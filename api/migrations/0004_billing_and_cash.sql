CREATE TABLE invoices (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL UNIQUE REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  invoice_number TEXT NOT NULL UNIQUE,
  shop_name TEXT NOT NULL,
  customer_name TEXT NOT NULL,
  registration TEXT NOT NULL,
  vehicle_name TEXT NOT NULL,
  description TEXT NOT NULL,
  total_paise INTEGER NOT NULL CHECK (total_paise > 0),
  business_date TEXT NOT NULL,
  issued_at TEXT NOT NULL,
  issued_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE INDEX invoices_shop_date ON invoices(shop_id, business_date);

CREATE TABLE cash_closures (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  opening_paise INTEGER NOT NULL,
  cash_collected_paise INTEGER NOT NULL,
  upi_collected_paise INTEGER NOT NULL,
  bank_collected_paise INTEGER NOT NULL,
  expenses_paise INTEGER NOT NULL,
  owner_pickup_paise INTEGER NOT NULL,
  expected_paise INTEGER NOT NULL,
  counted_paise INTEGER NOT NULL CHECK (counted_paise >= 0),
  note TEXT,
  closed_at TEXT NOT NULL,
  closed_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (shop_id, business_date)
);

CREATE TABLE invoice_payments (
  id TEXT PRIMARY KEY,
  receipt_id TEXT NOT NULL,
  invoice_id TEXT NOT NULL REFERENCES invoices(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  reference TEXT NOT NULL DEFAULT '',
  collected_at TEXT NOT NULL,
  collected_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE INDEX invoice_payments_invoice ON invoice_payments(invoice_id);
CREATE INDEX invoice_payments_register ON invoice_payments(shop_id, business_date);

CREATE TABLE cash_expenses (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('EXPENSE', 'OWNER_PICKUP')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  description TEXT NOT NULL,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE INDEX cash_expenses_register ON cash_expenses(shop_id, business_date);

CREATE VIEW closed_cash_days AS
  SELECT shop_id, business_date FROM cash_closures
  UNION ALL
  SELECT shop_id, business_date FROM cash_register_summaries WHERE closed_at IS NOT NULL;

CREATE TRIGGER invoice_payment_guard BEFORE INSERT ON invoice_payments
BEGIN
  SELECT RAISE(ABORT, 'INVOICE_SCOPE_MISMATCH') WHERE NOT EXISTS (
    SELECT 1 FROM invoices WHERE id = NEW.invoice_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE NEW.amount_paise + COALESCE((
    SELECT SUM(amount_paise) FROM invoice_payments WHERE invoice_id = NEW.invoice_id
  ), 0) > (SELECT total_paise FROM invoices WHERE id = NEW.invoice_id);
END;

CREATE TRIGGER cash_expense_guard BEFORE INSERT ON cash_expenses
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
END;

CREATE TRIGGER cash_closure_guard BEFORE INSERT ON cash_closures
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
END;
