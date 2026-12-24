import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { getBusinessDate, nowUtcIso } from './lib/date.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type BillingContext = Context<Bindings>;

const positivePaise = z.number().int().positive().max(100_000_000);
const issueSchema = z.object({ description: z.string().trim().min(1).max(200), totalPaise: positivePaise });
const tendersSchema = z.object({
  tenders: z.array(z.object({
    mode: z.enum(['CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER']),
    amountPaise: positivePaise,
    reference: z.string().trim().max(100).default(''),
  })).min(1).max(4),
});
const expenseSchema = z.object({
  amountPaise: positivePaise,
  description: z.string().trim().min(1).max(200),
  isOwnerPickup: z.boolean().default(false),
});
const closingSchema = z.object({
  businessDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  countedPaise: z.number().int().min(0).max(100_000_000),
  note: z.string().trim().max(200).default(''),
});
const estimateSchema = z.object({
  expectedRevision: z.number().int().nonnegative(),
  lines: z.array(z.object({
    type: z.enum(['LABOUR', 'PART', 'EXTERNAL', 'SERVICE']),
    description: z.string().trim().min(1).max(200),
    quantity: z.number().int().min(1).max(1000),
    unitPaise: z.number().int().min(0).max(100_000_000),
    catalogId: z.string().min(1).max(100).optional(),
    overrideReason: z.string().trim().max(200).optional(),
    discountPaise: z.number().int().min(0).max(100_000_000).default(0),
    discountReason: z.string().trim().max(200).optional(),
  })).min(1).max(50),
});
const catalogSchema = z.object({
  name: z.string().trim().min(1).max(100),
  type: z.enum(['LABOUR', 'SERVICE']),
  segment: z.enum(['TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY']),
  unitPaise: z.number().int().min(0).max(100_000_000),
});
const catalogChangeSchema = z.discriminatedUnion('action', [
  z.object({ action: z.literal('edit'), expectedVersion: z.number().int().nonnegative(),
    name: catalogSchema.shape.name, unitPaise: catalogSchema.shape.unitPaise }),
  z.object({ action: z.literal('retire'), expectedVersion: z.number().int().nonnegative() }),
]);
const decisionSchema = z.object({
  customerName: z.string().trim().min(1).max(80),
  decisions: z.array(z.enum(['ACCEPTED', 'DECLINED', 'DEFERRED'])).min(1).max(50),
});
const qualitySchema = z.object({
  checks: z.array(z.object({ description: z.string().trim().min(1).max(120), passed: z.boolean() })).min(1).max(30),
  note: z.string().trim().max(500).default(''),
});
const inspectionSchema = z.object({
  items: z.array(z.object({
    name: z.string().trim().min(1).max(120),
    result: z.enum(['OK', 'ATTENTION', 'URGENT', 'NOT_APPLICABLE']),
    note: z.string().trim().max(300).default(''),
  })).min(1).max(60),
  note: z.string().trim().max(500).default(''),
});
const handoverSchema = z.object({
  recipient: z.string().trim().min(1).max(80),
  oldPartsOutcome: z.enum(['RETURNED', 'DECLINED', 'NOT_APPLICABLE']),
  note: z.string().trim().max(500).default(''),
});
const paymentReversalSchema = z.object({ reason: z.string().trim().min(1).max(200), businessDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/) });
const openingDueSchema = z.object({
  shopId: z.string().trim().min(1), customerName: z.string().trim().min(1).max(80),
  registration: z.string().trim().max(18).default(''), amountPaise: positivePaise,
  note: z.string().trim().max(200).default(''),
});

interface BillingWrite {
  key: string;
  hash: string;
  route: string;
  at: string;
  date: string;
}

const day = (c: BillingContext) => getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata');

async function replay(c: BillingContext, write: BillingWrite): Promise<Response | null> {
  const previous = await findIdempotencyRecord(c.env.DB, write.key, c.get('actor').id, write.route);
  if (!previous) return null;
  if (previous.request_hash !== write.hash) {
    return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This receipt or document request was already used.');
  }
  return new Response(previous.response_body, {
    status: previous.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true', 'x-request-id': c.get('requestId') },
  });
}

