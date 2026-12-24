CREATE TABLE opening_dues (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  customer_name TEXT NOT NULL,
  registration TEXT NOT NULL DEFAULT '',
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  business_date TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX opening_dues_shop ON opening_dues(shop_id, business_date);

CREATE TABLE opening_due_payments (
  id TEXT PRIMARY KEY,
  receipt_id TEXT NOT NULL,
  due_id TEXT NOT NULL REFERENCES opening_dues(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  reference TEXT NOT NULL DEFAULT '',
  collected_at TEXT NOT NULL,
  collected_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX opening_due_payments_due ON opening_due_payments(due_id);
CREATE TRIGGER opening_due_payment_guard BEFORE INSERT ON opening_due_payments
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE NOT EXISTS (
    SELECT 1 FROM opening_dues WHERE id = NEW.due_id AND shop_id = NEW.shop_id
      AND amount_paise >= NEW.amount_paise + COALESCE((SELECT SUM(p.amount_paise) FROM opening_due_payments p WHERE p.due_id = NEW.due_id
        AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'OPENING' AND r.payment_id = p.id)), 0)
  );
END;
