import type { Hono } from 'hono';
import { z } from 'zod';
import { command, finish, audit } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const itemSchema = z.object({
  shopId: z.string().min(1), sku: z.string().trim().min(1).max(60), name: z.string().trim().min(1).max(120),
  barcode: z.string().trim().max(80).default(''), fitment: z.string().trim().max(300).default(''),
  brand: z.string().trim().max(80).default(''), category: z.string().trim().max(80).default(''),
  rack: z.string().trim().max(80).default(''), unit: z.string().trim().min(1).max(20).default('pcs'),
  minimumMilli: z.number().int().min(0).max(1000000000), sellingPaise: z.number().int().min(0).max(100000000),
  purchasePaise: z.number().int().min(0).max(100000000).nullable().default(null),
  openingMilli: z.number().int().min(0).max(1000000000),
});
const importSchema = z.object({shopId: z.string().min(1), items: z.array(z.object({
  sku:z.string().trim().min(1).max(60), name:z.string().trim().min(1).max(120), barcode:z.string().trim().max(80).default(''),
  fitment:z.string().trim().max(300).default(''), brand:z.string().trim().max(80).default(''), category:z.string().trim().max(80).default(''),
  rack:z.string().trim().max(80).default(''), unit:z.string().trim().min(1).max(20).default('pcs'),
  minimumMilli:z.number().int().min(0).max(1000000000).default(0), openingMilli:z.number().int().min(0).max(1000000000).default(0),
  sellingPaise:z.number().int().min(0).max(100000000).default(0), purchasePaise:z.number().int().min(0).max(100000000).nullable().default(null),
})).min(1).max(100)});
const adjustmentSchema = z.object({deltaMilli: z.number().int().min(-1000000000).max(1000000000).refine(value => value !== 0), reason: z.string().trim().min(1).max(200)});
const transferSchema = z.object({fromShopId: z.string().min(1), toShopId: z.string().min(1), sku: z.string().trim().min(1), quantityMilli: z.number().int().positive().max(1000000000)});
const externalSchema = z.object({
  shopId: z.string().min(1), jobPlate: z.string().trim().min(1).max(18), partName: z.string().trim().min(1).max(120),
  vendorName: z.string().trim().min(1).max(120), buyerName: z.string().trim().min(1).max(80),
  conditionTag: z.enum(['GENUINE_OEM', 'OES_AFTERMARKET', 'USED_SECOND_HAND']),
  costPaise: z.number().int().positive().max(100000000), billPricePaise: z.number().int().min(0).max(100000000),
  paymentStatus: z.enum(['PAID_CASH', 'PAID_UPI', 'VENDOR_UDHAR']), warrantyNote: z.string().trim().max(200).default(''),
});
const settlementSchema = z.object({
  amountPaise: z.number().int().positive().max(100000000), mode: z.enum(['CASH', 'UPI']),
  reference: z.string().trim().max(100).default(''),
});

