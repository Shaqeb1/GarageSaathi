import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type Ctx = Context<Bindings>;
const validDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value => {
  const date = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
});
const createSchema = z.object({
  shopId: z.string().trim().min(1),
  customerName: z.string().trim().min(1).max(80),
  customerId: z.string().trim().min(1).optional(),
  vehicleId: z.string().trim().min(1).optional(),
  phoneLast4: z.string().trim().regex(/^\d{4}$/).optional().or(z.literal('')),
  registration: z.string().trim().max(18).optional().or(z.literal('')),
  dueDate: validDate,
  note: z.string().trim().min(1).max(300),
});
const completeSchema = z.object({
  outcome: z.enum(['CONTACTED', 'NO_ANSWER', 'RESCHEDULED', 'DECLINED', 'OTHER']),
  outcomeNote: z.string().trim().max(300).optional().default(''),
});
const rescheduleSchema = z.object({
  expectedDueDate: validDate,
  dueDate: validDate,
  reason: z.string().trim().max(300).default(''),
}).refine(input => input.expectedDueDate !== input.dueDate);
const fields = `id, shop_id AS shopId, customer_name AS customerName, phone_last4 AS phoneLast4,
 customer_id AS customerId, vehicle_id AS vehicleId,
 registration, due_date AS dueDate, note, status, outcome, outcome_note AS outcomeNote,
 created_at AS createdAt, completed_at AS completedAt`;

async function command<T extends z.ZodType>(c: Ctx, schema: T, run: (input: z.output<T>, key: string, hash: string, route: string, at: string) => Promise<Response>) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid follow-up details.'); }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the follow-up details.');
  const hash = await hashRequestBody(raw);
  const route = `${c.req.method}:${c.req.path}`;
  const existing = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (existing) return existing.request_hash === hash
    ? new Response(existing.response_body, { status: existing.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } })
    : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  try {
    return await run(parsed.data, key, hash, route, new Date().toISOString());
  } catch (error) {
    // D1 may report a write error after a concurrent request with the same key
    // committed. Return its receipt when the exact request was already stored.
    const raced = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
    if (raced?.request_hash === hash) return new Response(raced.response_body, {
      status: raced.response_status,
      headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' },
    });
    throw error;
  }
}