export async function command<T extends z.ZodType>(
  c: BillingContext, schema: T, run: (data: z.output<T>, write: BillingWrite) => Promise<Response>,
) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A valid request key is required.');
  const raw = await c.req.text();
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid request.'); }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the amounts and required fields.');
  const at = nowUtcIso();
  const write = {
    key, hash: await hashRequestBody(raw), route: c.req.method + ':' + c.req.path, at,
    date: getBusinessDate(new Date(at), c.env.TIMEZONE || 'Asia/Kolkata'),
  };
  const previous = await replay(c, write);
  if (previous) return previous;
  try {
    return await run(parsed.data, write);
  } catch (error) {
    const raced = await replay(c, write);
    if (raced) return raced;
    const message = error instanceof Error ? error.message : '';
    if (message.includes('PAYMENT_OVER_BALANCE')) return jsonError(c, 409, 'CONFLICT', 'The amount exceeds the outstanding balance. Reload the order.');
    if (message.includes('STOCK_INSUFFICIENT')) return jsonError(c, 409, 'CONFLICT', 'The available stock changed or is insufficient. Refresh inventory.');
    if (message.includes('PURCHASE_ORDER_STALE') || message.includes('PURCHASE_ORDER_RECEIPT_STALE') || message.includes('PURCHASE_ORDER_RECEIPT_INVALID')) {
      return jsonError(c, 409, 'CONFLICT', 'The purchase order changed. Refresh it and review the remaining quantities.');
    }
    if (message.includes('SUPPLIER_STALE')) return jsonError(c, 409, 'CONFLICT', 'The supplier changed. Refresh the supplier list before changing its status again.');
    if (message.includes('WARRANTY_LINK_STALE')) return jsonError(c, 409, 'CONFLICT', 'The warranty link changed. Refresh the record before correcting it.');
    if (message.includes('WARRANTY_LINK_INVALID_VISIT') || message.includes('WARRANTY_LINK_NOT_LINKED')) return jsonError(c, 409, 'CONFLICT', 'That visit cannot be linked to this warranty record. Refresh and choose a later visit for the same vehicle at this branch.');
    if (message.includes('UNIQUE constraint failed: inventory_items.shop_id')) return jsonError(c, 409, 'CONFLICT', 'This SKU already exists in the branch.');
    if (message.includes('UNIQUE constraint failed: suppliers.shop_id, suppliers.name')) return jsonError(c, 409, 'CONFLICT', 'A supplier with this name already exists at this branch.');
    if (message.includes('ESTIMATE_REVISION_CONFLICT') || message.includes('INVOICE_ALREADY_ISSUED')) return jsonError(c, 409, 'CONFLICT', 'The estimate changed or the invoice was issued. Reload the job.');
    if (message.includes('ESTIMATE_APPROVAL_REQUIRED')) return jsonError(c, 409, 'CONFLICT', 'Approve the latest estimate and use its approved total.');
    if (message.includes('PRICING_CHANGED')) return jsonError(c, 409, 'CONFLICT', 'A catalog price changed. Reload the prices and review this estimate.');
    if (message.includes('EMPLOYEE_STALE') || message.includes('TASK_STALE')) return jsonError(c, 409, 'CONFLICT', 'The record changed. Reload and try again.');
    if (message.includes('PAY_TERMS_STALE')) return jsonError(c, 409, 'CONFLICT', 'Salary terms changed. Reload the payroll.');
    if (message.includes('ATTENDANCE_BRANCH_CONFLICT')) return jsonError(c, 409, 'CONFLICT', 'Attendance for this date was recorded at another branch.');
    if (message.includes('UNIQUE constraint failed: employee_money_entries.reversal_of')) return jsonError(c, 409, 'CONFLICT', 'This payroll entry has already been reversed.');
    if (message.includes('UNIQUE constraint failed: payment_reversals.payment_kind')) return jsonError(c, 409, 'CONFLICT', 'This payment has already been reversed.');
    if (message.includes('EMPLOYEE_TASK_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The employee must be active and assigned to the job branch.');
    if (message.includes('UNIQUE constraint failed: employee_pay_terms.employee_id')) return jsonError(c, 409, 'CONFLICT', 'Salary terms already exist for this month.');
    if (message.includes('UNIQUE constraint failed: job_estimate_decisions.estimate_id') || message.includes('UNIQUE constraint failed: job_handovers.job_id')) return jsonError(c, 409, 'CONFLICT', 'This record already exists. Reload the job.');
    if (message.includes('CASH_DAY_CLOSED')) return jsonError(c, 409, 'CONFLICT', 'This branch drawer has already closed for the business day.');
    if (message.includes('COUNTER_SALE_RETURN_STALE')) return jsonError(c, 409, 'CONFLICT', 'The sale quantities changed. Refresh the return details and try again.');
    if (message.includes('UNIQUE constraint failed: counter_sale_payment_reversals.payment_id')) return jsonError(c, 409, 'CONFLICT', 'This counter sale payment has already been reversed.');
    if (message.includes('UNIQUE constraint failed: counter_sales.shop_id, counter_sales.sale_number')) return jsonError(c, 409, 'CONFLICT', 'Another sale was recorded at the same time. Retry the saved sale request.');
    if (message.includes('UNIQUE constraint failed: invoices.job_id')) {
      return jsonError(c, 409, 'CONFLICT', 'An invoice already exists for this job. Reload to view it.');
    }
    throw error;
  }
}

