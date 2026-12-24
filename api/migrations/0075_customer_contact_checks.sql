-- A staff-reported check is not provider/OTP verification or consent. Events
-- reference a contact revision rather than copying or hashing the phone number.
CREATE TABLE customer_contact_check_events (
  id TEXT PRIMARY KEY,
  customer_id TEXT NOT NULL REFERENCES customers(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  expected_event_id TEXT NOT NULL DEFAULT '',
  expected_customer_revision INTEGER NOT NULL CHECK(expected_customer_revision >= 0),
  phone_revision INTEGER NOT NULL CHECK(phone_revision > 0),
  action TEXT NOT NULL CHECK(action IN ('CONFIRM','REVOKE')),
  note TEXT NOT NULL CHECK(length(trim(note)) BETWEEN 1 AND 300),
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id),
  recorded_at TEXT NOT NULL
);
CREATE INDEX customer_contact_check_lookup ON customer_contact_check_events(customer_id,shop_id);
CREATE TRIGGER customer_contact_check_guard BEFORE INSERT ON customer_contact_check_events
BEGIN
  SELECT RAISE(ABORT,'CONTACT_CHECK_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM customer_contacts cc JOIN customers c ON c.id=cc.customer_id
    WHERE cc.customer_id=NEW.customer_id AND cc.shop_id=NEW.shop_id
      AND cc.phone_number IS NOT NULL AND length(trim(cc.phone_number))>0
      AND cc.revision=NEW.phone_revision AND c.contact_revision=NEW.expected_customer_revision
  ) OR COALESCE((SELECT id FROM customer_contact_check_events e WHERE e.customer_id=NEW.customer_id
    AND e.shop_id=NEW.shop_id ORDER BY e.rowid DESC LIMIT 1),'') != NEW.expected_event_id;
  SELECT RAISE(ABORT,'CONTACT_CHECK_STATE') WHERE NEW.action='REVOKE' AND NOT EXISTS (
    SELECT 1 FROM customer_contact_check_events e WHERE e.id=NEW.expected_event_id AND e.action='CONFIRM'
      AND e.customer_id=NEW.customer_id AND e.shop_id=NEW.shop_id AND e.phone_revision=NEW.phone_revision
  );
  SELECT RAISE(ABORT,'CONTACT_CHECK_STATE') WHERE NEW.action='CONFIRM' AND EXISTS (
    SELECT 1 FROM customer_contact_check_events e WHERE e.id=NEW.expected_event_id AND e.action='CONFIRM'
      AND e.customer_id=NEW.customer_id AND e.shop_id=NEW.shop_id AND e.phone_revision=NEW.phone_revision
  );
END;
CREATE TRIGGER customer_contact_check_no_update BEFORE UPDATE ON customer_contact_check_events
BEGIN SELECT RAISE(ABORT,'CONTACT_CHECK_APPEND_ONLY'); END;
CREATE TRIGGER customer_contact_check_no_delete BEFORE DELETE ON customer_contact_check_events
BEGIN SELECT RAISE(ABORT,'CONTACT_CHECK_APPEND_ONLY'); END;
