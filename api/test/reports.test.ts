import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { beforeAll, describe, expect, it } from 'vitest';
import app from '../src/index.js';
import seedSql from '../seeds/seed.sql?raw';

async function runSeedSql(db: D1Database, sqlText: string) {
  const statements = sqlText
    .split(/\r?\n/)
    .filter(line => !line.trimStart().startsWith('--'))
    .join('\n')
    .split(';')
    .map(statement => statement.trim())
    .filter(Boolean);
  for (const statement of statements) await db.prepare(statement).run();
}

function ownerReport(query: string, actor = 'usr_owner_demo') {
  return app.request(`/api/v1/reports/owner${query}`, {
    headers: { 'x-dev-user-id': actor },
  }, env);
}

async function seedReportRows() {
  // Use a date not present in the seed so this file remains repeatable and does
  // not depend on the current business date or another test's writes.
  const date = '2026-12-08';
  for (let index = 0; index < 12; index += 1) {
    const id = `report_${index}`;
    await env.DB.batch([
      env.DB.prepare('INSERT OR IGNORE INTO customers (id, name, phone_last4, created_at) VALUES (?, ?, ?, ?)')
        .bind(`cust_${id}`, `Report Customer ${index}`, String(index).padStart(4, '0'), `${date}T01:00:00.000Z`),
      env.DB.prepare(`INSERT OR IGNORE INTO vehicles
        (id, customer_id, registration_display, registration_normalized, make_model, segment, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)`)
        .bind(`veh_${id}`, `cust_${id}`, `RP ${index} AA 1000`, `RP${index}AA1000`, 'Report test vehicle', 'HATCHBACK', `${date}T01:00:00.000Z`),
      env.DB.prepare(`INSERT OR IGNORE INTO job_cards
        (id, job_number, shop_id, vehicle_id, customer_id, business_date, stage, complaint_summary,
         promised_at, is_overdue, estimated_total_paise, created_by_user_id, created_at, updated_at)
        VALUES (?, ?, 'shop_1', ?, ?, ?, 'READY_FOR_DELIVERY', 'Report test job', NULL, 0, 10000,
          'usr_owner_demo', ?, ?)`)
        .bind(`job_${id}`, 900 + index, `veh_${id}`, `cust_${id}`, date, `${date}T01:00:00.000Z`, `${date}T01:00:00.000Z`),
      env.DB.prepare(`INSERT OR IGNORE INTO invoices
        (id, job_id, shop_id, invoice_number, shop_name, customer_name, registration, vehicle_name,
         description, total_paise, business_date, issued_at, issued_by)
        VALUES (?, ?, 'shop_1', ?, 'Report Branch', ?, ?, 'Report test vehicle', 'Report test invoice',
          10000, ?, ?, 'usr_owner_demo')`)
        .bind(`inv_${id}`, `job_${id}`, `REPORT-${index}`, `Report Customer ${index}`, `RP ${index} AA 1000`, date, `${date}T02:00:00.000Z`),
      env.DB.prepare(`INSERT OR IGNORE INTO invoice_payments
        (id, receipt_id, invoice_id, shop_id, business_date, mode, amount_paise, reference, collected_at, collected_by)
        VALUES (?, ?, ?, 'shop_1', ?, 'CASH', ?, ?, ?, 'usr_owner_demo')`)
        .bind(`pay_${id}`, `receipt_${id}`, `inv_${id}`, date, index === 0 ? 3000 : 1000, `report-ref-${index}`, `${date}T02:30:00.000Z`),
    ]);
  }

  // The reversal is written before the cash closure because the migration
  // guard correctly treats a closed day as immutable.
  await env.DB.prepare(`INSERT OR IGNORE INTO payment_reversals
    (id, payment_kind, payment_id, shop_id, business_date, reason, created_at, created_by)
    VALUES ('rev_report_0', 'INVOICE', 'pay_report_0', 'shop_1', ?, 'Report correction', ?, 'usr_owner_demo')`)
    .bind(date, `${date}T03:00:00.000Z`).run();

  await env.DB.prepare(`INSERT OR IGNORE INTO cash_closures
    (id, shop_id, business_date, opening_paise, cash_collected_paise, upi_collected_paise,
     bank_collected_paise, expenses_paise, owner_pickup_paise, expected_paise, counted_paise,
     note, closed_at, closed_by)
    VALUES ('close_report_1', 'shop_1', ?, 0, 14000, 0, 0, 0, 0, 14000, 13900,
      'Report test close', ?, 'usr_owner_demo')`)
    .bind(date, `${date}T04:00:00.000Z`).run();
}

