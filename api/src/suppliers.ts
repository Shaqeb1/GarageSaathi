import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const supplierSchema = z.object({ shopId: z.string().trim().min(1), name: z.string().trim().min(1).max(120),
  contactName: z.string().trim().max(100).default(''), phone: z.string().trim().max(40).default(''),
  email: z.string().trim().max(160).default(''), notes: z.string().trim().max(500).default('') });
const lineSchema = z.object({ description: z.string().trim().min(1).max(160), sku: z.string().trim().max(80).default(''),
  quantityMilli: z.number().int().positive().max(1_000_000_000), unit: z.string().trim().min(1).max(30),
  unitCostPaise: z.number().int().nonnegative().max(100_000_000).optional() });
const orderSchema = z.object({ shopId: z.string().trim().min(1), supplierId: z.string().trim().min(1),
  notes: z.string().trim().max(500).default(''), lines: z.array(lineSchema).min(1).max(100) });
const receiveSchema = z.object({ lines: z.array(z.object({ lineId: z.string().trim().min(1),
  quantityMilli: z.number().int().positive().max(1_000_000_000) })).min(1).max(100).refine(
    lines => new Set(lines.map(line => line.lineId)).size === lines.length, 'Each order line may appear only once per receipt.'),
  note: z.string().trim().max(300).default('') });
const emptySchema = z.object({});
const stockPostSchema = z.object({ itemId: z.string().trim().min(1) });
const receiptReturnSchema = z.object({ quantityMilli: z.number().int().positive().max(1_000_000_000),
  reason: z.string().trim().min(1).max(300) });
const invoiceReferenceSchema = z.object({ reference: z.string().trim().min(1).max(120),
  invoiceDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value => {
    const date = new Date(`${value}T00:00:00.000Z`);
    return Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value;
  }) });
const voidInvoiceReferenceSchema = z.object({reason: z.string().trim().min(1).max(300)});
const creditReferenceSchema = z.object({ reference: z.string().trim().min(1).max(120),
  invoiceReferenceId: z.string().trim().min(1).max(128).optional(),
  creditDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value => {
    const date = new Date(`${value}T00:00:00.000Z`);
    return Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value;
  }) });
const reorderSchema = z.object({ supplierId: z.string().trim().min(1), quantityMilli: z.number().int().positive().max(1_000_000_000),
  expectedQuantityMilli: z.number().int().nonnegative(), expectedMinimumMilli: z.number().int().nonnegative() });
const supplierStatusSchema = z.object({
  expectedUpdatedAt: z.string().trim().min(1).max(40),
  isActive: z.boolean(),
});
const supplierProfileSchema = z.object({
  expectedUpdatedAt: z.string().trim().min(1).max(40),
  name: z.string().trim().min(1).max(120),
  contactName: z.string().trim().max(100).default(''),
  phone: z.string().trim().max(40).default(''),
  email: z.string().trim().max(160).default(''),
  notes: z.string().trim().max(500).default(''),
});

function branchWrite(c: Context<Bindings>, requested: string) {
  const scope = resolveWriteShopScope(c.get('actor'), requested);
  return scope.ok ? scope : jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
}

