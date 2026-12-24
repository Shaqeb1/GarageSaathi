import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { nowUtcIso } from './lib/date.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type AppointmentContext = Context<Bindings>;
const createSchema = z.object({
  shopId: z.string().trim().min(1), customerName: z.string().trim().min(1).max(100),
  phone: z.string().trim().min(7).max(20), registration: z.string().trim().min(4).max(18).regex(/^[A-Za-z0-9 ]+$/),
  scheduledAt: z.string().datetime({ offset: true }), concern: z.string().trim().min(1).max(500),
});
const statusSchema = z.object({ expectedStatus: z.literal('BOOKED'), status: z.enum(['ARRIVED', 'CANCELLED']) });
const rescheduleSchema = z.object({
  expectedScheduledAt: z.string().datetime({ offset: true }),
  scheduledAt: z.string().datetime({ offset: true }),
});
const rowSelect = `SELECT a.id, a.appointment_number AS appointmentNumber, a.shop_id AS shopId,
 a.customer_name AS customerName, a.phone, a.registration_display AS registration,
 a.scheduled_at AS scheduledAt, a.concern, a.status, a.created_at AS createdAt,
 l.id AS linkedJobLinkId, l.job_id AS linkedJobId, j.job_number AS linkedJobNumber,
 j.stage AS linkedJobStage, l.created_at AS linkedJobCreatedAt
 FROM appointments a LEFT JOIN appointment_job_links l ON l.appointment_id=a.id AND l.is_active=1
 LEFT JOIN job_cards j ON j.id=l.job_id`;

async function replay(c: AppointmentContext, key: string, route: string, hash: string) {
  const old = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!old) return null;
  if (old.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(old.response_body, { status: old.response_status, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}
async function command<T extends z.ZodType>(c: AppointmentContext, schema: T, run: (input: z.output<T>, key: string, hash: string, route: string, at: string) => Promise<Response>) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid request.'); }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the appointment details.');
  const hash = await hashRequestBody(raw); const route = c.req.method + ':' + c.req.path;
  const previous = await replay(c, key, route, hash); if (previous) return previous;
  try { return await run(parsed.data, key, hash, route, nowUtcIso()); }
  catch (error) {
    const raced = await replay(c, key, route, hash);
    if (raced) return raced;
    const message = error instanceof Error ? error.message : '';
    if (message.includes('UNIQUE constraint failed: appointments.shop_id, appointments.appointment_number')) {
      return jsonError(c, 409, 'CONFLICT', 'Another appointment was saved at the same time. Please retry.');
    }
    throw error;
  }
}
function receipt(c: AppointmentContext, key: string, hash: string, route: string, at: string, id: string, token?: string) {
  return c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
    SELECT ?,?,?,?,?,201,json_object('data',json_object('appointment',json_object(
      'id',id,'appointmentNumber',appointment_number,'shopId',shop_id,'customerName',customer_name,'phone',phone,
      'registration',registration_display,'scheduledAt',scheduled_at,'concern',concern,'status',status,'createdAt',created_at)),
      'meta',json_object('requestId',?)),? FROM appointments WHERE id=? ${token ? 'AND status_write_token=?' : ''}`)
    .bind(...[crypto.randomUUID(), key, c.get('actor').id, route, hash, c.get('requestId'), at, id, ...(token ? [token] : [])]);
}
function audit(c: AppointmentContext, shopId: string, id: string, action: string, at: string, token?: string) {
  return c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
    SELECT ?,?,?,?,?, 'appointment', ?, ? FROM appointments WHERE id=? ${token ? 'AND status_write_token=?' : ''}`)
    .bind(...[crypto.randomUUID(), c.get('requestId'), shopId, c.get('actor').id, action, id, at, id, ...(token ? [token] : [])]);
}

function listLimit(raw?: string): number {
  const value = Number(raw || 100);
  return Number.isInteger(value) && value > 0 ? Math.min(value, 100) : 100;
}

function listOffset(raw?: string): number {
  const value = Number(raw || 0);
  return Number.isSafeInteger(value) && value >= 0 ? Math.min(value, 1_000_000) : 0;
}