describe('owner reports: access, pagination and recorded-source metadata', () => {
  beforeAll(async () => {
    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
    await runSeedSql(env.DB, seedSql);
    await seedReportRows();
  });

  it('requires owner access and rejects invalid date ranges', async () => {
    expect((await ownerReport('?from=2026-12-08&to=2026-12-08', 'usr_mgr_shop1')).status).toBe(403);
    expect((await ownerReport('?from=2026-12-09&to=2026-12-08')).status).toBe(400);
    expect((await ownerReport('?from=not-a-date&to=2026-12-08')).status).toBe(400);
    expect((await ownerReport('?from=2026-12-08&to=2026-12-08&page_size=0')).status).toBe(200);
  });

  it('keeps invoice and collection pagination independent and reports hasMore', async () => {
    const first = await ownerReport(
      '?from=2026-12-08&to=2026-12-08&page_size=10&invoice_page=1&collection_page=1&due_page=1',
    );
    expect(first.status).toBe(200);
    const firstBody = await first.json<{data: {
      invoicing: { invoices: Array<{id: string}>; pagination: {page: number; pageSize: number; hasMore: boolean} };
      collections: { events: Array<{paymentId: string}>; pagination: {page: number; pageSize: number; hasMore: boolean} };
      customerDues: { items: Array<{sourceType: string}>; pagination: {page: number; hasMore: boolean} };
    }}>();
    expect(firstBody.data.invoicing.pagination).toMatchObject({ page: 1, pageSize: 10, hasMore: true });
    expect(firstBody.data.collections.pagination).toMatchObject({ page: 1, pageSize: 10, hasMore: true });
    expect(firstBody.data.invoicing.invoices).toHaveLength(10);
    expect(firstBody.data.collections.events).toHaveLength(10);
    expect(firstBody.data.customerDues.pagination.page).toBe(1);

    const second = await ownerReport(
      '?from=2026-12-08&to=2026-12-08&page_size=10&invoice_page=2&collection_page=2&due_page=2',
    );
    expect(second.status).toBe(200);
    const secondBody = await second.json<{data: {
      invoicing: { invoices: Array<{id: string}>; pagination: {page: number; hasMore: boolean} };
      collections: { events: Array<{paymentId: string}>; pagination: {page: number; hasMore: boolean} };
      customerDues: { items: Array<{sourceType: string}>; pagination: {page: number; hasMore: boolean} };
    }}>();
    expect(secondBody.data.invoicing.pagination).toMatchObject({ page: 2, hasMore: false });
    expect(secondBody.data.collections.pagination).toMatchObject({ page: 2, hasMore: false });
    expect(secondBody.data.invoicing.invoices).toHaveLength(2);
    expect(secondBody.data.collections.events).toHaveLength(3);
    expect(secondBody.data.customerDues.pagination).toMatchObject({ page: 2, hasMore: false });
  });

  it('keeps reversal source links, as-of labels, reconciliation and export policy gates explicit', async () => {
    const response = await ownerReport('?from=2026-12-08&to=2026-12-08&page_size=100');
    expect(response.status).toBe(200);
    const body = await response.json<{data: {
      scope: {asOf: string; from: string; to: string; generatedAt: string; readConsistency: string};
      collections: {events: Array<{reversed: number; sourceId: string; jobId: string; reversalReason: string}>};
      reconciliation: {status: string; asOf: string; checks: Array<{key: string}>; exclusions: string};
      accountantExport: {status: string; available: boolean; sources: string[]; reason: string};
    }}>();
    expect(body.data.scope).toMatchObject({ asOf: '2026-12-08', from: '2026-12-08', to: '2026-12-08' });
    expect(body.data.scope.generatedAt).toMatch(/T/);
    expect(body.data.scope.readConsistency).toContain('read separately');
    expect(body.data.collections.events.find(event => event.reversed === 1)).toMatchObject({
      sourceId: 'inv_report_0', jobId: 'job_report_0', reversalReason: 'Report correction',
    });
    expect(body.data.reconciliation.status).toBe('RECORDED_LEDGER_ONLY');
    expect(body.data.reconciliation.asOf).toBe('2026-12-08');
    expect(body.data.reconciliation.checks.map(check => check.key)).toEqual(
      expect.arrayContaining(['invoice_period', 'invoice_collections_period', 'cash_close_variance_loaded']),
    );
    expect(body.data.reconciliation.exclusions).toContain('GST/tax treatment');
    expect(body.data.accountantExport).toMatchObject({ status: 'PREVIEW_ONLY_PENDING_APPROVAL', available: false });
    expect(body.data.accountantExport.sources).toContain('payment_reversals');
    expect(body.data.accountantExport.reason).toContain('Accountant-approved columns');
  });
});
