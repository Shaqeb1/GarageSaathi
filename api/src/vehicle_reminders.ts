import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type Ctx = Context<Bindings>;
const kinds = ['SERVICE', 'INSURANCE', 'PUC', 'WARRANTY'] as const;
const validDate = (value: string) => {
  const date = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
};
const createSchema = z.object({
  shopId: z.string().trim().min(1), vehicleId: z.string().trim().min(1),
  kind: z.enum(kinds), dueDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(validDate),
  note: z.string().trim().max(300).default(''),
});
const completeSchema = z.object({
  expectedRevision: z.number().int().nonnegative(),
  completionNote: z.string().trim().max(300).default(''),
});
const selectFields = `r.id, r.shop_id AS shopId, r.vehicle_id AS vehicleId,
 v.registration_display AS registration, v.make_model AS makeModel, cu.name AS customerName,
 r.reminder_kind AS kind, r.due_date AS dueDate, r.note, r.status,
 r.completion_note AS completionNote, r.revision, r.created_at AS createdAt,
 r.completed_at AS completedAt`;

async function replay(c: Ctx, key: string, hash: string, route: string) {
  const previous = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!previous) return null;
  if (previous.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(previous.response_body, { status: previous.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}

async function complete(c: Ctx, reminderId: string) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid completion details.'); }
  const parsed = completeSchema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Refresh the reminder and try again.');
  const hash = await hashRequestBody(raw);
  const route = `${c.req.method}:${c.req.path}`;
  const prior = await replay(c, key, hash, route);
  if (prior) return prior;
  const reminder = await c.env.DB.prepare(`SELECT ${selectFields} FROM vehicle_reminders r
    JOIN vehicles v ON v.id = r.vehicle_id JOIN customers cu ON cu.id = v.customer_id WHERE r.id = ?`)
    .bind(reminderId).first<Record<string, any>>();
  if (!reminder) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle reminder not found.');
  const scope = resolveWriteShopScope(c.get('actor'), reminder.shopId);
  if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
  const token = crypto.randomUUID();
  const at = new Date().toISOString();
  const revision = parsed.data.expectedRevision + 1;
  const responseBody = JSON.stringify({ data: { reminder: { ...reminder, status: 'DONE',
    completionNote: parsed.data.completionNote || null, completedAt: at, revision } },
    meta: { requestId: c.get('requestId') } });
  try {
    const results = await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE vehicle_reminders SET status='DONE', completion_note=?, completed_by=?, completed_at=?, revision=revision+1, write_token=?
        WHERE id=? AND shop_id=? AND status='OPEN' AND revision=?`)
        .bind(parsed.data.completionNote || null, c.get('actor').id, at, token, reminderId, scope.shopId, parsed.data.expectedRevision),
      c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
        SELECT ?,?,?,?,?, 'vehicle_reminder', ?, ?, ? FROM vehicle_reminders WHERE id=? AND write_token=?`)
        .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, 'COMPLETE', reminderId,
          JSON.stringify({ revision, completionNote: parsed.data.completionNote }), at, reminderId, token),
      c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
        SELECT ?,?,?,?,?,200,?,?,? FROM vehicle_reminders WHERE id=? AND write_token=?`)
        .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at, reminderId, token),
    ]);
    if (results[0]?.meta.changes !== 1) {
      const raced = await replay(c, key, hash, route);
      return raced ?? jsonError(c, 409, 'CONFLICT', 'This reminder changed. Refresh the list and try again.');
    }
    return new Response(responseBody, { headers: { 'content-type': 'application/json; charset=UTF-8' } });
  } catch (error) {
    const raced = await replay(c, key, hash, route);
    if (raced) return raced;
    throw error;
  }
}

export function registerVehicleReminderRoutes(app: Hono<Bindings>) {
  // One row per shop and vehicle. Never use another owner's visit to address the current customer.
  app.get('/api/v1/service-followups', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const offset = Number(c.req.query('offset') ?? 0);
    if (!Number.isSafeInteger(offset) || offset < 0) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid page.');
    }
    const search = (c.req.query('q') ?? '').trim().toUpperCase().replace(/\s+/g, '');
    const { results } = await c.env.DB.prepare(`
      WITH visits AS (
        SELECT j.shop_id AS shopId, v.id AS vehicleId, cu.id AS customerId,
          v.registration_display AS registration, v.make_model AS makeModel,
          cu.name AS customerName, MAX(j.business_date) AS lastServiceDate
        FROM job_cards j JOIN vehicles v ON j.vehicle_id=v.id AND j.customer_id=v.customer_id
        JOIN customers cu ON cu.id=j.customer_id
        WHERE j.stage='DELIVERED_AND_CLOSED' AND (?1 IS NULL OR j.shop_id=?1)
          AND (?2='' OR instr(v.registration_normalized,?2)>0
          OR instr(upper(replace(cu.name,' ','')),?2)>0 OR instr(upper(replace(v.make_model,' ','')),?2)>0)
        GROUP BY j.shop_id, v.id
      )
      SELECT visits.*, r.id AS reminderId, r.revision, r.due_date AS dueDate
      FROM visits LEFT JOIN vehicle_reminders r ON r.id=(
        SELECT id FROM vehicle_reminders WHERE vehicle_id=visits.vehicleId AND shop_id=visits.shopId
          AND reminder_kind='SERVICE' AND status='OPEN' AND due_date > visits.lastServiceDate
        ORDER BY due_date, id LIMIT 1
      )
      ORDER BY r.due_date IS NULL, r.due_date, lastServiceDate, shopId, vehicleId
      LIMIT 51 OFFSET ?3`).bind(scope.shopId,search,offset).all();
    return jsonSuccess(c, { visits: results.slice(0,50), hasMore: results.length > 50 });
  });

  app.get('/api/v1/vehicle-reminders', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT ${selectFields} FROM vehicle_reminders r
      JOIN vehicles v ON v.id = r.vehicle_id JOIN customers cu ON cu.id = v.customer_id
      WHERE (? IS NULL OR r.shop_id = ?)
      ORDER BY CASE r.status WHEN 'OPEN' THEN 0 ELSE 1 END, r.due_date, r.created_at DESC LIMIT 300`)
      .bind(scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { reminders: results });
  });

  app.post('/api/v1/vehicle-reminders', c => command(c, createSchema, async (input, write) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const vehicle = await c.env.DB.prepare(`SELECT v.id, v.registration_display AS registration, v.make_model AS makeModel,
      cu.name AS customerName FROM vehicles v JOIN customers cu ON cu.id=v.customer_id
      WHERE v.id=? AND EXISTS (SELECT 1 FROM job_cards j JOIN shops s ON s.id=j.shop_id
        WHERE j.vehicle_id=v.id AND j.shop_id=? AND s.is_active=1)`)
      .bind(input.vehicleId, scope.shopId).first<Record<string, string>>();
    if (!vehicle) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle is not available in this branch directory.');
    const id = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO vehicle_reminders (id,shop_id,vehicle_id,reminder_kind,due_date,note,created_by,created_at)
        VALUES (?,?,?,?,?,?,?,?)`).bind(id, scope.shopId, input.vehicleId, input.kind, input.dueDate,
        input.note, c.get('actor').id, write.at),
      audit(c, write, scope.shopId, 'CREATE', 'vehicle_reminder', id),
    ], { reminder: { id, shopId: scope.shopId, vehicleId: vehicle.id,
      registration: vehicle.registration, makeModel: vehicle.makeModel, customerName: vehicle.customerName, kind: input.kind,
      dueDate: input.dueDate, note: input.note, status: 'OPEN', completionNote: null, revision: 0,
      createdAt: write.at, completedAt: null } });
  }));

  app.post('/api/v1/vehicle-reminders/:id/complete', c => complete(c, c.req.param('id')));
}
