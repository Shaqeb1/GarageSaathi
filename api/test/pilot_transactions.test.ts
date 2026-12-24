import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { beforeAll, expect, it, vi } from 'vitest';
import app from '../src/index.js';
import seedSql from '../seeds/seed.sql?raw';
import { readCashSummary } from '../src/billing.js';

beforeAll(async () => {
  await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
  const sql = seedSql.split('\n').filter(line => !line.trimStart().startsWith('--')).join('\n');
  for (const statement of sql.split(';').map(part => part.trim()).filter(Boolean)) {
    await env.DB.prepare(statement).run();
  }
});

function request(path: string, key: string, body?: unknown, method = 'POST', actor = 'usr_owner_demo') {
  return app.request(path, {
    method: body === undefined ? 'GET' : method,
    headers: { 'x-dev-user-id': actor, 'idempotency-key': key, 'content-type': 'application/json' },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  }, env);
}

it('finds profiles by phone or plate, shows job history and scopes linked callbacks', async () => {
  const base = '/api/v1/';
  async function read(path: string) {
    const res = await request(base + path, 'read', undefined, 'GET', 'usr_mgr_shop1');
    expect(res.status, await res.clone().text()).toBe(200);
    return (await res.json<{data: Record<string, unknown>}>()).data;
  }
  const customer = await read('customers/cust_demo_1?shopId=shop_1');
  expect(customer.customer).toMatchObject({vehicles: [{id: 'veh_demo_1'}]});
  const last4 = (customer.customer as {phoneLast4: string}).phoneLast4;
  expect(last4).toMatch(/^\d{4}$/);
  for (const q of [last4,'mh02dk4281']) {
    expect((await read('customers?shopId=shop_1&q=' + q)).customers)
      .toContainEqual(expect.objectContaining({id:'cust_demo_1'}));
    expect((await read('vehicles?shopId=shop_1&q=' + q)).vehicles)
      .toContainEqual(expect.objectContaining({id:'veh_demo_1', customerId:'cust_demo_1'}));
  }
  expect((await read('vehicles/veh_demo_1?shopId=shop_1')).vehicle).toMatchObject({
    visits: [{jobId:'job_demo_184', complaintSummary:'Front brake noise and vibration'}],
  });
  const body = {shopId:'shop_1', customerId:'cust_demo_1', vehicleId:'veh_demo_1',
    customerName:'Ravi', registration:'MH02 DK 4281', dueDate:'2039-02-15', note:'Check brakes'};
  expect((await request(base + 'followups', 'wrong-vehicle', {...body, vehicleId:'veh_demo_4'})).status).toBe(409);
  expect((await request(base + 'followups', 'wrong-shop', {...body, shopId:'shop_2'})).status).toBe(409);
  expect((await request(base + 'followups', 'linked-call', body)).status).toBe(201);
  expect((await read('followups?shop_id=shop_1')).followups).toContainEqual(expect.objectContaining(body));
});

it('keeps received orders visible for stocking until each receipt is posted', async () => {
  async function save(path: string, key: string, body: unknown) {
    const res = await request('/api/v1/' + path, 'stock-check-' + key, body);
    expect(res.ok, await res.clone().text()).toBe(true);
    return (await res.json<{data: Record<string, string>}>()).data;
  }
  const shopId = 'shop_1';
  const sku = 'STOCK-TEST-1';
  const { id: itemId } = await save('inventory', 'item', {
    shopId, sku, name: 'Gear oil', unit: 'L', openingMilli: 0, minimumMilli: 2000, sellingPaise: 70000,
  });
  const { supplierId } = await save('suppliers', 'supplier', { shopId, name: 'Oil supplier' });
  const { id } = await save('purchase-orders', 'draft', {
    shopId, supplierId, lines: [{ sku, description: 'Gear oil', unit: 'L', quantityMilli: 1250 }],
  });
  const path = 'purchase-orders/' + id;
  const detail = async () => (await (await request('/api/v1/' + path, 'read')).json<{
    data: { purchaseOrder: { lines: {id: string}[], receipts: {id: string}[] } }
  }>()).data.purchaseOrder;
  const list = async (shop: string) => (await (await request('/api/v1/purchase-orders?shop_id=' + shop,
    'read')).json<{data: {purchaseOrders: {id: string}[]}}>()).data.purchaseOrders.find(o => o.id === id);
  expect(await list('shop_2')).toBeUndefined();
  expect(await list(shopId)).toMatchObject({ partNames: 'Gear oil', partCodes: sku, pendingStockCount: 0 });
  await save(path + '/order', 'ordered', {});
  await save(path + '/receipts', 'received', { lines: [{ lineId: (await detail()).lines[0]!.id, quantityMilli: 1250 }] });
  expect(await list(shopId)).toMatchObject({ status: 'RECEIVED', pendingStockCount: 1 });
  await save(path + '/receipts/' + (await detail()).receipts[0]!.id + '/stock', 'posted', { itemId });
  expect(await list(shopId)).toMatchObject({ pendingStockCount: 0 });
});

it('shows reservations, stock with staff and actual usage separately on open repairs', async () => {
  const item = await request('/api/v1/inventory', 'repair-stock-item', {
    shopId: 'shop_1', sku: 'USE-TEST', name: 'Oil', unit: 'L',
    openingMilli: 5500, minimumMilli: 1000, sellingPaise: 60000,
  });
  const itemId = (await item.json<{data: {id: string}}>()).data.id;
  const path = '/api/v1/jobs/job_demo_184/parts';
  for (const [key, route, body] of [
    ['hold', '/reservations', { action: 'RESERVE', quantityMilli: 2000 }],
    ['issue', '/reservations', { action: 'ISSUE', quantityMilli: 1500 }],
    ['fit', '/consumption', { quantityMilli: 1000 }],
    ['return', '', { action: 'RETURN', quantityMilli: 250 }],
  ] as const) {
    const result = await request(path + route, 'stock-test-' + key, {itemId, ...body});
    expect(result.ok, await result.clone().text()).toBe(true);
  }
  const url = '/api/v1/inventory/repair-parts?shop_id=';
  expect((await request(url + 'shop_2', 'read', undefined, 'GET', 'usr_mgr_shop1')).status).toBe(403);
  const response = await request(url + 'shop_1', 'read', undefined, 'GET', 'usr_mgr_shop1');
  expect(response.status, await response.clone().text()).toBe(200);
  const {data} = await response.json<{data: {parts: {itemId: string}[]}}>();
  expect(data.parts.find(row => row.itemId === itemId)).toMatchObject({
    jobId: 'job_demo_184', reservedMilli: 500, unconsumedMilli: 250, consumedMilli: 1000,
  });
});

it('shows owners daily cash entries for the selected shop and business date', async () => {
  vi.setSystemTime(new Date('2039-02-09T05:00:00Z'));
  try {
    const path = '/api/v1/cash/activity?shop_id=shop_1&section=';
    expect((await request(path + 'expenses', 'read', undefined, 'GET', 'usr_mgr_shop1')).status).toBe(403);
    for (const shop of ['shop_1', 'shop_2']) {
      expect((await request('/api/v1/shops/' + shop + '/cash/expenses', 'tea-' + shop,
        { amountPaise: 7500, description: 'Tea', isOwnerPickup: false })).status).toBe(201);
    }
    const expenses = await (await request(path + 'expenses', 'read')).json<{ data: {entries: unknown[]} }>();
    expect(expenses.data.entries).toMatchObject([{ description: 'Tea', shopId: 'shop_1', amountPaise: 7500 }]);
    const wash = await (await request('/api/v1/washes','daily-wash', {
      shopId: 'shop_1', registration: 'QA00 AA 5678', segment: 'SEDAN', packageName: 'Wash',
      assignedWasher: 'Staff', amountPaise: 40000, paymentMode: 'PENDING',
    })).json<{data: {wash: {id: string}}}>();
    expect((await request('/api/v1/washes/' + wash.data.wash.id + '/payments', 'daily-paid',
      { tenders: [{mode: 'CASH', amountPaise: 40000}] })).status).toBe(201);
    const receipts = await (await request(path + 'receipts', 'read')).json<{ data: {entries: unknown[]} }>();
    expect(receipts.data.entries).toMatchObject([{ kind: 'WASH', mode: 'CASH', amountPaise: 40000 }]);
    vi.setSystemTime(new Date('2039-02-10T05:00:00Z'));
    const next = await (await request(path + 'expenses', 'read')).json<{ data: {entries: unknown[]} }>();
    expect(next.data.entries).toEqual([]);
  } finally { vi.useRealTimers(); }
});

