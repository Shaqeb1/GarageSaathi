CREATE TABLE payment_reversals (
  id TEXT PRIMARY KEY,
  payment_kind TEXT NOT NULL CHECK (payment_kind IN ('INVOICE', 'WASH', 'OPENING')),
  payment_id TEXT NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (payment_kind, payment_id)
);

CREATE TRIGGER payment_reversal_guard BEFORE INSERT ON payment_reversals
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_SCOPE_MISMATCH') WHERE NOT (
    (NEW.payment_kind = 'INVOICE' AND EXISTS (SELECT 1 FROM invoice_payments WHERE id = NEW.payment_id AND shop_id = NEW.shop_id)) OR
    (NEW.payment_kind = 'WASH' AND EXISTS (SELECT 1 FROM wash_payments WHERE id = NEW.payment_id AND shop_id = NEW.shop_id)) OR
    (NEW.payment_kind = 'OPENING' AND EXISTS (SELECT 1 FROM opening_due_payments WHERE id = NEW.payment_id AND shop_id = NEW.shop_id))
  );
END;

CREATE TRIGGER wash_payment_reversed AFTER INSERT ON payment_reversals
WHEN NEW.payment_kind = 'WASH'
BEGIN
  UPDATE wash_orders SET is_paid = 0 WHERE id = (SELECT wash_id FROM wash_payments WHERE id = NEW.payment_id);
END;

DROP TRIGGER invoice_payment_guard;
CREATE TRIGGER invoice_payment_guard BEFORE INSERT ON invoice_payments
BEGIN
  SELECT RAISE(ABORT, 'INVOICE_SCOPE_MISMATCH') WHERE NOT EXISTS (
    SELECT 1 FROM invoices WHERE id = NEW.invoice_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
  SELECT RAISE(ABORT, 'PAYMENT_OVER_BALANCE') WHERE NEW.amount_paise + COALESCE((
    SELECT SUM(p.amount_paise) FROM invoice_payments p WHERE p.invoice_id = NEW.invoice_id
      AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'INVOICE' AND r.payment_id = p.id)
  ), 0) > (SELECT total_paise FROM invoices WHERE id = NEW.invoice_id);
END;

DROP TRIGGER wash_payment_guard;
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
    NEW.amount_paise + COALESCE((SELECT SUM(p.amount_paise) FROM wash_payments p WHERE p.wash_id = NEW.wash_id
      AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'WASH' AND r.payment_id = p.id)), 0)
      > (SELECT amount_paise FROM wash_orders WHERE id = NEW.wash_id);
END;

DROP TRIGGER wash_payment_settled;
CREATE TRIGGER wash_payment_settled AFTER INSERT ON wash_payments
BEGIN
  UPDATE wash_orders SET is_paid = 1 WHERE id = NEW.wash_id AND
    (SELECT SUM(p.amount_paise) FROM wash_payments p WHERE p.wash_id = NEW.wash_id
      AND NOT EXISTS (SELECT 1 FROM payment_reversals r WHERE r.payment_kind = 'WASH' AND r.payment_id = p.id)) = amount_paise;
END;
