import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type Ctx = Context<Bindings>;

function validPhone(value: string): boolean {
  if (value === '') return true;
  if (!/^[+0-9().\-\s]+$/.test(value) || (value.match(/\+/g)?.length ?? 0) > 1) return false;
  if (value.includes('+') && !value.trimStart().startsWith('+')) return false;
  const digits = value.replace(/\D/g, '');
  if (digits.length < 7 || digits.length > 15) return false;
  // A 00 international prefix and common Indian trunk form are accepted;
  // otherwise the digit count is compatible with domestic or E.164 numbers.
  if (digits.startsWith('00') && digits.length < 9) return false;
  return true;
}
const updateSchema = z.object({
  shopId: z.string().trim().min(1),
  phone: z.string().trim().max(30).refine(validPhone, 'Enter a valid phone number or leave it blank to clear the contact.'),
  expectedRevision: z.number().int().nonnegative(),
});
const contactCheckSchema = z.object({
  shopId:z.string().trim().min(1), expectedRevision:z.number().int().nonnegative(),
  phoneRevision:z.number().int().positive(), expectedEventId:z.string().max(80).default(''),
  action:z.enum(['CONFIRM','REVOKE']), note:z.string().trim().min(1).max(300),
});
const communicationSchema = z.object({
  channel: z.enum(['PHONE', 'SMS', 'WHATSAPP', 'OTHER']),
  outcome: z.enum(['ATTEMPTED', 'SENT', 'REACHED', 'NO_ANSWER', 'DECLINED', 'OTHER']),
  note: z.string().trim().max(300).default(''),
  estimateRevisionId: z.string().trim().min(1).max(128).optional(),
});
const communicationVoidSchema = z.object({ reason: z.string().trim().min(1).max(300) });
const preferenceSchema = z.object({
  shopId: z.string().trim().min(1),
  expectedRevision: z.number().int().nonnegative(),
  phone: z.enum(['UNKNOWN', 'PREFERRED', 'OPTED_OUT']),
  sms: z.enum(['UNKNOWN', 'PREFERRED', 'OPTED_OUT']),
  whatsapp: z.enum(['UNKNOWN', 'PREFERRED', 'OPTED_OUT']),
});

async function findCustomer(c: Ctx, customerId: string, shopId: string) {
  return c.env.DB.prepare(`SELECT c.id, c.name AS customerName, c.phone_last4 AS directoryPhoneLast4,
      cc.phone_last4 AS phoneLast4, c.contact_revision AS revision, cc.phone_number AS phone, cc.revision AS phoneRevision
    FROM customers c LEFT JOIN customer_contacts cc ON cc.customer_id = c.id AND cc.shop_id = ?
    WHERE c.id = ? AND EXISTS (SELECT 1 FROM job_cards j WHERE j.customer_id = c.id AND j.shop_id = ?)`)
    .bind(shopId, customerId, shopId)
    .first<{id:string;customerName:string;phoneLast4:string|null;directoryPhoneLast4:string|null;revision:number;phone:string|null;phoneRevision:number|null}>();
}