export function registerAppointmentsRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/appointments', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const limit = listLimit(c.req.query('limit'));
    const offset = listOffset(c.req.query('offset'));
    const { results } = await c.env.DB.prepare(rowSelect + " WHERE (? IS NULL OR a.shop_id=?) ORDER BY CASE WHEN a.status = 'BOOKED' THEN 0 ELSE 1 END, a.scheduled_at ASC, a.id LIMIT ? OFFSET ?").bind(scope.shopId, scope.shopId, limit + 1, offset).all();
    const hasMore = results.length > limit;
    const appointments = results.slice(0, limit).map(row => {
      const { linkedJobLinkId, linkedJobId, linkedJobNumber, linkedJobStage, linkedJobCreatedAt, ...appointment } = row as Record<string, unknown>;
      return { ...appointment, linkedJobId: linkedJobId ?? null,
        linkedJobNumber: linkedJobNumber ?? null, linkedJobStage: linkedJobStage ?? null,
        jobLink: linkedJobLinkId ? {
        id: linkedJobLinkId, jobId: linkedJobId, jobNumber: linkedJobNumber,
        stage: linkedJobStage, linkedAt: linkedJobCreatedAt,
      } : null };
    });
    return jsonSuccess(c, { appointments, page: { limit, offset, hasMore } });
  });
  app.post('/api/v1/appointments', c => command(c, createSchema, async (input, key, hash, route, at) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id=? AND is_active=1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const id = crypto.randomUUID();
    await c.env.DB.batch([
      c.env.DB.prepare(`INSERT INTO appointments (id,appointment_number,shop_id,customer_name,phone,registration_display,scheduled_at,concern,status,created_by_user_id,created_at)
       SELECT ?,COALESCE(MAX(appointment_number),0)+1,?,?,?,?,?,?,'BOOKED',?,? FROM appointments WHERE shop_id=?`)
        .bind(id, scope.shopId, input.customerName, input.phone, input.registration.toUpperCase(), new Date(input.scheduledAt).toISOString(), input.concern, c.get('actor').id, at, scope.shopId),
      audit(c, scope.shopId, id, 'CREATE', at), receipt(c, key, hash, route, at, id),
    ]);
    return (await replay(c, key, route, hash))!;
  }));
  app.post('/api/v1/appointments/:id/status', c => command(c, statusSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const appointment = await c.env.DB.prepare('SELECT shop_id AS shopId FROM appointments WHERE id=?').bind(id).first<{shopId:string}>();
    if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
    const scope = resolveWriteShopScope(c.get('actor'), appointment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const token = crypto.randomUUID();
    await c.env.DB.batch([
      c.env.DB.prepare('UPDATE appointments SET status=?,status_write_token=? WHERE id=? AND status=?').bind(input.status, token, id, input.expectedStatus),
      audit(c, scope.shopId, id, input.status, at, token), receipt(c, key, hash, route, at, id, token),
    ]);
    return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'The appointment changed. Refresh and try again.');
  }));
  app.post('/api/v1/appointments/:id/reschedule', c => command(c, rescheduleSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const appointment = await c.env.DB.prepare('SELECT shop_id AS shopId FROM appointments WHERE id=?').bind(id).first<{shopId:string}>();
    if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
    const scope = resolveWriteShopScope(c.get('actor'), appointment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const expected = new Date(input.expectedScheduledAt).toISOString();
    const scheduled = new Date(input.scheduledAt).toISOString();
    if (expected === scheduled) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a different appointment time.');
    const token = crypto.randomUUID();
    await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE appointments SET scheduled_at=?,status_write_token=?
        WHERE id=? AND shop_id=? AND status='BOOKED' AND scheduled_at=?`)
        .bind(scheduled, token, id, scope.shopId, expected),
      audit(c, scope.shopId, id, 'RESCHEDULE', at, token),
      receipt(c, key, hash, route, at, id, token),
    ]);
    return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'The appointment changed or is no longer booked. Refresh and try again.');
  }));
}
