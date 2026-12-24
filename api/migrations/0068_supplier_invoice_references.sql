-- Operational document references only. No payable, tax, stock or payment is
-- created; an invoice may legitimately be referenced by multiple orders.
CREATE TABLE supplier_invoice_references (
  id TEXT PRIMARY KEY,
  purchase_order_id TEXT NOT NULL,
  shop_id TEXT NOT NULL,
  reference TEXT NOT NULL CHECK (length(trim(reference)) BETWEEN 1 AND 120),
  invoice_date TEXT NOT NULL CHECK (invoice_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(invoice_date, '+0 days') IS NOT NULL AND date(invoice_date, '+0 days') = invoice_date),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  FOREIGN KEY (purchase_order_id, shop_id) REFERENCES purchase_orders(id, shop_id)
);
CREATE INDEX supplier_invoice_reference_order ON supplier_invoice_references(purchase_order_id, created_at, id);
CREATE TABLE supplier_invoice_reference_voids (
  id TEXT PRIMARY KEY,
  reference_id TEXT NOT NULL UNIQUE REFERENCES supplier_invoice_references(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER supplier_invoice_reference_guard BEFORE INSERT ON supplier_invoice_references
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_orders WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_DUPLICATE') WHERE EXISTS (
    SELECT 1 FROM supplier_invoice_references r LEFT JOIN supplier_invoice_reference_voids v ON v.reference_id = r.id
    WHERE r.purchase_order_id = NEW.purchase_order_id AND upper(trim(r.reference)) = upper(trim(NEW.reference)) AND v.id IS NULL
  );
END;
CREATE TRIGGER supplier_invoice_reference_void_guard BEFORE INSERT ON supplier_invoice_reference_voids
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_VOID_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM supplier_invoice_references r WHERE r.id = NEW.reference_id AND r.shop_id = NEW.shop_id
      AND NOT EXISTS (SELECT 1 FROM supplier_invoice_reference_voids v WHERE v.reference_id = r.id)
  );
END;
CREATE TRIGGER supplier_invoice_reference_no_update BEFORE UPDATE ON supplier_invoice_references
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_invoice_reference_no_delete BEFORE DELETE ON supplier_invoice_references
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_invoice_reference_void_no_update BEFORE UPDATE ON supplier_invoice_reference_voids
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_invoice_reference_void_no_delete BEFORE DELETE ON supplier_invoice_reference_voids
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_INVOICE_REFERENCE_APPEND_ONLY'); END;
