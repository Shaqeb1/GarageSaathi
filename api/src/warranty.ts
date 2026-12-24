import type { Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const warrantySchema = z.object({
  note: z.string().trim().min(1).max(500),
  coverage: z.string().trim().min(1).max(300),
  reference: z.string().trim().max(120).default(''),
});
const warrantyLinkSchema = z.discriminatedUnion('action', [
  z.object({ action: z.literal('LINK'), expectedEventId: z.string().max(80).default(''), visitJobId: z.string().trim().min(1), note: z.string().trim().max(300).default('') }),
  z.object({ action: z.literal('UNLINK'), expectedEventId: z.string().max(80).min(1), note: z.string().trim().max(300).default('') }),
]);
const warrantyOutcomeSchema = z.object({
  outcome: z.enum(['IN_PROGRESS', 'RESOLVED', 'REFERRED', 'UNRESOLVED']),
  note: z.string().trim().min(1).max(1000),
  visitJobId: z.string().trim().min(1).optional(),
  contextLinkEventId: z.string().trim().min(1).optional(),
}).refine(input => !input.contextLinkEventId || !!input.visitJobId);
const warrantyOutcomeVoidSchema = z.object({ reason: z.string().trim().min(1).max(500) });
const costSchema = z.object({
  category: z.enum(['PARTS','LABOUR','OUTSIDE','OTHER']),
  amountPaise: z.number().int().positive().max(100_000_000),
  note: z.string().trim().min(1).max(500),
  visitJobId: z.string().trim().min(1).optional(),
});
const voidCostSchema = z.object({ reason: z.string().trim().min(1).max(500) });

export function registerWarrantyRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/jobs/:id/warranties/:recordId/cost-notes', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
    const record = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_warranty_records WHERE id=? AND original_job_id=?')
      .bind(c.req.param('recordId'), c.req.param('id')).first<{shopId:string}>();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found.');
    const scope = resolveReadShopScope(c.get('actor'), record.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT n.id,n.action,n.reverses_id AS reversesId,n.category,
      n.amount_paise AS amountPaise,n.note,n.created_at AS createdAt,u.display_name AS createdByName,
      visit.job_number AS visitJobNumber,
      EXISTS(SELECT 1 FROM job_warranty_cost_notes v WHERE v.reverses_id=n.id) AS isVoided
      FROM job_warranty_cost_notes n JOIN users_profiles u ON u.id=n.created_by
      LEFT JOIN job_cards visit ON visit.id=n.visit_job_id AND visit.shop_id=n.shop_id
      WHERE n.warranty_record_id=? AND n.shop_id=? ORDER BY n.rowid DESC`)
      .bind(c.req.param('recordId'), record.shopId).all();
    return jsonSuccess(c, { costNotes: results });
  });

  app.post('/api/v1/jobs/:id/warranties/:recordId/cost-notes', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
    const record = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_warranty_records WHERE id=? AND original_job_id=?')
      .bind(c.req.param('recordId'), c.req.param('id')).first<{shopId:string}>();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found.');
    const scope = resolveWriteShopScope(c.get('actor'), record.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, costSchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_warranty_cost_notes (id,warranty_record_id,shop_id,visit_job_id,action,reverses_id,category,amount_paise,note,created_at,created_by)
          VALUES (?,?,?,?,'RECORD',NULL,?,?,?,?,?)`)
          .bind(id,c.req.param('recordId'),record.shopId,input.visitJobId ?? null,input.category,input.amountPaise,input.note,write.at,c.get('actor').id),
        audit(c, write, record.shopId, 'RECORD', 'warranty_cost_note', id),
      ], { id });
    }); } catch (error) {
      if (error instanceof Error && error.message.includes('WARRANTY_COST_VISIT')) return jsonError(c, 409, 'CONFLICT', 'Choose a later visit for the same vehicle at this branch.');
      throw error;
    }
  });

  app.post('/api/v1/jobs/:id/warranties/:recordId/cost-notes/:costId/void', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
    const record = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_warranty_records WHERE id=? AND original_job_id=?')
      .bind(c.req.param('recordId'), c.req.param('id')).first<{shopId:string}>();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found.');
    const scope = resolveWriteShopScope(c.get('actor'), record.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, voidCostSchema, async (input, write) => {
      const prior = await c.env.DB.prepare(`SELECT category,amount_paise AS amountPaise,visit_job_id AS visitJobId
        FROM job_warranty_cost_notes WHERE id=? AND warranty_record_id=? AND shop_id=? AND action='RECORD'`)
        .bind(c.req.param('costId'),c.req.param('recordId'),record.shopId)
        .first<{category:string;amountPaise:number;visitJobId:string|null}>();
      if (!prior) return jsonError(c, 404, 'NOT_FOUND', 'Cost note not found.');
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_warranty_cost_notes (id,warranty_record_id,shop_id,visit_job_id,action,reverses_id,category,amount_paise,note,created_at,created_by)
          VALUES (?,?,?,?,'VOID',?,?,?,?,?,?)`)
          .bind(id,c.req.param('recordId'),record.shopId,prior.visitJobId,c.req.param('costId'),prior.category,prior.amountPaise,input.reason,write.at,c.get('actor').id),
        audit(c, write, record.shopId, 'VOID', 'warranty_cost_note', id),
      ], { id });
    }); } catch (error) {
      if (error instanceof Error && (error.message.includes('WARRANTY_COST_VOID') || error.message.includes('UNIQUE constraint failed: job_warranty_cost_notes.reverses_id')))
        return jsonError(c, 409, 'CONFLICT', 'This note has already been voided. Refresh the history.');
      throw error;
    }
  });
  app.get('/api/v1/jobs/:id/warranty-origins', async c => {
    const visitId = c.req.param('id');
    const visit = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(visitId).first<{ shopId: string }>();
    if (!visit) return jsonError(c, 404, 'NOT_FOUND', 'Visit not found.');
    const scope = resolveReadShopScope(c.get('actor'), visit.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT w.id AS warrantyRecordId,
      w.original_job_id AS originalJobId, original.job_number AS originalJobNumber,
      original.business_date AS originalBusinessDate, w.note, w.coverage, w.reference,
      e.id AS linkEventId, e.note AS linkNote, e.created_at AS linkedAt,
      u.display_name AS linkedByName,
      outcome.outcome AS visitOutcome, outcome.note AS visitOutcomeNote,
      outcome.created_at AS visitOutcomeAt, outcomeActor.display_name AS visitOutcomeBy
      FROM job_warranty_link_events e
      JOIN job_warranty_records w ON w.id = e.warranty_record_id AND w.shop_id = e.shop_id
      JOIN job_cards original ON original.id = w.original_job_id AND original.shop_id = w.shop_id
      JOIN users_profiles u ON u.id = e.created_by
      LEFT JOIN job_warranty_outcome_events outcome ON outcome.id=(
        SELECT o.id FROM job_warranty_outcome_events o WHERE o.warranty_record_id=w.id
          AND o.shop_id=w.shop_id AND o.visit_job_id=e.visit_job_id
          AND NOT EXISTS (SELECT 1 FROM job_warranty_outcome_voids ov WHERE ov.outcome_id=o.id)
          ORDER BY o.rowid DESC LIMIT 1
      )
      LEFT JOIN users_profiles outcomeActor ON outcomeActor.id=outcome.created_by
      WHERE e.visit_job_id = ? AND e.shop_id = ? AND e.action = 'LINK'
        AND e.id = (SELECT latest.id FROM job_warranty_link_events latest
          WHERE latest.warranty_record_id = w.id ORDER BY latest.rowid DESC LIMIT 1)
      ORDER BY e.rowid DESC`)
      .bind(visitId, visit.shopId).all();
    return jsonSuccess(c, { origins: results });
  });

  app.get('/api/v1/jobs/:id/warranties', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Original job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT w.id, w.original_job_id AS originalJobId,
      j.job_number AS originalJobNumber, w.note, w.coverage, w.reference,
      w.created_at AS createdAt, u.display_name AS createdByName,
      latest.id AS latestLinkEventId, latest.action AS latestLinkAction,
      latest.visit_job_id AS linkedVisitJobId, linked.job_number AS linkedVisitJobNumber,
      linked.business_date AS linkedVisitDate
      FROM job_warranty_records w JOIN job_cards j ON j.id = w.original_job_id
      JOIN users_profiles u ON u.id = w.created_by
      LEFT JOIN job_warranty_link_events latest ON latest.id = (
        SELECT e.id FROM job_warranty_link_events e WHERE e.warranty_record_id = w.id ORDER BY e.rowid DESC LIMIT 1
      )
      LEFT JOIN job_cards linked ON linked.id = latest.visit_job_id AND linked.shop_id = w.shop_id
      WHERE w.original_job_id = ? AND w.shop_id = ? ORDER BY w.created_at DESC, w.id DESC`)
      .bind(jobId, job.shopId).all();
    const { results: history } = await c.env.DB.prepare(`SELECT e.warranty_record_id AS warrantyRecordId,
      e.id, e.action, e.note, e.created_at AS createdAt, u.display_name AS createdByName,
      visit.job_number AS visitJobNumber, visit.business_date AS visitDate
      FROM job_warranty_link_events e JOIN users_profiles u ON u.id = e.created_by
      LEFT JOIN job_cards visit ON visit.id = e.visit_job_id AND visit.shop_id = e.shop_id
      JOIN job_warranty_records w ON w.id = e.warranty_record_id
      WHERE w.original_job_id = ? AND e.shop_id = ? ORDER BY e.rowid DESC`)
      .bind(jobId, job.shopId).all<Record<string, unknown> & { warrantyRecordId: string }>();
    const historyByRecord = new Map<string, Record<string, unknown>[]>();
    for (const event of history) {
      const list = historyByRecord.get(event.warrantyRecordId) ?? [];
      list.push(event);
      historyByRecord.set(event.warrantyRecordId, list);
    }
    const { results: outcomes } = await c.env.DB.prepare(`SELECT e.warranty_record_id AS warrantyRecordId,
      e.id, e.outcome, e.note, e.created_at AS createdAt, u.display_name AS createdByName,
      visit.job_number AS visitJobNumber, visit.business_date AS visitDate,
      ov.id AS voidId, ov.reason AS voidReason, ov.created_at AS voidAt, voidActor.display_name AS voidByName
      FROM job_warranty_outcome_events e JOIN users_profiles u ON u.id=e.created_by
      LEFT JOIN job_cards visit ON visit.id=e.visit_job_id AND visit.shop_id=e.shop_id
      JOIN job_warranty_records w ON w.id=e.warranty_record_id
      LEFT JOIN job_warranty_outcome_voids ov ON ov.outcome_id=e.id
      LEFT JOIN users_profiles voidActor ON voidActor.id=ov.created_by
      WHERE w.original_job_id=? AND e.shop_id=? ORDER BY e.rowid DESC`)
      .bind(jobId, job.shopId).all<Record<string, unknown> & { warrantyRecordId: string }>();
    const outcomesByRecord = new Map<string, Record<string, unknown>[]>();
    for (const event of outcomes) {
      const list = outcomesByRecord.get(event.warrantyRecordId) ?? [];
      list.push(event);
      outcomesByRecord.set(event.warrantyRecordId, list);
    }
    return jsonSuccess(c, { warranties: results.map(record => ({
      ...record,
      linkHistory: historyByRecord.get(String(record.id)) ?? [],
      outcomeHistory: outcomesByRecord.get(String(record.id)) ?? [],
    })) });
  });

  app.get('/api/v1/jobs/:id/warranties/visits', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare(`SELECT shop_id AS shopId, vehicle_id AS vehicleId, created_at AS createdAt
      FROM job_cards WHERE id = ?`).bind(jobId).first<{ shopId: string; vehicleId: string; createdAt: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Original job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT id, job_number AS jobNumber, business_date AS businessDate,
      stage, complaint_summary AS summary
      FROM job_cards WHERE shop_id = ? AND vehicle_id = ? AND created_at > ?
      ORDER BY created_at DESC, job_number DESC LIMIT 100`)
      .bind(job.shopId, job.vehicleId, job.createdAt).all();
    return jsonSuccess(c, { visits: results });
  });

  app.post('/api/v1/jobs/:id/warranties', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId, job_number AS jobNumber FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string; jobNumber: number }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Original job not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return command(c, warrantySchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_warranty_records
          (id, original_job_id, shop_id, note, coverage, reference, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, jobId, scope.shopId, input.note, input.coverage, input.reference, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, 'CREATE', 'job_warranty_record', id),
      ], { id, originalJobId: jobId, originalJobNumber: job.jobNumber });
    });
  });

  app.post('/api/v1/jobs/:id/warranties/:recordId/link', async c => {
    const originalJobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(originalJobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Original job not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const recordId = c.req.param('recordId');
    const record = await c.env.DB.prepare('SELECT id FROM job_warranty_records WHERE id = ? AND original_job_id = ? AND shop_id = ?')
      .bind(recordId, originalJobId, scope.shopId).first();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found for this job.');
    return command(c, warrantyLinkSchema, async (input, write) => {
      const eventId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_warranty_link_events
          (id, warranty_record_id, shop_id, expected_event_id, action, visit_job_id, note, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(eventId, recordId, scope.shopId, input.expectedEventId, input.action,
            input.action === 'LINK' ? input.visitJobId : null, input.note, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, input.action, 'job_warranty_record', recordId),
      ], { id: eventId, warrantyRecordId: recordId, action: input.action });
    });
  });

  app.post('/api/v1/jobs/:id/warranties/:recordId/outcomes', async c => {
    const originalJobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(originalJobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Original job not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const recordId = c.req.param('recordId');
    const record = await c.env.DB.prepare('SELECT id FROM job_warranty_records WHERE id=? AND original_job_id=? AND shop_id=?')
      .bind(recordId, originalJobId, scope.shopId).first();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found for this job.');
    try {
      return await command(c, warrantyOutcomeSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO job_warranty_outcome_events
            (id,warranty_record_id,shop_id,visit_job_id,outcome,note,created_at,created_by,context_link_event_id)
            VALUES (?,?,?,?,?,?,?,?,?)`)
            .bind(id, recordId, scope.shopId, input.visitJobId ?? null, input.outcome, input.note, write.at, c.get('actor').id, input.contextLinkEventId ?? null),
          audit(c, write, scope.shopId, 'RECORD_OUTCOME', 'job_warranty_outcome_event', id),
        ], { id, warrantyRecordId: recordId, outcome: input.outcome, visitJobId: input.visitJobId ?? null });
      });
    } catch (error) {
      if (error instanceof Error && error.message.includes('WARRANTY_OUTCOME_LINK_CHANGED'))
        return jsonError(c, 409, 'CONFLICT', 'The warranty link changed. Refresh this visit before recording its outcome.');
      if (error instanceof Error && error.message.includes('WARRANTY_OUTCOME_INVALID_VISIT'))
        return jsonError(c, 409, 'CONFLICT', 'That visit cannot be associated with this warranty record. Choose a later visit for the same vehicle at this branch.');
      throw error;
    }
  });

  app.post('/api/v1/jobs/:id/warranties/:recordId/outcomes/:outcomeId/void', async c => {
    const jobId = c.req.param('id'), recordId = c.req.param('recordId'), outcomeId = c.req.param('outcomeId');
    const record = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_warranty_records WHERE id=? AND original_job_id=?')
      .bind(recordId,jobId).first<{shopId:string}>();
    if (!record) return jsonError(c, 404, 'NOT_FOUND', 'Warranty record not found.');
    const scope = resolveWriteShopScope(c.get('actor'), record.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, warrantyOutcomeVoidSchema, async (input,write) => {
        const outcome = await c.env.DB.prepare('SELECT id FROM job_warranty_outcome_events WHERE id=? AND warranty_record_id=? AND shop_id=?')
          .bind(outcomeId,recordId,record.shopId).first();
        if (!outcome) return jsonError(c, 404, 'NOT_FOUND', 'Warranty outcome not found.');
        const id = crypto.randomUUID();
        return finish(c,write,[
          c.env.DB.prepare(`INSERT INTO job_warranty_outcome_voids (id,outcome_id,warranty_record_id,shop_id,reason,created_at,created_by)
            VALUES (?,?,?,?,?,?,?)`).bind(id,outcomeId,recordId,record.shopId,input.reason,write.at,c.get('actor').id),
          audit(c,write,record.shopId,'VOID','job_warranty_outcome_event',outcomeId),
        ],{ id, outcomeId });
      });
    } catch (error) {
      if (error instanceof Error && (error.message.includes('WARRANTY_OUTCOME_VOID_STALE') || error.message.includes('UNIQUE constraint failed: job_warranty_outcome_voids.outcome_id')))
        return jsonError(c, 409, 'CONFLICT', 'This outcome has already been corrected. Refresh the history.');
      throw error;
    }
  });
}