it('carries unclosed cash movements forward and rejects a stale closing date', async () => {
  vi.setSystemTime(new Date('2040-01-01T05:00:00Z'));
  try {
    const close = { businessDate: '2040-01-01', countedPaise: 100000 };
    expect((await request('/api/v1/shops/shop_3/cash/close', 'rollover-close', close)).status).toBe(201);
    vi.setSystemTime(new Date('2040-01-02T05:00:00Z'));
    const order = await (await request('/api/v1/washes', 'rollover-order', {
      shopId: 'shop_3', registration: 'QA03 CC 1234', segment: 'SEDAN', packageName: 'Wash',
      assignedWasher: 'Staff', amountPaise: 45000, paymentMode: 'PENDING',
    })).json<{data: {wash: {id: string}}}>();
    expect((await request(`/api/v1/washes/${order.data.wash.id}/payments`, 'rollover-receipt', {
      tenders: [{mode: 'CASH', amountPaise: 45000}],
    })).status).toBe(201);
    vi.setSystemTime(new Date('2040-01-03T05:00:00Z'));
    const summary = await readCashSummary(env.DB, 'shop_3', '2040-01-03');
    expect(summary.openingPaise).toBe(145000);
    expect((await request('/api/v1/shops/shop_3/cash/close', 'rollover-stale', {
      businessDate: '2040-01-02', countedPaise: 145000,
    })).status).toBe(409);
  } finally { vi.useRealTimers(); }
});

it('allocates distinct job numbers and reuses the vehicle across simultaneous check-ins', async () => {
  const payload = {
    shopId: 'shop_1', registration: 'QA00 CK 6012', makeModel: 'Synthetic car',
    customerName: 'Synthetic driver', complaintSummary: 'Scheduled check-in',
  };
  const responses = await Promise.all([1, 2, 3, 4].map(n => request('/api/v1/jobs', 'concurrent-job-' + n, payload)));
  expect(responses.map(response => response.status)).toEqual([201, 201, 201, 201]);
  const jobs = await Promise.all(responses.map(async response => (await response.json<{ data: { job: { jobNumber: number } } }>()).data.job));
  expect(new Set(jobs.map(job => job.jobNumber)).size).toBe(4);
  const rows = await env.DB.prepare(
    "SELECT COUNT(*) AS count FROM vehicles WHERE registration_normalized='QA00CK6012'",
  ).first<{count: number}>();
  expect(rows?.count).toBe(1);
});

it('uses the entered customer for a returning vehicle without changing older jobs', async () => {
  const response = await request('/api/v1/jobs', 'returning-new-customer', {
    shopId: 'shop_1', registration: 'MH02 DK 4281', makeModel: 'Maruti Suzuki Swift',
    customerName: 'New customer', complaintSummary: 'Inspection',
    confirmedDifferentCustomerOwnerId: 'cust_demo_1',
  });
  expect(response.status).toBe(201);
  const created = await response.json<{data: {job: {id: string; customerName: string}}}>();
  expect(created.data.job.customerName).toBe('New customer');
  const original = await (await request('/api/v1/jobs/job_demo_184', 'read')).json<{data: {job: {customerName: string}}}>();
  expect(original.data.job.customerName).toBe('Ravi Mehta (Demo)');
});

it('calculates overdue status from a structured promised time', async () => {
  const response = await request('/api/v1/jobs', 'deadline-job', {
    shopId: 'shop_2', registration: 'QA02 DE 3444', makeModel: 'Test car',
    customerName: 'Customer', complaintSummary: 'Repair', promisedAt: '2001-01-01T12:00:00.000Z',
  });
  expect(response.status).toBe(201);
  const created = await response.json<{data: {job: {id: string}}}>();
  const detail = await (await request(`/api/v1/jobs/${created.data.job.id}`, 'read')).json<{data: {job: {isOverdue: boolean}}}>();
  expect(detail.data.job.isOverdue).toBe(true);
  const overview = await (await request('/api/v1/overview?shop_id=shop_2', 'read')).json<{data: {jobs: Array<{id: string; isOverdue: boolean}>}}>();
  expect(overview.data.jobs.find(job => job.id === created.data.job.id)?.isOverdue).toBe(true);
  expect((await request(`/api/v1/jobs/${created.data.job.id}/stage`, 'deadline-ready', {
    stage: 'READY_FOR_DELIVERY', expectedRevision: 0,
  }, 'PATCH')).status).toBe(200);
  const ready = await (await request(`/api/v1/jobs/${created.data.job.id}`, 'read')).json<{data: {job: {isOverdue: boolean}}}>();
  expect(ready.data.job.isOverdue).toBe(false);
});

