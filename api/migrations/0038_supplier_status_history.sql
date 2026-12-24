-- Supplier activation changes are append-only and compare against the version
-- displayed to the user, so two staff actions cannot silently overwrite each other.
CREATE TABLE supplier_status_events (
  id TEXT PRIMARY KEY,
  supplier_id TEXT NOT NULL,
  shop_id TEXT NOT NULL,
  expected_updated_at TEXT NOT NULL,
  is_active INTEGER NOT NULL CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  FOREIGN KEY (supplier_id) REFERENCES suppliers(id),
  FOREIGN KEY (shop_id) REFERENCES shops(id)
);
CREATE INDEX supplier_status_events_supplier ON supplier_status_events(supplier_id, created_at);

CREATE TRIGGER supplier_status_event_guard BEFORE INSERT ON supplier_status_events
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM suppliers WHERE id = NEW.supplier_id AND shop_id = NEW.shop_id
      AND updated_at = NEW.expected_updated_at AND is_active != NEW.is_active
  );
END;
CREATE TRIGGER supplier_status_event_apply AFTER INSERT ON supplier_status_events
BEGIN
  UPDATE suppliers SET is_active = NEW.is_active, updated_at = NEW.created_at
  WHERE id = NEW.supplier_id AND shop_id = NEW.shop_id;
END;
CREATE TRIGGER supplier_status_event_no_update BEFORE UPDATE ON supplier_status_events
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_STATUS_APPEND_ONLY'); END;
CREATE TRIGGER supplier_status_event_no_delete BEFORE DELETE ON supplier_status_events
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_STATUS_APPEND_ONLY'); END;
