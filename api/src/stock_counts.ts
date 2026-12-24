import type { Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const countSchema = z.object({
  expectedQuantityMilli: z.number().int().min(0).max(1_000_000_000),
  expectedMovementRevision: z.number().int().min(0).max(1_000_000_000),
  countedQuantityMilli: z.number().int().min(0).max(1_000_000_000),
  reason: z.string().trim().min(1).max(300),
});

export function registerStockCountRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/inventory/:id/count-token', async c => {
    const item = await c.env.DB.prepare(`SELECT i.shop_id AS shopId, i.quantity_milli AS quantityMilli,
      (SELECT COUNT(*) FROM inventory_movements m WHERE m.item_id = i.id) AS movementRevision,
      COALESCE((SELECT SUM(CASE r.action WHEN 'RESERVE' THEN r.quantity_milli ELSE -r.quantity_milli END)
        FROM job_part_reservation_events r WHERE r.item_id = i.id AND r.shop_id = i.shop_id), 0) AS reservedMilli
      FROM inventory_items i WHERE i.id = ?`)
      .bind(c.req.param('id')).first<{ shopId: string; quantityMilli: number; movementRevision: number; reservedMilli: number }>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveReadShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return jsonSuccess(c, { quantityMilli: item.quantityMilli, movementRevision: item.movementRevision, reservedMilli: item.reservedMilli });
  });

  app.get('/api/v1/inventory/:id/counts', async c => {
    const item = await c.env.DB.prepare('SELECT shop_id AS shopId FROM inventory_items WHERE id = ?')
      .bind(c.req.param('id')).first<{ shopId: string }>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveReadShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT c.id, c.expected_quantity_milli AS expectedQuantityMilli,
      c.counted_quantity_milli AS countedQuantityMilli, c.reason, c.created_at AS createdAt,
      u.display_name AS createdByName FROM inventory_stock_counts c
      JOIN users_profiles u ON u.id = c.created_by
      WHERE c.item_id = ? AND c.shop_id = ? ORDER BY c.created_at DESC, c.id DESC LIMIT 51`)
      .bind(c.req.param('id'), item.shopId).all();
    return jsonSuccess(c, { counts: results.slice(0, 50), hasMore: results.length > 50 });
  });

  app.post('/api/v1/inventory/:id/counts', async c => {
    const itemId = c.req.param('id');
    const item = await c.env.DB.prepare('SELECT shop_id AS shopId FROM inventory_items WHERE id = ?')
      .bind(itemId).first<{ shopId: string }>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveWriteShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, countSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO inventory_stock_counts
            (id, item_id, shop_id, expected_quantity_milli, expected_movement_revision, counted_quantity_milli, reason, created_at, created_by)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
            .bind(id, itemId, scope.shopId, input.expectedQuantityMilli, input.expectedMovementRevision, input.countedQuantityMilli,
              input.reason, write.at, c.get('actor').id),
          audit(c, write, scope.shopId, 'STOCK_COUNT', 'inventory_item', itemId),
        ], { id, itemId });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('STOCK_COUNT_STALE')) return jsonError(c, 409, 'CONFLICT', 'Stock changed after the count began. Refresh inventory and recount.');
      if (message.includes('STOCK_COUNT_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The item branch changed. Refresh inventory.');
      throw error;
    }
  });
}
