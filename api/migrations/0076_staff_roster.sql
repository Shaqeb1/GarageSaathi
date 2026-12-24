-- Planned shifts are operational notes, separate from attendance and payroll.
-- Every correction or cancellation appends a new revision to the assignment.
CREATE TABLE staff_roster_events (
  id TEXT PRIMARY KEY,
  assignment_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 0),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shift_date TEXT NOT NULL CHECK (length(shift_date) = 10),
  starts_at TEXT NOT NULL CHECK (length(starts_at) = 5),
  ends_at TEXT NOT NULL CHECK (length(ends_at) = 5 AND ends_at > starts_at),
  status TEXT NOT NULL CHECK (status IN ('PLANNED', 'CANCELLED')),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (assignment_id, revision)
);
CREATE INDEX staff_roster_by_branch_date ON staff_roster_events(shop_id, shift_date, assignment_id, revision DESC);
CREATE TRIGGER staff_roster_event_guard BEFORE INSERT ON staff_roster_events
BEGIN
  SELECT RAISE(ABORT, 'ROSTER_STALE') WHERE NEW.revision !=
    COALESCE((SELECT MAX(revision) FROM staff_roster_events WHERE assignment_id = NEW.assignment_id), 0) + 1;
  SELECT RAISE(ABORT, 'ROSTER_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM employees WHERE id = NEW.employee_id AND shop_id = NEW.shop_id AND active = 1
  );
  SELECT RAISE(ABORT, 'ROSTER_STALE') WHERE NEW.revision = 1 AND NEW.status != 'PLANNED';
  SELECT RAISE(ABORT, 'ROSTER_STALE') WHERE NEW.revision > 1 AND NOT EXISTS (
    SELECT 1 FROM staff_roster_events previous WHERE previous.assignment_id = NEW.assignment_id
      AND previous.revision = NEW.revision - 1 AND previous.shop_id = NEW.shop_id
      AND previous.employee_id = NEW.employee_id AND previous.status = 'PLANNED'
  );
  SELECT RAISE(ABORT, 'ROSTER_STALE') WHERE NEW.status = 'CANCELLED' AND NOT EXISTS (
    SELECT 1 FROM staff_roster_events previous WHERE previous.assignment_id = NEW.assignment_id
      AND previous.revision = NEW.revision - 1 AND previous.shift_date = NEW.shift_date
      AND previous.starts_at = NEW.starts_at AND previous.ends_at = NEW.ends_at
  );
END;
CREATE TRIGGER staff_roster_no_update BEFORE UPDATE ON staff_roster_events
BEGIN SELECT RAISE(ABORT, 'ROSTER_APPEND_ONLY'); END;
CREATE TRIGGER staff_roster_no_delete BEFORE DELETE ON staff_roster_events
BEGIN SELECT RAISE(ABORT, 'ROSTER_APPEND_ONLY'); END;
