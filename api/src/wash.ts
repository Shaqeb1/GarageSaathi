import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { getBusinessDate, normalizeRegistration, nowUtcIso } from './lib/date.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type WashContext = Context<Bindings>;
const stages = ['WAITING', 'WASHING_AND_DRYING', 'READY_FOR_PICKUP', 'DELIVERED'] as const;
const createSchema = z.object({
  shopId: z.string().trim().min(1),
  registration: z.string().trim().min(4).max(18).regex(/^[A-Za-z0-9 ]+$/),
  segment: z.enum(['TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY']),
  packageName: z.string().trim().min(1).max(80),
  assignedWasher: z.string().trim().min(1).max(60),
  amountPaise: z.number().int().min(0).max(100_000_000),
  paymentMode: z.enum(['CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'PENDING']),
  billingChoice: z.enum(['SEPARATE','COMPLIMENTARY']).default('SEPARATE'),
  complimentaryReason: z.string().trim().max(200).default(''),
  catalogPackage: z.object({ id: z.string().trim().min(1), expectedVersion: z.number().int().nonnegative() }).optional(),
  repairJobId: z.string().trim().min(1).max(128).optional(),
  addOns: z.array(z.object({ id: z.string().trim().min(1), expectedAmountPaise: z.number().int().positive(), expectedVersion: z.number().int().nonnegative() })).max(20).default([]),
});
const stageSchema = z.object({ expectedStageIndex: z.number().int().min(0).max(2) });
const assignmentSchema = z.object({
  assignedWasher: z.string().trim().min(1).max(60),
  expectedWasher: z.string().trim().min(1).max(60),
});

const selectWash = `SELECT id, wash_number AS washNumber, shop_id AS shopId,
 registration_display AS registrationDisplay, segment, package_name AS packageName,
 assigned_washer AS assignedWasher, amount_paise AS amountPaise,
 package_catalog_item_id AS packageCatalogItemId, package_catalog_version AS packageCatalogVersion,
 package_amount_paise AS packageAmountPaise,
 repair_job_id AS repairJobId,
 billing_choice AS billingChoice, complimentary_reason AS complimentaryReason,
 (SELECT j.job_number FROM job_cards j WHERE j.id=wash_orders.repair_job_id) AS repairJobNumber,
 CASE stage WHEN 'WAITING' THEN 0 WHEN 'WASHING_AND_DRYING' THEN 1
 WHEN 'READY_FOR_PICKUP' THEN 2 ELSE 3 END AS stageIndex,
 payment_mode AS paymentMode, is_paid AS isPaid,
 (SELECT json_group_array(json_object('name',a.name_snapshot,'amountPaise',a.amount_paise)) FROM wash_order_add_ons a WHERE a.wash_id=wash_orders.id) AS addOns,
 CASE WHEN is_paid = 1 AND NOT EXISTS (SELECT 1 FROM wash_payments p WHERE p.wash_id = wash_orders.id)
 THEN amount_paise ELSE COALESCE((SELECT SUM(p.amount_paise) FROM wash_payments p WHERE p.wash_id = wash_orders.id
   AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'WASH' AND r.payment_id = p.id)), 0) END AS paidPaise
 FROM wash_orders`;

const responseJson = `json_object('data', json_object('wash', json_object(
 'id', id, 'washNumber', wash_number, 'shopId', shop_id,
 'registrationDisplay', registration_display, 'segment', segment, 'packageName', package_name,
 'assignedWasher', assigned_washer, 'amountPaise', amount_paise,
 'packageCatalogItemId', package_catalog_item_id, 'packageCatalogVersion', package_catalog_version,
 'packageAmountPaise', package_amount_paise,
 'repairJobId', repair_job_id, 'repairJobNumber', (SELECT j.job_number FROM job_cards j WHERE j.id=wash_orders.repair_job_id),
 'billingChoice', billing_choice, 'complimentaryReason', complimentary_reason,
 'stageIndex', CASE stage WHEN 'WAITING' THEN 0 WHEN 'WASHING_AND_DRYING' THEN 1
 WHEN 'READY_FOR_PICKUP' THEN 2 ELSE 3 END, 'paymentMode', payment_mode,
 'isPaid', json(CASE is_paid WHEN 1 THEN 'true' ELSE 'false' END),
 'addOns', json(COALESCE((SELECT json_group_array(json_object('name',a.name_snapshot,'amountPaise',a.amount_paise))
   FROM wash_order_add_ons a WHERE a.wash_id=wash_orders.id), '[]')))),
 'meta', json_object('requestId', ?))`;

async function replay(c: WashContext, key: string, route: string, hash: string) {
  const old = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!old) return null;
  if (old.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(old.response_body, { status: old.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}
async function command<T extends z.ZodType>(
  c: WashContext, schema: T,
  run: (data: z.output<T>, key: string, hash: string, route: string, at: string) => Promise<Response>,
) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid request.'); }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the wash details.');
  const hash = await hashRequestBody(raw);
  const route = c.req.method + ':' + c.req.path;
  const previous = await replay(c, key, route, hash);
  if (previous) return previous;
  try {
    return await run(parsed.data, key, hash, route, nowUtcIso());
  } catch (error) {
    const raced = await replay(c, key, route, hash);
    if (raced) return raced;
    throw error;
  }
}

function receipt(c: WashContext, key: string, hash: string, route: string, at: string, id: string, token?: string) {
  return c.env.DB.prepare(`INSERT INTO idempotency_keys
    (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
    SELECT ?, ?, ?, ?, ?, 201, ${responseJson}, ? FROM wash_orders WHERE id = ?
    ${token ? 'AND stage_write_token = ?' : ''}`)
    .bind(...[crypto.randomUUID(), key, c.get('actor').id, route, hash, c.get('requestId'), at, id, ...(token ? [token] : [])]);
}

function audit(c: WashContext, shopId: string, id: string, action: string, at: string, token?: string) {
  return c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, created_at)
    SELECT ?, ?, ?, ?, ?, 'wash_order', ?, ? FROM wash_orders WHERE id = ?
    ${token ? 'AND stage_write_token = ?' : ''}`)
    .bind(...[crypto.randomUUID(), c.get('requestId'), shopId, c.get('actor').id, action, id, at, id, ...(token ? [token] : [])]);
}

export function registerWashRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/washes/history', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(selectWash +
      " WHERE stage = 'DELIVERED' AND (? IS NULL OR shop_id = ?) ORDER BY rowid DESC LIMIT 50")
      .bind(scope.shopId, scope.shopId).all<Record<string, unknown>>();
    return jsonSuccess(c, { washes: results.map(row => ({ ...row, isPaid: row.isPaid === 1 })) });
  });

  app.get('/api/v1/washes/:id/payments', async c => {
    const order = await c.env.DB.prepare('SELECT shop_id AS shopId FROM wash_orders WHERE id = ?')
      .bind(c.req.param('id')).first<{shopId: string}>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Wash order not found.');
    const scope = resolveReadShopScope(c.get('actor'), order.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT p.id, receipt_id AS receiptId, mode,
      amount_paise AS amountPaise, reference, collected_at AS collectedAt,
      EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'WASH' AND r.payment_id = p.id) AS isReversed
      FROM wash_payments p WHERE wash_id = ? ORDER BY collected_at DESC, p.rowid DESC`)
      .bind(c.req.param('id')).all();
    return jsonSuccess(c, { payments: results });
  });

  app.get('/api/v1/washes', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(selectWash +
      " WHERE (stage != 'DELIVERED' OR (is_paid = 0 AND amount_paise > 0)) AND (? IS NULL OR shop_id = ?) ORDER BY created_at, wash_number")
      .bind(scope.shopId, scope.shopId).all<Record<string, unknown>>();
    return jsonSuccess(c, { washes: results.map(row => ({ ...row, isPaid: row.isPaid === 1 })) });
  });

  app.post('/api/v1/washes', c => command(c, createSchema, async (input, key, hash, route, at) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const registration = normalizeRegistration(input.registration);
    if (registration.length < 4) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid registration.');
    if (input.catalogPackage) {
      const service = await c.env.DB.prepare(`SELECT package_name AS name, amount_paise AS amountPaise, version
        FROM wash_pricing_catalog WHERE id=? AND shop_id=? AND segment=? AND item_type='SERVICE' AND is_active=1`)
        .bind(input.catalogPackage.id, scope.shopId, input.segment)
        .first<{name:string; amountPaise:number; version:number}>();
      if (!service || service.name !== input.packageName || service.amountPaise !== input.amountPaise || service.version !== input.catalogPackage.expectedVersion)
        return jsonError(c, 409, 'CONFLICT', 'The wash package changed. Refresh prices and confirm the updated total.');
    }
    const addOns: Array<{id:string; name:string; amountPaise:number}> = [];
    const addOnIds = input.addOns.map(item => item.id);
    if (input.addOns.length) {
      if (new Set(addOnIds).size !== addOnIds.length) return jsonError(c, 400, 'VALIDATION_ERROR', 'An add-on can only be selected once.');
      const { results } = await c.env.DB.prepare(`SELECT id, package_name AS name, amount_paise AS amountPaise
        FROM wash_pricing_catalog WHERE shop_id=? AND segment=? AND item_type='ADD_ON' AND is_active=1
          AND id IN (${addOnIds.map(() => '?').join(',')})`)
        .bind(scope.shopId, input.segment, ...addOnIds).all<{id:string;name:string;amountPaise:number}>();
      if (results.length !== input.addOns.length) return jsonError(c, 409, 'CONFLICT', 'An add-on is no longer available. Refresh prices and try again.');
      if (results.some(item => input.addOns.find(expected => expected.id === item.id)!.expectedAmountPaise !== item.amountPaise))
        return jsonError(c, 409, 'CONFLICT', 'An add-on price changed. Refresh prices and confirm the updated total.');
      addOns.push(...results);
    }
    if (input.billingChoice === 'COMPLIMENTARY' && !input.complimentaryReason.trim())
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter the reason for this complimentary wash.');
    if (input.billingChoice === 'SEPARATE' && input.complimentaryReason.trim())
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Remove the complimentary reason for a separately charged wash.');
    const totalPaise = input.billingChoice === 'COMPLIMENTARY' ? 0 : input.amountPaise + addOns.reduce((sum, item) => sum + item.amountPaise, 0);
    if (totalPaise > 100_000_000) return jsonError(c, 400, 'VALIDATION_ERROR', 'The wash total is too high.');
    const id = crypto.randomUUID();
    const date = getBusinessDate(new Date(at), c.env.TIMEZONE || 'Asia/Kolkata');
    const guards: string[] = [];
    const guardParams: Array<string | number> = [];
    if (input.repairJobId) {
      guards.push(`EXISTS (SELECT 1 FROM job_cards j JOIN vehicles v ON v.id=j.vehicle_id
        WHERE j.id=? AND j.shop_id=?
          AND UPPER(REPLACE(COALESCE(j.registration_display_snapshot,v.registration_display),' ',''))=?)`);
      guardParams.push(input.repairJobId, scope.shopId, registration);
    }
    if (input.catalogPackage) {
      guards.push(`EXISTS (SELECT 1 FROM wash_pricing_catalog WHERE id=? AND shop_id=? AND segment=?
        AND item_type='SERVICE' AND is_active=1 AND package_name=? AND amount_paise=? AND version=?)`);
      guardParams.push(input.catalogPackage.id, scope.shopId, input.segment, input.packageName, input.amountPaise, input.catalogPackage.expectedVersion);
    }
    if (input.addOns.length) {
      guards.push(`(SELECT COUNT(*) FROM wash_pricing_catalog WHERE shop_id=? AND segment=? AND is_active=1 AND item_type='ADD_ON'
          AND (${input.addOns.map(() => '(id=? AND amount_paise=? AND version=?)').join(' OR ')})) = ?`);
      guardParams.push(scope.shopId, input.segment, ...input.addOns.flatMap(item => [item.id, item.expectedAmountPaise, item.expectedVersion]), input.addOns.length);
    }
    const insertWash = c.env.DB.prepare(`INSERT INTO wash_orders
        (id, wash_number, shop_id, registration_display, registration_normalized, package_name, amount_paise,
         stage, business_date, created_at, segment, assigned_washer, payment_mode,
         package_catalog_item_id, package_catalog_version, package_amount_paise, repair_job_id, billing_choice, complimentary_reason)
        SELECT ?, COALESCE(MAX(wash_number),0)+1, ?, ?, ?, ?, ?, 'WAITING', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
        FROM wash_orders WHERE shop_id = ? ${guards.length ? `HAVING ${guards.join(' AND ')}` : ''}`)
      .bind(...[id, scope.shopId, input.registration.toUpperCase(), registration, input.packageName, totalPaise,
        date, at, input.segment, input.assignedWasher, input.paymentMode,
        input.catalogPackage?.id ?? null, input.catalogPackage?.expectedVersion ?? null, input.amountPaise, input.repairJobId ?? null,
        input.billingChoice, input.billingChoice === 'COMPLIMENTARY' ? input.complimentaryReason.trim() : null,
        scope.shopId, ...guardParams]);
    await c.env.DB.batch([
      insertWash,
      ...input.addOns.map(expected => c.env.DB.prepare(`INSERT INTO wash_order_add_ons (id,wash_id,catalog_item_id,name_snapshot,amount_paise,created_at)
        SELECT ?, ?, id, package_name, amount_paise, ? FROM wash_pricing_catalog
        WHERE id=? AND shop_id=? AND segment=? AND item_type='ADD_ON' AND is_active=1 AND amount_paise=? AND version=?
          AND EXISTS (SELECT 1 FROM wash_orders WHERE id=?)`)
        .bind(crypto.randomUUID(), id, at, expected.id, scope.shopId, input.segment, expected.expectedAmountPaise, expected.expectedVersion, id)),
      audit(c, scope.shopId, id, 'CREATE', at),
      receipt(c, key, hash, route, at, id),
    ]);
    return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'The job or selected prices changed while saving. Refresh and try again.');
  }));

  app.post('/api/v1/washes/:id/advance', c => command(c, stageSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const wash = await c.env.DB.prepare('SELECT shop_id AS shopId FROM wash_orders WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!wash) return jsonError(c, 404, 'NOT_FOUND', 'Wash order not found.');
    const scope = resolveWriteShopScope(c.get('actor'), wash.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const token = crypto.randomUUID();
    await c.env.DB.batch([
      c.env.DB.prepare('UPDATE wash_orders SET stage = ?, stage_write_token = ? WHERE id = ? AND stage = ?')
        .bind(stages[input.expectedStageIndex + 1], token, id, stages[input.expectedStageIndex]),
      audit(c, scope.shopId, id, 'ADVANCE', at, token),
      receipt(c, key, hash, route, at, id, token),
    ]);
    return (await replay(c, key, route, hash)) ??
      jsonError(c, 409, 'CONFLICT', 'The wash stage changed. Refresh the queue and try again.');
  }));

  app.post('/api/v1/washes/:id/assignment', c => command(c, assignmentSchema, async (input, key, hash, route, at) => {
    const id = c.req.param('id');
    const wash = await c.env.DB.prepare('SELECT shop_id AS shopId FROM wash_orders WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!wash) return jsonError(c, 404, 'NOT_FOUND', 'Wash order not found.');
    const scope = resolveWriteShopScope(c.get('actor'), wash.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const token = crypto.randomUUID();
    await c.env.DB.batch([
      c.env.DB.prepare(`UPDATE wash_orders SET assigned_washer = ?, stage_write_token = ?
        WHERE id = ? AND assigned_washer = ? AND stage != 'DELIVERED'`)
        .bind(input.assignedWasher, token, id, input.expectedWasher),
      audit(c, scope.shopId, id, 'ASSIGN', at, token),
      receipt(c, key, hash, route, at, id, token),
    ]);
    return (await replay(c, key, route, hash)) ??
      jsonError(c, 409, 'CONFLICT', 'The assignment changed or the wash was delivered. Refresh the queue.');
  }));
}