export function registerInventoryRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/external-purchases', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const {results} = await c.env.DB.prepare(`SELECT id, shop_id AS shopId, job_plate AS jobPlate, part_name AS partName,
      vendor_name AS vendorName, condition_tag AS conditionTag, buyer_name AS buyerName, bill_paise AS billPricePaise,
      CASE WHEN p.payment_status = 'VENDOR_UDHAR' AND
        COALESCE((SELECT SUM(v.amount_paise) FROM vendor_settlements v WHERE v.purchase_id = p.id), 0) >= p.cost_paise
        THEN 'PAID' ELSE p.payment_status END AS paymentStatus,
      warranty_note AS warrantyNote, CASE WHEN ?2 = 1 THEN cost_paise ELSE NULL END AS costPaise,
      CASE WHEN ?2 = 1 AND p.payment_status = 'VENDOR_UDHAR' THEN p.cost_paise -
        COALESCE((SELECT SUM(v.amount_paise) FROM vendor_settlements v WHERE v.purchase_id = p.id), 0) ELSE NULL END AS vendorDuePaise
      FROM external_purchases p WHERE (?1 IS NULL OR shop_id = ?1) ORDER BY created_at DESC`)
      .bind(scope.shopId, c.get('actor').role === 'OWNER_ADMIN' ? 1 : 0).all();
    return jsonSuccess(c, {purchases: results});
  });
  app.post('/api/v1/external-purchases/:id/settlements', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can settle vendor credit.');
    const id = c.req.param('id');
    const purchase = await c.env.DB.prepare('SELECT shop_id AS shopId, part_name AS partName FROM external_purchases WHERE id = ?')
      .bind(id).first<{shopId: string; partName: string}>();
    if (!purchase) return jsonError(c, 404, 'NOT_FOUND', 'Purchase not found.');
    return command(c, settlementSchema, async (input, write) => {
      const settlementId = crypto.randomUUID();
      const statements = [c.env.DB.prepare(`INSERT INTO vendor_settlements
        (id, purchase_id, shop_id, amount_paise, mode, reference, business_date, created_at, created_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(settlementId, id, purchase.shopId, input.amountPaise, input.mode, input.reference, write.date, write.at, c.get('actor').id)];
      if (input.mode === 'CASH') statements.push(c.env.DB.prepare(`INSERT INTO cash_expenses
        (id, shop_id, business_date, kind, amount_paise, description, recorded_at, recorded_by)
        VALUES (?, ?, ?, 'EXPENSE', ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), purchase.shopId, write.date, input.amountPaise, `Vendor payment: ${purchase.partName}`, write.at, c.get('actor').id));
      statements.push(audit(c, write, purchase.shopId, 'SETTLE', 'external_purchase', id));
      return finish(c, write, statements, {id: settlementId});
    });
  });
  app.post('/api/v1/external-purchases', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can record external purchases.');
    return command(c, externalSchema, async (input, write) => {
      const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.shopId).first();
      if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
      const id = crypto.randomUUID();
      const statements = [c.env.DB.prepare(`INSERT INTO external_purchases (id, shop_id, job_plate, part_name, vendor_name,
        condition_tag, buyer_name, cost_paise, bill_paise, payment_status, warranty_note, business_date, created_at, created_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(id, input.shopId, input.jobPlate.toUpperCase(), input.partName, input.vendorName, input.conditionTag,
          input.buyerName, input.costPaise, input.billPricePaise, input.paymentStatus, input.warrantyNote || null,
          write.date, write.at, c.get('actor').id)];
      if (input.paymentStatus === 'PAID_CASH') statements.push(c.env.DB.prepare(`INSERT INTO cash_expenses
        (id, shop_id, business_date, kind, amount_paise, description, recorded_at, recorded_by)
        VALUES (?, ?, ?, 'EXPENSE', ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), input.shopId, write.date, input.costPaise, `External part: ${input.partName}`, write.at, c.get('actor').id));
      statements.push(audit(c, write, input.shopId, 'CREATE', 'external_purchase', id));
      return finish(c, write, statements, {id});
    });
  });
  app.get('/api/v1/inventory', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const {results} = await c.env.DB.prepare(`SELECT id, shop_id AS shopId, sku, name, barcode, fitment, brand, category, rack, unit,
      quantity_milli / 1000.0 AS quantity, minimum_milli / 1000.0 AS minimum,
      COALESCE((SELECT SUM(CASE e.action WHEN 'RESERVE' THEN e.quantity_milli ELSE -e.quantity_milli END)
        FROM job_part_reservation_events e WHERE e.item_id = inventory_items.id), 0) / 1000.0 AS reserved,
      selling_paise AS sellingPricePaise, CASE WHEN ?3 = 1 THEN purchase_paise ELSE NULL END AS purchasePricePaise
      FROM inventory_items WHERE (?1 IS NULL OR shop_id = ?1)
        AND (?4 = '' OR lower(sku) LIKE '%' || lower(?4) || '%' OR lower(barcode) LIKE '%' || lower(?4) || '%'
          OR lower(name) LIKE '%' || lower(?4) || '%' OR lower(brand) LIKE '%' || lower(?4) || '%'
          OR lower(category) LIKE '%' || lower(?4) || '%' OR lower(fitment) LIKE '%' || lower(?4) || '%'
          OR lower(rack) LIKE '%' || lower(?4) || '%') ORDER BY name, sku`)
      .bind(scope.shopId, scope.shopId, c.get('actor').role === 'OWNER_ADMIN' ? 1 : 0, (c.req.query('q') ?? '').slice(0, 100)).all();
    return jsonSuccess(c, {items: results});
  });
  app.get('/api/v1/inventory/reconciliation', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    // One statement supplies both the mismatch rows and their total; no costs,
    // corrections or stock postings are included in this diagnostic.
    const { results } = await c.env.DB.prepare(`WITH balances AS (
      SELECT i.id, i.shop_id AS shopId, i.sku, i.name, i.unit, i.quantity_milli AS onHandMilli,
        COALESCE((SELECT SUM(m.delta_milli) FROM inventory_movements m WHERE m.item_id=i.id AND m.shop_id=i.shop_id),0) AS ledgerMilli,
        COALESCE((SELECT SUM(CASE e.action WHEN 'RESERVE' THEN e.quantity_milli ELSE -e.quantity_milli END)
          FROM job_part_reservation_events e WHERE e.item_id=i.id AND e.shop_id=i.shop_id),0) AS reservedMilli
      FROM inventory_items i WHERE (?1 IS NULL OR i.shop_id=?1)
    ) SELECT *, COUNT(*) OVER() AS mismatchCount FROM balances
      WHERE onHandMilli != ledgerMilli OR reservedMilli < 0 OR reservedMilli > onHandMilli
      ORDER BY shopId, name COLLATE NOCASE, sku, id LIMIT 100`).bind(scope.shopId).all<{mismatchCount:number}>();
    return jsonSuccess(c, { items: results, mismatchCount: results[0]?.mismatchCount ?? 0,
      basis: 'On-hand quantity compared with the sum of recorded item movements; reserved quantity checked against on-hand. Not a physical count or valuation.' });
  });
  app.get('/api/v1/inventory/:id/availability', async c => {
    const item = await c.env.DB.prepare('SELECT shop_id AS shopId, sku FROM inventory_items WHERE id = ?')
      .bind(c.req.param('id')).first<{shopId: string; sku: string}>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveReadShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const {results} = await c.env.DB.prepare(`SELECT s.id AS shopId, (COALESCE(i.quantity_milli, 0) - COALESCE((
      SELECT SUM(CASE e.action WHEN 'RESERVE' THEN e.quantity_milli ELSE -e.quantity_milli END)
      FROM job_part_reservation_events e WHERE e.item_id = i.id),0)) / 1000.0 AS quantity,
      COALESCE(i.unit, '') AS unit FROM shops s LEFT JOIN inventory_items i ON i.shop_id = s.id AND i.sku = ?
      WHERE s.is_active = 1 ORDER BY s.code`).bind(item.sku).all();
    return jsonSuccess(c, {availability: results});
  });
  app.get('/api/v1/inventory/:id/movements', async c => {
    const item = await c.env.DB.prepare('SELECT shop_id AS shopId FROM inventory_items WHERE id = ?')
      .bind(c.req.param('id')).first<{shopId: string}>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveReadShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    // Source associations below use immutable movement identifiers, not a
    // textual reason match. Legacy manual adjustments remain unclassified.
    const { results } = await c.env.DB.prepare(`SELECT m.id, m.delta_milli AS deltaMilli,
      m.reason, m.created_at AS createdAt, u.display_name AS createdByName,
      CASE WHEN ret.id IS NOT NULL THEN 'SUPPLIER_RETURN'
        WHEN csr.id IS NOT NULL THEN 'COUNTER_SALE_RETURN'
        WHEN cs.id IS NOT NULL THEN 'COUNTER_SALE'
        WHEN post.id IS NOT NULL THEN 'PURCHASE_RECEIPT'
        WHEN jp.id IS NOT NULL THEN 'JOB_PART'
        WHEN sc.id IS NOT NULL THEN 'STOCK_COUNT'
        WHEN tr.id IS NOT NULL OR transfer.id IS NOT NULL OR m.transfer_id IS NOT NULL THEN 'TRANSFER'
        ELSE 'OTHER' END AS sourceType,
      CASE WHEN po.id IS NOT NULL THEN po.order_number
        WHEN csr.id IS NOT NULL THEN 'Sale #' || csret.sale_number || ' return'
        WHEN cs.id IS NOT NULL THEN 'Sale #' || cs.sale_number
        WHEN job.id IS NOT NULL THEN CAST(job.job_number AS TEXT)
        WHEN tr.id IS NOT NULL THEN tr.transfer_id
        WHEN transfer.id IS NOT NULL THEN transfer.id
        WHEN m.transfer_id IS NOT NULL THEN m.transfer_id
        ELSE NULL END AS sourceReference
      FROM inventory_movements m JOIN users_profiles u ON u.id = m.created_by
      LEFT JOIN purchase_receipt_returns ret ON m.id = 'prr_' || ret.id AND ret.shop_id = m.shop_id
      LEFT JOIN purchase_receipt_stock_posts post ON post.id = COALESCE(ret.stock_post_id, m.id) AND post.shop_id = m.shop_id
      LEFT JOIN purchase_order_receipt_lines pr ON pr.id = post.receipt_line_id
      LEFT JOIN purchase_orders po ON po.id = pr.purchase_order_id AND po.shop_id = m.shop_id
      LEFT JOIN counter_sale_lines csl ON m.id = csl.movement_id
      LEFT JOIN counter_sales cs ON cs.id = csl.sale_id AND cs.shop_id = m.shop_id
      LEFT JOIN counter_sale_return_lines crr ON m.id = crr.movement_id
      LEFT JOIN counter_sale_returns csr ON csr.id = crr.return_id AND csr.shop_id = m.shop_id
      LEFT JOIN counter_sales csret ON csret.id = csr.sale_id AND csret.shop_id = m.shop_id
      LEFT JOIN job_part_movements jp ON m.id = 'jpm_' || jp.id AND jp.shop_id = m.shop_id
      LEFT JOIN job_cards job ON job.id = jp.job_id AND job.shop_id = m.shop_id
      LEFT JOIN inventory_stock_counts sc ON m.id = 'scm_' || sc.id AND sc.shop_id = m.shop_id
      LEFT JOIN stock_transfer_receipts tr ON m.id = 'strmr_' || tr.id
      LEFT JOIN stock_transfers transfer ON m.id = 'strm_' || transfer.id || '_out'
        OR m.id = 'strm_' || transfer.id || '_in' OR m.id = 'strm_' || transfer.id || '_cancel'
      WHERE m.item_id = ? AND m.shop_id = ? ORDER BY m.created_at DESC, m.id DESC LIMIT 101`)
      .bind(c.req.param('id'), item.shopId).all();
    return jsonSuccess(c, { movements: results.slice(0, 100), hasMore: results.length > 100 });
  });
  app.post('/api/v1/inventory', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can add inventory items.');
    return command(c, itemSchema, async (input, write) => {
      const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.shopId).first();
      if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
      const id = crypto.randomUUID();
      const statements = [c.env.DB.prepare(`INSERT INTO inventory_items
        (id, shop_id, sku, name, barcode, fitment, brand, category, rack, unit, minimum_milli, selling_paise, purchase_paise)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(id, input.shopId, input.sku.toUpperCase(), input.name, input.barcode, input.fitment, input.brand, input.category, input.rack,
          input.unit, input.minimumMilli, input.sellingPaise, input.purchasePaise)];
      if (input.openingMilli > 0) statements.push(c.env.DB.prepare(`INSERT INTO inventory_movements
        (id, item_id, shop_id, delta_milli, reason, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), id, input.shopId, input.openingMilli, 'Opening stock', write.at, c.get('actor').id));
      statements.push(audit(c, write, input.shopId, 'CREATE', 'inventory_item', id));
      return finish(c, write, statements, {id});
    });
  });
  app.post('/api/v1/inventory/import/validate', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can validate inventory imports.');
    const parsed = importSchema.safeParse(await c.req.json().catch(() => null));
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Import rows are invalid.', parsed.error.flatten());
    const input = parsed.data;
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id=? AND is_active=1').bind(input.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const seen = new Set<string>(); const duplicates = new Set<string>();
    for (const row of input.items) { const sku=row.sku.toUpperCase(); if(seen.has(`s:${sku}`)) duplicates.add(sku); seen.add(`s:${sku}`);
      if(row.barcode && seen.has(`b:${row.barcode}`)) duplicates.add(`barcode:${row.barcode}`); if(row.barcode) seen.add(`b:${row.barcode}`); }
    const existing = await c.env.DB.prepare('SELECT sku, barcode FROM inventory_items WHERE shop_id=?').bind(input.shopId).all<{sku:string;barcode:string}>();
    const knownSku=new Set(existing.results.map(row=>row.sku.toUpperCase())); const knownBarcode=new Set(existing.results.map(row=>row.barcode).filter(Boolean));
    for(const row of input.items){if(knownSku.has(row.sku.toUpperCase()))duplicates.add(row.sku.toUpperCase()); if(row.barcode&&knownBarcode.has(row.barcode))duplicates.add(`barcode:${row.barcode}`);}
    return jsonSuccess(c,{valid:duplicates.size===0, rowCount:input.items.length, duplicates:[...duplicates],
      message:duplicates.size?'Resolve duplicate SKU/barcode values before committing.':'Rows validated; no records have been written.'});
  });
  app.post('/api/v1/inventory/import', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can import inventory.');
    return command(c, importSchema, async (input, write) => {
      const shop=await c.env.DB.prepare('SELECT id FROM shops WHERE id=? AND is_active=1').bind(input.shopId).first();
      if(!shop) return jsonError(c,404,'NOT_FOUND','Branch not found.');
      const existing=await c.env.DB.prepare('SELECT sku,barcode FROM inventory_items WHERE shop_id=?').bind(input.shopId).all<{sku:string;barcode:string}>();
      const skuSet=new Set(existing.results.map(r=>r.sku.toUpperCase())); const barSet=new Set(existing.results.map(r=>r.barcode).filter(Boolean));
      const duplicate:string[]=[];
      for(const row of input.items){const sku=row.sku.toUpperCase(); if(skuSet.has(sku)) duplicate.push(sku); skuSet.add(sku);
        if(row.barcode&&barSet.has(row.barcode)) duplicate.push(`barcode:${row.barcode}`); if(row.barcode)barSet.add(row.barcode);}
      if(duplicate.length) return jsonError(c,409,'CONFLICT',`Import contains duplicate SKU/barcode values: ${duplicate.slice(0,10).join(', ')}`);
      const statements=[] as ReturnType<typeof c.env.DB.prepare>[];
      for(const row of input.items){const id=crypto.randomUUID(); statements.push(c.env.DB.prepare(`INSERT INTO inventory_items
        (id,shop_id,sku,name,barcode,fitment,brand,category,rack,unit,minimum_milli,selling_paise,purchase_paise)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)`).bind(id,input.shopId,row.sku.toUpperCase(),row.name,row.barcode,row.fitment,row.brand,row.category,row.rack,row.unit,row.minimumMilli,row.sellingPaise,row.purchasePaise));
        if(row.openingMilli>0) statements.push(c.env.DB.prepare(`INSERT INTO inventory_movements
        (id,item_id,shop_id,delta_milli,reason,created_at,created_by) VALUES(?,?,?,?,?,?,?)`)
        .bind(crypto.randomUUID(),id,input.shopId,row.openingMilli,'Validated catalogue import opening balance',write.at,c.get('actor').id));}
      statements.push(audit(c,write,input.shopId,'IMPORT','inventory_catalogue',input.shopId));
      return finish(c,write,statements,{imported:input.items.length});
    });
  });
  app.post('/api/v1/inventory/:id/adjust', async c => {
    const id = c.req.param('id');
    const item = await c.env.DB.prepare('SELECT shop_id AS shopId FROM inventory_items WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!item) return jsonError(c, 404, 'NOT_FOUND', 'Inventory item not found.');
    const scope = resolveWriteShopScope(c.get('actor'), item.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return command(c, adjustmentSchema, async (input, write) => finish(c, write, [
      c.env.DB.prepare('INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)')
        .bind(crypto.randomUUID(), id, scope.shopId, input.deltaMilli, input.reason, write.at, c.get('actor').id),
      audit(c, write, scope.shopId, 'ADJUST', 'inventory_item', id),
    ], {id}));
  });
  app.post('/api/v1/inventory/transfer', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can transfer stock.');
    return command(c, transferSchema, async (input, write) => {
      if (input.fromShopId === input.toShopId) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a different destination.');
      const source = await c.env.DB.prepare('SELECT id FROM inventory_items WHERE shop_id = ? AND sku = ?')
        .bind(input.fromShopId, input.sku.toUpperCase()).first<{id: string}>();
      if (!source) return jsonError(c, 404, 'NOT_FOUND', 'Source item not found.');
      const destination = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.toShopId).first();
      if (!destination) return jsonError(c, 404, 'NOT_FOUND', 'Destination branch not found.');
      const transferId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO inventory_items (id, shop_id, sku, name, barcode, fitment, brand, category, rack, unit, minimum_milli, selling_paise, purchase_paise)
          SELECT ?, ?, sku, name, barcode, fitment, brand, category, '', unit, minimum_milli, selling_paise, purchase_paise FROM inventory_items WHERE id = ?
          ON CONFLICT(shop_id, sku) DO NOTHING`).bind(crypto.randomUUID(), input.toShopId, source.id),
        c.env.DB.prepare(`INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, transfer_id, created_at, created_by)
          VALUES (?, ?, ?, ?, 'Transfer out', ?, ?, ?)`)
          .bind(crypto.randomUUID(), source.id, input.fromShopId, -input.quantityMilli, transferId, write.at, c.get('actor').id),
        c.env.DB.prepare(`INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, transfer_id, created_at, created_by)
          SELECT ?, id, ?, ?, 'Transfer in', ?, ?, ? FROM inventory_items WHERE shop_id = ? AND sku = ?`)
          .bind(crypto.randomUUID(), input.toShopId, input.quantityMilli, transferId, write.at, c.get('actor').id, input.toShopId, input.sku.toUpperCase()),
        audit(c, write, input.fromShopId, 'TRANSFER', 'inventory_item', source.id),
      ], {id: transferId});
    });
  });
}
