-- Manual fleet notes only. These records document what staff entered; they do
-- not assign invoice liability, create statements/ageing, or post accounting.
CREATE TABLE fleet_account_manual_notes (
  id TEXT PRIMARY KEY,
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  category TEXT NOT NULL CHECK (category IN ('COMMERCIAL_TERMS','INVOICE_RESPONSIBILITY')),
  action TEXT NOT NULL CHECK (action IN ('RECORD','VOID')),
  reverses_id TEXT REFERENCES fleet_account_manual_notes(id),
  note TEXT NOT NULL CHECK(length(trim(note)) BETWEEN 1 AND 1000),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX fleet_manual_notes_history ON fleet_account_manual_notes(fleet_account_id,created_at DESC,id DESC);
CREATE UNIQUE INDEX fleet_manual_note_void_once ON fleet_account_manual_notes(reverses_id)
  WHERE action='VOID' AND reverses_id IS NOT NULL;
CREATE TRIGGER fleet_manual_note_scope_guard BEFORE INSERT ON fleet_account_manual_notes
BEGIN
  SELECT RAISE(ABORT,'FLEET_MANUAL_NOTE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM fleet_accounts WHERE id=NEW.fleet_account_id AND shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT,'FLEET_MANUAL_NOTE_VOID_SCOPE') WHERE NEW.action='VOID' AND NOT EXISTS (
    SELECT 1 FROM fleet_account_manual_notes prior
    WHERE prior.id=NEW.reverses_id AND prior.fleet_account_id=NEW.fleet_account_id
      AND prior.shop_id=NEW.shop_id AND prior.action='RECORD'
      AND NOT EXISTS (SELECT 1 FROM fleet_account_manual_notes existing WHERE existing.reverses_id=prior.id)
  );
END;
CREATE TRIGGER fleet_manual_note_no_update BEFORE UPDATE ON fleet_account_manual_notes
BEGIN SELECT RAISE(ABORT,'FLEET_MANUAL_NOTE_APPEND_ONLY'); END;
CREATE TRIGGER fleet_manual_note_no_delete BEFORE DELETE ON fleet_account_manual_notes
BEGIN SELECT RAISE(ABORT,'FLEET_MANUAL_NOTE_APPEND_ONLY'); END;