export function registerSupplierRoutes(app: Hono<Bindings>) {
  app.post('/api/v1/inventory/:id/reorder-draft', async c => command(c, reorderSchema, async (input, write) => {
    const item = await c.env.DB.prepare(`SELECT id, shop_id AS shopId, sku, name, unit, quantity_milli AS quantityMilli,
      minimum_milli AS minimumMilli FROM inventory_items WHERE id = ?`).bind(c.req.param('id'))
      .first<{ id: string; shopId: string; sku: string; name: string; unit: string; quantityMilli: number; minimumMilli: number }>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Stock item not found.');
    const scoped = branchWrite(c, item.shopId); if ('status' in scoped) return scoped;
    if (item.quantityMilli !== input.expectedQuantityMilli || item.minimumMilli !== input.expectedMinimumMilli || item.quantityMilli >= item.minimumMilli) {
      return jsonError(c, 409, 'CONFLICT', 'Stock or minimum changed. Refresh the item before planning a reorder.');
    }
    const existing = await c.env.DB.prepare(`SELECT p.order_number AS orderNumber FROM purchase_orders p
      JOIN purchase_order_lines l ON l.purchase_order_id = p.id
      WHERE p.shop_id = ? AND upper(trim(l.sku)) = ? AND p.status IN ('DRAFT','ORDERED','PARTIALLY_RECEIVED') LIMIT 1`)
      .bind(item.shopId, item.sku).first<{ orderNumber: string }>();
    if (existing) return jsonError(c, 409, 'CONFLICT', `An active order for this SKU already exists (${existing.orderNumber}). Review it first.`);
    const supplier = await c.env.DB.prepare('SELECT id FROM suppliers WHERE id = ? AND shop_id = ? AND is_active = 1')
      .bind(input.supplierId, item.shopId).first<{ id: string }>();
    if (!supplier) return jsonError(c, 409, 'CONFLICT', 'Choose an active supplier for this branch.');
    const orderId = crypto.randomUUID();
    const orderNumber = `PO-${write.date.replaceAll('-', '')}-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO purchase_orders (id, shop_id, supplier_id, order_number, status, notes, created_at, created_by, updated_at)
        VALUES (?, ?, ?, ?, 'DRAFT', 'Low-stock reorder draft', ?, ?, ?)`)
        .bind(orderId, item.shopId, supplier.id, orderNumber, write.at, c.get('actor').id, write.at),
      c.env.DB.prepare(`INSERT INTO purchase_order_lines
        (id, purchase_order_id, shop_id, line_number, description, sku, ordered_quantity_milli, received_quantity_milli, unit, unit_cost_paise)
        VALUES (?, ?, ?, 1, ?, ?, ?, 0, ?, NULL)`)
        .bind(crypto.randomUUID(), orderId, item.shopId, item.name, item.sku, input.quantityMilli, item.unit),
      c.env.DB.prepare(`INSERT INTO low_stock_reorder_drafts
        (id, item_id, order_id, shop_id, expected_quantity_milli, expected_minimum_milli, created_at, created_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), item.id, orderId, item.shopId, input.expectedQuantityMilli, input.expectedMinimumMilli, write.at, c.get('actor').id),
      c.env.DB.prepare(`INSERT INTO purchase_order_events (id, purchase_order_id, shop_id, action, created_at, created_by)
        VALUES (?, ?, ?, 'CREATED', ?, ?)`)
        .bind(crypto.randomUUID(), orderId, item.shopId, write.at, c.get('actor').id),
      audit(c, write, item.shopId, 'CREATE_REORDER_DRAFT', 'purchase_order', orderId),
    ], { id: orderId, orderNumber, status: 'DRAFT' });
  }));

  app.get('/api/v1/suppliers', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const q = (c.req.query('q') || '').trim();
    const result = await c.env.DB.prepare(`SELECT id, shop_id AS shopId, name, contact_name AS contactName,
      phone, email, notes, is_active AS isActive, created_at AS createdAt, updated_at AS updatedAt
      FROM suppliers WHERE (? IS NULL OR shop_id = ?) AND (? = '' OR name LIKE '%' || ? || '%' COLLATE NOCASE)
      ORDER BY is_active DESC, name COLLATE NOCASE LIMIT 200`)
      .bind(scope.shopId, scope.shopId, q, q).all();
    return jsonSuccess(c, { suppliers: result.results });
  });

  app.post('/api/v1/suppliers', async c => command(c, supplierSchema, async (input, write) => {
    const scoped = branchWrite(c, input.shopId);
    if ('status' in scoped) return scoped;
    const id = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO suppliers (id, shop_id, name, contact_name, phone, email, notes, is_active, created_at, created_by, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)`)
        .bind(id, scoped.shopId, input.name, input.contactName, input.phone, input.email, input.notes, write.at, c.get('actor').id, write.at),
      audit(c, write, scoped.shopId, 'CREATE', 'supplier', id),
    ], { supplierId: id });
  }));

  app.post('/api/v1/suppliers/:id/status', async c => command(c, supplierStatusSchema, async (input, write) => {
    const id = c.req.param('id');
    const supplier = await c.env.DB.prepare('SELECT shop_id AS shopId FROM suppliers WHERE id = ?')
      .bind(id).first<{ shopId: string }>();
    if (!supplier) return jsonError(c, 404, 'NOT_FOUND', 'Supplier not found.');
    const scoped = branchWrite(c, supplier.shopId);
    if ('status' in scoped) return scoped;
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO supplier_status_events
        (id, supplier_id, shop_id, expected_updated_at, is_active, created_at, created_by)
        VALUES (?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), id, supplier.shopId, input.expectedUpdatedAt, input.isActive ? 1 : 0, write.at, c.get('actor').id),
      audit(c, write, supplier.shopId, input.isActive ? 'ACTIVATE' : 'DEACTIVATE', 'supplier', id),
    ], { supplierId: id, isActive: input.isActive });
  }));

  app.get('/api/v1/suppliers/:id/profile-history', async c => {
    const supplier = await c.env.DB.prepare('SELECT shop_id AS shopId FROM suppliers WHERE id = ?')
      .bind(c.req.param('id')).first<{ shopId: string }>();
    if (!supplier) return jsonError(c, 404, 'NOT_FOUND', 'Supplier not found.');
    const scope = resolveReadShopScope(c.get('actor'), supplier.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT e.id, e.previous_profile_json AS previousProfile,
      e.profile_json AS profile, e.created_at AS createdAt,
      u.display_name AS recordedBy FROM supplier_profile_events e JOIN users_profiles u ON u.id=e.created_by
      WHERE e.supplier_id=? AND e.shop_id=? ORDER BY e.created_at DESC LIMIT 100`)
      .bind(c.req.param('id'), scope.shopId).all();
    return jsonSuccess(c, { profileEvents: results });
  });

  app.post('/api/v1/suppliers/:id/profile', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid supplier profile details.'); }
    const parsed = supplierProfileSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', parsed.error.issues[0]?.message ?? 'Check supplier details.');
    const input = parsed.data;
    const id = c.req.param('id');
    const supplier = await c.env.DB.prepare('SELECT shop_id AS shopId FROM suppliers WHERE id = ?')
      .bind(id).first<{ shopId: string }>();
    if (!supplier) return jsonError(c, 404, 'NOT_FOUND', 'Supplier not found.');
    const scoped = resolveWriteShopScope(c.get('actor'), supplier.shopId);
    if (!scoped.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scoped.message);
    const route = `${c.req.method}:${c.req.path}`; const hash = await hashRequestBody(raw);
    const replay = async () => {
      const prior = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
      if (!prior) return null;
      if (prior.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
      return new Response(prior.response_body, { status: prior.response_status,
        headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
    };
    const prior = await replay(); if (prior) return prior;
    const at = new Date().toISOString(); const eventId = crypto.randomUUID();
    const profile = { name: input.name, contactName: input.contactName, phone: input.phone, email: input.email, notes: input.notes };
    const responseBody = JSON.stringify({ data: { supplier: { id, shopId: scoped.shopId, ...profile, updatedAt: at } },
      meta: { requestId: c.get('requestId') } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO supplier_profile_events
          (id,supplier_id,shop_id,expected_updated_at,previous_profile_json,profile_json,created_at,created_by)
          SELECT ?,s.id,s.shop_id,?,json_object('name',s.name,'contactName',s.contact_name,'phone',s.phone,'email',s.email,'notes',s.notes),?,?,?,?
          FROM suppliers s WHERE s.id=? AND s.shop_id=? AND s.updated_at=?`)
          .bind(eventId, input.expectedUpdatedAt, JSON.stringify(profile), at, c.get('actor').id, id, scoped.shopId, input.expectedUpdatedAt),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,?, 'supplier',?,?,? FROM supplier_profile_events WHERE id=? AND created_by=?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scoped.shopId, c.get('actor').id, 'UPDATE_PROFILE', id,
            JSON.stringify({ eventId }), at, eventId, c.get('actor').id),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,? FROM supplier_profile_events WHERE id=? AND created_by=?`)
          .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at, eventId, c.get('actor').id),
      ]);
      if (batch[0]?.meta.changes !== 1) {
        const raced = await replay(); if (raced) return raced;
        return jsonError(c, 409, 'CONFLICT', 'Supplier profile or status changed. Refresh before saving.');
      }
      return new Response(responseBody, { headers: { 'content-type': 'application/json' } });
    } catch (error) {
      const raced = await replay(); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('SUPPLIER_STALE')) return jsonError(c, 409, 'CONFLICT', 'Supplier profile or status changed. Refresh before saving.');
      if (message.includes('UNIQUE constraint failed: suppliers.shop_id, suppliers.name')) return jsonError(c, 409, 'CONFLICT', 'A supplier with this name already exists at the branch.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders', async c => command(c, orderSchema, async (input, write) => {
    if (c.get('actor').role !== 'OWNER_ADMIN' && input.lines.some(line => line.unitCostPaise !== undefined))
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can record purchase costs.');
    const scoped = branchWrite(c, input.shopId);
    if ('status' in scoped) return scoped;
    const supplier = await c.env.DB.prepare('SELECT id FROM suppliers WHERE id = ? AND shop_id = ? AND is_active = 1')
      .bind(input.supplierId, scoped.shopId).first<{ id: string }>();
    if (!supplier) return jsonError(c, 404, 'NOT_FOUND', 'Active supplier not found at the selected branch.');
    const orderId = crypto.randomUUID();
    const orderNumber = `PO-${write.date.replaceAll('-', '')}-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;
    const statements = [c.env.DB.prepare(`INSERT INTO purchase_orders
      (id, shop_id, supplier_id, order_number, status, notes, created_at, created_by, updated_at)
      VALUES (?, ?, ?, ?, 'DRAFT', ?, ?, ?, ?)`)
      .bind(orderId, scoped.shopId, supplier.id, orderNumber, input.notes, write.at, c.get('actor').id, write.at)];
    input.lines.forEach((line, index) => statements.push(c.env.DB.prepare(`INSERT INTO purchase_order_lines
      (id, purchase_order_id, shop_id, line_number, description, sku, ordered_quantity_milli, received_quantity_milli, unit, unit_cost_paise)
      VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?)`)
      .bind(crypto.randomUUID(), orderId, scoped.shopId, index + 1, line.description, line.sku, line.quantityMilli, line.unit, line.unitCostPaise ?? null)));
    statements.push(c.env.DB.prepare(`INSERT INTO purchase_order_events
      (id, purchase_order_id, shop_id, action, created_at, created_by) VALUES (?, ?, ?, 'CREATED', ?, ?)`)
      .bind(crypto.randomUUID(), orderId, scoped.shopId, write.at, c.get('actor').id));
    statements.push(audit(c, write, scoped.shopId, 'CREATE', 'purchase_order', orderId));
    return finish(c, write, statements, { id: orderId, orderNumber, status: 'DRAFT' });
  }));

  app.get('/api/v1/purchase-orders', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT p.id, p.shop_id AS shopId, p.order_number AS orderNumber,
      p.status, p.notes, p.created_at AS createdAt, s.id AS supplierId, s.name AS supplierName,
      COUNT(l.id) AS lineCount,
      GROUP_CONCAT(l.description, ', ') AS partNames, GROUP_CONCAT(l.sku, ', ') AS partCodes,
      (SELECT COUNT(*) FROM purchase_order_lines ol
        JOIN purchase_order_receipt_lines r ON r.purchase_order_line_id = ol.id
        LEFT JOIN purchase_receipt_stock_posts sp ON sp.receipt_line_id = r.id
        WHERE ol.purchase_order_id = p.id AND sp.id IS NULL) AS pendingStockCount
      FROM purchase_orders p JOIN suppliers s ON s.id = p.supplier_id LEFT JOIN purchase_order_lines l ON l.purchase_order_id = p.id
      WHERE (? IS NULL OR p.shop_id = ?) GROUP BY p.id ORDER BY p.created_at DESC LIMIT 200`)
      .bind(scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { purchaseOrders: results });
  });

  app.get('/api/v1/purchase-orders/:id', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const id = c.req.param('id');
    const order = await c.env.DB.prepare(`SELECT p.id, p.shop_id AS shopId, p.order_number AS orderNumber,
      p.status, p.notes, p.created_at AS createdAt, p.updated_at AS updatedAt,
      s.id AS supplierId, s.name AS supplierName
      FROM purchase_orders p JOIN suppliers s ON s.id = p.supplier_id
      WHERE p.id = ? AND (? IS NULL OR p.shop_id = ?)`)
      .bind(id, scope.shopId, scope.shopId).first<Record<string, unknown>>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Purchase order not found.');
    const owner = c.get('actor').role === 'OWNER_ADMIN';
    const { results: lines } = await c.env.DB.prepare(`SELECT id, line_number AS lineNumber,
      description, sku, ordered_quantity_milli AS orderedQuantityMilli,
      received_quantity_milli AS receivedQuantityMilli, unit,
      ${owner ? 'unit_cost_paise' : 'NULL'} AS unitCostPaise
      FROM purchase_order_lines WHERE purchase_order_id = ? ORDER BY line_number`)
      .bind(id).all();
    const { results: receipts } = await c.env.DB.prepare(`SELECT r.id, r.purchase_order_line_id AS lineId,
      r.quantity_milli AS quantityMilli, e.created_at AS receivedAt, u.display_name AS receivedBy,
      sp.id AS stockPostId, sp.created_at AS stockPostedAt, i.id AS matchingItemId, i.name AS matchingItemName
      FROM purchase_order_receipt_lines r
      JOIN purchase_order_lines l ON l.id = r.purchase_order_line_id
      JOIN purchase_order_events e ON e.id = r.event_id
      JOIN users_profiles u ON u.id = e.created_by
      LEFT JOIN purchase_receipt_stock_posts sp ON sp.receipt_line_id = r.id
      LEFT JOIN inventory_items i ON i.shop_id = l.shop_id AND i.sku = upper(trim(l.sku))
        AND lower(trim(i.unit)) = lower(trim(l.unit)) AND length(trim(l.sku)) > 0
      WHERE r.purchase_order_id = ? ORDER BY e.created_at, r.id`).bind(id).all();
    const { results: invoiceReferences } = await c.env.DB.prepare(`SELECT r.id, r.reference, r.invoice_date AS invoiceDate,
      r.created_at AS recordedAt, u.display_name AS recordedBy, v.created_at AS voidedAt,
      v.reason AS voidReason, vu.display_name AS voidedBy
      FROM supplier_invoice_references r JOIN users_profiles u ON u.id = r.created_by
      LEFT JOIN supplier_invoice_reference_voids v ON v.reference_id = r.id
      LEFT JOIN users_profiles vu ON vu.id = v.created_by
      WHERE r.purchase_order_id = ? AND r.shop_id = ? ORDER BY r.created_at DESC, r.id DESC`)
      .bind(id, order.shopId).all();
    const { results: supplierReturns } = await c.env.DB.prepare(`SELECT t.id, p.receipt_line_id AS receiptId,
      t.quantity_milli AS quantityMilli, t.reason, t.created_at AS createdAt, u.display_name AS createdBy
      FROM purchase_receipt_returns t JOIN purchase_receipt_stock_posts p ON p.id=t.stock_post_id
      JOIN purchase_order_receipt_lines r ON r.id=p.receipt_line_id
      JOIN users_profiles u ON u.id=t.created_by
      WHERE r.purchase_order_id=? AND t.shop_id=? ORDER BY t.created_at, t.id`)
      .bind(id, order.shopId).all();
    const { results: supplierCreditReferences } = await c.env.DB.prepare(`SELECT cr.id, cr.purchase_return_id AS returnId,
      cr.reference, cr.credit_date AS creditDate, cr.created_at AS recordedAt, u.display_name AS recordedBy,
      v.created_at AS voidedAt, v.reason AS voidReason, vu.display_name AS voidedBy,
      inv.id AS invoiceReferenceId, inv.reference AS invoiceReference, iv.created_at AS invoiceVoidedAt
      FROM supplier_credit_references cr JOIN purchase_receipt_returns rt ON rt.id=cr.purchase_return_id
      JOIN purchase_receipt_stock_posts p ON p.id=rt.stock_post_id
      JOIN purchase_order_receipt_lines r ON r.id=p.receipt_line_id
      JOIN users_profiles u ON u.id=cr.created_by
      LEFT JOIN supplier_credit_reference_voids v ON v.reference_id=cr.id
      LEFT JOIN users_profiles vu ON vu.id=v.created_by
      LEFT JOIN supplier_invoice_references inv ON inv.id=cr.invoice_reference_id
      LEFT JOIN supplier_invoice_reference_voids iv ON iv.reference_id=inv.id
      WHERE r.purchase_order_id=? AND cr.shop_id=? ORDER BY cr.created_at, cr.id`)
      .bind(id, order.shopId).all();
    return jsonSuccess(c, { purchaseOrder: { ...order, lines, receipts, invoiceReferences, supplierReturns, supplierCreditReferences } });
  });

  app.post('/api/v1/purchase-orders/:id/returns/:returnId/credit-references', async c => {
    const returnId = c.req.param('returnId');
    const purchaseReturn = await c.env.DB.prepare(`SELECT rt.shop_id AS shopId FROM purchase_receipt_returns rt
      JOIN purchase_receipt_stock_posts p ON p.id=rt.stock_post_id JOIN purchase_order_receipt_lines r ON r.id=p.receipt_line_id
      WHERE rt.id=? AND r.purchase_order_id=?`).bind(returnId, c.req.param('id')).first<{shopId:string}>();
    if (!purchaseReturn) return jsonError(c, 404, 'NOT_FOUND', 'Purchase return not found.');
    const scope = branchWrite(c, purchaseReturn.shopId); if ('status' in scope) return scope;
    try {
      return await command(c, creditReferenceSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO supplier_credit_references
            (id,purchase_return_id,shop_id,reference,credit_date,created_at,created_by,invoice_reference_id) VALUES (?,?,?,?,?,?,?,?)`)
            .bind(id, returnId, scope.shopId, input.reference, input.creditDate, write.at, c.get('actor').id, input.invoiceReferenceId ?? null),
          audit(c, write, scope.shopId, 'RECORD', 'supplier_credit_reference', id),
        ], {id});
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('SUPPLIER_CREDIT_REFERENCE_DUPLICATE')) return jsonError(c, 409, 'CONFLICT', 'This credit reference is already active on the return.');
      if (message.includes('SUPPLIER_CREDIT_REFERENCE_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The purchase return changed. Refresh the order.');
      if (message.includes('SUPPLIER_CREDIT_INVOICE_LINK_INVALID')) return jsonError(c, 409, 'CONFLICT', 'The linked invoice reference is no longer active on this order. Refresh the order.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders/:id/returns/:returnId/credit-references/:creditId/void', async c => {
    const reference = await c.env.DB.prepare(`SELECT cr.shop_id AS shopId FROM supplier_credit_references cr
      JOIN purchase_receipt_returns rt ON rt.id=cr.purchase_return_id JOIN purchase_receipt_stock_posts p ON p.id=rt.stock_post_id
      JOIN purchase_order_receipt_lines r ON r.id=p.receipt_line_id WHERE cr.id=? AND rt.id=? AND r.purchase_order_id=?`)
      .bind(c.req.param('creditId'), c.req.param('returnId'), c.req.param('id')).first<{shopId:string}>();
    if (!reference) return jsonError(c, 404, 'NOT_FOUND', 'Supplier credit reference not found.');
    const scope = branchWrite(c, reference.shopId); if ('status' in scope) return scope;
    try {
      return await command(c, voidInvoiceReferenceSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO supplier_credit_reference_voids
            (id,reference_id,shop_id,reason,created_at,created_by) VALUES (?,?,?,?,?,?)`)
            .bind(id, c.req.param('creditId'), scope.shopId, input.reason, write.at, c.get('actor').id),
          audit(c, write, scope.shopId, 'VOID', 'supplier_credit_reference', c.req.param('creditId')),
        ], {id});
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('SUPPLIER_CREDIT_REFERENCE_VOID_STALE')) return jsonError(c, 409, 'CONFLICT', 'This credit reference has already been voided. Refresh the order.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders/:id/receipts/:receiptId/returns', async c => {
    const receipt = await c.env.DB.prepare(`SELECT p.id AS postId, p.shop_id AS shopId
      FROM purchase_receipt_stock_posts p JOIN purchase_order_receipt_lines r ON r.id=p.receipt_line_id
      WHERE r.purchase_order_id=? AND r.id=?`).bind(c.req.param('id'), c.req.param('receiptId'))
      .first<{postId:string; shopId:string}>();
    if (!receipt) return jsonError(c, 404, 'NOT_FOUND', 'Posted purchase receipt not found.');
    const scope = branchWrite(c, receipt.shopId); if ('status' in scope) return scope;
    try {
      return await command(c, receiptReturnSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO purchase_receipt_returns
            (id, stock_post_id, shop_id, quantity_milli, reason, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)`)
            .bind(id, receipt.postId, scope.shopId, input.quantityMilli, input.reason, write.at, c.get('actor').id),
          audit(c, write, scope.shopId, 'RETURN', 'purchase_receipt', c.req.param('receiptId')),
        ], {id});
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('PURCHASE_RECEIPT_RETURN_STALE')) return jsonError(c, 409, 'CONFLICT', 'The returned quantity exceeds the remaining posted receipt. Refresh the order.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders/:id/invoice-references', async c => {
    const id = c.req.param('id');
    const order = await c.env.DB.prepare('SELECT shop_id AS shopId FROM purchase_orders WHERE id = ?')
      .bind(id).first<{shopId:string}>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Purchase order not found.');
    const scope = branchWrite(c, order.shopId); if ('status' in scope) return scope;
    try {
      return await command(c, invoiceReferenceSchema, async (input, write) => {
        const referenceId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO supplier_invoice_references
            (id, purchase_order_id, shop_id, reference, invoice_date, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)`)
            .bind(referenceId, id, scope.shopId, input.reference, input.invoiceDate, write.at, c.get('actor').id),
          audit(c, write, scope.shopId, 'RECORD', 'supplier_invoice_reference', referenceId),
        ], { id: referenceId });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('SUPPLIER_INVOICE_REFERENCE_DUPLICATE')) return jsonError(c, 409, 'CONFLICT', 'This invoice reference is already active on the order.');
      if (message.includes('SUPPLIER_INVOICE_REFERENCE_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The purchase order changed. Refresh and try again.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders/:id/invoice-references/:referenceId/void', async c => {
    const orderId = c.req.param('id'), referenceId = c.req.param('referenceId');
    const reference = await c.env.DB.prepare(`SELECT shop_id AS shopId FROM supplier_invoice_references
      WHERE id = ? AND purchase_order_id = ?`).bind(referenceId, orderId).first<{shopId:string}>();
    if (!reference) return jsonError(c, 404, 'NOT_FOUND', 'Invoice reference not found.');
    const scope = branchWrite(c, reference.shopId); if ('status' in scope) return scope;
    try {
      return await command(c, voidInvoiceReferenceSchema, async (input, write) => {
        const id = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO supplier_invoice_reference_voids (id, reference_id, shop_id, reason, created_at, created_by)
            VALUES (?, ?, ?, ?, ?, ?)`).bind(id, referenceId, scope.shopId, input.reason, write.at, c.get('actor').id),
          audit(c, write, scope.shopId, 'VOID', 'supplier_invoice_reference', referenceId),
        ], { id, referenceId });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('SUPPLIER_INVOICE_REFERENCE_VOID_STALE')) return jsonError(c, 409, 'CONFLICT', 'This reference has already been voided. Refresh the order.');
      throw error;
    }
  });

  app.post('/api/v1/purchase-orders/:id/receipts/:receiptId/stock', async c => command(c, stockPostSchema, async (input, write) => {
    const id = c.req.param('id');
    const receiptId = c.req.param('receiptId');
    const receipt = await c.env.DB.prepare(`SELECT p.shop_id AS shopId, sp.id AS postedId,
      i.id AS itemId FROM purchase_order_receipt_lines r
      JOIN purchase_order_lines l ON l.id = r.purchase_order_line_id
      JOIN purchase_orders p ON p.id = r.purchase_order_id
      LEFT JOIN purchase_receipt_stock_posts sp ON sp.receipt_line_id = r.id
      LEFT JOIN inventory_items i ON i.id = ? AND i.shop_id = p.shop_id
        AND i.sku = upper(trim(l.sku)) AND lower(trim(i.unit)) = lower(trim(l.unit))
        AND length(trim(l.sku)) > 0
      WHERE r.id = ? AND p.id = ?`).bind(input.itemId, receiptId, id)
      .first<{ shopId: string; postedId: string | null; itemId: string | null }>();
    if (!receipt) return jsonError(c, 404, 'NOT_FOUND', 'Purchase receipt not found.');
    const scoped = branchWrite(c, receipt.shopId); if ('status' in scoped) return scoped;
    if (receipt.postedId) return jsonError(c, 409, 'CONFLICT', 'This receipt line has already been posted to stock.');
    if (!receipt.itemId) return jsonError(c, 409, 'CONFLICT', 'A branch stock item with the same SKU and unit is required.');
    const postId = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO purchase_receipt_stock_posts
        (id, receipt_line_id, item_id, shop_id, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?)`)
        .bind(postId, receiptId, receipt.itemId, receipt.shopId, write.at, c.get('actor').id),
      audit(c, write, receipt.shopId, 'POST_RECEIPT_STOCK', 'purchase_order_receipt_line', receiptId),
    ], { id: postId, receiptId, itemId: receipt.itemId });
  }));

  app.post('/api/v1/purchase-orders/:id/order', async c => command(c, emptySchema, async (_input, write) => {
    const id = c.req.param('id');
    const order = await c.env.DB.prepare('SELECT shop_id AS shopId, status FROM purchase_orders WHERE id = ?').bind(id).first<{ shopId: string; status: string }>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Purchase order not found.');
    const scoped = branchWrite(c, order.shopId); if ('status' in scoped) return scoped;
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO purchase_order_events (id, purchase_order_id, shop_id, action, created_at, created_by)
        VALUES (?, ?, ?, 'ORDERED', ?, ?)`)
        .bind(crypto.randomUUID(), id, order.shopId, write.at, c.get('actor').id),
      audit(c, write, order.shopId, 'ORDER', 'purchase_order', id),
    ], { id, status: 'ORDERED' });
  }));

  app.post('/api/v1/purchase-orders/:id/receipts', async c => command(c, receiveSchema, async (input, write) => {
    const id = c.req.param('id');
    const order = await c.env.DB.prepare('SELECT shop_id AS shopId, status FROM purchase_orders WHERE id = ?').bind(id).first<{ shopId: string; status: string }>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Purchase order not found.');
    const scoped = branchWrite(c, order.shopId); if ('status' in scoped) return scoped;
    if (!['ORDERED', 'PARTIALLY_RECEIVED'].includes(order.status)) return jsonError(c, 409, 'CONFLICT', 'Only ordered, unfinished orders can receive quantities.');
    const lines = await c.env.DB.prepare('SELECT id, ordered_quantity_milli AS ordered, received_quantity_milli AS received FROM purchase_order_lines WHERE purchase_order_id = ?')
      .bind(id).all<{ id: string; ordered: number; received: number }>();
    const map = new Map(lines.results.map(line => [line.id, line]));
    for (const receipt of input.lines) {
      const line = map.get(receipt.lineId);
      if (!line || receipt.quantityMilli > line.ordered - line.received) return jsonError(c, 409, 'CONFLICT', 'Receipt exceeds an outstanding line quantity. Reload the order.');
    }
    const eventId = crypto.randomUUID();
    const updates: D1PreparedStatement[] = [c.env.DB.prepare(`INSERT INTO purchase_order_events
      (id, purchase_order_id, shop_id, action, note, created_at, created_by) VALUES (?, ?, ?, 'RECEIPT_RECORDED', ?, ?, ?)`)
      .bind(eventId, id, order.shopId, input.note, write.at, c.get('actor').id)];
    input.lines.forEach(receipt => {
      const line = map.get(receipt.lineId)!;
      updates.push(c.env.DB.prepare(`INSERT INTO purchase_order_receipt_lines
        (id, event_id, purchase_order_id, purchase_order_line_id, expected_received_quantity_milli, quantity_milli)
        VALUES (?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), eventId, id, receipt.lineId, line.received, receipt.quantityMilli));
    });
    updates.push(c.env.DB.prepare(`UPDATE purchase_orders SET status = CASE
      WHEN NOT EXISTS (SELECT 1 FROM purchase_order_lines WHERE purchase_order_id = ? AND received_quantity_milli < ordered_quantity_milli)
        THEN 'RECEIVED' ELSE 'PARTIALLY_RECEIVED' END, updated_at = ? WHERE id = ? AND status IN ('ORDERED', 'PARTIALLY_RECEIVED')`)
      .bind(id, write.at, id));
    updates.push(audit(c, write, order.shopId, 'RECEIPT_RECORDED', 'purchase_order', id));
    return finish(c, write, updates, { id, receiptRecorded: true });
  }));
}
