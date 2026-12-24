-- Counter sales snapshot the charged price and stock identity at issue time.
-- Inventory movements and receipts are posted by the API in the same batch.
CREATE TABLE counter_sales (
  id TEXT PRIMARY KEY,
  sale_number INTEGER NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  customer_name TEXT NOT NULL DEFAULT '',
  total_paise INTEGER NOT NULL CHECK (total_paise > 0),
  business_date TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  voided_at TEXT,
  void_reason TEXT,
  UNIQUE (shop_id, sale_number)
);
CREATE TABLE counter_sale_lines (
  id TEXT PRIMARY KEY,
  sale_id TEXT NOT NULL REFERENCES counter_sales(id),
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  movement_id TEXT NOT NULL UNIQUE,
  sku_snapshot TEXT NOT NULL,
  name_snapshot TEXT NOT NULL,
  unit_snapshot TEXT NOT NULL,
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  returned_milli INTEGER NOT NULL DEFAULT 0 CHECK (returned_milli >= 0 AND returned_milli <= quantity_milli),
  unit_price_paise INTEGER NOT NULL CHECK (unit_price_paise >= 0),
  line_total_paise INTEGER NOT NULL CHECK (line_total_paise >= 0)
);
CREATE INDEX counter_sale_lines_sale ON counter_sale_lines(sale_id);
CREATE TABLE counter_sale_payments (
  id TEXT PRIMARY KEY,
  receipt_id TEXT NOT NULL,
  sale_id TEXT NOT NULL REFERENCES counter_sales(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('CASH','UPI_SHOP_QR','UPI_PERSONAL','BANK_TRANSFER')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  reference TEXT NOT NULL DEFAULT '',
  collected_at TEXT NOT NULL,
  collected_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX counter_sale_payments_sale ON counter_sale_payments(sale_id);
CREATE TABLE counter_sale_payment_reversals (
  id TEXT PRIMARY KEY,
  payment_id TEXT NOT NULL UNIQUE REFERENCES counter_sale_payments(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TABLE counter_sale_returns (
  id TEXT PRIMARY KEY,
  sale_id TEXT NOT NULL REFERENCES counter_sales(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TABLE counter_sale_return_lines (
  id TEXT PRIMARY KEY,
  return_id TEXT NOT NULL REFERENCES counter_sale_returns(id),
  sale_line_id TEXT NOT NULL REFERENCES counter_sale_lines(id),
  movement_id TEXT NOT NULL UNIQUE,
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  refund_paise INTEGER NOT NULL CHECK (refund_paise >= 0)
);
CREATE TRIGGER counter_sale_payment_guard BEFORE INSERT ON counter_sale_payments BEGIN
  SELECT RAISE(ABORT, 'COUNTER_SALE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM counter_sales WHERE id=NEW.sale_id AND shop_id=NEW.shop_id AND voided_at IS NULL);
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id=NEW.shop_id AND business_date=NEW.business_date);
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE NEW.amount_paise + COALESCE((
    SELECT SUM(p.amount_paise) FROM counter_sale_payments p WHERE p.sale_id=NEW.sale_id
      AND NOT EXISTS (SELECT 1 FROM counter_sale_payment_reversals r WHERE r.payment_id=p.id)
  ),0) > (SELECT total_paise FROM counter_sales WHERE id=NEW.sale_id);
END;
CREATE TRIGGER counter_sale_return_guard BEFORE INSERT ON counter_sale_return_lines BEGIN
  SELECT RAISE(ABORT, 'COUNTER_SALE_RETURN_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM counter_sales s JOIN counter_sale_returns r ON r.sale_id=s.id
      JOIN counter_sale_lines l ON l.sale_id=s.id
    WHERE r.id=NEW.return_id AND l.id=NEW.sale_line_id AND s.id=r.sale_id AND s.shop_id=r.shop_id AND s.voided_at IS NULL);
  SELECT RAISE(ABORT, 'COUNTER_SALE_RETURN_STALE') WHERE NEW.quantity_milli + COALESCE((
    SELECT SUM(quantity_milli) FROM counter_sale_return_lines WHERE sale_line_id=NEW.sale_line_id
  ),0) > (SELECT quantity_milli FROM counter_sale_lines WHERE id=NEW.sale_line_id);
END;
CREATE TRIGGER counter_sale_payment_reversal_guard BEFORE INSERT ON counter_sale_payment_reversals BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id=NEW.shop_id AND business_date=NEW.business_date);
  SELECT RAISE(ABORT, 'COUNTER_SALE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM counter_sale_payments WHERE id=NEW.payment_id AND shop_id=NEW.shop_id);
END;
CREATE TRIGGER counter_sale_return_quantity_guard BEFORE UPDATE OF returned_milli ON counter_sale_lines
WHEN NEW.returned_milli < OLD.returned_milli OR NEW.returned_milli > NEW.quantity_milli
BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_RETURN_STALE'); END;
CREATE TRIGGER counter_sale_no_update BEFORE UPDATE ON counter_sales
WHEN NEW.voided_at IS NOT OLD.voided_at OR NEW.void_reason IS NOT OLD.void_reason
BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_no_delete BEFORE DELETE ON counter_sales BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_line_no_update BEFORE UPDATE ON counter_sale_lines
WHEN NEW.returned_milli = OLD.returned_milli
BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_line_no_delete BEFORE DELETE ON counter_sale_lines BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_payment_no_update BEFORE UPDATE ON counter_sale_payments BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_payment_no_delete BEFORE DELETE ON counter_sale_payments BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_return_no_update BEFORE UPDATE ON counter_sale_returns BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
CREATE TRIGGER counter_sale_return_no_delete BEFORE DELETE ON counter_sale_returns BEGIN SELECT RAISE(ABORT, 'COUNTER_SALE_APPEND_ONLY'); END;
