CREATE TABLE vehicle_reminders (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  reminder_kind TEXT NOT NULL CHECK (reminder_kind IN ('SERVICE', 'INSURANCE', 'PUC', 'WARRANTY')),
  due_date TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'DONE')),
  completion_note TEXT,
  revision INTEGER NOT NULL DEFAULT 0 CHECK (revision >= 0),
  write_token TEXT,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  completed_by TEXT REFERENCES users_profiles(id),
  completed_at TEXT
);
CREATE INDEX vehicle_reminders_shop_due ON vehicle_reminders(shop_id, status, due_date);
CREATE INDEX vehicle_reminders_vehicle ON vehicle_reminders(vehicle_id, due_date);

CREATE TRIGGER vehicle_reminder_branch_guard BEFORE INSERT ON vehicle_reminders
BEGIN
  SELECT RAISE(ABORT, 'VEHICLE_REMINDER_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM vehicles v JOIN job_cards j ON j.vehicle_id = v.id
      JOIN shops s ON s.id = j.shop_id
    WHERE v.id = NEW.vehicle_id AND j.shop_id = NEW.shop_id AND s.is_active = 1
  );
END;
CREATE TRIGGER vehicle_reminder_no_delete BEFORE DELETE ON vehicle_reminders
BEGIN
  SELECT RAISE(ABORT, 'VEHICLE_REMINDER_APPEND_ONLY');
END;
