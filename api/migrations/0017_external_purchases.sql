CREATE TABLE external_purchases (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  job_plate TEXT NOT NULL,
  part_name TEXT NOT NULL,
  vendor_name TEXT NOT NULL,
  condition_tag TEXT NOT NULL CHECK (condition_tag IN ('GENUINE_OEM', 'OES_AFTERMARKET', 'USED_SECOND_HAND')),
  buyer_name TEXT NOT NULL,
  cost_paise INTEGER NOT NULL CHECK (cost_paise > 0),
  bill_paise INTEGER NOT NULL CHECK (bill_paise >= 0),
  payment_status TEXT NOT NULL CHECK (payment_status IN ('PAID_CASH', 'PAID_UPI', 'VENDOR_UDHAR')),
  warranty_note TEXT,
  business_date TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX external_purchases_shop ON external_purchases(shop_id, created_at);
CREATE TABLE vendor_settlements (
  id TEXT PRIMARY KEY,
  purchase_id TEXT NOT NULL REFERENCES external_purchases(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  mode TEXT NOT NULL CHECK (mode IN ('CASH', 'UPI')),
  reference TEXT NOT NULL DEFAULT '',
  business_date TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX vendor_settlements_purchase ON vendor_settlements(purchase_id);
CREATE TRIGGER vendor_settlement_guard BEFORE INSERT ON vendor_settlements
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE NOT EXISTS (
    SELECT 1 FROM external_purchases WHERE id = NEW.purchase_id AND shop_id = NEW.shop_id
      AND payment_status = 'VENDOR_UDHAR' AND cost_paise >= NEW.amount_paise +
        COALESCE((SELECT SUM(amount_paise) FROM vendor_settlements WHERE purchase_id = NEW.purchase_id), 0)
  );
END;