it('reverses individual repair and wash payments once and updates the drawer and balances', async () => {
  vi.setSystemTime(new Date('2044-01-02T05:00:00Z'));
  try {
    const job = await (await request('/api/v1/jobs', 'reversal-job', {
      shopId: 'shop_1', registration: 'QA01 RF 2377', makeModel: 'Test car',
      customerName: 'Customer', complaintSummary: 'Repair',
    })).json<{data: {job: {id: string}}}>();
    const jobPath = `/api/v1/jobs/${job.data.job.id}`;
    expect((await request(`${jobPath}/invoice`, 'reversal-invoice', {description: 'Repair', totalPaise: 80000})).status).toBe(201);
    expect((await request(`${jobPath}/payments`, 'reversal-payment', {tenders: [{mode: 'CASH', amountPaise: 80000}]})).status).toBe(201);
    const detail = await (await request(jobPath, 'read')).json<{data: {job: {payments: Array<{id: string}>}}}>();
    const paymentPath = `/api/v1/payments/invoice/${detail.data.job.payments[0]!.id}/reverse`;
    expect((await request(paymentPath, 'reversal-denied', {reason: 'Refund', businessDate: '2044-01-02'}, 'POST', 'usr_mgr_shop1')).status).toBe(403);
    expect((await request(paymentPath, 'reversal-repair', {reason: 'Refund issued', businessDate: '2044-01-02'})).status).toBe(201);
    expect((await request(paymentPath, 'reversal-repair', {reason: 'Refund issued', businessDate: '2044-01-02'})).status).toBe(201);
    expect((await request(paymentPath, 'reversal-repair-again', {reason: 'Refund issued', businessDate: '2044-01-02'})).status).toBe(409);
    const corrected = await (await request(jobPath, 'read')).json<{data: {job: {paidPaise: number}}}>();
    expect(corrected.data.job.paidPaise).toBe(0);
    expect((await request(`${jobPath}/payments`, 'reversal-repay', {tenders: [{mode: 'UPI_SHOP_QR', amountPaise: 80000}]})).status).toBe(201);
    const wash = await (await request('/api/v1/washes', 'reversal-wash', {
      shopId: 'shop_1', registration: 'QA01 RF 2378', segment: 'SEDAN', packageName: 'Wash',
      assignedWasher: 'Staff', amountPaise: 50000, paymentMode: 'PENDING',
    })).json<{data: {wash: {id: string}}}>();
    const washPath = `/api/v1/washes/${wash.data.wash.id}`;
    expect((await request(`${washPath}/payments`, 'reversal-wash-payment', {tenders: [{mode: 'CASH', amountPaise: 50000}]})).status).toBe(201);
    const receipts = await (await request(`${washPath}/payments`, 'read')).json<{data: {payments: Array<{id: string}>}}>();
    expect((await request(`/api/v1/payments/wash/${receipts.data.payments[0]!.id}/reverse`, 'reversal-wash-refund', {reason: 'Refund issued', businessDate: '2044-01-02'})).status).toBe(201);
    const queue = await (await request('/api/v1/washes?shop_id=shop_1', 'read')).json<{data: {washes: Array<{id: string; paidPaise: number; isPaid: boolean}>}}>();
    expect(queue.data.washes.find(item => item.id === wash.data.wash.id)).toMatchObject({paidPaise: 0, isPaid: false});
    expect((await request(`${washPath}/payments`, 'reversal-wash-repay', {tenders: [{mode: 'UPI_SHOP_QR', amountPaise: 50000}]})).status).toBe(201);
    const cash = await readCashSummary(env.DB, 'shop_1', '2044-01-02');
    expect(cash.cashCollectedPaise).toBe(0);
    expect(cash.upiCollectedPaise).toBe(130000);
    expect((await request('/api/v1/shops/shop_1/cash/close', 'reversal-day-close', {
      businessDate: '2044-01-02', countedPaise: 0,
    })).status).toBe(201);
    const refreshed = await (await request(jobPath, 'read')).json<{data: {job: {payments: Array<{id: string; isReversed: number}>}}}>();
    const active = refreshed.data.job.payments.find(payment => !payment.isReversed)!;
    expect((await request(`/api/v1/payments/invoice/${active.id}/reverse`, 'reversal-after-close', {reason: 'Correction', businessDate: '2044-01-02'})).status).toBe(409);
    vi.setSystemTime(new Date('2044-01-03T05:00:00Z'));
    expect((await request(`/api/v1/payments/invoice/${active.id}/reverse`, 'reversal-next-day', {reason: 'Correction', businessDate: '2044-01-03'})).status).toBe(201);
    const next = await readCashSummary(env.DB, 'shop_1', '2044-01-03');
    expect(next.upiCollectedPaise).toBe(-80000);
  } finally { vi.useRealTimers(); }
});