async function replay(c: Ctx, key: string, hash: string, route: string) {
  const old = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!old) return null;
  if (old.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(old.response_body, { status: old.response_status, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}

export function registerCustomerContactRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/jobs/:id/communication-contact', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id=?')
      .bind(jobId).first<{shopId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    // One read binds the status to the saved branch contact revision; never
    // expose the full number through the message composer endpoint.
    const row = await c.env.DB.prepare(`SELECT cc.phone_last4 AS phoneLast4,
      CASE WHEN cc.phone_number IS NOT NULL AND length(trim(cc.phone_number))>0 THEN 1 ELSE 0 END AS hasPhone,
      CASE WHEN cc.phone_number IS NOT NULL AND length(trim(cc.phone_number))>0
        AND e.action='CONFIRM' AND e.phone_revision=cc.revision THEN 1 ELSE 0 END AS checked,
      e.action AS lastAction, e.recorded_at AS lastCheckedAt, u.display_name AS lastCheckedBy
      FROM job_cards j LEFT JOIN customer_contacts cc ON cc.customer_id=j.customer_id AND cc.shop_id=j.shop_id
      LEFT JOIN customer_contact_check_events e ON e.id=(SELECT x.id FROM customer_contact_check_events x
        WHERE x.customer_id=j.customer_id AND x.shop_id=j.shop_id ORDER BY x.rowid DESC LIMIT 1)
      LEFT JOIN users_profiles u ON u.id=e.recorded_by WHERE j.id=? AND j.shop_id=?`)
      .bind(jobId,job.shopId).first<{phoneLast4:string|null;hasPhone:number;checked:number;lastAction:string|null;lastCheckedAt:string|null;lastCheckedBy:string|null}>();
    if (!row) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    return jsonSuccess(c, { contactStatus: { phoneLast4:row.phoneLast4, hasPhone:row.hasPhone === 1,
      checked:row.checked === 1, lastAction:row.lastAction, lastCheckedAt:row.lastCheckedAt, lastCheckedBy:row.lastCheckedBy } });
  });

  app.get('/api/v1/jobs/:id/communication-preferences', async c => {
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId, customer_id AS customerId FROM job_cards WHERE id=?')
      .bind(c.req.param('id')).first<{shopId:string;customerId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const preference = await c.env.DB.prepare(`SELECT phone,sms,whatsapp,revision,updated_by AS updatedBy,updated_at AS updatedAt
      FROM customer_communication_preferences WHERE customer_id=? AND shop_id=?`).bind(job.customerId, job.shopId).first();
    return jsonSuccess(c, { preference: preference ?? { phone: 'UNKNOWN', sms: 'UNKNOWN', whatsapp: 'UNKNOWN', revision: 0, updatedBy: null, updatedAt: null } });
  });

  app.get('/api/v1/customers/:id/communication-preferences', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    if (scope.mode === 'all') return jsonError(c, 400, 'VALIDATION_ERROR', 'Select one branch to view communication preferences.');
    const customerId = c.req.param('id');
    if (!await findCustomer(c, customerId, scope.shopId)) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const preference = await c.env.DB.prepare(`SELECT phone,sms,whatsapp,revision,updated_by AS updatedBy,updated_at AS updatedAt
      FROM customer_communication_preferences WHERE customer_id=? AND shop_id=?`)
      .bind(customerId, scope.shopId).first();
    return jsonSuccess(c, { preference: preference ?? { phone: 'UNKNOWN', sms: 'UNKNOWN', whatsapp: 'UNKNOWN', revision: 0, updatedBy: null, updatedAt: null } });
  });

  app.post('/api/v1/customers/:id/communication-preferences', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid communication preferences.'); }
    const parsed = preferenceSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the communication preferences.');
    const actor = c.get('actor'), input = parsed.data, customerId = c.req.param('id');
    const scope = resolveWriteShopScope(actor, input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    if (!await findCustomer(c, customerId, scope.shopId)) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const hash = await hashRequestBody(raw), route = `${c.req.method}:${c.req.path}`;
    const previous = await replay(c, key, hash, route);
    if (previous) return previous;
    const token = crypto.randomUUID(), at = new Date().toISOString();
    const response = JSON.stringify({ data: { preference: { phone: input.phone, sms: input.sms, whatsapp: input.whatsapp,
      revision: input.expectedRevision + 1, updatedBy: actor.id, updatedAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      const results = await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO customer_communication_preferences
          (customer_id,shop_id,phone,sms,whatsapp,revision,write_token,updated_by,updated_at)
          SELECT ?,?,?,?,?,1,?,?,? WHERE ?=0 OR EXISTS (
            SELECT 1 FROM customer_communication_preferences WHERE customer_id=? AND shop_id=?)
          ON CONFLICT(customer_id,shop_id) DO UPDATE SET phone=excluded.phone,sms=excluded.sms,whatsapp=excluded.whatsapp,
            revision=customer_communication_preferences.revision+1,write_token=excluded.write_token,
            updated_by=excluded.updated_by,updated_at=excluded.updated_at
            WHERE customer_communication_preferences.revision=?`)
          .bind(customerId, scope.shopId, input.phone, input.sms, input.whatsapp, token, actor.id, at,
            input.expectedRevision, customerId, scope.shopId, input.expectedRevision),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,'UPDATE','communication_preferences',?,?,? FROM customer_communication_preferences
          WHERE customer_id=? AND shop_id=? AND write_token=?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, actor.id, customerId,
            JSON.stringify({ revision: input.expectedRevision + 1, phone: input.phone, sms: input.sms, whatsapp: input.whatsapp }), at,
            customerId, scope.shopId, token),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,? FROM customer_communication_preferences WHERE customer_id=? AND shop_id=? AND write_token=?`)
          .bind(crypto.randomUUID(), key, actor.id, route, hash, response, at, customerId, scope.shopId, token),
      ]);
      if (results[0]?.meta.changes !== 1) return (await replay(c, key, hash, route)) ?? jsonError(c, 409, 'CONFLICT', 'Preferences changed. Reload before saving.');
    } catch (error) {
      const raced = await replay(c, key, hash, route);
      if (raced) return raced;
      throw error;
    }
    return new Response(response, { headers: { 'content-type': 'application/json; charset=UTF-8' } });
  });

  app.get('/api/v1/jobs/:id/communications', async c => {
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id=?')
      .bind(c.req.param('id')).first<{shopId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT o.id, o.channel, o.outcome, o.note,
      o.recorded_by AS recordedBy, recorded.display_name AS recordedByName, o.recorded_at AS recordedAt,
      e.id AS estimateRevisionId, e.revision AS estimateRevision,
      v.id AS voidId, v.reason AS voidReason, v.recorded_by AS voidBy, voider.display_name AS voidByName, v.recorded_at AS voidAt
      FROM job_communication_outcomes o JOIN users_profiles recorded ON recorded.id=o.recorded_by
      LEFT JOIN job_estimate_revisions e ON e.id=o.estimate_revision_id AND e.job_id=o.job_id AND e.shop_id=o.shop_id
      LEFT JOIN job_communication_voids v ON v.communication_id=o.id
      LEFT JOIN users_profiles voider ON voider.id=v.recorded_by
      WHERE o.job_id=? AND o.shop_id=? ORDER BY o.recorded_at DESC, o.rowid DESC LIMIT 100`)
      .bind(c.req.param('id'), job.shopId).all();
    return jsonSuccess(c, { communications: results });
  });

  app.post('/api/v1/jobs/:id/communications', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid outcome.'); }
    const parsed = communicationSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the communication outcome and note.');
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id=?').bind(jobId).first<{shopId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const actor = c.get('actor');
    const scope = resolveWriteShopScope(actor, job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const hash = await hashRequestBody(raw), route = `${c.req.method}:${c.req.path}`;
    const previous = await replay(c, key, hash, route);
    if (previous) return previous;
    const id = crypto.randomUUID(), at = new Date().toISOString();
    const entry = { id, ...parsed.data, recordedBy: actor.id, recordedAt: at };
    const response = JSON.stringify({ data: { communication: entry }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO job_communication_outcomes
          (id,job_id,shop_id,channel,outcome,note,recorded_by,recorded_at,estimate_revision_id) VALUES (?,?,?,?,?,?,?,?,?)`)
          .bind(id, jobId, scope.shopId, parsed.data.channel, parsed.data.outcome, parsed.data.note, actor.id, at, parsed.data.estimateRevisionId ?? null),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?, 'RECORD', 'job_communication', ?, ?, ?)`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, actor.id, id,
            JSON.stringify({ jobId, channel: parsed.data.channel, outcome: parsed.data.outcome, estimateRevisionId: parsed.data.estimateRevisionId ?? null }), at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,201,?,?)`).bind(crypto.randomUUID(), key, actor.id, route, hash, response, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, hash, route);
      if (raced) return raced;
      if (error instanceof Error && error.message.includes('COMMUNICATION_ESTIMATE_SCOPE'))
        return jsonError(c, 409, 'CONFLICT', 'That estimate does not belong to this job and branch. Reload the job.');
      throw error;
    }
    return new Response(response, { status: 201, headers: { 'content-type': 'application/json; charset=UTF-8' } });
  });

  app.post('/api/v1/jobs/:id/communications/:communicationId/void', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for the correction.'); }
    const parsed = communicationVoidSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for the correction.');
    const jobId = c.req.param('id'), communicationId = c.req.param('communicationId');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id=?').bind(jobId).first<{shopId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const actor = c.get('actor'), scope = resolveWriteShopScope(actor, job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const hash = await hashRequestBody(raw), route = `${c.req.method}:${c.req.path}`;
    const previous = await replay(c, key, hash, route); if (previous) return previous;
    const existing = await c.env.DB.prepare('SELECT id FROM job_communication_outcomes WHERE id=? AND job_id=? AND shop_id=?')
      .bind(communicationId,jobId,scope.shopId).first();
    if (!existing) return jsonError(c, 404, 'NOT_FOUND', 'Communication outcome not found.');
    const id = crypto.randomUUID(), at = new Date().toISOString();
    const response = JSON.stringify({ data: { void: { id, communicationId, reason:parsed.data.reason, recordedBy:actor.id, recordedAt:at } }, meta:{ requestId:c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO job_communication_voids (id,communication_id,job_id,shop_id,reason,recorded_by,recorded_at)
          VALUES (?,?,?,?,?,?,?)`).bind(id,communicationId,jobId,scope.shopId,parsed.data.reason,actor.id,at),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,'VOID','job_communication',?,?,?)`)
          .bind(crypto.randomUUID(),c.get('requestId'),scope.shopId,actor.id,communicationId,JSON.stringify({jobId,voidId:id}),at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,200,?,?)`).bind(crypto.randomUUID(),key,actor.id,route,hash,response,at),
      ]);
    } catch (error) {
      const raced = await replay(c,key,hash,route); if (raced) return raced;
      if (error instanceof Error && (error.message.includes('COMMUNICATION_VOID_STALE') || error.message.includes('UNIQUE constraint failed: job_communication_voids.communication_id')))
        return jsonError(c, 409, 'CONFLICT', 'This outcome has already been corrected. Refresh the history.');
      throw error;
    }
    return new Response(response, { headers: { 'content-type':'application/json; charset=UTF-8' } });
  });

  app.get('/api/v1/customers/:id/contact', async c => {
    const requestedShop = c.req.query('shop_id');
    const scope = resolveReadShopScope(c.get('actor'), requestedShop);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    if (scope.mode === 'all') return jsonError(c, 400, 'VALIDATION_ERROR', 'Select one branch to read a customer contact.');
    const contact = await findCustomer(c, c.req.param('id'), scope.shopId);
    if (!contact) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const check = await c.env.DB.prepare(`SELECT e.id,e.action,e.phone_revision AS phoneRevision,e.note,
      e.recorded_at AS recordedAt,u.display_name AS recordedByName FROM customer_contact_check_events e
      JOIN users_profiles u ON u.id=e.recorded_by WHERE e.customer_id=? AND e.shop_id=? ORDER BY e.rowid DESC LIMIT 1`)
      .bind(contact.id,scope.shopId).first<{id:string;action:string;phoneRevision:number;note:string;recordedAt:string;recordedByName:string}>();
    return jsonSuccess(c, { contact: { customerId: contact.id, customerName: contact.customerName,
      shopId: scope.shopId, phone: contact.phone, phoneLast4: contact.phoneLast4,
      directoryPhoneLast4: contact.directoryPhoneLast4, revision: contact.revision, phoneRevision: contact.phoneRevision,
      latestCheck: check, checked: Boolean(contact.phone && check?.action === 'CONFIRM' && check.phoneRevision === contact.phoneRevision) } });
  });

  app.get('/api/v1/customers/:id/contact-check-history', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    if (scope.mode === 'all') return jsonError(c, 400, 'VALIDATION_ERROR', 'Select one branch to view contact check history.');
    const customerId = c.req.param('id');
    if (!await findCustomer(c,customerId,scope.shopId)) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const { results } = await c.env.DB.prepare(`SELECT e.id,e.action,e.phone_revision AS phoneRevision,e.note,
      e.recorded_at AS recordedAt,u.display_name AS recordedByName FROM customer_contact_check_events e
      JOIN users_profiles u ON u.id=e.recorded_by WHERE e.customer_id=? AND e.shop_id=? ORDER BY e.rowid DESC LIMIT 100`)
      .bind(customerId,scope.shopId).all();
    return jsonSuccess(c, { history:results });
  });

  app.post('/api/v1/customers/:id/contact-check', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid contact check details.'); }
    const parsed = contactCheckSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the contact and enter how it was checked or why it is being cleared.');
    const input = parsed.data, scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const customerId = c.req.param('id');
    if (!await findCustomer(c, customerId, scope.shopId)) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const prior = await replay(c,key,hash,route); if (prior) return prior;
    const id = crypto.randomUUID(), at = new Date().toISOString();
    const response = JSON.stringify({ data:{ check:{ id,action:input.action,phoneRevision:input.phoneRevision,recordedAt:at } },meta:{ requestId:c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO customer_contact_check_events
          (id,customer_id,shop_id,expected_event_id,expected_customer_revision,phone_revision,action,note,recorded_by,recorded_at)
          VALUES (?,?,?,?,?,?,?,?,?,?)`)
          .bind(id,customerId,scope.shopId,input.expectedEventId,input.expectedRevision,input.phoneRevision,input.action,input.note,c.get('actor').id,at),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,?,'customer_contact_check',?,?,?)`)
          .bind(crypto.randomUUID(),c.get('requestId'),scope.shopId,c.get('actor').id,input.action,customerId,JSON.stringify({checkId:id,phoneRevision:input.phoneRevision}),at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,200,?,?)`).bind(crypto.randomUUID(),key,c.get('actor').id,route,hash,response,at),
      ]);
    } catch (error) {
      const raced = await replay(c,key,hash,route); if (raced) return raced;
      if (error instanceof Error && (error.message.includes('CONTACT_CHECK_STALE') || error.message.includes('CONTACT_CHECK_STATE')))
        return jsonError(c, 409, 'CONFLICT', 'The saved number or its check changed. Reload the contact.');
      throw error;
    }
    return new Response(response,{headers:{'content-type':'application/json; charset=UTF-8'}});
  });

  app.post('/api/v1/customers/:id/contact', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid contact details.'); }
    const parsed = updateSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid phone number or leave it blank to clear the contact.');
    const hash = await hashRequestBody(raw);
    const route = `${c.req.method}:${c.req.path}`;
    const actor = c.get('actor');
    const scope = resolveWriteShopScope(actor, parsed.data.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const current = await findCustomer(c, c.req.param('id'), scope.shopId);
    if (!current) return jsonError(c, 404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    const previous = await replay(c, key, hash, route);
    if (previous) return previous;
    const token = crypto.randomUUID();
    const at = new Date().toISOString();
    const digits = parsed.data.phone.replace(/\D/g, '');
    const last4 = digits.length ? digits.slice(-4) : null;
    // The idempotency response intentionally contains no full phone number.
    const responseBody = JSON.stringify({ data: { contact: { customerId: current.id, shopId: scope.shopId,
      hasPhone: Boolean(digits), revision: parsed.data.expectedRevision + 1 } },
      meta: { requestId: c.get('requestId') } });
    try {
      const results = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE customers SET contact_revision = contact_revision + 1, contact_write_token = ?
          WHERE id = ? AND contact_revision = ? AND EXISTS (
            SELECT 1 FROM job_cards j WHERE j.customer_id = customers.id AND j.shop_id = ?)`)
          .bind(token, current.id, parsed.data.expectedRevision, scope.shopId),
        c.env.DB.prepare(`INSERT INTO customer_contacts (customer_id,shop_id,phone_number,phone_last4,revision,updated_by,updated_at)
          SELECT ?, ?, ?, ?, contact_revision, ?, ? FROM customers WHERE id = ? AND contact_write_token = ?
          ON CONFLICT(customer_id,shop_id) DO UPDATE SET phone_number=excluded.phone_number, phone_last4=excluded.phone_last4,
            revision=excluded.revision,updated_by=excluded.updated_by,updated_at=excluded.updated_at`)
          .bind(current.id, scope.shopId, parsed.data.phone || null, last4, actor.id, at, current.id, token),
        c.env.DB.prepare(`UPDATE customers SET phone_last4 = (
            SELECT phone_last4 FROM customer_contacts WHERE customer_id = ? AND phone_number IS NOT NULL
            ORDER BY updated_at DESC, shop_id ASC LIMIT 1)
          WHERE id = ? AND contact_write_token = ?`)
          .bind(current.id, current.id, token),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,?, 'customer_contact', ?, ?, ? FROM customers WHERE id=? AND contact_write_token=?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, actor.id, 'UPDATE', current.id,
            JSON.stringify({ revision: parsed.data.expectedRevision + 1 }), at, current.id, token),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,?,? FROM customers WHERE id=? AND contact_write_token=?`)
          .bind(crypto.randomUUID(), key, actor.id, route, hash, responseBody, at, current.id, token),
      ]);
      if (results[0]?.meta.changes !== 1) {
        const raced = await replay(c, key, hash, route);
        return raced ?? jsonError(c, 409, 'CONFLICT', 'The contact changed in another update. Reload it before saving again.');
      }
      return new Response(responseBody, { headers: { 'content-type': 'application/json; charset=UTF-8' } });
    } catch (error) {
      const raced = await replay(c, key, hash, route);
      if (raced) return raced;
      throw error;
    }
  });
}
