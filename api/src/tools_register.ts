import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { command, finish, audit } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type Ctx = Context<Bindings>;
const createSchema = z.object({
  shopId: z.string().trim().min(1), name: z.string().trim().min(1).max(100),
  category: z.string().trim().max(60).default(''), serialNumber: z.string().trim().max(80).default(''),
  note: z.string().trim().max(250).default(''),
});
const mutationSchema = z.object({
  expectedRevision: z.number().int().nonnegative(),
  personName: z.string().trim().min(1).max(80),
  note: z.string().trim().max(250).default(''),
});
const transferSchema = z.object({
  toShopId: z.string().trim().min(1), expectedRevision: z.number().int().nonnegative(),
  personName: z.string().trim().min(1).max(80), note: z.string().trim().max(250).default(''),
});
const availabilitySchema = z.object({
  expectedRevision: z.number().int().nonnegative(),
  reason: z.string().trim().min(1).max(500),
});
const toolFields = `id, shop_id AS shopId, name, category, serial_number AS serialNumber, note,
 status, custodian_name AS custodianName, availability_hold AS availabilityHold, revision, created_at AS createdAt`;

async function mutationCommand<T extends z.ZodType>(c: Ctx, schema: T, action: 'ISSUE' | 'RETURN') {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid custody details.'); }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a name and refresh the tool record.');
  const input = parsed.data as z.output<typeof mutationSchema>;
  const hash = await hashRequestBody(raw);
  const route = `${c.req.method}:${c.req.path}`;
  const actor = c.get('actor');
  const prior = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
  if (prior) return prior.request_hash === hash
    ? new Response(prior.response_body, { status: prior.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } })
    : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');

  const id = c.req.param('id');
  const tool = await c.env.DB.prepare(`SELECT ${toolFields} FROM tools_register WHERE id = ?`).bind(id).first<Record<string, any>>();
  if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
  const scope = resolveWriteShopScope(actor, tool.shopId);
  if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
  const nextStatus = action === 'ISSUE' ? 'ISSUED' : 'AVAILABLE';
  const custodian = action === 'ISSUE' ? input.personName : null;
  const at = new Date().toISOString();
  const token = crypto.randomUUID();
  const nextRevision = input.expectedRevision + 1;
  const responseBody = JSON.stringify({ data: { tool: { ...tool, status: nextStatus, custodianName: custodian, revision: nextRevision } }, meta: { requestId: c.get('requestId') } });
  try {
    const batch = await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE tools_register SET status = ?, custodian_name = ?, revision = revision + 1, write_token = ?
        WHERE id = ? AND shop_id = ? AND revision = ? AND status = ? AND (? = 'RETURN' OR availability_hold = 0)`)
        .bind(nextStatus, custodian, token, id, scope.shopId, input.expectedRevision, action === 'ISSUE' ? 'AVAILABLE' : 'ISSUED', action),
      c.env.DB.prepare(`INSERT INTO tool_events (id, tool_id, shop_id, action, person_name, custodian_after, note, revision, actor_user_id, created_at)
        SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ? FROM tools_register WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), id, scope.shopId, action, input.personName, custodian, input.note, nextRevision, actor.id, at, id, token),
      c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
        SELECT ?, ?, ?, ?, ?, 'tool', ?, ?, ? FROM tools_register WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, actor.id, action, id, JSON.stringify({ personName: input.personName, revision: nextRevision }), at, id, token),
      c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
        SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM tools_register WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), key, actor.id, route, hash, responseBody, at, id, token),
    ]);
    if (batch[0]?.meta.changes !== 1) {
      const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
      if (raced && raced.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      return jsonError(c, 409, 'CONFLICT', 'This tool changed or is unavailable. Refresh it and try again.');
    }
    return new Response(responseBody, { headers: { 'content-type': 'application/json' } });
  } catch (error) {
    const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
    if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
    throw error;
  }
}

