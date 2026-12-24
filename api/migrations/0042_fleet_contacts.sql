CREATE TABLE fleet_contacts (
  id TEXT PRIMARY KEY,
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  contact_name TEXT NOT NULL CHECK (length(trim(contact_name)) BETWEEN 2 AND 100),
  role_title TEXT NOT NULL DEFAULT '' CHECK (length(role_title) <= 80),
  phone TEXT NOT NULL DEFAULT '' CHECK (length(phone) <= 20),
  can_authorize_work INTEGER NOT NULL DEFAULT 0 CHECK (can_authorize_work IN (0,1)),
  authorization_note TEXT NOT NULL DEFAULT '' CHECK (length(authorization_note) <= 300),
  active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
  revision INTEGER NOT NULL DEFAULT 0 CHECK (revision >= 0),
  write_token TEXT,
  created_at TEXT NOT NULL,
  created_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  CHECK (can_authorize_work = 0 OR length(trim(authorization_note)) > 0)
);
CREATE INDEX fleet_contacts_account ON fleet_contacts(fleet_account_id, contact_name);
CREATE TABLE fleet_contact_history (
  id TEXT PRIMARY KEY,
  contact_id TEXT NOT NULL REFERENCES fleet_contacts(id),
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  action TEXT NOT NULL CHECK (action IN ('CREATE','UPDATE','REVOKE_AUTHORIZATION','DEACTIVATE')),
  revision INTEGER NOT NULL CHECK (revision >= 0),
  snapshot_json TEXT NOT NULL,
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX fleet_contact_history_contact ON fleet_contact_history(contact_id, revision DESC);
CREATE TRIGGER fleet_contact_history_no_update BEFORE UPDATE ON fleet_contact_history
BEGIN SELECT RAISE(ABORT, 'FLEET_CONTACT_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER fleet_contact_history_no_delete BEFORE DELETE ON fleet_contact_history
BEGIN SELECT RAISE(ABORT, 'FLEET_CONTACT_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER fleet_contact_scope_guard BEFORE INSERT ON fleet_contacts
BEGIN
  SELECT RAISE(ABORT, 'FLEET_CONTACT_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM fleet_accounts f WHERE f.id=NEW.fleet_account_id AND f.shop_id=NEW.shop_id
  );
END;
