-- These are staff-recorded communication preferences, not proof of legal consent.
CREATE TABLE customer_communication_preferences (
  customer_id TEXT NOT NULL REFERENCES customers(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  phone TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (phone IN ('UNKNOWN', 'PREFERRED', 'OPTED_OUT')),
  sms TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (sms IN ('UNKNOWN', 'PREFERRED', 'OPTED_OUT')),
  whatsapp TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (whatsapp IN ('UNKNOWN', 'PREFERRED', 'OPTED_OUT')),
  revision INTEGER NOT NULL CHECK (revision > 0),
  write_token TEXT NOT NULL,
  updated_by TEXT NOT NULL REFERENCES users_profiles(id),
  updated_at TEXT NOT NULL,
  PRIMARY KEY (customer_id, shop_id)
);
CREATE TRIGGER customer_communication_preference_scope_insert BEFORE INSERT ON customer_communication_preferences
BEGIN
  SELECT RAISE(ABORT, 'CUSTOMER_PREFERENCE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards WHERE customer_id=NEW.customer_id AND shop_id=NEW.shop_id
  );
END;
CREATE TRIGGER customer_communication_preference_scope_update BEFORE UPDATE ON customer_communication_preferences
BEGIN
  SELECT RAISE(ABORT, 'CUSTOMER_PREFERENCE_SCOPE') WHERE NEW.customer_id != OLD.customer_id OR NEW.shop_id != OLD.shop_id
    OR NOT EXISTS (SELECT 1 FROM job_cards WHERE customer_id=NEW.customer_id AND shop_id=NEW.shop_id);
END;
