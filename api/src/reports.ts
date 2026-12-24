import type { Context, Hono } from 'hono';
import { resolveReadShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type ReportContext = Context<Bindings>;

function validDate(value: string | undefined): value is string {
  if (!value || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(parsed.valueOf()) && parsed.toISOString().slice(0, 10) === value;
}

function boundedInt(value: string | undefined, fallback: number, min: number, max: number): number {
  if (!value || !/^\d+$/.test(value)) return fallback;
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) ? Math.min(max, Math.max(min, parsed)) : fallback;
}

export function registerReportRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/reports/owner', async (c: ReportContext) => {
    if (c.get('actor').role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Owner access is required for reporting.');
    }
    const from = c.req.query('from');
    const to = c.req.query('to');
    if (!validDate(from) || !validDate(to) || from > to) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid date range with the start on or before the end.');
    }
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = scope.shopId;
    // Detail rows are deliberately paged independently from summary totals. A
    // report can therefore remain useful for a busy branch without implying
    // that a capped preview is a complete accountant export.
    const pageSize = boundedInt(c.req.query('page_size'), 100, 10, 100);
    const invoicePage = boundedInt(c.req.query('invoice_page'), 1, 1, 10000);
    const collectionPage = boundedInt(c.req.query('collection_page'), 1, 1, 10000);
    const duePage = boundedInt(c.req.query('due_page'), 1, 1, 10000);
    const closurePage = boundedInt(c.req.query('closure_page'), 1, 1, 10000);
    const invoiceOffset = (invoicePage - 1) * pageSize;
    const collectionOffset = (collectionPage - 1) * pageSize;
    const dueOffset = (duePage - 1) * pageSize;
    const closureOffset = (closurePage - 1) * pageSize;

    const [branches, branchComparisons, invoiceTotals, invoices, collectionTotals, collections, dueTotals, dues, expenses, washTotals, cashClosures] = await Promise.all([
      c.env.DB.prepare('SELECT id, code, name FROM shops WHERE is_active=1 AND (?1 IS NULL OR id=?1) ORDER BY code')
        .bind(shop).all<{id:string;code:string;name:string}>(),
      c.env.DB.prepare(`WITH
        invoice_totals AS (
          SELECT shop_id, COUNT(*) AS invoice_count, SUM(total_paise) AS issued_paise
          FROM invoices WHERE business_date BETWEEN ?1 AND ?2 GROUP BY shop_id
        ),
        collection_events AS (
          SELECT shop_id, amount_paise FROM invoice_payments WHERE business_date BETWEEN ?1 AND ?2
          UNION ALL SELECT shop_id, amount_paise FROM wash_payments WHERE business_date BETWEEN ?1 AND ?2
          UNION ALL SELECT shop_id, amount_paise FROM opening_due_payments WHERE business_date BETWEEN ?1 AND ?2
          UNION ALL SELECT r.shop_id, -CASE r.payment_kind WHEN 'INVOICE' THEN i.amount_paise
            WHEN 'WASH' THEN w.amount_paise ELSE o.amount_paise END
            FROM payment_reversals r
            LEFT JOIN invoice_payments i ON r.payment_kind='INVOICE' AND r.payment_id=i.id
            LEFT JOIN wash_payments w ON r.payment_kind='WASH' AND r.payment_id=w.id
            LEFT JOIN opening_due_payments o ON r.payment_kind='OPENING' AND r.payment_id=o.id
            WHERE r.business_date BETWEEN ?1 AND ?2
        ),
        collection_totals AS (
          SELECT shop_id, SUM(amount_paise) AS net_paise FROM collection_events GROUP BY shop_id
        ),
        due_balances AS (
          SELECT i.shop_id, i.total_paise - COALESCE((SELECT SUM(p.amount_paise) FROM invoice_payments p
            WHERE p.invoice_id=i.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='INVOICE' AND r.payment_id=p.id AND r.business_date<=?2)),0) AS balance_paise
            FROM invoices i WHERE i.business_date<=?2
          UNION ALL
          SELECT d.shop_id, d.amount_paise - COALESCE((SELECT SUM(p.amount_paise) FROM opening_due_payments p
            WHERE p.due_id=d.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='OPENING' AND r.payment_id=p.id AND r.business_date<=?2)),0)
            FROM opening_dues d WHERE d.business_date<=?2
        ),
        due_totals AS (
          SELECT shop_id, SUM(balance_paise) AS outstanding_paise, COUNT(*) AS due_count
          FROM due_balances WHERE balance_paise>0 GROUP BY shop_id
        ),
        outflow_totals AS (
          SELECT shop_id,
            SUM(CASE WHEN kind='EXPENSE' THEN amount_paise ELSE 0 END) AS expenses_paise,
            SUM(CASE WHEN kind='OWNER_PICKUP' THEN amount_paise ELSE 0 END) AS owner_pickup_paise
          FROM cash_expenses WHERE business_date BETWEEN ?1 AND ?2 GROUP BY shop_id
        ),
        wash_totals AS (
          SELECT shop_id, COUNT(*) AS wash_count, SUM(amount_paise) AS wash_charges_paise
          FROM wash_orders WHERE business_date BETWEEN ?1 AND ?2 AND stage='DELIVERED' GROUP BY shop_id
        )
        SELECT s.id AS shopId, s.code, s.name,
          COALESCE(i.invoice_count,0) AS invoiceCount, COALESCE(i.issued_paise,0) AS invoicedPaise,
          COALESCE(c.net_paise,0) AS netCollectionsPaise,
          COALESCE(d.outstanding_paise,0) AS outstandingPaise, COALESCE(d.due_count,0) AS dueCount,
          COALESCE(o.expenses_paise,0) AS expensesPaise, COALESCE(o.owner_pickup_paise,0) AS ownerPickupPaise,
          COALESCE(w.wash_count,0) AS deliveredWashCount, COALESCE(w.wash_charges_paise,0) AS deliveredWashPaise
        FROM shops s
        LEFT JOIN invoice_totals i ON i.shop_id=s.id
        LEFT JOIN collection_totals c ON c.shop_id=s.id
        LEFT JOIN due_totals d ON d.shop_id=s.id
        LEFT JOIN outflow_totals o ON o.shop_id=s.id
        LEFT JOIN wash_totals w ON w.shop_id=s.id
        WHERE s.is_active=1 ORDER BY s.code`).bind(from, to).all(),
      c.env.DB.prepare(`SELECT COUNT(*) AS count, COALESCE(SUM(total_paise),0) AS invoicedPaise
        FROM invoices WHERE (?1 IS NULL OR shop_id=?1) AND business_date BETWEEN ?2 AND ?3`)
        .bind(shop, from, to).first<{count:number;invoicedPaise:number}>(),
      c.env.DB.prepare(`SELECT id, job_id AS jobId, shop_id AS shopId, invoice_number AS invoiceNumber, customer_name AS customerName,
        registration, description, total_paise AS totalPaise, business_date AS businessDate
        FROM invoices WHERE (?1 IS NULL OR shop_id=?1) AND business_date BETWEEN ?2 AND ?3
        ORDER BY business_date DESC, issued_at DESC LIMIT ?4 OFFSET ?5`).bind(shop, from, to, pageSize + 1, invoiceOffset).all(),
      c.env.DB.prepare(`WITH movements AS (
        SELECT 'INVOICE' AS kind, p.mode, p.amount_paise AS amountPaise, p.business_date AS businessDate, p.shop_id AS shopId
          FROM invoice_payments p WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT 'WASH', p.mode, p.amount_paise, p.business_date, p.shop_id
          FROM wash_payments p WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT 'OPENING_DUE', p.mode, p.amount_paise, p.business_date, p.shop_id
          FROM opening_due_payments p WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT CASE r.payment_kind WHEN 'INVOICE' THEN 'INVOICE' WHEN 'WASH' THEN 'WASH' ELSE 'OPENING_DUE' END,
          CASE r.payment_kind WHEN 'INVOICE' THEN i.mode WHEN 'WASH' THEN w.mode ELSE o.mode END,
          -CASE r.payment_kind WHEN 'INVOICE' THEN i.amount_paise WHEN 'WASH' THEN w.amount_paise ELSE o.amount_paise END,
          r.business_date, r.shop_id
          FROM payment_reversals r
          LEFT JOIN invoice_payments i ON r.payment_kind='INVOICE' AND r.payment_id=i.id
          LEFT JOIN wash_payments w ON r.payment_kind='WASH' AND r.payment_id=w.id
          LEFT JOIN opening_due_payments o ON r.payment_kind='OPENING' AND r.payment_id=o.id
          WHERE r.business_date BETWEEN ?2 AND ?3
      ) SELECT kind, mode, SUM(amountPaise) AS netPaise FROM movements
        WHERE (?1 IS NULL OR shopId=?1) GROUP BY kind, mode ORDER BY kind, mode`).bind(shop, from, to).all(),
      c.env.DB.prepare(`WITH movements AS (
        SELECT 'INVOICE' AS kind, p.id AS paymentId, p.receipt_id AS receiptId, p.shop_id AS shopId,
          p.business_date AS businessDate, p.mode, p.amount_paise AS amountPaise, p.reference,
          i.customer_name AS customerName, i.registration, i.invoice_number AS documentNumber,
          i.id AS sourceId, i.job_id AS jobId, NULL AS reversalReason, 0 AS reversed
          FROM invoice_payments p JOIN invoices i ON i.id=p.invoice_id WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT 'WASH', p.id, p.receipt_id, p.shop_id, p.business_date, p.mode, p.amount_paise, p.reference,
          NULL, w.registration_display, CAST(w.wash_number AS TEXT), w.id, NULL, NULL, 0
          FROM wash_payments p JOIN wash_orders w ON w.id=p.wash_id WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT 'OPENING_DUE', p.id, p.receipt_id, p.shop_id, p.business_date, p.mode, p.amount_paise, p.reference,
          d.customer_name, d.registration, 'Opening due', d.id, NULL, NULL, 0
          FROM opening_due_payments p JOIN opening_dues d ON d.id=p.due_id WHERE p.business_date BETWEEN ?2 AND ?3
        UNION ALL SELECT CASE r.payment_kind WHEN 'INVOICE' THEN 'INVOICE' WHEN 'WASH' THEN 'WASH' ELSE 'OPENING_DUE' END,
          r.payment_id, NULL, r.shop_id, r.business_date,
          CASE r.payment_kind WHEN 'INVOICE' THEN i.mode WHEN 'WASH' THEN w.mode ELSE o.mode END,
          -CASE r.payment_kind WHEN 'INVOICE' THEN i.amount_paise WHEN 'WASH' THEN w.amount_paise ELSE o.amount_paise END,
          '', COALESCE(inv.customer_name, d.customer_name), COALESCE(inv.registration, wo.registration_display, d.registration),
          COALESCE(inv.invoice_number, CAST(wo.wash_number AS TEXT), 'Opening due'),
          CASE r.payment_kind WHEN 'INVOICE' THEN inv.id WHEN 'WASH' THEN wo.id ELSE d.id END,
          inv.job_id, r.reason, 1
          FROM payment_reversals r LEFT JOIN invoice_payments i ON r.payment_kind='INVOICE' AND r.payment_id=i.id
          LEFT JOIN invoices inv ON inv.id=i.invoice_id
          LEFT JOIN wash_payments w ON r.payment_kind='WASH' AND r.payment_id=w.id
          LEFT JOIN wash_orders wo ON wo.id=w.wash_id
          LEFT JOIN opening_due_payments o ON r.payment_kind='OPENING' AND r.payment_id=o.id
          LEFT JOIN opening_dues d ON d.id=o.due_id WHERE r.business_date BETWEEN ?2 AND ?3
      ) SELECT paymentId, receiptId, kind, shopId, businessDate, mode, amountPaise, reference, customerName,
        registration, documentNumber, sourceId, jobId, reversalReason, reversed FROM movements
        WHERE (?1 IS NULL OR shopId=?1) ORDER BY businessDate DESC LIMIT ?4 OFFSET ?5`).bind(shop, from, to, pageSize + 1, collectionOffset).all(),
      c.env.DB.prepare(`WITH balances AS (
        SELECT i.shop_id AS shopId, i.id, i.invoice_number AS documentNumber, i.customer_name AS customerName, i.registration,
          i.job_id AS jobId, i.business_date AS businessDate, i.total_paise - COALESCE((SELECT SUM(p.amount_paise) FROM invoice_payments p
            WHERE p.invoice_id=i.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='INVOICE' AND r.payment_id=p.id AND r.business_date<=?2)),0) AS balancePaise
          FROM invoices i WHERE i.business_date<=?2 AND (?1 IS NULL OR i.shop_id=?1)
        UNION ALL SELECT d.shop_id, d.id, 'Opening due', d.customer_name, d.registration, NULL, d.business_date,
          d.amount_paise - COALESCE((SELECT SUM(p.amount_paise) FROM opening_due_payments p
            WHERE p.due_id=d.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='OPENING' AND r.payment_id=p.id AND r.business_date<=?2)),0)
          FROM opening_dues d WHERE d.business_date<=?2 AND (?1 IS NULL OR d.shop_id=?1)
      ) SELECT COALESCE(SUM(balancePaise),0) AS outstandingPaise, COUNT(*) AS count,
        COALESCE(SUM(CASE WHEN julianday(?2)-julianday(businessDate) BETWEEN 0 AND 30 THEN balancePaise ELSE 0 END),0) AS age0To30Paise,
        COALESCE(SUM(CASE WHEN julianday(?2)-julianday(businessDate) BETWEEN 31 AND 60 THEN balancePaise ELSE 0 END),0) AS age31To60Paise,
        COALESCE(SUM(CASE WHEN julianday(?2)-julianday(businessDate) BETWEEN 61 AND 90 THEN balancePaise ELSE 0 END),0) AS age61To90Paise,
        COALESCE(SUM(CASE WHEN julianday(?2)-julianday(businessDate) > 90 THEN balancePaise ELSE 0 END),0) AS ageOver90Paise,
        COALESCE(SUM(CASE WHEN julianday(businessDate) IS NULL THEN balancePaise ELSE 0 END),0) AS ageUnknownPaise
        FROM balances WHERE balancePaise>0`).bind(shop, to).first<{
          outstandingPaise:number;count:number;age0To30Paise:number;age31To60Paise:number;
          age61To90Paise:number;ageOver90Paise:number;ageUnknownPaise:number;
        }>(),
      c.env.DB.prepare(`WITH balances AS (
        SELECT i.shop_id AS shopId, i.id, i.invoice_number AS documentNumber, i.customer_name AS customerName, i.registration,
          i.job_id AS jobId, i.business_date AS businessDate, i.total_paise - COALESCE((SELECT SUM(p.amount_paise) FROM invoice_payments p
            WHERE p.invoice_id=i.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='INVOICE' AND r.payment_id=p.id AND r.business_date<=?2)),0) AS balancePaise
          FROM invoices i WHERE i.business_date<=?2 AND (?1 IS NULL OR i.shop_id=?1)
        UNION ALL SELECT d.shop_id, d.id, 'Opening due', d.customer_name, d.registration, NULL, d.business_date,
          d.amount_paise - COALESCE((SELECT SUM(p.amount_paise) FROM opening_due_payments p
            WHERE p.due_id=d.id AND p.business_date<=?2 AND NOT EXISTS
              (SELECT 1 FROM payment_reversals r WHERE r.payment_kind='OPENING' AND r.payment_id=p.id AND r.business_date<=?2)),0)
          FROM opening_dues d WHERE d.business_date<=?2 AND (?1 IS NULL OR d.shop_id=?1)
      ) SELECT shopId, id, documentNumber, customerName, registration, jobId, businessDate, balancePaise,
        CASE WHEN documentNumber='Opening due' THEN 'OPENING_DUE' ELSE 'INVOICE' END AS sourceType,
        id AS sourceId
        FROM balances WHERE balancePaise>0 ORDER BY businessDate, customerName LIMIT ?3 OFFSET ?4`).bind(shop, to, pageSize + 1, dueOffset).all(),
      c.env.DB.prepare(`SELECT shop_id AS shopId, kind, SUM(amount_paise) AS amountPaise, COUNT(*) AS count
        FROM cash_expenses WHERE (?1 IS NULL OR shop_id=?1) AND business_date BETWEEN ?2 AND ?3
        GROUP BY shop_id, kind ORDER BY shop_id, kind`).bind(shop, from, to).all(),
      c.env.DB.prepare(`SELECT COUNT(*) AS count, COALESCE(SUM(amount_paise),0) AS washChargesPaise
        FROM wash_orders WHERE (?1 IS NULL OR shop_id=?1) AND business_date BETWEEN ?2 AND ?3 AND stage='DELIVERED'`)
        .bind(shop, from, to).first<{count:number;washChargesPaise:number}>(),
      c.env.DB.prepare(`SELECT cl.shop_id AS shopId, s.name AS shopName, cl.business_date AS businessDate,
        cl.opening_paise AS openingPaise, cl.cash_collected_paise AS cashCollectedPaise,
        cl.expected_paise AS expectedPaise, cl.counted_paise AS countedPaise, (cl.counted_paise - cl.expected_paise) AS variancePaise,
        cl.note, cl.closed_at AS closedAt, u.display_name AS closedByName
        FROM cash_closures cl JOIN shops s ON s.id=cl.shop_id JOIN users_profiles u ON u.id=cl.closed_by
        WHERE (?1 IS NULL OR cl.shop_id=?1) AND cl.business_date BETWEEN ?2 AND ?3
        ORDER BY cl.business_date DESC, cl.shop_id LIMIT ?4 OFFSET ?5`).bind(shop, from, to, pageSize + 1, closureOffset).all(),
    ]);

    const invoiceRows = invoices.results.slice(0, pageSize);
    const collectionRows = collections.results.slice(0, pageSize);
    const dueRows = dues.results.slice(0, pageSize);
    const closureRows = cashClosures.results.slice(0, pageSize);
    const closureVariancePaise = closureRows.reduce((total, row) => total + Number((row as { variancePaise?: number }).variancePaise ?? 0), 0);

    const invoicePaymentNet = new Map<string, number>();
    const collectionByMode = new Map<string, number>();
    const categorized: Record<string, number> = { INVOICE: 0, WASH: 0, OPENING_DUE: 0 };
    for (const row of collectionTotals.results as Array<{kind:string;mode:string;netPaise:number}>) {
      categorized[row.kind] = (categorized[row.kind] ?? 0) + row.netPaise;
      collectionByMode.set(row.mode, (collectionByMode.get(row.mode) ?? 0) + row.netPaise);
      if (row.kind === 'INVOICE') invoicePaymentNet.set(row.mode, (invoicePaymentNet.get(row.mode) ?? 0) + row.netPaise);
    }
    const expenseTotals = (expenses.results as Array<{kind:string;amountPaise:number}>).reduce((acc, row) => {
      acc[row.kind] = (acc[row.kind] ?? 0) + row.amountPaise; return acc;
    }, {} as Record<string, number>);
    return jsonSuccess(c, {
      scope: { shopId: shop, branchNames: branches.results.map(branch => branch.name), from, to, asOf: to,
        generatedAt: new Date().toISOString(),
        readConsistency: 'Summary queries and row previews are read separately; activity recorded during a report load may appear in one before another.' },
      branchComparisons: {
        branches: branchComparisons.results,
        basis: 'All active branches; invoice, collection, outflow, and delivered wash events use the selected business-date range. Customer dues are open repair and opening balances as of the end date. Reversals subtract on their own business date for collections; balances exclude reversed payments through the end date.',
        exclusions: 'Wash balances, non-cash vendor settlements, payroll cash movements, and profit or margin are excluded. Owner pickups are listed separately from expenses.',
      },
      invoicing: {
        invoiceCount: invoiceTotals?.count ?? 0, issuedPaise: invoiceTotals?.invoicedPaise ?? 0, invoices: invoiceRows,
        pagination: { page: invoicePage, pageSize, hasMore: invoices.results.length > pageSize },
      },
      collections: {
        basis: 'Net payment events dated within range; reversals subtract on their own reversal business date.',
        invoiceNetPaise: categorized.INVOICE, washNetPaise: categorized.WASH, openingDueNetPaise: categorized.OPENING_DUE,
        overallNetPaise: (categorized.INVOICE ?? 0) + (categorized.WASH ?? 0) + (categorized.OPENING_DUE ?? 0),
        invoiceByMode: [...invoicePaymentNet.entries()].map(([mode, amountPaise]) => ({ mode, amountPaise })),
        overallByMode: [...collectionByMode.entries()].map(([mode, amountPaise]) => ({ mode, amountPaise })),
        events: collectionRows,
        pagination: { page: collectionPage, pageSize, hasMore: collections.results.length > pageSize },
      },
      customerDues: {
        asOf: to, outstandingPaise: dueTotals?.outstandingPaise ?? 0,
        count: dueTotals?.count ?? 0, items: dueRows,
        pagination: { page: duePage, pageSize, hasMore: dues.results.length > pageSize },
        ageing: {
          basis: 'Calendar days since invoice or opening-balance business date, as of the selected end date; not days past a payment deadline. Wash balances are excluded.',
          age0To30Paise: dueTotals?.age0To30Paise ?? 0,
          age31To60Paise: dueTotals?.age31To60Paise ?? 0,
          age61To90Paise: dueTotals?.age61To90Paise ?? 0,
          ageOver90Paise: dueTotals?.ageOver90Paise ?? 0,
          ageUnknownPaise: dueTotals?.ageUnknownPaise ?? 0,
        },
      },
      outflows: {
        basis: 'Recorded cash_expenses rows dated within range, including cash vendor purchases and settlements written to that table. Owner pickups are shown separately and are not expenses.',
        expensesPaise: expenseTotals.EXPENSE ?? 0, ownerPickupPaise: expenseTotals.OWNER_PICKUP ?? 0,
        entries: expenses.results,
      },
      washOrders: { basis: 'Charges for delivered wash orders whose order business_date is in range; not invoiced revenue.', count: washTotals?.count ?? 0, chargesPaise: washTotals?.washChargesPaise ?? 0 },
      cashClosures: {
        basis: 'Recorded physical cash closure snapshots for the selected dates, not cash currently on hand. Older cash_register_summaries are excluded.',
        rows: closureRows,
        pagination: { page: closurePage, pageSize, hasMore: cashClosures.results.length > pageSize },
      },
      reconciliation: {
        status: 'RECORDED_LEDGER_ONLY',
        asOf: to,
        checks: [
          { key: 'invoice_period', label: 'Repair invoices issued in range', amountPaise: invoiceTotals?.invoicedPaise ?? 0, source: 'invoices.total_paise' },
          { key: 'invoice_collections_period', label: 'Net repair-invoice payment events in range', amountPaise: categorized.INVOICE ?? 0, source: 'invoice_payments and payment_reversals' },
          { key: 'cash_close_variance_loaded', label: 'Loaded cash-close variance', amountPaise: closureVariancePaise, source: 'cash_closures.counted_paise minus expected_paise' },
        ],
        exclusions: 'This is a recorded-source diagnostic, not an accountant reconciliation. It excludes vendor payables and settlements, GST/tax treatment, historical costing, margins, payroll cash, and opening-balance approval.',
      },
      accountantExport: {
        status: 'PREVIEW_ONLY_PENDING_APPROVAL',
        available: false,
        reason: 'Accountant-approved columns, GST treatment, numbering, opening balances and costing rules have not been supplied.',
        loadedPreviewCaps: { invoices: pageSize, collectionEvents: pageSize, customerDues: pageSize },
        sources: ['invoices', 'invoice_payments', 'wash_payments', 'opening_due_payments', 'payment_reversals', 'cash_expenses', 'cash_closures'],
      },
    });
  });
}
