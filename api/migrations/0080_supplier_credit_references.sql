-- Document references only: no credit value, payable, tax, payment or stock
-- effect is implied. One supplier document may cover multiple physical returns.
CREATE TABLE supplier_credit_references (
  id TEXT PRIMARY KEY,
  purchase_return_id TEXT NOT NULL REFERENCES purchase_receipt_returns(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  reference TEXT NOT NULL CHECK (length(trim(reference)) BETWEEN 1 AND 120),
  credit_date TEXT NOT NULL CHECK (credit_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(credit_date, '+0 days') IS NOT NULL AND date(credit_date, '+0 days') = credit_date),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX supplier_credit_reference_return ON supplier_credit_references(purchase_return_id, created_at, id);
CREATE TABLE supplier_credit_reference_voids (
  id TEXT PRIMARY KEY,
  reference_id TEXT NOT NULL UNIQUE REFERENCES supplier_credit_references(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER supplier_credit_reference_guard BEFORE INSERT ON supplier_credit_references
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_receipt_returns r WHERE r.id=NEW.purchase_return_id AND r.shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_DUPLICATE') WHERE EXISTS (
    SELECT 1 FROM supplier_credit_references r LEFT JOIN supplier_credit_reference_voids v ON v.reference_id=r.id
    WHERE r.purchase_return_id=NEW.purchase_return_id AND upper(trim(r.reference))=upper(trim(NEW.reference)) AND v.id IS NULL
  );
END;
CREATE TRIGGER supplier_credit_reference_void_guard BEFORE INSERT ON supplier_credit_reference_voids
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_VOID_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM supplier_credit_references r WHERE r.id=NEW.reference_id AND r.shop_id=NEW.shop_id
      AND NOT EXISTS (SELECT 1 FROM supplier_credit_reference_voids v WHERE v.reference_id=r.id)
  );
END;
CREATE TRIGGER supplier_credit_reference_no_update BEFORE UPDATE ON supplier_credit_references
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_credit_reference_no_delete BEFORE DELETE ON supplier_credit_references
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_credit_reference_void_no_update BEFORE UPDATE ON supplier_credit_reference_voids
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_credit_reference_void_no_delete BEFORE DELETE ON supplier_credit_reference_voids
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_REFERENCE_APPEND_ONLY'); END;
