import type { Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const movementSchema = z.object({
  itemId: z.string().min(1),
  action: z.enum(['ISSUE', 'RETURN']),
  quantityMilli: z.number().int().positive().max(1_000_000_000),
});
const reservationSchema = z.object({
  itemId: z.string().min(1),
  action: z.enum(['RESERVE', 'RELEASE', 'ISSUE']),
  quantityMilli: z.number().int().positive().max(1_000_000_000),
});
const consumptionSchema = z.object({
  itemId: z.string().min(1),
  quantityMilli: z.number().int().positive().max(1_000_000_000),
  note: z.string().trim().max(300).default(''),
});

export function registerJobPartRoutes(app: Hono<Bindings>) {
  // One branch-scoped read for the repair list. Combining signed events before
  // grouping avoids multiplying movements by the number of reservations.
  app.get('/api/v1/inventory/repair-parts', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`
      WITH active AS (
        SELECT id, shop_id FROM job_cards
        WHERE stage <> 'DELIVERED_AND_CLOSED' AND (?1 IS NULL OR shop_id = ?1)
      ), changes(job_id, item_id, shop_id, held, issued, used) AS (
        SELECT j.id, e.item_id, j.shop_id,
          CASE e.action WHEN 'RESERVE' THEN e.quantity_milli ELSE -e.quantity_milli END, 0, 0
        FROM active j JOIN job_part_reservation_events e ON e.job_id=j.id AND e.shop_id=j.shop_id
        UNION ALL
        SELECT j.id, m.item_id, j.shop_id, 0,
          CASE m.action WHEN 'ISSUE' THEN m.quantity_milli ELSE -m.quantity_milli END, 0
        FROM active j JOIN job_part_movements m ON m.job_id=j.id AND m.shop_id=j.shop_id
        UNION ALL
        SELECT j.id, c.item_id, j.shop_id, 0, 0,
          CASE WHEN c.reversal_of IS NULL THEN c.quantity_milli ELSE -c.quantity_milli END
        FROM active j JOIN job_part_consumption_events c ON c.job_id=j.id AND c.shop_id=j.shop_id
      )
      SELECT a.job_id AS jobId, i.id AS itemId, i.name, i.sku, i.unit,
        SUM(held) AS reservedMilli, SUM(issued-used) AS unconsumedMilli, SUM(used) AS consumedMilli
      FROM changes a JOIN inventory_items i ON i.id=a.item_id AND i.shop_id=a.shop_id
      GROUP BY a.job_id, i.id HAVING SUM(held)>0 OR SUM(issued)>0 ORDER BY i.name`)
      .bind(scope.shopId).all();
    return jsonSuccess(c, { parts: results });
  });

  app.get('/api/v1/jobs/:id/parts', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`
      SELECT m.id, m.item_id AS itemId, i.sku, i.name, i.unit,
        m.action, m.quantity_milli AS quantityMilli, m.quantity_milli / 1000.0 AS quantity,
        m.created_at AS createdAt, u.display_name AS createdByName
      FROM job_part_movements m JOIN inventory_items i ON i.id = m.item_id
      JOIN users_profiles u ON u.id = m.created_by
      WHERE m.job_id = ? AND m.shop_id = ? ORDER BY m.created_at, m.id`)
      .bind(jobId, scope.shopId ?? job.shopId).all<{
        itemId: string; sku: string; name: string; unit: string;
        action: 'ISSUE' | 'RETURN'; quantityMilli: number;
      }>();
    // Aggregate the exact integer quantities from the same rows returned to
    // the client, so the summary and history cannot disagree during loading.
    const totals = new Map<string, { itemId: string; sku: string; name: string; unit: string;
      issuedMilli: number; returnedMilli: number; netIssuedMilli: number; consumedMilli: number; unconsumedMilli: number }>();
    for (const row of results) {
      const total = totals.get(row.itemId) ?? { itemId: row.itemId, sku: row.sku, name: row.name,
        unit: row.unit, issuedMilli: 0, returnedMilli: 0, netIssuedMilli: 0, consumedMilli: 0, unconsumedMilli: 0 };
      if (row.action === 'ISSUE') total.issuedMilli += row.quantityMilli;
      else total.returnedMilli += row.quantityMilli;
      total.netIssuedMilli = total.issuedMilli - total.returnedMilli;
      totals.set(row.itemId, total);
    }
    const { results: consumptionRows } = await c.env.DB.prepare(`SELECT e.id, e.item_id AS itemId,
      i.sku, i.name, i.unit, e.quantity_milli AS quantityMilli, e.note, e.created_at AS createdAt,
      e.reversal_of AS reversalOf,
      EXISTS(SELECT 1 FROM job_part_consumption_events r WHERE r.reversal_of=e.id) AS isReversed,
      u.display_name AS createdByName FROM job_part_consumption_events e
      JOIN inventory_items i ON i.id=e.item_id JOIN users_profiles u ON u.id=e.created_by
      WHERE e.job_id=? AND e.shop_id=? ORDER BY e.created_at, e.id`)
      .bind(jobId, job.shopId).all<{itemId:string; sku:string; name:string; unit:string; quantityMilli:number;
        reversalOf:string|null; isReversed:number}>();
    for (const row of consumptionRows) {
      const total = totals.get(row.itemId);
      if (total) total.consumedMilli += (row.reversalOf ? -1 : 1) * row.quantityMilli;
    }
    for (const total of totals.values()) total.unconsumedMilli = total.netIssuedMilli - total.consumedMilli;
    const { results: reservationRows } = await c.env.DB.prepare(`SELECT e.id, e.item_id AS itemId,
      i.sku, i.name, i.unit, e.action, e.quantity_milli AS quantityMilli, e.created_at AS createdAt,
      u.display_name AS createdByName FROM job_part_reservation_events e
      JOIN inventory_items i ON i.id = e.item_id JOIN users_profiles u ON u.id = e.created_by
      WHERE e.job_id = ? AND e.shop_id = ? ORDER BY e.created_at, e.id`)
      .bind(jobId, job.shopId).all<{itemId:string; sku:string; name:string; unit:string;
        action:'RESERVE'|'RELEASE'|'ISSUE'; quantityMilli:number}>();
    const reserved = new Map<string, {itemId:string; sku:string; name:string; unit:string; reservedMilli:number}>();
    for (const row of reservationRows) {
      const total = reserved.get(row.itemId) ?? {itemId:row.itemId, sku:row.sku, name:row.name, unit:row.unit, reservedMilli:0};
      total.reservedMilli += row.action === 'RESERVE' ? row.quantityMilli : -row.quantityMilli;
      reserved.set(row.itemId, total);
    }
    return jsonSuccess(c, { movements: results, summary: [...totals.values()], consumptionHistory: consumptionRows,
      reservations: [...reserved.values()], reservationHistory: reservationRows });
  });

  app.post('/api/v1/jobs/:id/parts/consumption', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, consumptionSchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_part_consumption_events
          (id, job_id, item_id, shop_id, quantity_milli, note, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, jobId, input.itemId, scope.shopId, input.quantityMilli, input.note, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, 'CONSUME', 'job_part_consumption', id),
      ], { id });
    }); } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('JOB_PART_CONSUMED_OVER_ISSUED')) return jsonError(c, 409, 'CONFLICT', 'Consumed quantity exceeds issued quantity that has not been returned. Refresh job parts and try again.');
      if (message.includes('JOB_PART_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The job or part branch changed. Refresh the job and inventory.');
      if (message.includes('JOB_PART_CLOSED')) return jsonError(c, 409, 'CONFLICT', 'Parts cannot be consumed after this job is closed.');
      throw error;
    }
  });

  app.post('/api/v1/jobs/:id/parts/consumption/:entryId/reverse', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const entryId = c.req.param('entryId');
    try { return await command(c, z.object({ reason: z.string().trim().min(1).max(300) }), async (input, write) => {
      const original = await c.env.DB.prepare(`SELECT id, item_id AS itemId, quantity_milli AS quantityMilli
        FROM job_part_consumption_events e WHERE id=? AND job_id=? AND shop_id=? AND reversal_of IS NULL
          AND NOT EXISTS (SELECT 1 FROM job_part_consumption_events r WHERE r.reversal_of=e.id)`)
        .bind(entryId, jobId, scope.shopId).first<{id:string; itemId:string; quantityMilli:number}>();
      if (!original) return jsonError(c, 404, 'NOT_FOUND', 'Consumption entry not found.');
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_part_consumption_events
          (id, job_id, item_id, shop_id, quantity_milli, note, created_at, created_by, reversal_of)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, jobId, original.itemId, scope.shopId, original.quantityMilli, input.reason, write.at, c.get('actor').id, original.id),
        audit(c, write, scope.shopId, 'CORRECT', 'job_part_consumption', original.id),
      ], { id, originalId: original.id });
    }); } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('JOB_PART_CONSUMPTION_REVERSAL_INVALID')) return jsonError(c, 409, 'CONFLICT', 'This consumption entry changed. Refresh the job parts history.');
      if (message.includes('UNIQUE constraint failed: job_part_consumption_events.reversal_of')) return jsonError(c, 409, 'CONFLICT', 'This consumption entry was already corrected. Refresh the job parts history.');
      if (message.includes('JOB_PART_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The job or part branch changed. Refresh the job and inventory.');
      throw error;
    }
  });

  app.post('/api/v1/jobs/:id/parts/reservations', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{shopId:string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, reservationSchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_part_reservation_events
          (id, job_id, item_id, shop_id, action, quantity_milli, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, jobId, input.itemId, scope.shopId, input.action, input.quantityMilli, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, input.action, 'job_part_reservation', id),
      ], {id});
    }); } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('JOB_PART_RESERVATION_INSUFFICIENT')) return jsonError(c, 409, 'CONFLICT', 'Reserved quantity changed. Refresh the job parts and try again.');
      if (message.includes('JOB_PART_RESERVATION_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The job and item must belong to the same branch.');
      if (message.includes('JOB_PART_CLOSED')) return jsonError(c, 409, 'CONFLICT', 'A closed job can only release an existing reservation.');
      throw error;
    }
  });

  app.post('/api/v1/jobs/:id/parts', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?')
      .bind(jobId).first<{ shopId: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, movementSchema, async (input, write) => {
      const item = await c.env.DB.prepare('SELECT id FROM inventory_items WHERE id = ? AND shop_id = ?')
        .bind(input.itemId, scope.shopId).first<{ id: string }>();
      if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found in this branch.');
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_part_movements
          (id, job_id, item_id, shop_id, action, quantity_milli, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, jobId, item.id, scope.shopId, input.action, input.quantityMilli, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, input.action, 'job_part_movement', id),
      ], { id });
    }); } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('JOB_PART_RETURN_OVER_ISSUED')) return jsonError(c, 409, 'CONFLICT', 'Returned quantity exceeds issued stock that has not been consumed or returned. Refresh the job parts history.');
      if (message.includes('JOB_PART_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The job or part branch changed. Refresh the job and inventory.');
      if (message.includes('JOB_PART_CLOSED')) return jsonError(c, 409, 'CONFLICT', 'Parts cannot be issued or returned after this job is closed.');
      throw error;
    }
  });
}