export function registerFollowupRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/followups', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const offset = Number(c.req.query('offset') ?? 0);
    if (!Number.isSafeInteger(offset) || offset < 0) return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid offset.');
    const { results } = await c.env.DB.prepare(`SELECT ${fields} FROM followups WHERE (? IS NULL OR shop_id = ?)
      ORDER BY CASE status WHEN 'OPEN' THEN 0 ELSE 1 END, due_date, created_at DESC, id LIMIT 201 OFFSET ?`)
      .bind(scope.shopId, scope.shopId, offset).all();
    return jsonSuccess(c, { followups: results.slice(0, 200), hasMore: results.length > 200 });
  });

  app.post('/api/v1/followups', c => command(c, createSchema, async (input, key, hash, route, at) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    if (input.vehicleId && !input.customerId) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose the customer for this vehicle.');
    }
    if (input.customerId) {
      const link = await c.env.DB.prepare(`SELECT 1 FROM job_cards j JOIN vehicles v ON v.id=j.vehicle_id
        WHERE j.shop_id=?1 AND ((?3 IS NULL AND (j.customer_id=?2 OR v.customer_id=?2))
          OR (v.id=?3 AND v.customer_id=?2)) LIMIT 1`)
        .bind(scope.shopId, input.customerId, input.vehicleId ?? null).first();
      if (!link) return jsonError(c, 409, 'CONFLICT', 'Refresh this shop and check the customer and vehicle.');
    }
    const id = crypto.randomUUID();
    const response = JSON.stringify({ data: { followup: { id, shopId: scope.shopId, customerName: input.customerName,
      customerId: input.customerId ?? null, vehicleId: input.vehicleId ?? null,
      phoneLast4: input.phoneLast4 || null, registration: input.registration || null, dueDate: input.dueDate,
      note: input.note, status: 'OPEN', outcome: null, outcomeNote: null, createdAt: at, completedAt: null } },
      meta: { requestId: c.get('requestId') } });
    await c.env.DB.batch([
      c.env.DB.prepare(`INSERT INTO followups (id, shop_id, customer_name, phone_last4, registration, due_date,
        note, created_by, created_at, customer_id, vehicle_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(id, scope.shopId, input.customerName, input.phoneLast4 || null, input.registration || null,
          input.dueDate, input.note, c.get('actor').id, at, input.customerId ?? null, input.vehicleId ?? null),
      c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
        VALUES (?, ?, ?, ?, 'CREATE', 'followup', ?, ?, ?)`).bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, id, JSON.stringify({ dueDate: input.dueDate }), at),
      c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
        VALUES (?, ?, ?, ?, ?, 201, ?, ?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, response, at),
    ]);
    return new Response(response, { status: 201, headers: { 'content-type': 'application/json' } });
  }));

  app.post('/api/v1/followups/:id/complete', c => command(c, completeSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const row = await c.env.DB.prepare(`SELECT ${fields} FROM followups WHERE id = ?`).bind(id).first<Record<string, any>>();
    if (!row) return jsonError(c, 404, 'NOT_FOUND', 'Follow-up not found.');
    const scope = resolveWriteShopScope(c.get('actor'), row.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const token = crypto.randomUUID();
    const updated = { ...row, status: 'DONE', outcome: input.outcome, outcomeNote: input.outcomeNote || null, completedAt: at };
    const response = JSON.stringify({ data: { followup: updated }, meta: { requestId: c.get('requestId') } });
    const batch = await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE followups SET status = 'DONE', outcome = ?, outcome_note = ?, completed_by = ?, completed_at = ?, write_token = ?
        WHERE id = ? AND shop_id = ? AND status = 'OPEN'`).bind(input.outcome, input.outcomeNote || null, c.get('actor').id, at, token, id, scope.shopId),
      c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
        SELECT ?, ?, ?, ?, 'COMPLETE', 'followup', ?, ?, ? FROM followups WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, id, JSON.stringify({ outcome: input.outcome }), at, id, token),
      c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
        SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM followups WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, response, at, id, token),
    ]);
    if (batch[0]?.meta.changes !== 1) {
      const raced = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
      if (raced && raced.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      return jsonError(c, 409, 'CONFLICT', 'This follow-up was already completed. Refresh the list.');
    }
    return new Response(response, { headers: { 'content-type': 'application/json' } });
  }));

  app.post('/api/v1/followups/:id/reschedule', c => command(c, rescheduleSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const row = await c.env.DB.prepare(`SELECT ${fields} FROM followups WHERE id = ?`).bind(id).first<Record<string, any>>();
    if (!row) return jsonError(c, 404, 'NOT_FOUND', 'Follow-up not found.');
    const scope = resolveWriteShopScope(c.get('actor'), row.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const token = crypto.randomUUID();
    const updated = { ...row, dueDate: input.dueDate };
    const response = JSON.stringify({ data: { followup: updated }, meta: { requestId: c.get('requestId') } });
    const batch = await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE followups SET due_date = ?, write_token = ?
        WHERE id = ? AND shop_id = ? AND status = 'OPEN' AND due_date = ?`)
        .bind(input.dueDate, token, id, scope.shopId, input.expectedDueDate),
      c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
        SELECT ?, ?, ?, ?, 'RESCHEDULE', 'followup', ?, ?, ? FROM followups WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, id,
          JSON.stringify({ previousDueDate: input.expectedDueDate, dueDate: input.dueDate, reason: input.reason }), at, id, token),
      c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
        SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM followups WHERE id = ? AND write_token = ?`)
        .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, response, at, id, token),
    ]);
    if (batch[0]?.meta.changes !== 1) {
      const raced = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
      if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      return jsonError(c, 409, 'CONFLICT', 'This follow-up was completed or its date changed. Refresh the list.');
    }
    return new Response(response, { headers: { 'content-type': 'application/json' } });
  }));
}
