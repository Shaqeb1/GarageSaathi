import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type TransferContext = Context<Bindings>;
const dispatchSchema = z.object({
  destinationShopId: z.string().trim().min(1),
  quantityMilli: z.number().int().positive().max(1_000_000_000),
  note: z.string().trim().max(200).default(''),
});
const emptySchema = z.object({});
const partialReceiptSchema = z.object({ quantityMilli: z.number().int().positive().max(1_000_000_000),
  note: z.string().trim().max(200).default('') });
const discrepancySchema = z.object({ kind: z.enum(['MISSING', 'DAMAGED', 'OTHER']),
  quantityMilli: z.number().int().positive().max(1_000_000_000), note: z.string().trim().min(1).max(200) });
const shortfallSchema = z.object({ kind: z.enum(['MISSING', 'DAMAGED', 'OTHER']),
  expectedReceivedMilli: z.number().int().nonnegative().max(1_000_000_000),
  shortfallMilli: z.number().int().positive().max(1_000_000_000),
  reason: z.string().trim().min(1).max(300) });
const reopenShortfallSchema = z.object({ expectedClosureId: z.string().trim().min(1).max(128),
  reason: z.string().trim().min(1).max(300) });

export function registerStockTransferRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/stock-transfers', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT t.id, t.source_item_id AS sourceItemId,
      t.source_shop_id AS sourceShopId, src.code AS sourceShopCode, src.name AS sourceShopName,
      t.destination_item_id AS destinationItemId, t.destination_shop_id AS destinationShopId,
      dst.code AS destinationShopCode, dst.name AS destinationShopName,
      t.sku, t.item_name AS itemName, t.unit, t.quantity_milli AS quantityMilli,
      CASE WHEN t.status = 'RECEIVED' AND NOT EXISTS (SELECT 1 FROM stock_transfer_receipts r WHERE r.transfer_id=t.id)
        THEN t.quantity_milli ELSE COALESCE((SELECT SUM(r.quantity_milli) FROM stock_transfer_receipts r WHERE r.transfer_id=t.id), 0) END AS receivedQuantityMilli,
      t.note, CASE WHEN sc.id IS NOT NULL THEN 'SHORT_CLOSED' ELSE t.status END AS status,
      sc.id AS closureId, sc.shortfall_milli AS shortfallMilli, t.created_at AS createdAt, u.display_name AS dispatchedByName,
      e.action AS lastAction, e.created_at AS lastActionAt, eu.display_name AS lastActionByName
      FROM stock_transfers t JOIN shops src ON src.id = t.source_shop_id
      JOIN shops dst ON dst.id = t.destination_shop_id
      JOIN users_profiles u ON u.id = t.created_by
      LEFT JOIN stock_transfer_events e ON e.transfer_id = t.id
      LEFT JOIN stock_transfer_shortfall_closures sc ON sc.transfer_id = t.id
        AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens rr WHERE rr.closure_id = sc.id)
      LEFT JOIN users_profiles eu ON eu.id = e.created_by
      WHERE (?1 IS NULL OR t.source_shop_id = ?1 OR t.destination_shop_id = ?1)
      ORDER BY t.created_at DESC, t.id DESC LIMIT 200`)
      .bind(scope.shopId).all();
    return jsonSuccess(c, { transfers: results });
  });

  app.get('/api/v1/stock-transfers/:id/receipts', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const transfer = await c.env.DB.prepare(`SELECT t.id,
      CASE WHEN sc.id IS NOT NULL THEN 'SHORT_CLOSED' ELSE t.status END AS status,
      t.quantity_milli AS quantityMilli,
      COALESCE(sc.created_at, e.created_at) AS outcomeAt, COALESCE(su.display_name, u.display_name) AS outcomeBy,
      sc.shortfall_milli AS shortfallMilli, sc.kind AS shortfallKind, sc.reason AS shortfallReason
      FROM stock_transfers t LEFT JOIN stock_transfer_events e ON e.transfer_id = t.id
      LEFT JOIN users_profiles u ON u.id = e.created_by
      LEFT JOIN stock_transfer_shortfall_closures sc ON sc.transfer_id = t.id
        AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens rr WHERE rr.closure_id = sc.id)
      LEFT JOIN users_profiles su ON su.id = sc.created_by
      WHERE t.id = ? AND (? IS NULL OR t.source_shop_id = ? OR t.destination_shop_id = ?)`)
      .bind(c.req.param('id'), scope.shopId, scope.shopId, scope.shopId)
      .first<{ id: string; status: string; quantityMilli: number; outcomeAt: string | null; outcomeBy: string | null;
        shortfallMilli:number|null;shortfallKind:string|null;shortfallReason:string|null }>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const { results } = await c.env.DB.prepare(`SELECT r.id, r.quantity_milli AS quantityMilli, r.note,
      r.created_at AS createdAt, u.display_name AS recordedBy
      FROM stock_transfer_receipts r JOIN users_profiles u ON u.id = r.created_by
      WHERE r.transfer_id = ? ORDER BY r.created_at, r.id`).bind(transfer.id).all();
    const { results: discrepancies } = await c.env.DB.prepare(`SELECT d.id, d.kind, d.quantity_milli AS quantityMilli,
      d.note, d.created_at AS createdAt, u.display_name AS recordedBy FROM stock_transfer_discrepancy_notes d
      JOIN users_profiles u ON u.id = d.created_by WHERE d.transfer_id = ? ORDER BY d.created_at, d.id`)
      .bind(transfer.id).all();
    const { results: closureHistory } = await c.env.DB.prepare(`SELECT c.id, c.shortfall_milli AS shortfallMilli,
      c.kind, c.reason, c.created_at AS createdAt, u.display_name AS recordedBy,
      r.id AS reopenId, r.reason AS reopenReason, r.created_at AS reopenedAt, ru.display_name AS reopenedBy
      FROM stock_transfer_shortfall_closures c JOIN users_profiles u ON u.id=c.created_by
      LEFT JOIN stock_transfer_shortfall_reopens r ON r.closure_id=c.id
      LEFT JOIN users_profiles ru ON ru.id=r.created_by
      WHERE c.transfer_id=? ORDER BY c.created_at, c.id`).bind(transfer.id).all();
    const legacy = transfer.status === 'RECEIVED' && results.length === 0;
    return jsonSuccess(c, { receipts: results, discrepancies, status: transfer.status, outcomeAt: transfer.outcomeAt,
      outcomeBy: transfer.outcomeBy, legacyFullReceipt: legacy, legacyQuantityMilli: legacy ? transfer.quantityMilli : null,
      shortfallMilli: transfer.shortfallMilli, shortfallKind: transfer.shortfallKind, shortfallReason: transfer.shortfallReason, closureHistory });
  });

  app.post('/api/v1/inventory/:id/transfers', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can dispatch stock transfers.');
    }
    const sourceItemId = c.req.param('id');
    const source = await c.env.DB.prepare(`SELECT id, shop_id AS shopId, sku, name, brand, category, rack, unit,
      minimum_milli AS minimumMilli, selling_paise AS sellingPaise, purchase_paise AS purchasePaise
      FROM inventory_items WHERE id = ?`).bind(sourceItemId)
      .first<{ id: string; shopId: string; sku: string; name: string; brand: string; category: string; rack: string;
        unit: string; minimumMilli: number; sellingPaise: number; purchasePaise: number | null }>();
    if (!source) return jsonError(c, 404, 'NOT_FOUND', 'Source inventory item not found.');
    const sourceScope = resolveWriteShopScope(c.get('actor'), source.shopId);
    if (!sourceScope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', sourceScope.message);

    try {
      return await command(c, dispatchSchema, async (input, write) => {
        if (input.destinationShopId === source.shopId) {
          return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a different destination branch.');
        }
        const destination = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1')
          .bind(input.destinationShopId).first<{ id: string }>();
        if (!destination) return jsonError(c, 404, 'NOT_FOUND', 'Destination branch not found or inactive.');
        const target = await c.env.DB.prepare(`SELECT id, name, brand, category, unit FROM inventory_items
          WHERE shop_id = ? AND sku = ?`).bind(input.destinationShopId, source.sku)
          .first<{ id: string; name: string; brand: string; category: string; unit: string }>();
        if (target && (target.name !== source.name || target.brand !== source.brand ||
            target.category !== source.category || target.unit !== source.unit)) {
          return jsonError(c, 409, 'CONFLICT', 'The destination item has different details for this SKU. Resolve the inventory catalog mismatch first.');
        }

        const destinationItemId = target?.id ?? crypto.randomUUID();
        const id = crypto.randomUUID();
        const statements: D1PreparedStatement[] = [];
        if (!target) statements.push(c.env.DB.prepare(`INSERT INTO inventory_items
          (id, shop_id, sku, name, brand, category, rack, unit, minimum_milli, selling_paise, purchase_paise)
          VALUES (?, ?, ?, ?, ?, ?, '', ?, ?, ?, ?)`)
          .bind(destinationItemId, input.destinationShopId, source.sku, source.name, source.brand, source.category,
            source.unit, source.minimumMilli, source.sellingPaise, source.purchasePaise));
        statements.push(c.env.DB.prepare(`INSERT INTO stock_transfers
          (id, source_item_id, destination_item_id, source_shop_id, destination_shop_id, sku, item_name,
           brand, category, unit, quantity_milli, note, status, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'IN_TRANSIT', ?, ?)`)
          .bind(id, source.id, destinationItemId, source.shopId, input.destinationShopId, source.sku, source.name,
            source.brand, source.category, source.unit, input.quantityMilli, input.note, write.at, c.get('actor').id));
        statements.push(audit(c, write, source.shopId, 'DISPATCH', 'stock_transfer', id));
        return finish(c, write, statements, { id, status: 'IN_TRANSIT' });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('STOCK_INSUFFICIENT')) return jsonError(c, 409, 'CONFLICT', 'Source stock changed or is insufficient. Refresh inventory.');
      if (message.includes('STOCK_TRANSFER_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'Transfer branch or catalog details changed. Refresh inventory.');
      if (message.includes('FOREIGN KEY constraint failed') || message.includes('UNIQUE constraint failed: inventory_items.shop_id')) {
        return jsonError(c, 409, 'CONFLICT', 'Destination inventory changed during dispatch. Retry after refreshing.');
      }
      throw error;
    }
  });

  const settle = (action: 'RECEIVED' | 'CANCELLED') => async (c: TransferContext) => {
    if (c.get('actor').role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can receive or cancel stock transfers.');
    }
    const id = c.req.param('id') || '';
    if (!id) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const transfer = await c.env.DB.prepare('SELECT id, source_shop_id AS sourceShopId FROM stock_transfers WHERE id = ?')
      .bind(id).first<{ id: string; sourceShopId: string }>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const scope = resolveWriteShopScope(c.get('actor'), transfer.sourceShopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, emptySchema, async (_input, write) => {
        const eventId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO stock_transfer_events (id, transfer_id, action, created_at, created_by)
            VALUES (?, ?, ?, ?, ?)`)
            .bind(eventId, id, action, write.at, c.get('actor').id),
          audit(c, write, transfer.sourceShopId, action, 'stock_transfer', id),
        ], { id, status: action });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('STOCK_TRANSFER_NOT_IN_TRANSIT') || message.includes('UNIQUE constraint failed: stock_transfer_events.transfer_id')) {
        return jsonError(c, 409, 'CONFLICT', 'This transfer is no longer in transit. Refresh the transfer list.');
      }
      throw error;
    }
  };

  app.post('/api/v1/stock-transfers/:id/receive', settle('RECEIVED'));
  app.post('/api/v1/stock-transfers/:id/cancel', settle('CANCELLED'));

  app.post('/api/v1/stock-transfers/:id/shortfall-closure', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can close a transfer shortfall.');
    const id = c.req.param('id');
    const transfer = await c.env.DB.prepare('SELECT source_shop_id AS sourceShopId FROM stock_transfers WHERE id = ?')
      .bind(id).first<{sourceShopId:string}>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const scope = resolveWriteShopScope(c.get('actor'), transfer.sourceShopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, shortfallSchema, async (input, write) => {
        const closureId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO stock_transfer_shortfall_closures
            (id, transfer_id, expected_received_milli, shortfall_milli, kind, reason, created_at, created_by)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
            .bind(closureId, id, input.expectedReceivedMilli, input.shortfallMilli, input.kind, input.reason, write.at, c.get('actor').id),
          audit(c, write, transfer.sourceShopId, 'CLOSE_SHORTFALL', 'stock_transfer', id),
        ], {id, closureId, status:'SHORT_CLOSED'});
      });
    } catch (error) {
      if (error instanceof Error && error.message.includes('STOCK_TRANSFER_SHORTFALL_STALE')) {
        return jsonError(c, 409, 'CONFLICT', 'The transfer changed or was already closed. Refresh before settling the remaining quantity.');
      }
      throw error;
    }
  });

  app.post('/api/v1/stock-transfers/:id/shortfall-reopen', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can reopen a transfer shortfall.');
    const id = c.req.param('id');
    const transfer = await c.env.DB.prepare('SELECT source_shop_id AS sourceShopId FROM stock_transfers WHERE id = ?')
      .bind(id).first<{sourceShopId:string}>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const scope = resolveWriteShopScope(c.get('actor'), transfer.sourceShopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, reopenShortfallSchema, async (input, write) => {
        const closure = await c.env.DB.prepare('SELECT id FROM stock_transfer_shortfall_closures WHERE id=? AND transfer_id=?')
          .bind(input.expectedClosureId, id).first();
        if (!closure) return jsonError(c, 404, 'NOT_FOUND', 'Transfer closure not found.');
        const reopenId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO stock_transfer_shortfall_reopens (id,closure_id,reason,created_at,created_by) VALUES (?,?,?,?,?)`)
            .bind(reopenId, input.expectedClosureId, input.reason, write.at, c.get('actor').id),
          audit(c, write, transfer.sourceShopId, 'REOPEN_SHORTFALL', 'stock_transfer', id),
        ], {id, reopenId, status:'IN_TRANSIT'});
      });
    } catch (error) {
      if (error instanceof Error && error.message.includes('STOCK_TRANSFER_SHORTFALL_REOPEN_STALE'))
        return jsonError(c, 409, 'CONFLICT', 'The closure changed or was already reopened. Refresh the transfer.');
      throw error;
    }
  });

  app.post('/api/v1/stock-transfers/:id/receipts', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can receive stock transfers.');
    const id = c.req.param('id');
    const transfer = await c.env.DB.prepare('SELECT source_shop_id AS sourceShopId, destination_shop_id AS destinationShopId FROM stock_transfers WHERE id = ?')
      .bind(id).first<{ sourceShopId: string; destinationShopId: string }>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const scope = resolveWriteShopScope(c.get('actor'), transfer.destinationShopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, partialReceiptSchema, async (input, write) => {
        const receiptId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO stock_transfer_receipts (id, transfer_id, quantity_milli, note, created_at, created_by)
            VALUES (?, ?, ?, ?, ?, ?)`)
            .bind(receiptId, id, input.quantityMilli, input.note, write.at, c.get('actor').id),
          audit(c, write, transfer.destinationShopId, 'RECEIVE_PARTIAL', 'stock_transfer', id),
        ], { id, receiptId, quantityMilli: input.quantityMilli });
      });
    } catch (error) {
      if (error instanceof Error && error.message.includes('STOCK_TRANSFER_NOT_IN_TRANSIT')) {
        return jsonError(c, 409, 'CONFLICT', 'The transfer changed or the quantity exceeds the amount in transit. Refresh the transfer list.');
      }
      throw error;
    }
  });

  app.post('/api/v1/stock-transfers/:id/discrepancy-notes', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can record transfer discrepancies.');
    const id = c.req.param('id');
    const transfer = await c.env.DB.prepare('SELECT destination_shop_id AS destinationShopId FROM stock_transfers WHERE id = ?')
      .bind(id).first<{ destinationShopId: string }>();
    if (!transfer) return jsonError(c, 404, 'NOT_FOUND', 'Stock transfer not found.');
    const scope = resolveWriteShopScope(c.get('actor'), transfer.destinationShopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try {
      return await command(c, discrepancySchema, async (input, write) => {
        const noteId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO stock_transfer_discrepancy_notes
            (id, transfer_id, kind, quantity_milli, note, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)`)
            .bind(noteId, id, input.kind, input.quantityMilli, input.note, write.at, c.get('actor').id),
          audit(c, write, transfer.destinationShopId, 'NOTE_DISCREPANCY', 'stock_transfer', id),
        ], { id, noteId });
      });
    } catch (error) {
      if (error instanceof Error && error.message.includes('STOCK_TRANSFER_NOT_IN_TRANSIT')) {
        return jsonError(c, 409, 'CONFLICT', 'The transfer changed or the noted quantity exceeds the amount in transit. Refresh the transfer list.');
      }
      throw error;
    }
  });
}