export function audit(c: BillingContext, write: BillingWrite, shop: string | null, action: string, type: string, id: string) {
  return c.env.DB.prepare(
    `INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
  ).bind(crypto.randomUUID(), c.get('requestId'), shop, c.get('actor').id, action, type, id, write.at);
}

export async function finish(
  c: BillingContext, write: BillingWrite, statements: D1PreparedStatement[], data: Record<string, unknown>,
) {
  const body = JSON.stringify({ data, meta: { requestId: c.get('requestId'), businessDate: write.date, environment: c.env.ENVIRONMENT } });
  await c.env.DB.batch([
    ...statements,
    c.env.DB.prepare(
      `INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
       VALUES (?, ?, ?, ?, ?, 201, ?, ?)`,
    ).bind(crypto.randomUUID(), write.key, c.get('actor').id, write.route, write.hash, body, write.at),
  ]);
  return new Response(body, { status: 201, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-request-id': c.get('requestId') } });
}

interface Invoice {
  id: string;
  jobId: string;
  shopId: string;
  invoiceNumber: string;
  shopName: string;
  customerName: string;
  registration: string;
  vehicleName: string;
  description: string;
  totalPaise: number;
  businessDate: string;
  issuedAt: string;
  estimateRevisionId?: string | null;
}

const invoiceSelect = `SELECT id, job_id AS jobId, shop_id AS shopId, invoice_number AS invoiceNumber,
  shop_name AS shopName, customer_name AS customerName, registration, vehicle_name AS vehicleName,
  description, total_paise AS totalPaise, business_date AS businessDate, issued_at AS issuedAt,
  estimate_revision_id AS estimateRevisionId FROM invoices`;

async function invoiceForJob(db: D1Database, jobId: string) {
  return db.prepare(invoiceSelect + ' WHERE job_id = ?').bind(jobId).first<Invoice>();
}

export async function readJobBilling(db: D1Database, jobId: string) {
  const invoice = await invoiceForJob(db, jobId);
  if (!invoice) return { invoice: null, paidPaise: 0, payments: [] };
  const { results: payments } = await db.prepare(
    `SELECT id, receipt_id AS receiptId, mode, amount_paise AS amountPaise,
      reference, collected_at AS collectedAt,
      EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'INVOICE' AND r.payment_id = p.id) AS isReversed
      FROM invoice_payments p WHERE invoice_id = ? ORDER BY collected_at, id`,
  ).bind(invoice.id).all<{ amountPaise: number; isReversed: number }>();
  return { invoice, paidPaise: payments.reduce((sum, item) => sum + (item.isReversed ? 0 : item.amountPaise), 0), payments };
}

export async function readWorkshopRecords(db: D1Database, jobId: string) {
  const [revisions, quality, handover, inspections] = await db.batch<Record<string, unknown>>([
    db.prepare(`SELECT e.id, e.revision, e.lines_json AS linesJson, e.total_paise AS totalPaise, e.created_at AS createdAt,
      d.decisions_json AS decisionsJson, d.approved_total_paise AS approvedTotalPaise, d.customer_name AS customerName
      FROM job_estimate_revisions e LEFT JOIN job_estimate_decisions d ON d.estimate_id = e.id
      WHERE e.job_id = ? ORDER BY e.revision DESC`).bind(jobId),
    db.prepare(`SELECT checks_json AS checksJson, note, checked_at AS checkedAt FROM job_quality_checks
      WHERE job_id = ? ORDER BY checked_at DESC`).bind(jobId),
    db.prepare(`SELECT recipient, old_parts_outcome AS oldPartsOutcome, note, handed_over_at AS handedOverAt
      FROM job_handovers WHERE job_id = ?`).bind(jobId),
    db.prepare(`SELECT i.items_json AS itemsJson, i.note, i.inspected_at AS inspectedAt, u.display_name AS inspectedBy
      FROM job_inspections i JOIN users_profiles u ON u.id = i.inspected_by WHERE i.job_id = ?
      ORDER BY i.rowid DESC`).bind(jobId),
  ]);
  return {
    estimates: revisions!.results.map(row => ({ ...row,
      lines: JSON.parse(row.linesJson as string),
      decisions: row.decisionsJson ? JSON.parse(row.decisionsJson as string) : null })),
    qualityChecks: quality!.results.map(row => ({ ...row, checks: JSON.parse(row.checksJson as string) })),
    handover: handover!.results[0] ?? null,
    inspections: inspections!.results.map(row => ({ ...row, items: JSON.parse(row.itemsJson as string) })),
  };
}

// Numbered parameters let the same projection serve reads and the atomic close snapshot.
const drawerProjection = `
  SELECT
    COALESCE(SUM(COALESCE(legacy.opening_paise, previous.counted_paise, 0) +
      CASE WHEN legacy.opening_paise IS NOT NULL THEN 0 ELSE
        COALESCE((SELECT SUM(amount_paise) FROM invoice_payments WHERE shop_id = s.id AND mode = 'CASH' AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0) +
        COALESCE((SELECT SUM(amount_paise) FROM wash_payments WHERE shop_id = s.id AND mode = 'CASH' AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0) -
        COALESCE((SELECT SUM(p.amount_paise) FROM payment_reversals r JOIN opening_due_payments p ON r.payment_kind = 'OPENING' AND r.payment_id = p.id WHERE r.shop_id = s.id AND p.mode = 'CASH' AND r.business_date > COALESCE(previous.business_date, '') AND r.business_date < ?2), 0) +
        COALESCE((SELECT SUM(amount_paise) FROM opening_due_payments WHERE shop_id = s.id AND mode = 'CASH' AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0) +
        COALESCE((SELECT SUM(amount_paise) FROM counter_sale_payments WHERE shop_id = s.id AND mode = 'CASH' AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0) -
        COALESCE((SELECT SUM(p.amount_paise) FROM counter_sale_payment_reversals r JOIN counter_sale_payments p ON r.payment_id = p.id WHERE r.shop_id = s.id AND p.mode = 'CASH' AND r.business_date > COALESCE(previous.business_date, '') AND r.business_date < ?2), 0) -
        COALESCE((SELECT SUM(p.amount_paise) FROM payment_reversals r JOIN invoice_payments p ON r.payment_kind = 'INVOICE' AND r.payment_id = p.id WHERE r.shop_id = s.id AND p.mode = 'CASH' AND r.business_date > COALESCE(previous.business_date, '') AND r.business_date < ?2), 0) -
        COALESCE((SELECT SUM(p.amount_paise) FROM payment_reversals r JOIN wash_payments p ON r.payment_kind = 'WASH' AND r.payment_id = p.id WHERE r.shop_id = s.id AND p.mode = 'CASH' AND r.business_date > COALESCE(previous.business_date, '') AND r.business_date < ?2), 0) -
        COALESCE((SELECT SUM(amount_paise) FROM cash_expenses WHERE shop_id = s.id AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0) +
        COALESCE((SELECT SUM(amount_paise) FROM employee_cash_movements WHERE shop_id = s.id AND business_date > COALESCE(previous.business_date, '') AND business_date < ?2), 0)
      END),0) AS openingPaise,
    COALESCE(SUM(COALESCE(legacy.cash_collected_paise,0) + COALESCE(p.cash,0)),0) AS cashCollectedPaise,
    COALESCE(SUM(COALESCE(legacy.upi_collected_paise,0) + COALESCE(p.upi,0)),0) AS upiCollectedPaise,
    COALESCE(SUM(p.bank),0) AS bankCollectedPaise,
    COALESCE(SUM(COALESCE(legacy.cash_expenses_paise,0) + COALESCE(e.expenses,0) - COALESCE(payroll.movement,0)),0) AS cashExpensesPaise,
    COALESCE(SUM(e.pickups),0) AS ownerPickupPaise
  FROM shops s LEFT JOIN cash_register_summaries legacy ON legacy.shop_id = s.id AND legacy.business_date = ?2
  LEFT JOIN cash_closures previous ON previous.shop_id = s.id AND previous.business_date = (
    SELECT MAX(closed.business_date) FROM cash_closures closed WHERE closed.shop_id = s.id AND closed.business_date < ?2
  )
  LEFT JOIN (
    SELECT shop_id, SUM(CASE WHEN mode = 'CASH' THEN amount_paise ELSE 0 END) cash,
           SUM(CASE WHEN mode IN ('UPI_SHOP_QR','UPI_PERSONAL') THEN amount_paise ELSE 0 END) upi,
           SUM(CASE WHEN mode = 'BANK_TRANSFER' THEN amount_paise ELSE 0 END) bank
    FROM (
      SELECT p.shop_id, CASE WHEN x.reversed = 0 THEN p.business_date ELSE r.business_date END AS business_date,
        p.mode, CASE WHEN x.reversed = 0 THEN p.amount_paise ELSE -p.amount_paise END AS amount_paise
      FROM invoice_payments p CROSS JOIN (SELECT 0 AS reversed UNION ALL SELECT 1) x
      LEFT JOIN payment_reversals r ON r.payment_kind = 'INVOICE' AND r.payment_id = p.id AND x.reversed = 1
      WHERE x.reversed = 0 OR r.id IS NOT NULL
      UNION ALL
      SELECT p.shop_id, CASE WHEN x.reversed = 0 THEN p.business_date ELSE r.business_date END,
        p.mode, CASE WHEN x.reversed = 0 THEN p.amount_paise ELSE -p.amount_paise END
      FROM wash_payments p CROSS JOIN (SELECT 0 AS reversed UNION ALL SELECT 1) x
      LEFT JOIN payment_reversals r ON r.payment_kind = 'WASH' AND r.payment_id = p.id AND x.reversed = 1
      WHERE x.reversed = 0 OR r.id IS NOT NULL
      UNION ALL
      SELECT p.shop_id, CASE WHEN x.reversed = 0 THEN p.business_date ELSE r.business_date END,
        p.mode, CASE WHEN x.reversed = 0 THEN p.amount_paise ELSE -p.amount_paise END
      FROM opening_due_payments p CROSS JOIN (SELECT 0 AS reversed UNION ALL SELECT 1) x
      LEFT JOIN payment_reversals r ON r.payment_kind = 'OPENING' AND r.payment_id = p.id AND x.reversed = 1
      WHERE x.reversed = 0 OR r.id IS NOT NULL
      UNION ALL
      SELECT p.shop_id, CASE WHEN x.reversed = 0 THEN p.business_date ELSE r.business_date END,
        p.mode, CASE WHEN x.reversed = 0 THEN p.amount_paise ELSE -p.amount_paise END
      FROM counter_sale_payments p CROSS JOIN (SELECT 0 AS reversed UNION ALL SELECT 1) x
      LEFT JOIN counter_sale_payment_reversals r ON r.payment_id = p.id AND x.reversed = 1
      WHERE x.reversed = 0 OR r.id IS NOT NULL
    ) WHERE business_date = ?2 AND (?1 IS NULL OR shop_id = ?1) GROUP BY shop_id
  ) p ON p.shop_id = s.id
  LEFT JOIN (
    SELECT shop_id, SUM(CASE WHEN kind = 'EXPENSE' THEN amount_paise ELSE 0 END) expenses,
           SUM(CASE WHEN kind = 'OWNER_PICKUP' THEN amount_paise ELSE 0 END) pickups
    FROM cash_expenses WHERE business_date = ?2 AND (?1 IS NULL OR shop_id = ?1) GROUP BY shop_id
  ) e ON e.shop_id = s.id
  LEFT JOIN (
    SELECT shop_id, SUM(amount_paise) movement FROM employee_cash_movements
    WHERE business_date = ?2 AND (?1 IS NULL OR shop_id = ?1) GROUP BY shop_id
  ) payroll ON payroll.shop_id = s.id
  WHERE s.is_active = 1 AND (?1 IS NULL OR s.id = ?1)`;

interface DrawerTotals {
  openingPaise: number;
  cashCollectedPaise: number;
  upiCollectedPaise: number;
  bankCollectedPaise: number;
  cashExpensesPaise: number;
  ownerPickupPaise: number;
}

const balance = `(i.total_paise - COALESCE((SELECT SUM(p.amount_paise) FROM invoice_payments p WHERE p.invoice_id = i.id
  AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'INVOICE' AND r.payment_id = p.id)),0))`;
const openingBalance = `(d.amount_paise - COALESCE((SELECT SUM(p.amount_paise) FROM opening_due_payments p WHERE p.due_id = d.id
  AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'OPENING' AND r.payment_id = p.id)),0))`;

export async function readCashSummary(db: D1Database, shop: string | null, date: string) {
  const [movement, closing, dues] = await db.batch<Record<string, unknown>>([
    db.prepare(drawerProjection).bind(shop, date),
    db.prepare(
      `SELECT opening_paise AS openingPaise, cash_collected_paise AS cashCollectedPaise,
         upi_collected_paise AS upiCollectedPaise, bank_collected_paise AS bankCollectedPaise,
         expenses_paise AS cashExpensesPaise, owner_pickup_paise AS ownerPickupPaise,
         counted_paise AS countedClosingPaise, note AS closingNote, closed_at AS closedAt
       FROM cash_closures WHERE shop_id = ? AND business_date = ?`,
    ).bind(shop, date),
    db.prepare(
      `SELECT (SELECT COALESCE(SUM(${balance}),0) FROM invoices i WHERE (?1 IS NULL OR i.shop_id = ?1) AND i.business_date <= ?2)
       + (SELECT COALESCE(SUM(${openingBalance}),0) FROM opening_dues d WHERE (?1 IS NULL OR d.shop_id = ?1) AND d.business_date <= ?2) AS total`,
    ).bind(shop, date),
  ]);
  const totals = (closing?.results[0] ?? movement?.results[0]) as unknown as DrawerTotals;
  return {
    ...totals, shopId: shop ?? 'all', businessDate: date,
    pendingDuesPaise: Number(dues?.results[0]?.total ?? 0),
    expectedDrawerPaise: totals.openingPaise + totals.cashCollectedPaise - totals.cashExpensesPaise - totals.ownerPickupPaise,
  };
}

async function branchForWrite(c: BillingContext, shop: string) {
  const scope = resolveWriteShopScope(c.get('actor'), shop);
  if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
  const active = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(scope.shopId).first();
  return active ? scope.shopId : jsonError(c, 404, 'NOT_FOUND', 'The branch is unavailable.');
}

export function registerBillingRoutes(app: Hono<Bindings>) {
  app.post('/api/v1/payments/:kind/:id/reverse', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can reverse a payment.');
    const kind = c.req.param('kind');
    if (kind !== 'invoice' && kind !== 'wash' && kind !== 'opening') return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid payment type.');
    const paymentId = c.req.param('id');
    const table = kind === 'invoice' ? 'invoice_payments' : kind === 'wash' ? 'wash_payments' : 'opening_due_payments';
    const payment = await c.env.DB.prepare(`SELECT shop_id AS shopId FROM ${table} WHERE id = ?`)
      .bind(paymentId).first<{ shopId: string }>();
    if (!payment) return jsonError(c, 404, 'NOT_FOUND', 'Payment not found.');
    const shop = await branchForWrite(c, payment.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, paymentReversalSchema, async (input, write) => {
      if (input.businessDate !== write.date) return jsonError(c, 409, 'CONFLICT', 'The business date changed. Refresh before reversing this payment.');
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO payment_reversals (id, payment_kind, payment_id, shop_id, business_date, reason, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, kind.toUpperCase(), paymentId, shop, write.date, input.reason, write.at, c.get('actor').id),
        audit(c, write, shop, 'REVERSE', 'payment', paymentId),
      ], { id, paymentId });
    });
  });
  app.post('/api/v1/opening-dues', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can enter opening balances.');
    return command(c, openingDueSchema, async (input, write) => {
      const shop = await branchForWrite(c, input.shopId);
      if (typeof shop !== 'string') return shop;
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO opening_dues (id, shop_id, customer_name, registration, amount_paise, business_date, note, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(id, shop, input.customerName, input.registration.toUpperCase(), input.amountPaise, write.date, input.note, write.at, c.get('actor').id),
        audit(c, write, shop, 'CREATE', 'opening_due', id),
      ], {id});
    });
  });
  app.get('/api/v1/opening-dues', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const {results} = await c.env.DB.prepare(`SELECT d.id, d.shop_id AS shopId, d.customer_name AS customerName,
      d.registration, d.amount_paise AS amountPaise, d.business_date AS businessDate, d.note,
      ${openingBalance} AS balancePaise FROM opening_dues d WHERE (? IS NULL OR d.shop_id = ?) ORDER BY d.created_at DESC`)
      .bind(scope.shopId, scope.shopId).all();
    return jsonSuccess(c, {dues: results});
  });
  app.get('/api/v1/opening-dues/:id/payments', async c => {
    const id = c.req.param('id');
    const due = await c.env.DB.prepare('SELECT shop_id AS shopId FROM opening_dues WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!due) return jsonError(c, 404, 'NOT_FOUND', 'Opening balance not found.');
    const scope = resolveReadShopScope(c.get('actor'), due.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const {results} = await c.env.DB.prepare(`SELECT p.id, p.mode, p.amount_paise AS amountPaise, p.reference,
      p.collected_at AS collectedAt, EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'OPENING' AND r.payment_id = p.id) AS isReversed
      FROM opening_due_payments p WHERE p.due_id = ? ORDER BY p.rowid DESC`).bind(id).all();
    return jsonSuccess(c, {payments: results});
  });
  app.post('/api/v1/opening-dues/:id/payments', async c => {
    const id = c.req.param('id');
    const due = await c.env.DB.prepare('SELECT shop_id AS shopId FROM opening_dues WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!due) return jsonError(c, 404, 'NOT_FOUND', 'Opening balance not found.');
    const shop = await branchForWrite(c, due.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, tendersSchema, async ({tenders}, write) => {
      const receiptId = crypto.randomUUID();
      const statements = tenders.map(tender => c.env.DB.prepare(`INSERT INTO opening_due_payments
        (id, receipt_id, due_id, shop_id, business_date, mode, amount_paise, reference, collected_at, collected_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), receiptId, id, shop, write.date, tender.mode, tender.amountPaise,
          tender.reference, write.at, c.get('actor').id));
      statements.push(audit(c, write, shop, 'RECEIVE', 'opening_due_receipt', receiptId));
      return finish(c, write, statements, {receiptId});
    });
  });
  app.get('/api/v1/pricing', async c => {
    const segment = c.req.query('segment');
    const parsed = catalogSchema.shape.segment.safeParse(segment);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Select a valid vehicle segment.');
    const { results } = await c.env.DB.prepare(`SELECT id, name, type, segment, unit_paise AS unitPaise, version
      FROM pricing_catalog WHERE segment = ? AND active = 1 ORDER BY name, created_at`)
      .bind(parsed.data).all();
    return jsonSuccess(c, { prices: results });
  });

  app.post('/api/v1/pricing', c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only an owner can configure prices.');
    return command(c, catalogSchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO pricing_catalog (id, name, type, segment, unit_paise, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(id, input.name, input.type, input.segment, input.unitPaise, write.at, c.get('actor').id),
        audit(c, write, null, 'CREATE', 'pricing_catalog', id),
      ], { id });
    });
  });

  app.post('/api/v1/pricing/:id/change', c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only an owner can configure prices.');
    return command(c, catalogChangeSchema, async (input, write) => {
      const id = c.req.param('id');
      const previous = await c.env.DB.prepare(`SELECT name, unit_paise AS unitPaise, version, active
        FROM pricing_catalog WHERE id = ?`).bind(id).first<{name: string; unitPaise: number; version: number; active: number}>();
      if (!previous) return jsonError(c, 404, 'NOT_FOUND', 'Price not found.');
      const token = crypto.randomUUID();
      const body = JSON.stringify({ data: { id, version: input.expectedVersion + 1 },
        meta: { requestId: c.get('requestId'), businessDate: write.date, environment: c.env.ENVIRONMENT } });
      const [changed] = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE pricing_catalog SET name = ?, unit_paise = ?, active = ?,
          version = version + 1, write_token = ? WHERE id = ? AND active = 1 AND version = ?`)
          .bind(input.action === 'edit' ? input.name : previous.name,
            input.action === 'edit' ? input.unitPaise : previous.unitPaise,
            input.action === 'retire' ? 0 : 1, token, id, input.expectedVersion),
        c.env.DB.prepare(`INSERT INTO audit_logs (id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at)
          SELECT ?, ?, NULL, ?, ?, 'pricing_catalog', id, ?, ? FROM pricing_catalog WHERE id = ? AND write_token = ?`)
          .bind(crypto.randomUUID(), c.get('requestId'), c.get('actor').id, input.action === 'edit' ? 'UPDATE' : 'RETIRE',
            JSON.stringify({ before: previous, after: input }), write.at, id, token),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at)
          SELECT ?, ?, ?, ?, ?, 201, ?, ? FROM pricing_catalog WHERE id = ? AND write_token = ?`)
          .bind(crypto.randomUUID(), write.key, c.get('actor').id, write.route, write.hash, body, write.at, id, token),
      ]);
      if (changed?.meta.changes !== 1) {
        return (await replay(c, write)) ?? jsonError(c, 409, 'CONFLICT', 'This price changed or was retired. Reload the catalog.');
      }
      return new Response(body, { status: 201, headers: { 'content-type': 'application/json; charset=UTF-8', 'x-request-id': c.get('requestId') } });
    });
  });

  app.post('/api/v1/jobs/:id/estimates', async c => {
    const id = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT j.shop_id AS shopId, v.segment FROM job_cards j JOIN vehicles v ON v.id = j.vehicle_id WHERE j.id = ?').bind(id).first<{shopId: string; segment: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const shop = await branchForWrite(c, job.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, estimateSchema, async (input, write) => {
      const lines = [];
      for (const line of input.lines) {
        const gross = line.quantity * line.unitPaise;
        if (line.discountPaise > gross || (line.discountPaise > 0 && !line.discountReason)) {
          return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the discount and provide a reason.');
        }
        let catalogPricePaise: number | null = null;
        let catalogVersion: number | null = null;
        if (line.catalogId) {
          const price = await c.env.DB.prepare('SELECT name, type, segment, unit_paise AS unitPaise, version FROM pricing_catalog WHERE id = ? AND active = 1')
            .bind(line.catalogId).first<{name: string; type: string; segment: string; unitPaise: number; version: number}>();
          if (!price || price.segment !== job.segment || price.type !== line.type) return jsonError(c, 400, 'VALIDATION_ERROR', 'The selected price does not match this vehicle.');
          if (price.unitPaise !== line.unitPaise && !line.overrideReason) return jsonError(c, 400, 'VALIDATION_ERROR', 'Provide a reason for the price override.');
          catalogPricePaise = price.unitPaise;
          catalogVersion = price.version;
        }
        lines.push({ ...line, catalogPricePaise, catalogVersion, totalPaise: gross - line.discountPaise });
      }
      const totalPaise = lines.reduce((sum, line) => sum + line.totalPaise, 0);
      if (totalPaise > 100_000_000) return jsonError(c, 400, 'VALIDATION_ERROR', 'Estimate total is too large.');
      const estimateId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_estimate_revisions
          (id, job_id, shop_id, revision, lines_json, total_paise, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(estimateId, id, shop, input.expectedRevision + 1, JSON.stringify(lines), totalPaise, write.at, c.get('actor').id),
        audit(c, write, shop, 'CREATE', 'estimate', estimateId),
      ], { id: estimateId, revision: input.expectedRevision + 1, totalPaise });
    });
  });

  app.post('/api/v1/jobs/:id/estimates/:estimateId/decision', async c => {
    const id = c.req.param('id');
    const estimateId = c.req.param('estimateId');
    const estimate = await c.env.DB.prepare('SELECT shop_id AS shopId, lines_json AS linesJson FROM job_estimate_revisions WHERE id = ? AND job_id = ?')
      .bind(estimateId, id).first<{shopId: string; linesJson: string}>();
    if (!estimate) return jsonError(c, 404, 'NOT_FOUND', 'Estimate not found.');
    const shop = await branchForWrite(c, estimate.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, decisionSchema, async (input, write) => {
      const lines = JSON.parse(estimate.linesJson) as Array<{quantity: number; unitPaise: number; totalPaise?: number}>;
      if (input.decisions.length !== lines.length) return jsonError(c, 400, 'VALIDATION_ERROR', 'Record a decision for every line.');
      const approved = lines.reduce((sum, line, index) => sum + (input.decisions[index] === 'ACCEPTED' ? line.totalPaise ?? line.quantity * line.unitPaise : 0), 0);
      const decisionId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_estimate_decisions (id, estimate_id, decisions_json, approved_total_paise, customer_name, recorded_at, recorded_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(decisionId, estimateId, JSON.stringify(input.decisions), approved, input.customerName, write.at, c.get('actor').id),
        audit(c, write, shop, 'APPROVE', 'estimate', estimateId),
      ], { id: decisionId, approvedTotalPaise: approved });
    });
  });

  app.post('/api/v1/jobs/:id/quality', async c => {
    const id = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const shop = await branchForWrite(c, job.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, qualitySchema, async (input, write) => {
      const checkId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_quality_checks (id, job_id, shop_id, checks_json, note, checked_at, checked_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(checkId, id, shop, JSON.stringify(input.checks), input.note, write.at, c.get('actor').id),
        audit(c, write, shop, 'CHECK', 'job_quality', checkId),
      ], { id: checkId });
    });
  });

  app.post('/api/v1/jobs/:id/inspections', async c => {
    const id = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const shop = await branchForWrite(c, job.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, inspectionSchema, async (input, write) => {
      const normalized = input.items.map(item => item.name.toLocaleLowerCase());
      if (new Set(normalized).size !== normalized.length) {
        return jsonError(c, 400, 'VALIDATION_ERROR', 'Record each inspection item once.');
      }
      const inspectionId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_inspections (id, job_id, shop_id, items_json, note, inspected_at, inspected_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(inspectionId, id, shop, JSON.stringify(input.items), input.note, write.at, c.get('actor').id),
        audit(c, write, shop, 'INSPECT', 'job', id),
      ], { id: inspectionId });
    });
  });

  app.post('/api/v1/jobs/:id/handover', async c => {
    const id = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const shop = await branchForWrite(c, job.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, handoverSchema, async (input, write) => {
      const handoverId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO job_handovers (id, job_id, shop_id, recipient, old_parts_outcome, note, handed_over_at, handed_over_by)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)`).bind(handoverId, id, shop, input.recipient, input.oldPartsOutcome, input.note, write.at, c.get('actor').id),
        audit(c, write, shop, 'HANDOVER', 'job', id),
      ], { id: handoverId });
    });
  });
  app.post('/api/v1/washes/:id/payments', async (c) => {
    const id = c.req.param('id');
    const order = await c.env.DB.prepare('SELECT shop_id AS shopId FROM wash_orders WHERE id = ?')
      .bind(id).first<{ shopId: string }>();
    if (!order) return jsonError(c, 404, 'NOT_FOUND', 'Wash order not found.');
    const shop = await branchForWrite(c, order.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, tendersSchema, async ({ tenders }, write) => {
      if (tenders.some(tender => tender.mode === 'BANK_TRANSFER')) {
        return jsonError(c, 400, 'VALIDATION_ERROR', 'Select cash or UPI for a wash payment.');
      }
      const receiptId = crypto.randomUUID();
      const statements = tenders.map(tender => c.env.DB.prepare(
        `INSERT INTO wash_payments (id, receipt_id, wash_id, shop_id, business_date, mode,
          amount_paise, reference, collected_at, collected_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      ).bind(crypto.randomUUID(), receiptId, id, shop, write.date, tender.mode,
        tender.amountPaise, tender.reference, write.at, c.get('actor').id));
      statements.push(audit(c, write, shop, 'RECEIVE', 'wash_receipt', receiptId));
      return finish(c, write, statements, { receiptId, amountPaise: tenders.reduce((sum, tender) => sum + tender.amountPaise, 0) });
    });
  });

  app.post('/api/v1/jobs/:id/invoice', async (c) => {
    const id = c.req.param('id');
    const job = await c.env.DB.prepare(
      `SELECT j.id, j.shop_id AS shopId, j.job_number AS jobNumber, s.code AS shopCode, s.name AS shopName,
              cu.name AS customerName, v.registration_display AS registration, v.make_model AS vehicleName
         FROM job_cards j JOIN shops s ON s.id = j.shop_id JOIN customers cu ON cu.id = j.customer_id
         JOIN vehicles v ON v.id = j.vehicle_id WHERE j.id = ?`,
    ).bind(id).first<Pick<Invoice, 'id' | 'shopId' | 'shopName' | 'customerName' | 'registration' | 'vehicleName'> & { jobNumber: number; shopCode: string }>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    const shop = await branchForWrite(c, job.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, issueSchema, async (input, write) => {
      if (await invoiceForJob(c.env.DB, id)) {
        return (await replay(c, write)) ?? jsonError(c, 409, 'CONFLICT', 'An invoice already exists for this job.');
      }
      const invoice: Invoice = {
        id: crypto.randomUUID(), jobId: id, shopId: shop, invoiceNumber: `${job.shopCode}-${job.jobNumber}`,
        shopName: job.shopName, customerName: job.customerName, registration: job.registration, vehicleName: job.vehicleName,
        ...input, businessDate: write.date, issuedAt: write.at,
      };
      return finish(c, write, [
        c.env.DB.prepare(
          `INSERT INTO invoices (id, job_id, shop_id, invoice_number, shop_name, customer_name, registration, vehicle_name,
            description, total_paise, business_date, issued_at, issued_by, estimate_revision_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, (SELECT id FROM job_estimate_revisions WHERE job_id = ? ORDER BY revision DESC LIMIT 1))`,
        ).bind(invoice.id, id, shop, invoice.invoiceNumber, invoice.shopName, invoice.customerName, invoice.registration,
          invoice.vehicleName, invoice.description, invoice.totalPaise, write.date, write.at, c.get('actor').id, id),
        audit(c, write, shop, 'ISSUE', 'invoice', invoice.id),
      ], { invoice });
    });
  });

  app.post('/api/v1/jobs/:id/payments', async (c) => {
    const invoice = await invoiceForJob(c.env.DB, c.req.param('id'));
    if (!invoice) return jsonError(c, 404, 'NOT_FOUND', 'Issue an invoice before recording a payment.');
    const shop = await branchForWrite(c, invoice.shopId);
    if (typeof shop !== 'string') return shop;
    return command(c, tendersSchema, async ({ tenders }, write) => {
      const receiptId = crypto.randomUUID();
      const statements = tenders.map(tender => c.env.DB.prepare(
        `INSERT INTO invoice_payments (id, receipt_id, invoice_id, shop_id, business_date, mode,
          amount_paise, reference, collected_at, collected_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      ).bind(crypto.randomUUID(), receiptId, invoice.id, shop, write.date, tender.mode,
        tender.amountPaise, tender.reference, write.at, c.get('actor').id));
      statements.push(audit(c, write, shop, 'RECEIVE', 'receipt', receiptId));
      return finish(c, write, statements, { receiptId, amountPaise: tenders.reduce((sum, tender) => sum + tender.amountPaise, 0) });
    });
  });

  app.get('/api/v1/cash', async (c) => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return jsonSuccess(c, await readCashSummary(c.env.DB, scope.shopId, day(c)));
  });

  app.get('/api/v1/cash/activity', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Owner access is required for account details.');
    }
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const date = day(c);
    const section = c.req.query('section');
    const page = Number(c.req.query('page') ?? 1);
    if (!Number.isInteger(page) || page < 1 || page > 10000 || (section !== 'expenses' && section !== 'receipts')) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid list and page.');
    }
    // Keep each reversal on its own business date, including reversals of earlier receipts.
    const receipts = [
      ['invoice_payments', 'INVOICE', 'invoices d ON d.id=p.invoice_id', "d.invoice_number || ' · ' || d.customer_name"],
      ['wash_payments', 'WASH', 'wash_orders d ON d.id=p.wash_id', "'Wash · ' || d.registration_display"],
      ['opening_due_payments', 'OPENING', 'opening_dues d ON d.id=p.due_id', "'Old udhar · ' || d.customer_name"],
      ['counter_sale_payments', 'COUNTER_SALE', 'counter_sales d ON d.id=p.sale_id', "'Counter sale #' || d.sale_number"],
    ].map(([table, kind, document, label]) => {
      const reversal = kind === 'COUNTER_SALE' ? 'counter_sale_payment_reversals r ON r.payment_id=p.id'
        : `payment_reversals r ON r.payment_kind='${kind}' AND r.payment_id=p.id`;
      return `SELECT * FROM (SELECT p.id, p.shop_id AS shopId, '${kind}' AS kind, ${label} AS description,
        p.amount_paise AS amountPaise, p.mode, p.collected_at AS recordedAt, p.reference AS detail
        FROM ${table} p JOIN ${document} WHERE p.business_date=?2 AND (?1 IS NULL OR p.shop_id=?1)
        UNION ALL SELECT r.id, r.shop_id, 'REVERSAL', ${label}, -p.amount_paise, p.mode, r.created_at, r.reason
        FROM ${table} p JOIN ${document} JOIN ${reversal}
        WHERE r.business_date=?2 AND (?1 IS NULL OR r.shop_id=?1))`;
    }).join(' UNION ALL ');
    const expenses = `SELECT id, shop_id AS shopId, kind, description, amount_paise AS amountPaise, recorded_at AS recordedAt
      FROM cash_expenses WHERE business_date=?2 AND (?1 IS NULL OR shop_id=?1)
      UNION ALL SELECT id, shop_id, 'PAYROLL', 'Staff cash movement', -amount_paise, created_at
      FROM employee_cash_movements WHERE business_date=?2 AND (?1 IS NULL OR shop_id=?1)`;
    const size = 25;
    const { results } = await c.env.DB.prepare(`SELECT * FROM (${section === 'expenses' ? expenses : receipts})
      ORDER BY recordedAt DESC, id DESC LIMIT ?3 OFFSET ?4`).bind(scope.shopId, date, size + 1, (page - 1) * size).all();
    return jsonSuccess(c, { businessDate: date, entries: results.slice(0, size), hasMore: results.length > size });
  });

  app.get('/api/v1/dues', async (c) => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(
      `SELECT i.job_id AS id, i.shop_id AS shopId, j.job_number AS jobNumber, i.registration AS plate,
          j.customer_id AS customerId, j.vehicle_id AS vehicleId,
          i.customer_name AS customerName, i.total_paise AS totalPaise, i.total_paise - ${balance} AS paidPaise,
          CAST(julianday(?2) - julianday(i.business_date) AS INTEGER) AS daysOverdue
        FROM invoices i JOIN job_cards j ON j.id = i.job_id
        WHERE (?1 IS NULL OR i.shop_id = ?1) AND ${balance} > 0 ORDER BY i.business_date, i.invoice_number`,
    ).bind(scope.shopId, day(c)).all();
    const opening = await c.env.DB.prepare(`SELECT d.id, d.shop_id AS shopId, 0 AS jobNumber,
      d.registration AS plate, d.customer_name AS customerName, d.amount_paise AS totalPaise,
      d.amount_paise - ${openingBalance} AS paidPaise,
      CAST(julianday(?2) - julianday(d.business_date) AS INTEGER) AS daysOverdue, 1 AS isOpening
      FROM opening_dues d WHERE (?1 IS NULL OR d.shop_id = ?1) AND ${openingBalance} > 0 ORDER BY d.business_date`)
      .bind(scope.shopId, day(c)).all();
    return jsonSuccess(c, { dues: [...results, ...opening.results] });
  });

  app.post('/api/v1/shops/:id/cash/expenses', async (c) => {
    const shop = await branchForWrite(c, c.req.param('id'));
    if (typeof shop !== 'string') return shop;
    return command(c, expenseSchema, async (input, write) => {
      if (input.isOwnerPickup && c.get('actor').role !== 'OWNER_ADMIN') {
        return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'An owner must record cash pickups.');
      }
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(
          `INSERT INTO cash_expenses (id, shop_id, business_date, kind, amount_paise, description, recorded_at, recorded_by)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        ).bind(id, shop, write.date, input.isOwnerPickup ? 'OWNER_PICKUP' : 'EXPENSE',
          input.amountPaise, input.description, write.at, c.get('actor').id),
        audit(c, write, shop, 'CREATE', 'cash_expense', id),
      ], { id });
    });
  });

  app.post('/api/v1/shops/:id/cash/close', async (c) => {
    const shop = await branchForWrite(c, c.req.param('id'));
    if (typeof shop !== 'string') return shop;
    return command(c, closingSchema, async (input, write) => {
      if (input.businessDate !== write.date) {
        return jsonError(c, 409, 'CONFLICT', 'The business date changed. Refresh the drawer before closing.');
      }
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(
          `INSERT INTO cash_closures (id, shop_id, business_date, opening_paise, cash_collected_paise, upi_collected_paise,
             bank_collected_paise, expenses_paise, owner_pickup_paise, expected_paise, counted_paise, note, closed_at, closed_by)
          SELECT ?3, ?1, ?2, openingPaise, cashCollectedPaise, upiCollectedPaise, bankCollectedPaise, cashExpensesPaise,
             ownerPickupPaise, openingPaise + cashCollectedPaise - cashExpensesPaise - ownerPickupPaise, ?4, ?5, ?6, ?7
          FROM (${drawerProjection})`,
        ).bind(shop, write.date, id, input.countedPaise, input.note || null, write.at, c.get('actor').id),
        audit(c, write, shop, 'CLOSE', 'cash_drawer', id),
      ], { id, businessDate: write.date });
    });
  });
}
