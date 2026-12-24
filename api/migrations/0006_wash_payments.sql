CREATE TABLE wash_payments (
  id TEXT PRIMARY KEY,
  receipt_id TEXT NOT NULL,
  wash_id TEXT NOT NULL REFERENCES wash_orders(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  reference TEXT NOT NULL DEFAULT '',
  collected_at TEXT NOT NULL,
  collected_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX wash_payments_order ON wash_payments(wash_id);
CREATE INDEX wash_payments_register ON wash_payments(shop_id, business_date);

CREATE TRIGGER wash_payment_guard BEFORE INSERT ON wash_payments
BEGIN
  SELECT RAISE(ABORT, 'WASH_SCOPE_MISMATCH') WHERE NOT EXISTS (
    SELECT 1 FROM wash_orders WHERE id = NEW.wash_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE
    (SELECT is_paid FROM wash_orders WHERE id = NEW.wash_id) = 1 OR
    NEW.amount_paise + COALESCE((SELECT SUM(amount_paise) FROM wash_payments WHERE wash_id = NEW.wash_id), 0)
      > (SELECT amount_paise FROM wash_orders WHERE id = NEW.wash_id);
END;

CREATE TRIGGER wash_payment_settled AFTER INSERT ON wash_payments
BEGIN
  UPDATE wash_orders SET is_paid = 1 WHERE id = NEW.wash_id AND
    (SELECT SUM(amount_paise) FROM wash_payments WHERE wash_id = NEW.wash_id) = amount_paise;
END;
