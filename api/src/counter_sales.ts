import type { Hono } from 'hono';
import { z } from 'zod';
import { command, finish, audit } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const createSchema = z.object({ shopId: z.string().min(1), customerName: z.string().trim().max(80).default(''),
  lines: z.array(z.object({ itemId: z.string().min(1), quantityMilli: z.number().int().positive().max(1000000000) })).min(1).max(30) });
const tendersSchema = z.object({ tenders: z.array(z.object({ mode: z.enum(['CASH','UPI_SHOP_QR','UPI_PERSONAL','BANK_TRANSFER']),
  amountPaise: z.number().int().positive().max(100000000), reference: z.string().trim().max(100).default('') })).min(1).max(4) });
const reasonSchema = z.object({ reason: z.string().trim().min(1).max(200) });
const returnSchema = z.object({ reason: z.string().trim().min(1).max(200),
  lines: z.array(z.object({ saleLineId: z.string().min(1), quantityMilli: z.number().int().positive().max(1000000000) })).min(1).max(30) });

export function registerCounterSaleRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/counter-sales', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT s.id, s.sale_number AS saleNumber, s.shop_id AS shopId,
      s.customer_name AS customerName, s.total_paise AS totalPaise, s.business_date AS businessDate,
      s.created_at AS createdAt, s.voided_at AS voidedAt, s.void_reason AS voidReason,
      COALESCE((SELECT SUM(p.amount_paise) FROM counter_sale_payments p WHERE p.sale_id=s.id AND
        NOT EXISTS (SELECT 1 FROM counter_sale_payment_reversals r WHERE r.payment_id=p.id)),0) AS paidPaise,
      (SELECT json_group_array(json_object('id',l.id,'sku',l.sku_snapshot,'name',l.name_snapshot,'unit',l.unit_snapshot,
        'quantityMilli',l.quantity_milli,'returnedMilli',l.returned_milli,'unitPricePaise',l.unit_price_paise,'lineTotalPaise',l.line_total_paise))
        FROM counter_sale_lines l WHERE l.sale_id=s.id) AS lines
      FROM counter_sales s WHERE (?1 IS NULL OR s.shop_id=?1) ORDER BY s.created_at DESC LIMIT 100`).bind(scope.shopId).all();
    return jsonSuccess(c, { sales: results });
  });

  app.get('/api/v1/counter-sales/:id/payments', async c => {
    const sale = await c.env.DB.prepare('SELECT shop_id AS shopId FROM counter_sales WHERE id=?').bind(c.req.param('id')).first<{shopId:string}>();
    if (!sale) return jsonError(c,404,'NOT_FOUND','Counter sale not found.');
    const scope=resolveReadShopScope(c.get('actor'),sale.shopId);
    if (!scope.ok) return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    const {results}=await c.env.DB.prepare(`SELECT p.id,p.receipt_id AS receiptId,p.mode,p.amount_paise AS amountPaise,
      p.reference,p.collected_at AS collectedAt,r.business_date AS reversedBusinessDate,
      r.reason AS reversalReason,r.created_at AS reversedAt,
      CASE WHEN r.id IS NULL THEN 0 ELSE 1 END AS isReversed
      FROM counter_sale_payments p LEFT JOIN counter_sale_payment_reversals r ON r.payment_id=p.id
      WHERE p.sale_id=? ORDER BY p.collected_at DESC,p.rowid DESC`).bind(c.req.param('id')).all();
    return jsonSuccess(c,{payments:results});
  });

  app.get('/api/v1/counter-sales/:id/returns', async c => {
    const sale = await c.env.DB.prepare('SELECT shop_id AS shopId FROM counter_sales WHERE id=?').bind(c.req.param('id')).first<{shopId:string}>();
    if (!sale) return jsonError(c,404,'NOT_FOUND','Counter sale not found.');
    const scope=resolveReadShopScope(c.get('actor'),sale.shopId);
    if (!scope.ok) return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    const {results}=await c.env.DB.prepare(`SELECT r.id,r.reason,r.business_date AS businessDate,r.created_at AS createdAt,
      COALESCE((SELECT SUM(l.refund_paise) FROM counter_sale_return_lines l WHERE l.return_id=r.id),0) AS refundPaise,
      (SELECT json_group_array(json_object('sku',s.sku_snapshot,'name',s.name_snapshot,'quantityMilli',l.quantity_milli,'refundPaise',l.refund_paise))
        FROM counter_sale_return_lines l JOIN counter_sale_lines s ON s.id=l.sale_line_id WHERE l.return_id=r.id) AS lines
      FROM counter_sale_returns r WHERE r.sale_id=? ORDER BY r.created_at DESC`).bind(c.req.param('id')).all();
    return jsonSuccess(c,{returns:results});
  });

  app.post('/api/v1/counter-sales', c => command(c, createSchema, async (input, write) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const ids = input.lines.map(line => line.itemId);
    if (new Set(ids).size !== ids.length) return jsonError(c, 400, 'VALIDATION_ERROR', 'Combine quantities for each stock item.');
    const found = await c.env.DB.prepare(`SELECT id, sku, name, unit, selling_paise AS price FROM inventory_items
      WHERE shop_id=? AND id IN (${ids.map(() => '?').join(',')})`).bind(scope.shopId, ...ids).all<{id:string;sku:string;name:string;unit:string;price:number}>();
    if (found.results.length !== input.lines.length) return jsonError(c, 409, 'CONFLICT', 'A selected item is no longer available at this branch. Refresh inventory.');
    const items = new Map(found.results.map(item => [item.id, item]));
    const totalPaise = input.lines.reduce((sum, line) => sum + Math.round(line.quantityMilli * items.get(line.itemId)!.price / 1000), 0);
    if (totalPaise <= 0 || totalPaise > 100000000) return jsonError(c, 400, 'VALIDATION_ERROR', 'Counter sale total must be above zero and below the limit.');
    const saleId = crypto.randomUUID();
    const lines = input.lines.map(line => ({ ...line, item: items.get(line.itemId)!, amount: Math.round(line.quantityMilli * items.get(line.itemId)!.price / 1000),
      lineId: crypto.randomUUID(), movementId: crypto.randomUUID() }));
    const statements = [c.env.DB.prepare(`INSERT INTO counter_sales (id,sale_number,shop_id,customer_name,total_paise,business_date,created_at,created_by)
      SELECT ?,COALESCE(MAX(sale_number),0)+1,?,?,?,?,?,? FROM counter_sales WHERE shop_id=?`)
      .bind(saleId, scope.shopId, input.customerName, totalPaise, write.date, write.at, c.get('actor').id, scope.shopId)];
    for (const line of lines) {
      statements.push(c.env.DB.prepare(`INSERT INTO counter_sale_lines (id,sale_id,item_id,movement_id,sku_snapshot,name_snapshot,unit_snapshot,quantity_milli,unit_price_paise,line_total_paise)
        SELECT ?,?,?,?,?,?,?,?,?,? WHERE EXISTS (SELECT 1 FROM counter_sales WHERE id=?)`)
        .bind(line.lineId, saleId, line.item.id, line.movementId, line.item.sku, line.item.name, line.item.unit, line.quantityMilli, line.item.price, line.amount, saleId));
      statements.push(c.env.DB.prepare(`INSERT INTO inventory_movements (id,item_id,shop_id,delta_milli,reason,created_at,created_by)
        SELECT ?,?,?,?,'Counter sale ' || ?,?,? WHERE EXISTS (SELECT 1 FROM counter_sale_lines WHERE id=?)`)
        .bind(line.movementId, line.itemId, scope.shopId, -line.quantityMilli, saleId, write.at, c.get('actor').id, line.lineId));
    }
    statements.push(audit(c, write, scope.shopId, 'ISSUE', 'counter_sale', saleId));
    return finish(c, write, statements, { id: saleId, totalPaise, lines: lines.map(({lineId,item,quantityMilli,amount}) => ({id:lineId,sku:item.sku,name:item.name,quantityMilli,lineTotalPaise:amount})) });
  }));

  app.post('/api/v1/counter-sales/:id/payments', async c => {
    const sale = await c.env.DB.prepare('SELECT shop_id AS shopId FROM counter_sales WHERE id=?').bind(c.req.param('id')).first<{shopId:string}>();
    if (!sale) return jsonError(c,404,'NOT_FOUND','Counter sale not found.');
    const scope = resolveWriteShopScope(c.get('actor'), sale.shopId);
    if (!scope.ok) return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    return command(c,tendersSchema,async ({tenders},write) => {
      const receiptId=crypto.randomUUID();
      const statements=tenders.map(t=>c.env.DB.prepare(`INSERT INTO counter_sale_payments (id,receipt_id,sale_id,shop_id,business_date,mode,amount_paise,reference,collected_at,collected_by)
        VALUES (?,?,?,?,?,?,?,?,?,?)`).bind(crypto.randomUUID(),receiptId,c.req.param('id'),sale.shopId,write.date,t.mode,t.amountPaise,t.reference,write.at,c.get('actor').id));
      statements.push(audit(c,write,sale.shopId,'RECEIVE','counter_sale_receipt',receiptId));
      return finish(c,write,statements,{receiptId,amountPaise:tenders.reduce((n,t)=>n+t.amountPaise,0)});
    });
  });

  app.post('/api/v1/counter-sales/:id/payments/:paymentId/reverse', async c => {
    const sale = await c.env.DB.prepare('SELECT shop_id AS shopId FROM counter_sales WHERE id=?').bind(c.req.param('id')).first<{shopId:string}>();
    if (!sale) return jsonError(c,404,'NOT_FOUND','Counter sale not found.');
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c,403,'BRANCH_FORBIDDEN','Only an owner can reverse a counter sale payment.');
    const scope = resolveWriteShopScope(c.get('actor'), sale.shopId);
    if (!scope.ok) return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    return command(c,reasonSchema,async ({reason},write) => {
      const id=crypto.randomUUID(), paymentId=c.req.param('paymentId');
      const payment=await c.env.DB.prepare(`SELECT id FROM counter_sale_payments WHERE id=? AND sale_id=? AND NOT EXISTS
        (SELECT 1 FROM counter_sale_payment_reversals WHERE payment_id=counter_sale_payments.id)`)
        .bind(paymentId,c.req.param('id')).first();
      if (!payment) return jsonError(c,409,'CONFLICT','Payment is missing or has already been reversed. Refresh the receipt history.');
      return finish(c,write,[c.env.DB.prepare(`INSERT INTO counter_sale_payment_reversals (id,payment_id,shop_id,business_date,reason,created_at,created_by)
        SELECT ?,id,shop_id,?,?,?,? FROM counter_sale_payments WHERE id=? AND sale_id=?`)
        .bind(id,write.date,reason,write.at,c.get('actor').id,paymentId,c.req.param('id')),
        audit(c,write,sale.shopId,'REVERSE','counter_sale_payment',paymentId)],{id,paymentId});
    });
  });

  app.post('/api/v1/counter-sales/:id/returns', async c => {
    const saleId=c.req.param('id');
    const sale=await c.env.DB.prepare('SELECT shop_id AS shopId,voided_at AS voidedAt FROM counter_sales WHERE id=?').bind(saleId).first<{shopId:string;voidedAt:string|null}>();
    if (!sale) return jsonError(c,404,'NOT_FOUND','Counter sale not found.');
    const scope=resolveWriteShopScope(c.get('actor'),sale.shopId);
    if (!scope.ok) return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
    return command(c,returnSchema,async (input,write) => {
      if (sale.voidedAt) return jsonError(c,409,'CONFLICT','This sale has already been voided.');
      if (new Set(input.lines.map(l=>l.saleLineId)).size!==input.lines.length) return jsonError(c,400,'VALIDATION_ERROR','Combine quantities for each returned line.');
      const retId=crypto.randomUUID();
      const retLines=[] as Array<{id:string;movementId:string;saleLineId:string;quantityMilli:number;refund:number;itemId:string}>;
      for (const line of input.lines) {
        const existing=await c.env.DB.prepare(`SELECT l.item_id AS itemId,l.quantity_milli AS quantityMilli,l.returned_milli AS returnedMilli,
          l.unit_price_paise AS price FROM counter_sale_lines l WHERE l.id=? AND l.sale_id=?`).bind(line.saleLineId,saleId).first<{itemId:string;quantityMilli:number;returnedMilli:number;price:number}>();
        if (!existing || line.quantityMilli > existing.quantityMilli-existing.returnedMilli) return jsonError(c,409,'CONFLICT','A return quantity exceeds the remaining sold quantity. Refresh the sale.');
        retLines.push({id:crypto.randomUUID(),movementId:crypto.randomUUID(),saleLineId:line.saleLineId,quantityMilli:line.quantityMilli,
          refund:Math.round(line.quantityMilli*existing.price/1000),itemId:existing.itemId});
      }
      const statements=[c.env.DB.prepare(`INSERT INTO counter_sale_returns (id,sale_id,shop_id,business_date,reason,created_at,created_by) VALUES (?,?,?,?,?,?,?)`)
        .bind(retId,saleId,sale.shopId,write.date,input.reason,write.at,c.get('actor').id)];
      for (const line of retLines) {
        statements.push(c.env.DB.prepare(`INSERT INTO counter_sale_return_lines (id,return_id,sale_line_id,movement_id,quantity_milli,refund_paise)
          VALUES (?,?,?,?,?,?)`).bind(line.id,retId,line.saleLineId,line.movementId,line.quantityMilli,line.refund));
        statements.push(c.env.DB.prepare(`UPDATE counter_sale_lines SET returned_milli=returned_milli+? WHERE id=?`)
          .bind(line.quantityMilli,line.saleLineId));
        statements.push(c.env.DB.prepare(`INSERT INTO inventory_movements (id,item_id,shop_id,delta_milli,reason,created_at,created_by)
          VALUES (?,?,?,?,'Counter sale return ' || ?,?,?)`).bind(line.movementId,line.itemId,sale.shopId,line.quantityMilli,retId,write.at,c.get('actor').id));
      }
      statements.push(audit(c,write,sale.shopId,'RETURN','counter_sale',saleId));
      return finish(c,write,statements,{id:retId,refundPaise:retLines.reduce((n,l)=>n+l.refund,0),inventoryReturned:true,
        refundStatus:'RECORDED_ONLY',refundNote:'Cash or UPI refunds are not issued by this return record.'});
    });
  });
}