it('records opening dues and collects a partial split receipt exactly once', async () => {
  vi.setSystemTime(new Date('2045-03-01T05:00:00Z'));
  try {
    const body = {shopId: 'shop_2', customerName: 'Opening customer', registration: 'QA02 XX 1001', amountPaise: 100000, note: 'Ledger page 1'};
    expect((await request('/api/v1/opening-dues', 'opening-denied', body, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    const created = await (await request('/api/v1/opening-dues', 'opening-create', body)).json<{data: {id: string}}>();
    const path = `/api/v1/opening-dues/${created.data.id}/payments`;
    const payment = {tenders: [{mode: 'CASH', amountPaise: 20000}, {mode: 'UPI_SHOP_QR', amountPaise: 30000}]};
    expect((await request(path, 'opening-receipt', payment)).status).toBe(201);
    expect((await request(path, 'opening-receipt', payment)).status).toBe(201);
    expect((await request(path, 'opening-overpay', {tenders: [{mode: 'CASH', amountPaise: 50001}]})).status).toBe(409);
    const summary = await readCashSummary(env.DB, 'shop_2', '2045-03-01');
    expect(summary).toMatchObject({cashCollectedPaise: 20000, upiCollectedPaise: 30000, pendingDuesPaise: 50000});
    const dues = await (await request('/api/v1/dues?shop_id=shop_2', 'read')).json<{data: {dues: Array<{id: string; paidPaise: number; isOpening: number}>}}>();
    expect(dues.data.dues.find(item => item.id === created.data.id)).toMatchObject({paidPaise: 50000, isOpening: 1});
    const history = await (await request(path, 'read')).json<{data: {payments: Array<{id: string; mode: string}>}}>();
    const cashPayment = history.data.payments.find(item => item.mode === 'CASH')!;
    expect((await request(`/api/v1/payments/opening/${cashPayment.id}/reverse`, 'opening-reverse', {
      businessDate: '2045-03-01', reason: 'Correct payment',
    })).status).toBe(201);
    const after = await readCashSummary(env.DB, 'shop_2', '2045-03-01');
    expect(after).toMatchObject({cashCollectedPaise: 0, upiCollectedPaise: 30000, pendingDuesPaise: 70000});
  } finally { vi.useRealTimers(); }
});

it('keeps stock movements atomic and hides purchase cost from branch managers', async () => {
  const create = {shopId: 'shop_1', sku: 'PART-TEST', name: 'Test part', brand: '', category: '', rack: 'A1', unit: 'pcs',
    minimumMilli: 1000, sellingPaise: 20000, purchasePaise: 10000, openingMilli: 1000};
  const item = await (await request('/api/v1/inventory', 'stock-create', create)).json<{data: {id: string}}>();
  const manager = await (await request('/api/v1/inventory?shop_id=shop_1', 'read', undefined, 'GET', 'usr_mgr_shop1'))
    .json<{data: {items: Array<{id: string; purchasePricePaise: number | null}>}}>();
  expect(manager.data.items.find(row => row.id === item.data.id)?.purchasePricePaise).toBeNull();
  const transfer = {fromShopId: 'shop_1', toShopId: 'shop_2', sku: 'PART-TEST', quantityMilli: 1000};
  const result = await Promise.all([1, 2].map(n => request('/api/v1/inventory/transfer', `stock-transfer-${n}`, transfer)));
  expect(result.map(response => response.status).sort()).toEqual([201, 409]);
  const rows = await env.DB.prepare('SELECT shop_id, quantity_milli FROM inventory_items WHERE sku = ? ORDER BY shop_id').bind('PART-TEST').all();
  expect(rows.results).toMatchObject([{shop_id: 'shop_1', quantity_milli: 0}, {shop_id: 'shop_2', quantity_milli: 1000}]);
  const availability = await (await request(`/api/v1/inventory/${item.data.id}/availability`, 'read', undefined, 'GET', 'usr_mgr_shop1'))
    .json<{data: {availability: Array<Record<string, unknown>>}}>();
  expect(availability.data.availability).toContainEqual({shopId: 'shop_2', quantity: 1, unit: 'pcs'});
  expect(JSON.stringify(availability)).not.toContain('purchasePricePaise');
});

it('records external purchase cost in the cash drawer and redacts it from managers', async () => {
  vi.setSystemTime(new Date('2046-03-01T05:00:00Z'));
  try {
    const body = {shopId: 'shop_1', jobPlate: 'QA01 XX 2001', partName: 'Brake part', vendorName: 'Vendor',
      buyerName: 'Owner', conditionTag: 'GENUINE_OEM', costPaise: 12000, billPricePaise: 18000, paymentStatus: 'PAID_CASH'};
    expect((await request('/api/v1/external-purchases', 'external-buy', body)).status).toBe(201);
    expect((await request('/api/v1/external-purchases', 'external-buy', body)).status).toBe(201);
    const list = await (await request('/api/v1/external-purchases?shop_id=shop_1', 'read', undefined, 'GET', 'usr_mgr_shop1'))
      .json<{data: {purchases: Array<{costPaise: number | null}>}}>();
    expect(list.data.purchases).toHaveLength(1);
    expect(list.data.purchases[0]?.costPaise).toBeNull();
    const cash = await readCashSummary(env.DB, 'shop_1', '2046-03-01');
    expect(cash.cashExpensesPaise).toBe(12000);
    const credit = await (await request('/api/v1/external-purchases', 'external-credit', {...body, paymentStatus: 'VENDOR_UDHAR'}))
      .json<{data: {id: string}}>();
    const settlementPath = `/api/v1/external-purchases/${credit.data.id}/settlements`;
    expect((await request(settlementPath, 'vendor-partial', {amountPaise: 5000, mode: 'CASH'})).status).toBe(201);
    expect((await request(settlementPath, 'vendor-partial', {amountPaise: 5000, mode: 'CASH'})).status).toBe(201);
    expect((await request(settlementPath, 'vendor-overpay', {amountPaise: 7001, mode: 'UPI'})).status).toBe(409);
    const owner = await (await request('/api/v1/external-purchases?shop_id=shop_1', 'read'))
      .json<{data: {purchases: Array<{id: string; vendorDuePaise: number}>}}>();
    expect(owner.data.purchases.find(item => item.id === credit.data.id)?.vendorDuePaise).toBe(7000);
    expect((await readCashSummary(env.DB, 'shop_1', '2046-03-01')).cashExpensesPaise).toBe(17000);
  } finally { vi.useRealTimers(); }
});

it('persists intake fuel and belongings while preserving unknown legacy checklists', async () => {
  const created = await request('/api/v1/jobs', 'intake-checklist', {
    shopId: 'shop_1', registration: 'QA02 IN 7733', makeModel: 'Test car',
    customerName: 'Customer', complaintSummary: 'Service', fuelLevel: '3/4',
    belongings: ['Jack', 'Toolkit'], assignedStaffName: 'Technician',
  });
  expect(created.status).toBe(201);
  const payload = await created.json<{data: {job: {id: string; fuelLevel: string; belongings: string[]}}}>();
  expect(payload.data.job).toMatchObject({ fuelLevel: '3/4', belongings: ['Jack', 'Toolkit'] });
  const detail = await (await request('/api/v1/jobs/' + payload.data.job.id, 'read')).json<{data: {job: object}}>();
  expect(detail.data.job).toMatchObject({ fuelLevel: '3/4', belongings: ['Jack', 'Toolkit'], assignedStaffName: 'Technician' });
  const legacy = await (await request('/api/v1/jobs/job_demo_181', 'read')).json<{data: {job: object}}>();
  expect(legacy.data.job).toMatchObject({ fuelLevel: null, belongings: null });
});

it('records multiple inspection results with safe retries and branch access', async () => {
  const path = '/api/v1/jobs/job_demo_181/inspections';
  const input = { items: [
    { name: 'Engine oil', result: 'ATTENTION' },
    { name: 'Brake pads', result: 'OK' },
    { name: 'Battery', result: 'NOT_APPLICABLE' },
  ], note: 'Oil leak needs review' };
  expect((await request(path, 'inspection-forbidden', input, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  expect((await request(path, 'inspection-empty', { items: [] })).status).toBe(400);
  expect((await request(path, 'inspection-duplicate', { items: [
    {name: 'Battery', result: 'OK'}, {name: 'battery', result: 'ATTENTION'},
  ] })).status).toBe(400);
  const saved = await Promise.all([1, 2].map(() => request(path, 'inspection-retry', input)));
  expect(saved.map(response => response.status)).toEqual([201, 201]);
  const detail = await (await request('/api/v1/jobs/job_demo_181', 'read')).json<{data: {job: {inspections: Array<{items: unknown[]; note: string}>}}}>();
  expect(detail.data.job.inspections).toHaveLength(1);
  expect(detail.data.job.inspections[0]).toMatchObject({items: input.items, note: input.note});
});

it('scopes employee tasks and attendance and keeps payroll owner-only', async () => {
  // May 1 in India while UTC is still on April 30.
  vi.setSystemTime(new Date('2031-04-30T20:00:00Z'));
  try {
    const employee = {shopId: 'shop_1', name: 'Test technician', roleTitle: 'Mechanic'};
    expect((await request('/api/v1/employees', 'employee-wrong-branch', employee, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    const created = await request('/api/v1/employees', 'employee-create', employee);
    expect(created.status).toBe(201);
    const id = (await created.json<{data: {id: string}}>()).data.id;
    expect((await request('/api/v1/employees', 'employee-create', employee)).status).toBe(201);
    expect((await request('/api/v1/jobs/job_demo_189/tasks', 'task-cross-branch',
      {employeeId: id, description: 'Cross-branch task'})).status).toBe(409);
    const edit = {expectedVersion: 0, name: 'Test technician', roleTitle: 'Senior mechanic', active: true};
    expect((await request('/api/v1/employees/' + id + '/edit', 'employee-edit', edit)).status).toBe(201);
    expect((await request('/api/v1/employees/' + id + '/edit', 'employee-edit', edit)).status).toBe(201);
    expect((await request('/api/v1/employees/' + id + '/edit', 'employee-stale', edit)).status).toBe(409);
    const tasks = '/api/v1/jobs/job_demo_184/tasks';
    const task = await request(tasks, 'task-create', {employeeId: id, description: 'Replace pads'});
    expect(task.status).toBe(201);
    const taskId = (await task.json<{data: {id: string}}>()).data.id;
    const work = '/api/v1/staff/performance?shop_id=shop_1&include_tasks=1&month=';
    const readTasks = async (month: string) => (await (await request(work + month, 'read')).json<{
      data: {tasks: Array<{id: string; status: string; registrationDisplay: string}>}
    }>()).data.tasks;
    expect((await request(work + '2031-05', 'read', undefined, 'GET', 'usr_mgr_shop2')).status).toBe(403);
    expect((await readTasks('2031-04')).find(t => t.id === taskId)).toMatchObject({
      status: 'OPEN', employeeId: id, description: 'Replace pads', registrationDisplay: expect.any(String),
    });
    expect((await request('/api/v1/tasks/' + taskId + '/complete', 'complete-forbidden', {}, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    expect((await request('/api/v1/tasks/' + taskId + '/complete', 'complete-task', {})).status).toBe(201);
    expect((await request('/api/v1/tasks/' + taskId + '/complete', 'complete-task', {})).status).toBe(201);
    expect((await request('/api/v1/tasks/' + taskId + '/complete', 'complete-again', {})).status).toBe(409);
    const performance = await (await request('/api/v1/staff/performance?shop_id=shop_1&month=2031-05', 'read')).json<{data: {employees: Array<{id: string; completedTasks: number}>}}>();
    expect(performance.data.employees.find(item => item.id === id)?.completedTasks).toBe(1);
    expect((await readTasks('2031-04')).some(t => t.id === taskId)).toBe(false);
    expect((await readTasks('2031-05')).find(t => t.id === taskId)?.status).toBe('COMPLETED');
    const attendance = { businessDate: '2031-05-01', status: 'ABSENT', note: '' };
    expect((await request('/api/v1/employees/' + id + '/attendance', 'attendance-1', attendance)).status).toBe(201);
    const daily = '/api/v1/employees?shop_id=shop_1&date=';
    expect((await request(daily + '2031-02-31', 'read')).status).toBe(400);
    expect((await request(daily + '2031-05-01', 'read', undefined, 'GET', 'usr_mgr_shop2')).status).toBe(403);
    const day = await (await request(daily + '2031-05-01', 'read')).json<{data: {employees: Array<{id: string}>}}>();
    expect(day.data.employees.find(e => e.id === id)).toMatchObject({attendanceStatus: 'ABSENT', approvedLeave: 0});
    const leave = await (await request('/api/v1/leave-requests', 'request-leave', {
      shopId: 'shop_1', employeeId: id, startDate: '2031-05-02', endDate: '2031-05-03', reason: 'Travel',
    })).json<{data: {id: string}}>();
    const approval = '/api/v1/leave-requests/' + leave.data.id + '/approve';
    expect((await request(approval, 'denied-leave', {expectedRevision: 0}, 'POST', 'usr_mgr_shop1')).status).toBe(403);
    expect((await request(approval, 'approve-leave', {expectedRevision: 0})).status).toBe(201);
    for (const date of ['2031-05-02', '2031-05-03', '2031-05-04']) {
      const roster = await (await request(daily + date, 'read', undefined, 'GET', 'usr_mgr_shop1'))
        .json<{data: {employees: Array<{id: string}>}}>();
      expect(roster.data.employees.find(e => e.id === id)).toMatchObject({
        attendanceStatus: null, approvedLeave: date === '2031-05-04' ? 0 : 1,
      });
    }
    expect((await request('/api/v1/employees/' + id + '/attendance', 'attendance-2',
      {...attendance, status: 'HALF_DAY', note: 'Corrected after reviewing the shift record.'})).status).toBe(201);
    const auditCount = await env.DB.prepare('SELECT COUNT(*) AS count FROM employee_attendance_history WHERE employee_id = ?')
      .bind(id).first<{count: number}>();
    expect(auditCount?.count).toBe(2);
    expect((await request('/api/v1/employees/' + id + '/pay-terms', 'terms-denied',
      { effectiveMonth: '2031-05', monthlyPaise: 2000000 }, 'POST', 'usr_mgr_shop1')).status).toBe(403);
    expect((await request('/api/v1/employees/' + id + '/pay-terms', 'terms-owner',
      { effectiveMonth: '2031-05', monthlyPaise: 2000000 })).status).toBe(201);
    const payrollEntry = { salaryMonth: '2031-05', kind: 'ADVANCE', amountPaise: 250000, note: 'Advance', paymentMode: 'UPI' };
    expect((await request('/api/v1/employees/' + id + '/payments', 'pay-owner', payrollEntry)).status).toBe(201);
    expect((await request('/api/v1/employees/' + id + '/payments', 'pay-owner', payrollEntry)).status).toBe(201);
    expect((await request('/api/v1/employees/' + id + '/payments', 'salary-payment',
      {salaryMonth: '2031-05', kind: 'SALARY_PAYMENT', amountPaise: 1000000, note: '', paymentMode: 'BANK'})).status).toBe(201);
    expect((await request('/api/v1/employees/' + id + '/payroll?month=2031-05', 'read', undefined, 'POST', 'usr_mgr_shop1')).status).toBe(403);
    const payroll = await (await request('/api/v1/employees/' + id + '/payroll?month=2031-05', 'read')).json<{data: {monthlyPaise: number; advances: number; remainingPaise: number; entries: unknown[]}}>();
    expect(payroll.data).toMatchObject({ monthlyPaise: 2000000, advances: 250000, remainingPaise: 750000 });
    expect(payroll.data.entries).toHaveLength(2);
  } finally { vi.useRealTimers(); }
});

it('preserves branch history and reverses payroll without inventing cash returns', async () => {
  vi.setSystemTime(new Date('2032-02-10T05:00:00Z'));
  try {
    const employee = await (await request('/api/v1/employees', 'transfer-employee',
      {shopId: 'shop_1', name: 'Transfer tester', roleTitle: 'Technician'})).json<{data: {id: string}}>();
    const id = employee.data.id;
    const task = await (await request('/api/v1/jobs/job_demo_184/tasks', 'transfer-task',
      {employeeId: id, description: 'Inspection'})).json<{data: {id: string}}>();
    expect((await request('/api/v1/tasks/' + task.data.id + '/complete', 'transfer-task-complete', {})).status).toBe(201);
    const path = '/api/v1/employees/' + id;
    expect((await request(path + '/attendance', 'transfer-attendance', {businessDate: '2032-02-10', status: 'PRESENT'})).status).toBe(201);
    expect((await request(path + '/pay-terms', 'transfer-salary', {effectiveMonth: '2032-02', monthlyPaise: 100000})).status).toBe(201);
    const cash1 = await (await request(path + '/payments', 'transfer-cash-1',
      {salaryMonth: '2032-02', kind: 'ADVANCE', amountPaise: 10000, paymentMode: 'CASH'})).json<{data: {id: string}}>();
    const cash2 = await (await request(path + '/payments', 'transfer-cash-2',
      {salaryMonth: '2032-02', kind: 'SALARY_PAYMENT', amountPaise: 20000, paymentMode: 'CASH'})).json<{data: {id: string}}>();
    const cashSummary = await (await request('/api/v1/cash?shop_id=shop_1', 'read')).json<{data: Record<string, number>}>();
    expect(cashSummary.data).toMatchObject({cashExpensesPaise: 30000, expectedDrawerPaise: -30000});
    expect((await request(path + '/payslips', 'transfer-slip-1', {salaryMonth: '2032-02'})).status).toBe(201);
    const transfer = { expectedVersion: 0, fromShopId: 'shop_1', toShopId: 'shop_2' };
    expect((await request(path + '/transfer', 'transfer-denied', transfer, 'POST', 'usr_mgr_shop1')).status).toBe(403);
    expect((await request(path + '/transfer', 'transfer-ok', transfer)).status).toBe(201);
    expect((await request(path + '/transfer', 'transfer-ok', transfer)).status).toBe(201);
    expect((await request(path + '/attendance', 'transfer-attendance-other',
      {businessDate: '2032-02-10', status: 'HALF_DAY'}, 'POST', 'usr_mgr_shop2')).status).toBe(409);
    const scopedAttendance = await (await request(path + '/attendance?month=2032-02', 'read', undefined, 'POST', 'usr_mgr_shop2'))
      .json<{data: {attendance: unknown[]}}>();
    expect(scopedAttendance.data.attendance).toHaveLength(0);
    const oldPerformance = await (await request('/api/v1/staff/performance?shop_id=shop_1&month=2032-02', 'read')).json<{data: {employees: Array<{id: string; completedTasks: number}>}}>();
    const newPerformance = await (await request('/api/v1/staff/performance?shop_id=shop_2&month=2032-02', 'read')).json<{data: {employees: Array<{id: string; completedTasks: number}>}}>();
    expect(oldPerformance.data.employees.find(item => item.id === id)?.completedTasks).toBe(1);
    expect(newPerformance.data.employees.find(item => item.id === id)?.completedTasks).toBe(0);
    expect((await request(path + '/pay-terms/correct', 'correct-terms',
      {effectiveMonth: '2032-02', previousPaise: 100000, correctedPaise: 120000, reason: 'Correct rate'})).status).toBe(201);
    expect((await request(path + '/pay-terms/correct', 'stale-terms',
      {effectiveMonth: '2032-02', previousPaise: 100000, correctedPaise: 130000, reason: 'Stale'})).status).toBe(409);
    expect((await request('/api/v1/shops/shop_1/cash/close', 'transfer-close', {businessDate: '2032-02-10', countedPaise: 0})).status).toBe(201);
    expect((await request(path + '/payments', 'transfer-closed-payment', {
      salaryMonth: '2032-02', kind: 'ADVANCE', amountPaise: 5000, paymentMode: 'CASH', payingShopId: 'shop_1',
    })).status).toBe(409);
    const reversal = {reason: 'Cash returned', cashReturned: true, returnShopId: 'shop_1'};
    expect((await request(path + '/payments/' + cash2.data.id + '/reverse', 'reverse-cash', reversal)).status).toBe(409);
    vi.setSystemTime(new Date('2032-02-11T05:00:00Z'));
    expect((await request(path + '/payments/' + cash1.data.id + '/reverse', 'reverse-no-cash', {reason: 'Wrong employee', cashReturned: false})).status).toBe(201);
    expect((await request(path + '/payments/' + cash2.data.id + '/reverse', 'reverse-cash', reversal)).status).toBe(201);
    expect((await request(path + '/payments/' + cash2.data.id + '/reverse', 'reverse-cash', reversal)).status).toBe(201);
    expect((await request(path + '/payments/' + cash2.data.id + '/reverse', 'reverse-again', reversal)).status).toBe(409);
    const next = await (await request('/api/v1/cash?shop_id=shop_1', 'read')).json<{data: Record<string, number>}>();
    expect(next.data).toMatchObject({cashExpensesPaise: -20000, expectedDrawerPaise: 20000});
    expect((await request(path + '/payslips', 'transfer-slip-2', {salaryMonth: '2032-02'})).status).toBe(201);
    const slips = await (await request(path + '/payslips?month=2032-02', 'read')).json<{data: {payslips: Array<{basePaise: number; remainingPaise: number}>}}>();
    expect(slips.data.payslips).toMatchObject([{basePaise: 120000, remainingPaise: 120000}, {basePaise: 100000, remainingPaise: 70000}]);
    expect((await request(path + '/payslips?month=2032-02', 'read', undefined, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  } finally { vi.useRealTimers(); }
});

it('replays overlapping stage submissions and rejects competing revisions', async () => {
  const url = '/api/v1/jobs/job_demo_185/stage';
  const payload = { stage: 'QUALITY_CHECK_AND_WASH', expectedRevision: 0 };
  const replay = await Promise.all([1, 2].map(() => request(url, 'same-stage', payload, 'PATCH')));
  expect(replay.map(result => result.status)).toEqual([200, 200]);
  expect(replay.some(result => result.headers.get('x-idempotent-replay') === 'true')).toBe(true);
  const stages = ['WORK_IN_PROGRESS', 'READY_FOR_DELIVERY'];
  const changed = await Promise.all(stages.map((stage, index) => request(url, 'different-stage-' + index, {
    stage, expectedRevision: 1,
  }, 'PATCH')));
  expect(changed.map(result => result.status).sort()).toEqual([200, 409]);
  const history = await env.DB.prepare(
    "SELECT from_stage FROM job_stage_history WHERE job_id='job_demo_185' AND from_stage='QUALITY_CHECK_AND_WASH'",
  ).all();
  expect(history.results).toHaveLength(1);
});

it('issues one invoice, handles atomic split receipts and closes a drawer across business days', async () => {
  vi.setSystemTime(new Date('2029-07-10T05:00:00.000Z'));
  try {
    const jobPath = '/api/v1/jobs/job_demo_184';
    const invoiceBody = { description: 'Brake repair', totalPaise: 550000 };
    const issued = await Promise.all([1, 2].map(() => request(jobPath + '/invoice', 'issue-brakes', invoiceBody)));
    expect(issued.map(response => response.status)).toEqual([201, 201]);
    expect((await request(jobPath + '/invoice', 'different-issue', invoiceBody)).status).toBe(409);
    expect((await request(jobPath + '/payments', 'wrong-branch', {
      tenders: [{ mode: 'CASH', amountPaise: 1 }],
    }, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    const receipt = { tenders: [
      { mode: 'CASH', amountPaise: 200000 },
      { mode: 'UPI_SHOP_QR', amountPaise: 250000, reference: 'test reference' },
    ] };
    const collected = await Promise.all([1, 2].map(() => request(jobPath + '/payments', 'split-brakes', receipt)));
    expect(collected.map(item => item.status)).toEqual([201, 201]);
    expect((await request(jobPath + '/payments', 'excess-tender', {
      tenders: [{ mode: 'CASH', amountPaise: 1 }, { mode: 'UPI_PERSONAL', amountPaise: 100000 }],
    })).status).toBe(409);

    const cash = '/api/v1/shops/shop_1/cash';
    expect((await request(cash + '/expenses', 'parts-delivery-expense', {
      amountPaise: 1000, description: 'Courier', isOwnerPickup: false,
    })).status).toBe(201);
    const before = await (await request('/api/v1/cash?shop_id=shop_1', 'read')).json<{data: Record<string, number>}>();
    expect(before.data).toMatchObject({ cashCollectedPaise: 200000, upiCollectedPaise: 250000,
      pendingDuesPaise: 100000, expectedDrawerPaise: 199000 });
    const close = { businessDate: '2029-07-10', countedPaise: 198999, note: 'One paise difference' };
    expect((await request(cash + '/close', 'close-first-day', close)).status).toBe(201);
    expect((await request(cash + '/close', 'close-first-day', close)).status).toBe(201);
    expect((await request(cash + '/close', 'other-close', close)).status).toBe(409);
    expect((await request(jobPath + '/payments', 'late-same-day', {
      tenders: [{ mode: 'CASH', amountPaise: 100000 }],
    })).status).toBe(409);
    const snapshot = await env.DB.prepare(
      "SELECT counted_paise, expected_paise FROM cash_closures WHERE shop_id = 'shop_1'",
    ).first();
    expect(snapshot).toMatchObject({ counted_paise: 198999, expected_paise: 199000 });

    // The workshop did not open or count its drawer on July 11.
    vi.setSystemTime(new Date('2029-07-12T05:00:00.000Z'));
    expect((await request(jobPath + '/payments', 'later-udhar', {
      tenders: [{ mode: 'CASH', amountPaise: 100000 }],
    })).status).toBe(201);
    const after = await (await request('/api/v1/cash?shop_id=shop_1', 'read')).json<{data: Record<string, number>}>();
    expect(after.data).toMatchObject({ openingPaise: 198999, cashCollectedPaise: 100000,
      upiCollectedPaise: 0, pendingDuesPaise: 0, expectedDrawerPaise: 298999 });
    const details = await (await request(jobPath, 'read')).json<{data: {job: Record<string, unknown>}}>();
    expect(details.data.job).toMatchObject({ paidPaise: 550000, invoice: { totalPaise: 550000 } });
  } finally {
    vi.useRealTimers();
  }
});

it('counts records outside the visible queue', async () => {
  await env.DB.batch(Array.from({ length: 52 }, (_, index) => env.DB.prepare(
    `INSERT INTO job_cards (id, job_number, shop_id, vehicle_id, customer_id, business_date, stage,
         complaint_summary, created_by_user_id, created_at, updated_at)
       SELECT ?, ?, shop_id, vehicle_id, customer_id, business_date, 'CHECKED_IN',
         complaint_summary, created_by_user_id, created_at, updated_at FROM job_cards WHERE id = 'job_demo_181'`,
  ).bind('pilot-tested-queue-' + index, 1000 + index)));
  const actual = await env.DB.prepare("SELECT COUNT(*) AS count FROM job_cards WHERE stage != 'DELIVERED_AND_CLOSED' AND shop_id = 'shop_1'").first<{count: number}>();
  const overview = await (await request('/api/v1/overview?shop_id=shop_1', 'read')).json<{
    data: { kpis: { openJobsCount: number }; jobs: object[] };
  }>();
  expect(overview.data.jobs).toHaveLength(50);
  expect(overview.data.kpis.openJobsCount).toBe(actual?.count);
});

it('retains estimate decisions and quality and handover records', async () => {
  const path = '/api/v1/jobs/job_demo_186';
  const estimate = { expectedRevision: 0, lines: [
    { type: 'LABOUR', description: 'Brake work', quantity: 2, unitPaise: 25000 },
    { type: 'PART', description: 'Pads', quantity: 1, unitPaise: 40000 },
  ] };
  expect((await request(path + '/estimates', 'estimate-forbidden', estimate, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  const created = await request(path + '/estimates', 'estimate-first', estimate);
  expect(created.status).toBe(201);
  const data = await created.json<{data: {id: string; totalPaise: number}}>();
  expect(data.data.totalPaise).toBe(90000);
  expect((await request(path + '/estimates', 'estimate-stale', estimate)).status).toBe(409);
  expect((await request(path + '/invoice', 'invoice-before-approval', { description: 'Repair', totalPaise: 50000 })).status).toBe(409);
  const decision = { customerName: 'Customer', decisions: ['ACCEPTED', 'DEFERRED'] };
  const decisionPath = path + '/estimates/' + data.data.id + '/decision';
  expect((await request(decisionPath, 'estimate-decision', decision)).status).toBe(201);
  expect((await request(decisionPath, 'estimate-decision', decision)).status).toBe(201);
  expect((await request(path + '/invoice', 'invoice-wrong-amount', { description: 'Repair', totalPaise: 90000 })).status).toBe(409);
  expect((await request(path + '/invoice', 'invoice-approved', { description: 'Repair', totalPaise: 50000 })).status).toBe(201);
  expect((await request(path + '/estimates', 'estimate-after-invoice', { ...estimate, expectedRevision: 1 })).status).toBe(409);
  expect((await request(path + '/quality', 'qc-first', { checks: [{description: 'Brakes tested', passed: true}], note: '' })).status).toBe(201);
  const handover = { recipient: 'Customer', oldPartsOutcome: 'RETURNED', note: '' };
  expect((await request(path + '/handover', 'handover-first', handover)).status).toBe(201);
  expect((await request(path + '/handover', 'handover-first', handover)).status).toBe(201);
  expect((await request(path + '/handover', 'handover-again', handover)).status).toBe(409);
  const details = await (await request(path, 'read')).json<{data: {job: {estimates: unknown[]; qualityChecks: unknown[]; handover: object; invoice: {estimateRevisionId: string}}}}>();
  expect(details.data.job.estimates).toHaveLength(1);
  expect(details.data.job.invoice.estimateRevisionId).toBe(data.data.id);
  expect(details.data.job.qualityChecks).toHaveLength(1);
  expect(details.data.job.handover).toMatchObject({ recipient: 'Customer', oldPartsOutcome: 'RETURNED' });
});

it('preserves previous estimate decisions after a new revision', async () => {
  const path = '/api/v1/jobs/job_demo_181';
  const lines = [{ type: 'SERVICE', description: 'Inspection', quantity: 1, unitPaise: 30000 }];
  const first = await (await request(path + '/estimates', 'revision-one', { expectedRevision: 0, lines }))
    .json<{data: {id: string}}>();
  expect((await request(path + '/estimates/' + first.data.id + '/decision', 'first-decision',
    { customerName: 'Customer', decisions: ['DECLINED'] })).status).toBe(201);
  expect((await request(path + '/estimates', 'revision-two', { expectedRevision: 1, lines })).status).toBe(201);
  expect((await request(path + '/estimates/' + first.data.id + '/decision', 'old-decision',
    { customerName: 'Customer', decisions: ['ACCEPTED'] })).status).toBe(409);
  const detail = await (await request(path, 'read')).json<{data: {job: {estimates: Array<{revision: number; decisions: string[] | null}>}}}>();
  expect(detail.data.job.estimates.map(item => item.revision)).toEqual([2, 1]);
  expect(detail.data.job.estimates[1]?.decisions).toEqual(['DECLINED']);
});

it('prices segment catalog lines with explicit override and discount reasons', async () => {
  const price = { name: 'Full service', type: 'SERVICE', segment: 'COMPACT_SUV', unitPaise: 50000 };
  expect((await request('/api/v1/pricing', 'catalog-forbidden', price, 'POST', 'usr_mgr_shop1')).status).toBe(403);
  const created = await request('/api/v1/pricing', 'catalog-service', price);
  expect(created.status).toBe(201);
  const item = await created.json<{data: {id: string}}>();
  expect((await request('/api/v1/pricing', 'catalog-service', price)).status).toBe(201);
  const listing = await (await request('/api/v1/pricing?segment=COMPACT_SUV', 'read')).json<{data: {prices: Array<{id: string}>}}>();
  expect(listing.data.prices.filter(row => row.id === item.data.id)).toHaveLength(1);
  const path = '/api/v1/jobs/job_demo_185/estimates';
  const line = { type: 'SERVICE', description: 'Full service', quantity: 2, unitPaise: 45000, catalogId: item.data.id, discountPaise: 10000 };
  expect((await request(path, 'missing-reasons', {expectedRevision: 0, lines: [line]})).status).toBe(400);
  const estimate = await request(path, 'with-reasons', {expectedRevision: 0, lines: [{...line, overrideReason: 'Customer quote', discountReason: 'Loyalty'}]});
  expect(estimate.status).toBe(201);
  const saved = await estimate.json<{data: {id: string; totalPaise: number}}>();
  expect(saved.data.totalPaise).toBe(80000);
  const approved = await request(path + '/' + saved.data.id + '/decision', 'discount-approval',
    { customerName: 'Customer', decisions: ['ACCEPTED'] });
  expect((await approved.json<{data: {approvedTotalPaise: number}}>()).data.approvedTotalPaise).toBe(80000);
  const changePath = '/api/v1/pricing/' + item.data.id + '/change';
  const edit = { action: 'edit', expectedVersion: 0, name: 'Updated service', unitPaise: 65000 };
  expect((await request(changePath, 'price-edit-denied', edit, 'POST', 'usr_mgr_shop1')).status).toBe(403);
  const edits = await Promise.all([1, 2].map(() => request(changePath, 'price-edit', edit)));
  expect(edits.map(response => response.status)).toEqual([201, 201]);
  expect((await request(changePath, 'price-stale', edit)).status).toBe(409);
  const history = await (await request('/api/v1/jobs/job_demo_185', 'read')).json<{data: {job: {estimates: Array<{lines: Array<{catalogPricePaise: number; unitPaise: number}>; approvedTotalPaise: number}>}}}>();
  expect(history.data.job.estimates[0]).toMatchObject({approvedTotalPaise: 80000,
    lines: [{catalogPricePaise: 50000, unitPaise: 45000}]});
  expect((await request(changePath, 'price-retire', {action: 'retire', expectedVersion: 1})).status).toBe(201);
  expect((await request(changePath, 'price-retire', {action: 'retire', expectedVersion: 1})).status).toBe(201);
  const current = await (await request('/api/v1/pricing?segment=COMPACT_SUV', 'read')).json<{data: {prices: Array<{id: string}>}}>();
  expect(current.data.prices.some(row => row.id === item.data.id)).toBe(false);
  const jobPath = '/api/v1/jobs/job_demo_185/estimates';
  expect((await request(jobPath, 'retired-price', {expectedRevision: 1, lines: [{...line, overrideReason: 'Quote', discountReason: 'Loyalty'}]})).status).toBe(400);
});

it('requires the latest passing quality check and a handover before delivery', async () => {
  const path = '/api/v1/jobs/job_demo_191';
  const stage = { stage: 'DELIVERED_AND_CLOSED', expectedRevision: 0 };
  expect((await request(path + '/stage', 'delivery-no-check', stage, 'PATCH')).status).toBe(409);
  expect((await request(path + '/quality', 'quality-failed', {checks: [{description: 'Road test', passed: false}]})).status).toBe(201);
  expect((await request(path + '/stage', 'delivery-failed-check', stage, 'PATCH')).status).toBe(409);
  expect((await request(path + '/quality', 'quality-passed', {checks: [{description: 'Road test', passed: true}]})).status).toBe(201);
  expect((await request(path + '/stage', 'delivery-no-handover', stage, 'PATCH')).status).toBe(409);
  expect((await request(path + '/handover', 'delivery-handover', {recipient: 'Customer', oldPartsOutcome: 'RETURNED'})).status).toBe(201);
  expect((await request(path + '/quality', 'quality-later-failure', {checks: [{description: 'Final inspection', passed: false}]})).status).toBe(201);
  expect((await request(path + '/stage', 'delivery-latest-failed', stage, 'PATCH')).status).toBe(409);
  expect((await request(path + '/quality', 'quality-final-passed', {checks: [{description: 'Final inspection', passed: true}]})).status).toBe(201);
  expect((await request(path + '/stage', 'delivery-done', stage, 'PATCH')).status).toBe(200);
  expect((await request(path + '/stage', 'delivery-done', stage, 'PATCH')).status).toBe(200);
});

it('creates scoped wash orders once and advances only the expected stage', async () => {
  const existing = await env.DB.prepare(
    "SELECT segment, assigned_washer, payment_mode, is_paid FROM wash_orders WHERE id = 'wash_demo_29'",
  ).first();
  expect(existing).toMatchObject({ segment: 'HATCHBACK', assigned_washer: 'Unassigned', payment_mode: 'PENDING', is_paid: 0 });
  const input = {
    shopId: 'shop_1', registration: 'QA01 AA 8345', segment: 'SEDAN',
    packageName: 'Full wash', assignedWasher: 'Staff', amountPaise: 80000, paymentMode: 'CASH',
  };
  const created = await Promise.all([1, 2].map(() => request('/api/v1/washes', 'wash-create-same', input)));
  expect(created.map(response => response.status)).toEqual([201, 201]);
  const first = await created[0]!.json<{data: {wash: {id: string; isPaid: boolean; stageIndex: number}}}>();
  expect(first.data.wash).toMatchObject({ isPaid: false, stageIndex: 0 });
  const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM wash_orders WHERE registration_normalized = 'QA01AA8345'").first<{count: number}>();
  expect(count?.count).toBe(1);
  expect((await request('/api/v1/washes', 'wrong-wash-branch', input, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  const path = '/api/v1/washes/' + first.data.wash.id + '/advance';
  const assignmentPath = '/api/v1/washes/' + first.data.wash.id + '/assignment';
  const assignment = { assignedWasher: 'Asha', expectedWasher: 'Staff' };
  expect((await request(assignmentPath, 'wash-assignment', assignment)).status).toBe(201);
  expect((await request(assignmentPath, 'wash-assignment', assignment)).status).toBe(201);
  expect((await request(assignmentPath, 'wash-assignment-stale', assignment)).status).toBe(409);
  expect((await request(assignmentPath, 'wash-assignment-forbidden',
    { assignedWasher: 'Other', expectedWasher: 'Asha' }, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  const concurrent = await Promise.all([1, 2].map(n => request(path, 'advance-wash-' + n, { expectedStageIndex: 0 })));
  expect(concurrent.map(response => response.status).sort()).toEqual([201, 409]);
  const winner = concurrent[0]!.status === 201 ? 'advance-wash-1' : 'advance-wash-2';
  expect((await request(path, winner, { expectedStageIndex: 0 })).status).toBe(201);
  expect((await request(path, 'wrong-wash-update', { expectedStageIndex: 1 }, 'POST', 'usr_mgr_shop2')).status).toBe(403);
  expect((await request(path, 'wash-ready', { expectedStageIndex: 1 })).status).toBe(201);
  expect((await request(path, 'wash-delivered', { expectedStageIndex: 2 })).status).toBe(201);
  const listed = await (await request('/api/v1/washes?shop_id=shop_1', 'read')).json<{data: {washes: {id: string}[]}}>();
  expect(listed.data.washes.some(item => item.id === first.data.wash.id)).toBe(true);
  const history = await (await request('/api/v1/washes/history?shop_id=shop_1', 'read')).json<{data: {washes: {id: string}[]}}>();
  expect(history.data.washes.some(item => item.id === first.data.wash.id)).toBe(true);
  expect((await request('/api/v1/washes/history?shop_id=shop_1', 'read', undefined, 'POST', 'usr_mgr_shop2')).status).toBe(403);
});

it('includes split wash receipts in cash close and rejects duplicate or late collections', async () => {
  vi.setSystemTime(new Date('2030-03-03T05:00:00.000Z'));
  try {
    const input = { shopId: 'shop_3', registration: 'QA03 BB 1199', segment: 'SEDAN',
      packageName: 'Wash', assignedWasher: 'Staff', amountPaise: 50000, paymentMode: 'PENDING' };
    const order = await (await request('/api/v1/washes', 'ledger-wash', input)).json<{data: {wash: {id: string}}}>();
    const path = '/api/v1/washes/' + order.data.wash.id + '/payments';
    const split = { tenders: [{ mode: 'CASH', amountPaise: 20000 }, { mode: 'UPI_SHOP_QR', amountPaise: 20000, reference: 'upi-1' }] };
    expect((await request(path, 'wrong-branch-receipt', split, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    const results = await Promise.all([1, 2].map(() => request(path, 'wash-split', split)));
    expect(results.map(response => response.status)).toEqual([201, 201]);
    expect((await request('/api/v1/washes/' + order.data.wash.id + '/payments', 'read', undefined, 'POST', 'usr_mgr_shop2')).status).toBe(403);
    const receipts = await (await request('/api/v1/washes/' + order.data.wash.id + '/payments', 'read')).json<{data: {payments: Array<{reference: string}>}}>();
    expect(receipts.data.payments).toHaveLength(2);
    expect(receipts.data.payments.some(payment => payment.reference === 'upi-1')).toBe(true);
    expect((await request(path, 'wash-overpay', { tenders: [{mode: 'CASH', amountPaise: 10001}] })).status).toBe(409);
    expect((await request(path, 'wash-overpay-split', { tenders: [
      {mode: 'CASH', amountPaise: 5000}, {mode: 'UPI_SHOP_QR', amountPaise: 5001},
    ] })).status).toBe(409);
    const receiptCount = await env.DB.prepare('SELECT COUNT(*) AS count FROM wash_payments WHERE wash_id = ?')
      .bind(order.data.wash.id).first<{count: number}>();
    expect(receiptCount?.count).toBe(2);
    const cash = await (await request('/api/v1/cash?shop_id=shop_3', 'read')).json<{data: Record<string, number>}>();
    expect(cash.data).toMatchObject({ cashCollectedPaise: 20000, upiCollectedPaise: 20000, expectedDrawerPaise: 20000 });
    expect((await request('/api/v1/shops/shop_3/cash/close', 'wash-close', { businessDate: '2030-03-03', countedPaise: 20000 })).status).toBe(201);
    const close = await env.DB.prepare("SELECT cash_collected_paise, upi_collected_paise FROM cash_closures WHERE shop_id = 'shop_3' AND business_date = '2030-03-03'").first();
    expect(close).toMatchObject({ cash_collected_paise: 20000, upi_collected_paise: 20000 });
    expect((await request(path, 'wash-late', { tenders: [{mode: 'CASH', amountPaise: 10000}] })).status).toBe(409);
    vi.setSystemTime(new Date('2030-03-04T05:00:00.000Z'));
    expect((await request(path, 'wash-final', { tenders: [{mode: 'UPI_PERSONAL', amountPaise: 10000}] })).status).toBe(201);
    const final = await env.DB.prepare('SELECT is_paid FROM wash_orders WHERE id = ?').bind(order.data.wash.id).first();
    expect(final?.is_paid).toBe(1);
    const next = await (await request('/api/v1/cash?shop_id=shop_3', 'read')).json<{data: Record<string, number>}>();
    expect(next.data).toMatchObject({ openingPaise: 20000, upiCollectedPaise: 10000, expectedDrawerPaise: 20000 });
  } finally {
    vi.useRealTimers();
  }
});