export function registerToolsRegisterRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/tools', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT ${toolFields} FROM tools_register WHERE (? IS NULL OR shop_id = ?)
      ORDER BY CASE status WHEN 'ISSUED' THEN 0 ELSE 1 END, name COLLATE NOCASE LIMIT 300`)
      .bind(scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { tools: results });
  });
  app.get('/api/v1/tools/:id/history', async c => {
    const tool = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM tools_register WHERE id = ?').bind(c.req.param('id')).first<{id: string; shopId: string}>();
    if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
    const scope = resolveReadShopScope(c.get('actor'), tool.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const historyShop = c.get('actor').role === 'OWNER_ADMIN' ? null : scope.shopId;
    const { results } = await c.env.DB.prepare(`SELECT id, action, person_name AS personName, custodian_after AS custodianAfter,
      note, revision, created_at AS createdAt FROM tool_events
      WHERE tool_id = ? AND (? IS NULL OR shop_id = ?) ORDER BY revision DESC LIMIT 100`)
      .bind(tool.id, historyShop, historyShop).all();
    const { results: transfers } = await c.env.DB.prepare(`SELECT id, from_shop_id AS fromShopId, to_shop_id AS toShopId,
      person_name AS personName, note, revision, created_at AS createdAt FROM tool_transfer_events WHERE tool_id = ?
      AND (? IS NULL OR from_shop_id = ? OR to_shop_id = ?)
      ORDER BY revision DESC LIMIT 100`).bind(tool.id, historyShop, historyShop, historyShop).all();
    const { results: availability } = await c.env.DB.prepare(`SELECT id, action, reason, shop_id AS shopId,
      revision, created_at AS createdAt FROM tool_availability_events WHERE tool_id = ?
      AND (? IS NULL OR shop_id = ?) ORDER BY revision DESC LIMIT 100`)
      .bind(tool.id, historyShop, historyShop).all();
    const { results: timeline } = await c.env.DB.prepare(`
      SELECT eventId, eventType, action, shopId, personName, note, createdAt, revision,
        fromShopId, toShopId, eventDate, actorName
      FROM (
        SELECT e.id AS eventId, 'CUSTODY' AS eventType, e.action, e.shop_id AS shopId,
          e.person_name AS personName, e.note, e.created_at AS createdAt, e.revision,
          NULL AS fromShopId, NULL AS toShopId, NULL AS eventDate, u.display_name AS actorName
        FROM tool_events e JOIN users_profiles u ON u.id=e.actor_user_id
        WHERE e.tool_id=?1 AND (?2 IS NULL OR e.shop_id=?2)
        UNION ALL
        SELECT t.id, 'TRANSFER', 'TRANSFER', t.from_shop_id, t.person_name, t.note, t.created_at, t.revision,
          t.from_shop_id, t.to_shop_id, NULL, u.display_name
        FROM tool_transfer_events t JOIN users_profiles u ON u.id=t.actor_user_id
        WHERE t.tool_id=?1 AND (?2 IS NULL OR t.from_shop_id=?2 OR t.to_shop_id=?2)
        UNION ALL
        SELECT a.id, 'AVAILABILITY', a.action, a.shop_id, NULL, a.reason, a.created_at, a.revision,
          NULL, NULL, NULL, u.display_name
        FROM tool_availability_events a JOIN users_profiles u ON u.id=a.actor_user_id
        WHERE a.tool_id=?1 AND (?2 IS NULL OR a.shop_id=?2)
        UNION ALL
        SELECT c.id, 'CONDITION', c.event_type, c.shop_id, NULL, c.note, c.created_at, NULL,
          NULL, NULL, c.event_date, u.display_name
        FROM tool_condition_events c JOIN users_profiles u ON u.id=c.actor_user_id
        WHERE c.tool_id=?1 AND (?2 IS NULL OR c.shop_id=?2)
      ) ORDER BY createdAt DESC, eventId DESC LIMIT 300`)
      .bind(tool.id, historyShop).all();
    return jsonSuccess(c, { events: results, transfers, availability, timeline, timelineLimit: 300 });
  });
  app.post('/api/v1/tools', c => command(c, createSchema, async (input, write) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const id = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO tools_register (id, shop_id, name, category, serial_number, note, created_by, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(id, scope.shopId, input.name, input.category, input.serialNumber, input.note, c.get('actor').id, write.at),
      audit(c, write, scope.shopId, 'CREATE', 'tool', id),
    ], { tool: { id, shopId: scope.shopId, name: input.name, category: input.category, serialNumber: input.serialNumber,
      note: input.note, status: 'AVAILABLE', custodianName: null, availabilityHold: 0, revision: 0, createdAt: write.at } });
  }));
  app.post('/api/v1/tools/:id/issue', c => mutationCommand(c, mutationSchema, 'ISSUE'));
  app.post('/api/v1/tools/:id/return', c => mutationCommand(c, mutationSchema, 'RETURN'));
  const setAvailability = (action: 'HOLD' | 'RELEASE') => async (c: Ctx) => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid availability details.'); }
    const parsed = availabilitySchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason and refresh the tool record.');
    const actor = c.get('actor');
    const route = `${c.req.method}:${c.req.path}`;
    const hash = await hashRequestBody(raw);
    const prior = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
    if (prior) return prior.request_hash === hash
      ? new Response(prior.response_body, { status: prior.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } })
      : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    const id = c.req.param('id');
    const tool = await c.env.DB.prepare(`SELECT ${toolFields} FROM tools_register WHERE id = ?`).bind(id).first<Record<string, any>>();
    if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
    const scope = resolveWriteShopScope(actor, tool.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const nextHold = action === 'HOLD' ? 1 : 0;
    const at = new Date().toISOString();
    const token = crypto.randomUUID();
    const eventId = crypto.randomUUID();
    const revision = parsed.data.expectedRevision + 1;
    const responseBody = JSON.stringify({ data: { tool: { ...tool, availabilityHold: nextHold, revision } }, meta: { requestId: c.get('requestId') } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE tools_register SET availability_hold = ?, revision = revision + 1, write_token = ?
          WHERE id = ? AND shop_id = ? AND revision = ? AND availability_hold = ?`)
          .bind(nextHold, token, id, scope.shopId, parsed.data.expectedRevision, 1 - nextHold),
        c.env.DB.prepare(`INSERT INTO tool_availability_events (id, tool_id, shop_id, action, reason, revision, actor_user_id, created_at)
          SELECT ?, id, shop_id, ?, ?, ?, ?, ? FROM tools_register WHERE id = ? AND write_token = ?`)
          .bind(eventId, action, parsed.data.reason, revision, actor.id, at, id, token),
        c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
          SELECT ?, ?, ?, ?, ?, 'tool', ?, ?, ? FROM tool_availability_events WHERE id = ?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, actor.id, action, id, JSON.stringify({ eventId, revision, reason: parsed.data.reason }), at, eventId),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
          SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM tool_availability_events WHERE id = ?`)
          .bind(crypto.randomUUID(), key, actor.id, route, hash, responseBody, at, eventId),
      ]);
      if (batch[0]?.meta.changes !== 1) {
        const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
        if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
        return jsonError(c, 409, 'CONFLICT', 'This tool changed. Refresh its record and retry.');
      }
      return new Response(responseBody, { headers: { 'content-type': 'application/json' } });
    } catch (error) {
      const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
      if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      throw error;
    }
  };
  app.post('/api/v1/tools/:id/hold', setAvailability('HOLD'));
  app.post('/api/v1/tools/:id/release', setAvailability('RELEASE'));
  app.post('/api/v1/tools/:id/transfer', async c => {
    const actor = c.get('actor');
    if (actor.role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can transfer tools between branches.');
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid transfer details.'); }
    const parsed = transferSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a destination and enter who is transferring the tool.');
    const input = parsed.data;
    const route = `${c.req.method}:${c.req.path}`;
    const hash = await hashRequestBody(raw);
    const prior = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
    if (prior) return prior.request_hash === hash
      ? new Response(prior.response_body, { status: prior.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } })
      : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    const id = c.req.param('id');
    const tool = await c.env.DB.prepare(`SELECT ${toolFields} FROM tools_register WHERE id = ?`).bind(id).first<Record<string, any>>();
    if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
    const scope = resolveWriteShopScope(actor, tool.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    if (tool.status !== 'AVAILABLE' || tool.availabilityHold !== 0) return jsonError(c, 409, 'CONFLICT', 'Return the tool and release any availability hold before transferring it.');
    if (tool.shopId === input.toShopId) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a different branch.');
    const destination = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.toShopId).first();
    if (!destination) return jsonError(c, 404, 'NOT_FOUND', 'Destination branch not found.');
    const at = new Date().toISOString();
    const nextRevision = input.expectedRevision + 1;
    const eventId = crypto.randomUUID();
    const token = crypto.randomUUID();
    const responseBody = JSON.stringify({ data: { tool: { ...tool, shopId: input.toShopId, revision: nextRevision }, transfer: { id: eventId, fromShopId: tool.shopId, toShopId: input.toShopId, personName: input.personName, note: input.note, createdAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE tools_register SET shop_id = ?, revision = revision + 1, write_token = ?
          WHERE id = ? AND shop_id = ? AND revision = ? AND status = 'AVAILABLE' AND availability_hold = 0`)
          .bind(input.toShopId, token, id, tool.shopId, input.expectedRevision),
        c.env.DB.prepare(`INSERT INTO tool_transfer_events (id, tool_id, from_shop_id, to_shop_id, person_name, note, revision, actor_user_id, created_at)
          SELECT ?, ?, ?, ?, ?, ?, ?, ?, ? FROM tools_register WHERE id = ? AND shop_id = ? AND write_token = ?`)
          .bind(eventId, id, tool.shopId, input.toShopId, input.personName, input.note, nextRevision, actor.id, at, id, input.toShopId, token),
        c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
          SELECT ?, ?, ?, ?, 'TRANSFER', 'tool', ?, ?, ? FROM tool_transfer_events WHERE id = ?`)
          .bind(crypto.randomUUID(), c.get('requestId'), tool.shopId, actor.id, id, JSON.stringify({ fromShopId: tool.shopId, toShopId: input.toShopId, eventId }), at, eventId),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
          SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM tool_transfer_events WHERE id = ?`)
          .bind(crypto.randomUUID(), key, actor.id, route, hash, responseBody, at, eventId),
      ]);
      if (batch[0]?.meta.changes !== 1) {
        const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
        if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
        return jsonError(c, 409, 'CONFLICT', 'This tool changed. Refresh the record before transferring it.');
      }
      return new Response(responseBody, { headers: { 'content-type': 'application/json' } });
    } catch (error) {
      const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
      if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      throw error;
    }
  });
}
