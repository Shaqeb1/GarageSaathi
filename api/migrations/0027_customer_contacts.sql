ALTER TABLE customers ADD COLUMN contact_revision INTEGER NOT NULL DEFAULT 0 CHECK (contact_revision >= 0);
ALTER TABLE customers ADD COLUMN contact_write_token TEXT;

-- Full contact numbers are stored only against the branch that collected them.
CREATE TABLE customer_contacts (
  customer_id TEXT NOT NULL REFERENCES customers(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  phone_number TEXT,
  phone_last4 TEXT CHECK (phone_last4 IS NULL OR length(phone_last4) = 4),
  revision INTEGER NOT NULL CHECK (revision > 0),
  updated_by TEXT NOT NULL REFERENCES users_profiles(id),
  updated_at TEXT NOT NULL,
  PRIMARY KEY (customer_id, shop_id)
);
CREATE INDEX customer_contacts_shop ON customer_contacts(shop_id, customer_id);

CREATE TRIGGER customer_contact_scope_insert BEFORE INSERT ON customer_contacts
BEGIN
  SELECT RAISE(ABORT, 'CUSTOMER_CONTACT_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM customers c JOIN job_cards j ON j.customer_id = c.id
    WHERE c.id = NEW.customer_id AND j.shop_id = NEW.shop_id
  );
END;
CREATE TRIGGER customer_contact_scope_update BEFORE UPDATE ON customer_contacts
BEGIN
  SELECT RAISE(ABORT, 'CUSTOMER_CONTACT_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM customers c JOIN job_cards j ON j.customer_id = c.id
    WHERE c.id = NEW.customer_id AND j.shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'CUSTOMER_CONTACT_SCOPE') WHERE NEW.customer_id != OLD.customer_id OR NEW.shop_id != OLD.shop_id;
END;
