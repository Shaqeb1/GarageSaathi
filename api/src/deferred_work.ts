import type { Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { nowUtcIso } from './lib/date.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const linkSchema = z.object({ jobId: z.string().trim().min(1).max(100) });

function listLimit(raw?: string): number {
  const value = Number(raw || 100);
  return Number.isInteger(value) && value > 0 ? Math.min(value, 100) : 100;
}

function listOffset(raw?: string): number {
  const value = Number(raw || 0);
  return Number.isSafeInteger(value) && value >= 0 ? Math.min(value, 1_000_000) : 0;
}

/** Read every recorded deferral as a snapshot tied to its exact estimate revision. */
export function registerDeferredWorkRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/deferred-work', async (c) => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const limit = listLimit(c.req.query('limit'));
    const offset = listOffset(c.req.query('offset'));

    const { results } = await c.env.DB.prepare(`
      SELECT j.id AS jobId, j.job_number AS jobNumber, j.shop_id AS shopId,
        j.stage, j.business_date AS businessDate, j.complaint_summary AS complaintSummary,
        v.id AS vehicleId, COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
        COALESCE(j.make_model_snapshot, v.make_model) AS makeModel,
        COALESCE(j.customer_name_snapshot, cu.name) AS customerName, e.id AS estimateId, e.revision AS estimateRevision,
        d.customer_name AS decisionCustomerName, d.recorded_at AS decisionRecordedAt,
        (e.revision = (SELECT MAX(latest.revision) FROM job_estimate_revisions latest WHERE latest.job_id = e.job_id)) AS isLatestRevision,
        follow.id AS linkedJobLinkId, follow.job_id AS linkedJobId, linked.job_number AS linkedJobNumber, linked.stage AS linkedJobStage,
        CAST(decision.key AS INTEGER) AS lineIndex,
        json_extract(e.lines_json, '$[' || decision.key || ']') AS lineJson
      FROM job_estimate_revisions e
      JOIN job_cards j ON j.id = e.job_id AND j.shop_id = e.shop_id
      JOIN vehicles v ON v.id = j.vehicle_id
      JOIN customers cu ON cu.id = j.customer_id
      JOIN job_estimate_decisions d ON d.estimate_id = e.id
      LEFT JOIN deferred_work_links follow ON follow.estimate_id=e.id AND follow.line_index=CAST(decision.key AS INTEGER) AND follow.is_active=1
      LEFT JOIN job_cards linked ON linked.id=follow.job_id
      JOIN json_each(d.decisions_json) decision ON decision.value = 'DEFERRED'
      WHERE (? IS NULL OR j.shop_id = ?)
      ORDER BY j.created_at DESC, j.id, e.revision DESC, lineIndex
      LIMIT ? OFFSET ?
    `).bind(scope.shopId, scope.shopId, limit + 1, offset).all<Record<string, unknown>>();
    const hasMore = results.length > limit;

    return jsonSuccess(c, {
      scope: { mode: scope.mode, shopId: scope.shopId },
      items: results.slice(0, limit).flatMap((row) => {
        let line: Record<string, unknown> | null = null;
        try {
          const parsed: unknown = JSON.parse(String(row.lineJson));
          if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) line = parsed as Record<string, unknown>;
        } catch { /* Ignore malformed legacy line data rather than inventing a work item. */ }
        if (!line) return [];
        return [{
          jobId: row.jobId, jobNumber: row.jobNumber, shopId: row.shopId, stage: row.stage,
          businessDate: row.businessDate, complaintSummary: row.complaintSummary,
          vehicleId: row.vehicleId, registrationDisplay: row.registrationDisplay, makeModel: row.makeModel,
          customerName: row.customerName, estimateId: row.estimateId, estimateRevision: row.estimateRevision,
          decisionCustomerName: row.decisionCustomerName, decisionRecordedAt: row.decisionRecordedAt,
          lineIndex: row.lineIndex, line, isLatestRevision: Boolean(row.isLatestRevision),
          reconciliation: 'NOT_RECONCILED',
          linkedJobLinkId: row.linkedJobLinkId, linkedJobId: row.linkedJobId, linkedJobNumber: row.linkedJobNumber, linkedJobStage: row.linkedJobStage,
        }];
      }),
      page: { limit, offset, nextOffset: offset + Math.min(results.length, limit), hasMore },
    });
  });

  app.get('/api/v1/deferred-work/:estimateId/:lineIndex/candidates', async c => {
    const estimateId = c.req.param('estimateId');
    const lineIndex = Number(c.req.param('lineIndex'));
    if (!Number.isInteger(lineIndex) || lineIndex < 0 || lineIndex > 49) return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid estimate line.');
    const source = await c.env.DB.prepare(`SELECT e.shop_id AS shopId, e.job_id AS sourceJobId,
      source.vehicle_id AS vehicleId, source.registration_display_snapshot AS registration, d.recorded_at AS decisionRecordedAt
      FROM job_estimate_revisions e JOIN job_cards source ON source.id=e.job_id JOIN job_estimate_decisions d ON d.estimate_id=e.id
      WHERE e.id=? AND json_extract((SELECT decisions_json FROM job_estimate_decisions WHERE estimate_id=e.id), '$[' || ? || ']')='DEFERRED'
        AND json_array_length(e.lines_json)>?`).bind(estimateId, lineIndex, lineIndex).first<{
          shopId:string; sourceJobId:string; decisionRecordedAt:string; vehicleId:string; registration:string|null;
        }>();
    if (!source) return jsonError(c, 404, 'NOT_FOUND', 'Recorded deferral not found.');
    const scope = resolveReadShopScope(c.get('actor'), source.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT j.id, j.job_number AS jobNumber, j.stage, j.created_at AS createdAt,
      v.registration_display AS registrationDisplay, cu.name AS customerName
      FROM job_cards j JOIN vehicles v ON v.id=j.vehicle_id JOIN customers cu ON cu.id=j.customer_id
      WHERE j.shop_id=? AND j.vehicle_id=? AND j.id<>? AND j.created_at>?
      ORDER BY j.created_at DESC LIMIT 100`).bind(source.shopId, source.vehicleId, source.sourceJobId, source.decisionRecordedAt).all();
    const linked = await c.env.DB.prepare(`SELECT l.job_id AS jobId, j.job_number AS jobNumber, j.stage
      FROM deferred_work_links l JOIN job_cards j ON j.id=l.job_id WHERE l.estimate_id=? AND l.line_index=? AND l.is_active=1`)
      .bind(estimateId, lineIndex).first();
    return jsonSuccess(c, { source: { estimateId, lineIndex, registration: source.registration }, candidates: results, linkedJob: linked ?? null,
      meta: { selectionRequired: true, automaticMatching: false } });
  });

  app.post('/api/v1/deferred-work/:estimateId/:lineIndex/link', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text();
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid request.'); }
    const parsed = linkSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Select a valid job.');
    const estimateId = c.req.param('estimateId');
    const lineIndex = Number(c.req.param('lineIndex'));
    if (!Number.isInteger(lineIndex) || lineIndex < 0 || lineIndex > 49) return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid estimate line.');
    const hash = await hashRequestBody(raw);
    const route = c.req.method + ':' + c.req.path;
    const replay = async () => {
      const old = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
      if (!old) return null;
      if (old.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
      return new Response(old.response_body, { status: old.response_status, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
    };
    const prior = await replay(); if (prior) return prior;
    const source = await c.env.DB.prepare(`SELECT e.shop_id AS shopId, e.job_id AS sourceJobId,
      source.vehicle_id AS vehicleId, d.recorded_at AS decisionRecordedAt
      FROM job_estimate_revisions e JOIN job_cards source ON source.id=e.job_id JOIN job_estimate_decisions d ON d.estimate_id=e.id
      WHERE e.id=? AND json_extract((SELECT decisions_json FROM job_estimate_decisions WHERE estimate_id=e.id), '$[' || ? || ']')='DEFERRED'
        AND json_array_length(e.lines_json)>?`).bind(estimateId, lineIndex, lineIndex).first<{shopId:string;sourceJobId:string;decisionRecordedAt:string;vehicleId:string}>();
    if (!source) return jsonError(c, 404, 'NOT_FOUND', 'Recorded deferral not found.');
    const scope = resolveReadShopScope(c.get('actor'), source.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const write = resolveWriteShopScope(c.get('actor'), source.shopId);
    if (!write.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', write.message);
    const job = await c.env.DB.prepare(`SELECT id FROM job_cards WHERE id=? AND shop_id=? AND vehicle_id=? AND id<>? AND created_at>?`)
      .bind(parsed.data.jobId, source.shopId, source.vehicleId, source.sourceJobId, source.decisionRecordedAt).first();
    if (!job) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a later visit for the same vehicle in this branch.');
    const id = crypto.randomUUID(); const at = nowUtcIso(); const actor = c.get('actor'); const requestId = c.get('requestId');
    const receipt = c.env.DB.prepare(`INSERT INTO idempotency_keys
      (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
      SELECT ?,?,?,?,?,200,json_object('data',json_object('link',json_object('id',l.id,'estimateId',l.estimate_id,
        'lineIndex',l.line_index,'jobId',l.job_id,'shopId',l.shop_id,'createdAt',l.created_at)), 'meta',json_object('requestId',?)),?
      FROM deferred_work_links l WHERE l.id=?`).bind(crypto.randomUUID(), key, actor.id, route, hash, requestId, at, id);
    const audit = c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
      SELECT ?,?,?,?,?, 'deferred_work_link', ?, ? FROM deferred_work_links WHERE id=?`)
      .bind(crypto.randomUUID(), requestId, source.shopId, actor.id, 'LINK_TO_VISIT', id, at, id);
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO deferred_work_links (id,estimate_id,line_index,job_id,shop_id,linked_by_user_id,created_at)
          VALUES (?,?,?,?,?,?,?)`).bind(id, estimateId, lineIndex, parsed.data.jobId, source.shopId, actor.id, at),
        audit, receipt,
      ]);
    } catch (error) {
      const raced = await replay(); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (/UNIQUE constraint failed: deferred_work_links\.(estimate_id|line_index)|deferred_work link scope or source mismatch/.test(message)) {
        return jsonError(c, 409, 'CONFLICT', 'This deferral was linked elsewhere or its source changed. Refresh and try again.');
      }
      throw error;
    }
    return (await replay()) ?? jsonError(c, 409, 'CONFLICT', 'The deferral link was not saved. Refresh and try again.');
  });

  app.post('/api/v1/deferred-work/:estimateId/:lineIndex/link/remove', async c => {
    const key=c.req.header('idempotency-key')?.trim();
    if(!key||key.length>128)return jsonError(c,400,'MISSING_IDEMPOTENCY_KEY','A request key is required.');
    const raw=await c.req.text();let body:unknown;try{body=JSON.parse(raw);}catch{return jsonError(c,400,'VALIDATION_ERROR','Enter a valid request.');}
    const parsed=z.object({expectedLinkId:z.string().trim().min(1).max(100)}).safeParse(body);
    if(!parsed.success)return jsonError(c,400,'VALIDATION_ERROR','Refresh and select the current link.');
    const estimateId=c.req.param('estimateId'),lineIndex=Number(c.req.param('lineIndex'));
    if(!Number.isInteger(lineIndex)||lineIndex<0||lineIndex>49)return jsonError(c,400,'VALIDATION_ERROR','Invalid estimate line.');
    const hash=await hashRequestBody(raw),route=c.req.method+':'+c.req.path,actor=c.get('actor');
    const replay=async()=>{const old=await findIdempotencyRecord(c.env.DB,key,actor.id,route);if(!old)return null;
      if(old.request_hash!==hash)return jsonError(c,409,'IDEMPOTENCY_CONFLICT','This request key was already used with different details.');
      return new Response(old.response_body,{status:old.response_status,headers:{'content-type':'application/json; charset=UTF-8','x-idempotent-replay':'true'}});};
    const old=await replay();if(old)return old;
    const active=await c.env.DB.prepare('SELECT shop_id AS shopId FROM deferred_work_links WHERE id=? AND estimate_id=? AND line_index=? AND is_active=1')
      .bind(parsed.data.expectedLinkId,estimateId,lineIndex).first<{shopId:string}>();
    if(!active)return jsonError(c,409,'CONFLICT','The active link changed. Refresh before removing it.');
    const scope=resolveWriteShopScope(actor,active.shopId);if(!scope.ok)return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    const token=crypto.randomUUID(),at=nowUtcIso(),requestId=c.get('requestId'),id=parsed.data.expectedLinkId;
    const receipt=c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
      SELECT ?,?,?,?,?,200,json_object('data',json_object('removed',json('true'),'linkId',?),'meta',json_object('requestId',?)),?
      WHERE EXISTS (SELECT 1 FROM deferred_work_links WHERE id=? AND is_active=0 AND unlink_write_token=?)`)
      .bind(crypto.randomUUID(),key,actor.id,route,hash,id,requestId,at,id,token);
    const audit=c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
      SELECT ?,?,?,?,?, 'deferred_work_link', ?, ? WHERE EXISTS (SELECT 1 FROM deferred_work_links WHERE id=? AND is_active=0 AND unlink_write_token=?)`)
      .bind(crypto.randomUUID(),requestId,active.shopId,actor.id,'UNLINK',id,at,id,token);
    try{await c.env.DB.batch([c.env.DB.prepare('UPDATE deferred_work_links SET is_active=0,unlinked_at=?,unlinked_by_user_id=?,unlink_write_token=? WHERE id=? AND is_active=1 AND shop_id=?').bind(at,actor.id,token,id,active.shopId),audit,receipt]);}
    catch{const raced=await replay();if(raced)return raced;return jsonError(c,409,'CONFLICT','The active link changed. Refresh before removing it.');}
    return (await replay())??jsonError(c,409,'CONFLICT','The active link changed. Refresh before removing it.');
  });
}
