import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { nowUtcIso } from './lib/date.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type LinkContext = Context<Bindings>;
const linkSchema = z.object({ jobId: z.string().trim().min(1).max(100) });
const unlinkSchema = z.object({ expectedLinkId: z.string().trim().min(1).max(100) });

async function replay(c: LinkContext, key: string, route: string, hash: string) {
  const old = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!old) return null;
  if (old.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(old.response_body, { status: old.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}

async function readCommand<T extends z.ZodType>(c: LinkContext, schema: T) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return { error: jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.') } as const;
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return { error: jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid request.') } as const; }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return { error: jsonError(c, 400, 'VALIDATION_ERROR', 'Check the link details.') } as const;
  const hash = await hashRequestBody(raw);
  const route = c.req.method + ':' + c.req.path;
  return { key, hash, route, data: parsed.data } as const;
}

export function registerAppointmentJobLinkRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/appointments/:id/linkable-jobs', async c => {
    const appointment = await c.env.DB.prepare(`SELECT id, shop_id AS shopId,
      UPPER(REPLACE(registration_display, ' ', '')) AS registrationNormalized, status
      FROM appointments WHERE id=?`).bind(c.req.param('id')).first<{
        id: string; shopId: string; registrationNormalized: string; status: string;
      }>();
    if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
    const scope = resolveReadShopScope(c.get('actor'), appointment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const existing = await c.env.DB.prepare(`SELECT l.id, l.job_id AS jobId, j.job_number AS jobNumber,
      j.stage, l.created_at AS linkedAt FROM appointment_job_links l
      JOIN job_cards j ON j.id=l.job_id WHERE l.appointment_id=? AND l.is_active=1`)
      .bind(appointment.id).first();
    // Cancelled appointments may still need their existing association removed,
    // but they cannot be given a new one.
    if (appointment.status === 'CANCELLED') {
      if (!existing) return jsonError(c, 409, 'CONFLICT', 'Cancelled appointments cannot be linked.');
      return jsonSuccess(c, { jobs: [], linkedJob: existing });
    }
    const { results } = await c.env.DB.prepare(`SELECT j.id, j.job_number AS jobNumber, j.stage,
      j.complaint_summary AS complaintSummary, j.created_at AS createdAt
      FROM job_cards j JOIN vehicles v ON v.id=j.vehicle_id
      WHERE j.shop_id=? AND v.registration_normalized=?
        AND NOT EXISTS (SELECT 1 FROM appointment_job_links l WHERE l.job_id=j.id AND l.is_active=1)
      ORDER BY j.created_at DESC LIMIT 100`).bind(scope.shopId, appointment.registrationNormalized).all();
    return jsonSuccess(c, { jobs: results, linkedJob: existing ?? null });
  });

  app.post('/api/v1/appointments/:id/job-link', async c => {
    const command = await readCommand(c, linkSchema);
    if ('error' in command) return command.error;
    const appointmentId = c.req.param('id');
    const appointment = await c.env.DB.prepare('SELECT shop_id AS shopId, status FROM appointments WHERE id=?')
      .bind(appointmentId).first<{ shopId: string; status: string }>();
    if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
    const scope = resolveWriteShopScope(c.get('actor'), appointment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const prior = await replay(c, command.key, command.route, command.hash);
    if (prior) return prior;
    if (appointment.status === 'CANCELLED') return jsonError(c, 409, 'CONFLICT', 'Cancelled appointments cannot be linked.');
    const targetJob = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id=?')
      .bind(command.data.jobId).first<{ shopId: string }>();
    if (!targetJob) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    if (targetJob.shopId !== scope.shopId) return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'The job belongs to a different branch.');

    const id = crypto.randomUUID();
    const at = nowUtcIso();
    const requestId = c.get('requestId');
    const actorId = c.get('actor').id;
    const receipt = c.env.DB.prepare(`INSERT INTO idempotency_keys
      (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
      SELECT ?,?,?,?,?,200,json_object('data',json_object('link',json_object(
        'id',l.id,'appointmentId',l.appointment_id,'jobId',l.job_id,'shopId',l.shop_id,
        'createdAt',l.created_at,'isActive',json('true'))),
        'meta',json_object('requestId',?)),? FROM appointment_job_links l WHERE l.id=? AND l.is_active=1`)
      .bind(crypto.randomUUID(), command.key, actorId, command.route, command.hash, requestId, at, id);
    const audit = c.env.DB.prepare(`INSERT INTO audit_logs
      (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
      SELECT ?,?,?,?,?, 'appointment_job_link', ?, ? FROM appointment_job_links WHERE id=? AND is_active=1`)
      .bind(crypto.randomUUID(), requestId, scope.shopId, actorId, 'LINK', id, at, id);
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO appointment_job_links
          (id,appointment_id,job_id,shop_id,linked_by_user_id,created_at)
          VALUES (?,?,?,?,?,?)`).bind(id, appointmentId, command.data.jobId, scope.shopId, actorId, at),
        audit,
        receipt,
      ]);
    } catch (error) {
      const raced = await replay(c, command.key, command.route, command.hash);
      if (raced) return raced;
      const detail = error instanceof Error ? error.message : '';
      if (/appointment_job_links|appointment job link scope or registration mismatch/.test(detail)) {
        return jsonError(c, 409, 'CONFLICT', 'The appointment or job already has an active link, or their registrations no longer match. Refresh and try again.');
      }
      throw error;
    }
    return (await replay(c, command.key, command.route, command.hash)) ??
      jsonError(c, 409, 'CONFLICT', 'The appointment or job changed. Refresh and try again.');
  });

  app.post('/api/v1/appointments/:id/job-link/remove', async c => {
    const command = await readCommand(c, unlinkSchema);
    if ('error' in command) return command.error;
    const appointmentId = c.req.param('id');
    const appointment = await c.env.DB.prepare('SELECT shop_id AS shopId FROM appointments WHERE id=?')
      .bind(appointmentId).first<{ shopId: string }>();
    if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
    const scope = resolveWriteShopScope(c.get('actor'), appointment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const prior = await replay(c, command.key, command.route, command.hash);
    if (prior) return prior;

    const id = command.data.expectedLinkId;
    const token = crypto.randomUUID();
    const at = nowUtcIso();
    const requestId = c.get('requestId');
    const actorId = c.get('actor').id;
    const receipt = c.env.DB.prepare(`INSERT INTO idempotency_keys
      (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
      SELECT ?,?,?,?,?,200,json_object('data',json_object('link',json_object(
        'id',l.id,'appointmentId',l.appointment_id,'jobId',l.job_id,'shopId',l.shop_id,
        'createdAt',l.created_at,'isActive',json('false'),'unlinkedAt',l.unlinked_at)),
        'meta',json_object('requestId',?)),? FROM appointment_job_links l
      WHERE l.id=? AND l.is_active=0 AND l.unlink_write_token=?`)
      .bind(crypto.randomUUID(), command.key, actorId, command.route, command.hash, requestId, at, id, token);
    const audit = c.env.DB.prepare(`INSERT INTO audit_logs
      (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
      SELECT ?,?,?,?,?, 'appointment_job_link', ?, ? FROM appointment_job_links
      WHERE id=? AND is_active=0 AND unlink_write_token=?`)
      .bind(crypto.randomUUID(), requestId, scope.shopId, actorId, 'UNLINK', id, at, id, token);
    await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE appointment_job_links
        SET is_active=0,unlinked_at=?,unlinked_by_user_id=?,unlink_write_token=?
        WHERE id=? AND appointment_id=? AND shop_id=? AND is_active=1`)
        .bind(at, actorId, token, id, appointmentId, scope.shopId),
      audit,
      receipt,
    ]);
    return (await replay(c, command.key, command.route, command.hash)) ??
      jsonError(c, 409, 'CONFLICT', 'The active appointment link changed. Refresh before removing it.');
  });
}
