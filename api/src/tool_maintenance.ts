import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type Ctx = Context<Bindings>;
const recordSchema = z.object({
  eventType: z.enum(['MAINTENANCE', 'LOSS']),
  eventDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value => {
    const parsed = new Date(`${value}T00:00:00.000Z`);
    return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
  }),
  note: z.string().trim().min(1).max(500),
});

export function registerToolMaintenanceRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/tools/:id/condition-events', async c => {
    const tool = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM tools_register WHERE id = ?')
      .bind(c.req.param('id')).first<{ id: string; shopId: string }>();
    if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
    const scope = resolveReadShopScope(c.get('actor'), tool.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT id, event_type AS eventType, event_date AS eventDate,
      note, created_at AS createdAt FROM tool_condition_events WHERE tool_id = ? AND shop_id = ?
      ORDER BY created_at DESC, id DESC LIMIT 100`).bind(tool.id, scope.shopId).all();
    return jsonSuccess(c, { events: results });
  });

  app.post('/api/v1/tools/:id/condition-events', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid maintenance or loss details.'); }
    const parsed = recordSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a date and note for this record.');
    const input = parsed.data;
    const actor = c.get('actor');
    const route = `${c.req.method}:${c.req.path}`;
    const hash = await hashRequestBody(raw);
    const prior = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
    if (prior) return prior.request_hash === hash
      ? new Response(prior.response_body, { status: prior.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } })
      : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');

    const id = c.req.param('id');
    const tool = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM tools_register WHERE id = ?')
      .bind(id).first<{ id: string; shopId: string }>();
    if (!tool) return jsonError(c, 404, 'NOT_FOUND', 'Tool not found.');
    const scope = resolveWriteShopScope(actor, tool.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const at = new Date().toISOString();
    const eventId = crypto.randomUUID();
    const requestId = c.get('requestId');
    const responseBody = JSON.stringify({ data: { event: { id: eventId, toolId: id, shopId: scope.shopId,
      eventType: input.eventType, eventDate: input.eventDate, note: input.note, createdAt: at } }, meta: { requestId } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO tool_condition_events
          (id, tool_id, shop_id, event_type, event_date, note, actor_user_id, created_at)
          SELECT ?, t.id, t.shop_id, ?, ?, ?, ?, ? FROM tools_register t WHERE t.id = ? AND t.shop_id = ?`)
          .bind(eventId, input.eventType, input.eventDate, input.note, actor.id, at, id, scope.shopId),
        c.env.DB.prepare(`INSERT INTO audit_logs
          (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
          SELECT ?, ?, ?, ?, ?, 'tool', ?, ?, ? FROM tool_condition_events WHERE id = ? AND actor_user_id = ?`)
          .bind(crypto.randomUUID(), requestId, scope.shopId, actor.id, input.eventType, id,
            JSON.stringify({ eventId, eventDate: input.eventDate }), at, eventId, actor.id),
        c.env.DB.prepare(`INSERT INTO idempotency_keys
          (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
          SELECT ?, ?, ?, ?, ?, 200, ?, ? FROM tool_condition_events WHERE id = ? AND actor_user_id = ?`)
          .bind(crypto.randomUUID(), key, actor.id, route, hash, responseBody, at, eventId, actor.id),
      ]);
      if (batch[0]?.meta.changes !== 1) {
        const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
        if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
        return jsonError(c, 409, 'CONFLICT', 'The tool branch changed. Refresh and retry.');
      }
      return new Response(responseBody, { headers: { 'content-type': 'application/json' } });
    } catch (error) {
      const raced = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
      if (raced?.request_hash === hash) return new Response(raced.response_body, { status: raced.response_status, headers: { 'content-type': 'application/json', 'x-idempotent-replay': 'true' } });
      throw error;
    }
  });
}
