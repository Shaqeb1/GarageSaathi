ALTER TABLE fleet_accounts ADD COLUMN profile_revision INTEGER NOT NULL DEFAULT 0 CHECK (profile_revision >= 0);
ALTER TABLE fleet_accounts ADD COLUMN profile_write_token TEXT;

CREATE TABLE fleet_profile_events (
  id TEXT PRIMARY KEY,
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  previous_json TEXT NOT NULL,
  updated_json TEXT NOT NULL,
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  UNIQUE(fleet_account_id, revision)
);
CREATE TRIGGER fleet_profile_event_scope BEFORE INSERT ON fleet_profile_events
BEGIN
  SELECT RAISE(ABORT, 'FLEET_PROFILE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM fleet_accounts WHERE id = NEW.fleet_account_id AND shop_id = NEW.shop_id AND profile_revision = NEW.revision
  );
END;
CREATE TRIGGER fleet_profile_event_no_update BEFORE UPDATE ON fleet_profile_events
BEGIN SELECT RAISE(ABORT, 'FLEET_PROFILE_APPEND_ONLY'); END;
CREATE TRIGGER fleet_profile_event_no_delete BEFORE DELETE ON fleet_profile_events
BEGIN SELECT RAISE(ABORT, 'FLEET_PROFILE_APPEND_ONLY'); END;
