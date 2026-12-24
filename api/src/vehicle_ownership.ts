import type { Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const inputSchema = z.object({
  shopId: z.string().trim().min(1), expectedRevision: z.number().int().nonnegative(),
  newOwnerName: z.string().trim().min(1).max(100), effectiveDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  reason: z.string().trim().min(1).max(300),
});

function historyLimit(raw?: string): number {
  const value = Number(raw || 50);
  return Number.isInteger(value) && value > 0 ? Math.min(value, 100) : 50;
}

function historyOffset(raw?: string): number {
  const value = Number(raw || 0);
  return Number.isSafeInteger(value) && value >= 0 ? Math.min(value, 1_000_000) : 0;
}

export function registerVehicleOwnershipRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/vehicles/:id/ownership-history', async c => {
    const requested = c.req.query('shop_id');
    const scope = resolveReadShopScope(c.get('actor'), requested);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const vehicleId = c.req.param('id');
    const vehicle = await c.env.DB.prepare(`SELECT id,ownership_revision AS ownershipRevision FROM vehicles v WHERE v.id=? AND EXISTS
      (SELECT 1 FROM job_cards j WHERE j.vehicle_id=v.id AND (? IS NULL OR j.shop_id=?))`).bind(vehicleId, scope.shopId, scope.shopId).first<{id:string;ownershipRevision:number}>();
    if (!vehicle) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle is not available in this branch.');
    const limit = historyLimit(c.req.query('limit'));
    const offset = historyOffset(c.req.query('offset'));
    const { results } = await c.env.DB.prepare(`SELECT e.id,e.revision,e.effective_date AS effectiveDate,
      e.reason,e.created_at AS recordedAt,u.display_name AS recordedBy,
      previous.name AS previousOwnerName,next.name AS nextOwnerName
      FROM vehicle_ownership_events e JOIN customers previous ON previous.id=e.previous_customer_id
      JOIN customers next ON next.id=e.next_customer_id JOIN users_profiles u ON u.id=e.actor_user_id
      WHERE e.vehicle_id=? AND (? IS NULL OR e.shop_id=?) ORDER BY e.revision DESC LIMIT ? OFFSET ?`)
      .bind(vehicleId, scope.shopId, scope.shopId, limit + 1, offset).all();
    return jsonSuccess(c, { ownershipRevision: vehicle.ownershipRevision, history: results.slice(0, limit),
      page: { limit, offset, hasMore: results.length > limit } });
  });

  app.post('/api/v1/vehicles/:id/ownership', async c => {
    const actor = c.get('actor');
    if (actor.role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only an owner admin can record a vehicle ownership change.');
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid ownership change details.'); }
    const parsed = inputSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter an owner name, effective date and reason.');
    const input = parsed.data;
    const d = new Date(`${input.effectiveDate}T00:00:00Z`);
    if (Number.isNaN(d.valueOf()) || d.toISOString().slice(0, 10) !== input.effectiveDate) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid effective date.');
    const scope = resolveWriteShopScope(actor, input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const previous = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
    if (previous) return previous.request_hash === hash
      ? new Response(previous.response_body, { status: previous.response_status, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } })
      : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    const vehicleId = c.req.param('id');
    const current = await c.env.DB.prepare(`SELECT v.customer_id AS customerId,v.ownership_revision AS revision,c.name AS ownerName
      FROM vehicles v JOIN customers c ON c.id=v.customer_id WHERE v.id=? AND EXISTS
      (SELECT 1 FROM job_cards j WHERE j.vehicle_id=v.id AND j.shop_id=?)`).bind(vehicleId, scope.shopId)
      .first<{customerId:string;revision:number;ownerName:string}>();
    if (!current) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle is not available in this branch.');
    if (current.revision !== input.expectedRevision) return jsonError(c, 409, 'CONFLICT', 'Ownership changed in another update. Reload the vehicle.');
    if (current.ownerName.trim().toLocaleLowerCase() === input.newOwnerName.toLocaleLowerCase()) return jsonError(c, 400, 'VALIDATION_ERROR', 'The new owner name matches the current owner.');
    const eventId = `own_${crypto.randomUUID()}`, customerId = `cust_${crypto.randomUUID()}`;
    const now = new Date().toISOString(), requestId = c.get('requestId');
    const responseBody = JSON.stringify({ data: { vehicleId, revision: input.expectedRevision + 1,
      previousOwnerName: current.ownerName, nextOwnerName: input.newOwnerName, effectiveDate: input.effectiveDate }, meta: { requestId } });
    try {
      const result = await c.env.DB.batch([
        c.env.DB.prepare('INSERT INTO customers (id,name,created_at) VALUES (?,?,?)').bind(customerId, input.newOwnerName, now),
        c.env.DB.prepare(`INSERT INTO vehicle_ownership_events
          (id,vehicle_id,shop_id,revision,previous_customer_id,next_customer_id,effective_date,reason,actor_user_id,created_at)
          VALUES (?,?,?,?,?,?,?,?,?,?)`).bind(eventId, vehicleId, scope.shopId, input.expectedRevision + 1,
            current.customerId, customerId, input.effectiveDate, input.reason, actor.id, now),
        c.env.DB.prepare(`INSERT INTO audit_logs(id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,?, 'vehicle_ownership', ?, ?, ? FROM vehicles WHERE id=? AND ownership_write_token=?`)
          .bind(crypto.randomUUID(), requestId, scope.shopId, actor.id, 'TRANSFER', vehicleId,
            JSON.stringify({revision:input.expectedRevision + 1,effectiveDate:input.effectiveDate,reason:input.reason}), now, vehicleId, eventId),
        c.env.DB.prepare(`INSERT INTO idempotency_keys(id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,? FROM vehicles WHERE id=? AND ownership_write_token=?`)
          .bind(crypto.randomUUID(),key,actor.id,route,hash,responseBody,now,vehicleId,eventId),
      ]);
      if (result[1]?.meta.changes !== 1) return jsonError(c, 409, 'CONFLICT', 'Ownership changed in another update. Reload the vehicle.');
      return new Response(responseBody, { headers: { 'content-type': 'application/json; charset=UTF-8' } });
    } catch (error) {
      const replay = await findIdempotencyRecord(c.env.DB, key, actor.id, route);
      if (replay) return replay.request_hash === hash
        ? new Response(replay.response_body, { status: replay.response_status, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } })
        : jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
      const message = error instanceof Error ? error.message : '';
      if (message.includes('VEHICLE_OWNERSHIP_STALE')) return jsonError(c, 409, 'CONFLICT', 'Ownership changed in another update. Reload the vehicle.');
      throw error;
    }
  });
}
