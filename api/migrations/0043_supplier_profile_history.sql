-- Contact/profile edits keep the supplier identity and all order references intact.
-- The shared updated_at token also serializes profile edits against status changes.
CREATE TABLE supplier_profile_events (
  id TEXT PRIMARY KEY,
  supplier_id TEXT NOT NULL REFERENCES suppliers(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  expected_updated_at TEXT NOT NULL,
  previous_profile_json TEXT NOT NULL,
  profile_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX supplier_profile_events_supplier ON supplier_profile_events(supplier_id, created_at DESC);

CREATE TRIGGER supplier_profile_event_guard BEFORE INSERT ON supplier_profile_events
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM suppliers WHERE id = NEW.supplier_id AND shop_id = NEW.shop_id
      AND updated_at = NEW.expected_updated_at
  );
END;
CREATE TRIGGER supplier_profile_event_apply AFTER INSERT ON supplier_profile_events
BEGIN
  UPDATE suppliers SET
    name = json_extract(NEW.profile_json, '$.name'),
    contact_name = json_extract(NEW.profile_json, '$.contactName'),
    phone = json_extract(NEW.profile_json, '$.phone'),
    email = json_extract(NEW.profile_json, '$.email'),
    notes = json_extract(NEW.profile_json, '$.notes'),
    updated_at = NEW.created_at
  WHERE id = NEW.supplier_id AND shop_id = NEW.shop_id;
END;
CREATE TRIGGER supplier_profile_event_no_update BEFORE UPDATE ON supplier_profile_events
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_PROFILE_APPEND_ONLY'); END;
CREATE TRIGGER supplier_profile_event_no_delete BEFORE DELETE ON supplier_profile_events
BEGIN SELECT RAISE(ABORT, 'SUPPLIER_PROFILE_APPEND_ONLY'); END;
