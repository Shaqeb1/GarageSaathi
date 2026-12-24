-- Rebuild the append-only roster event table to allow shifts that end after
-- midnight. Existing same-day history is copied without changing its values.
DROP TRIGGER IF EXISTS staff_roster_event_guard;
DROP TRIGGER IF EXISTS staff_roster_no_update;
DROP TRIGGER IF EXISTS staff_roster_no_delete;

CREATE TABLE staff_roster_events_next (
  id TEXT PRIMARY KEY,
  assignment_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 0),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shift_date TEXT NOT NULL CHECK (length(shift_date) = 10),
  starts_at TEXT NOT NULL CHECK (length(starts_at) = 5),
  ends_at TEXT NOT NULL CHECK (length(ends_at) = 5 AND ends_at != starts_at),
  status TEXT NOT NULL CHECK (status IN ('PLANNED', 'CANCELLED')),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  recorded_business_date TEXT,
  UNIQUE (assignment_id, revision)
);

INSERT INTO staff_roster_events_next (
  id, assignment_id, revision, shop_id, employee_id, shift_date, starts_at,
  ends_at, status, note, created_at, created_by, recorded_business_date
)
SELECT id, assignment_id, revision, shop_id, employee_id, shift_date, starts_at,
  ends_at, status, note, created_at, created_by, recorded_business_date
FROM staff_roster_events;

DROP TABLE staff_roster_events;
ALTER TABLE staff_roster_events_next RENAME TO staff_roster_events;
CREATE INDEX staff_roster_by_branch_date ON staff_roster_events(shop_id, shift_date, assignment_id, revision DESC);
CREATE INDEX staff_roster_by_employee_date ON staff_roster_events(employee_id, shift_date, assignment_id, revision DESC);

CREATE TRIGGER staff_roster_event_guard BEFORE INSERT ON staff_roster_events
BEGIN
  SELECT RAISE(ABORT, 'ROSTER_STALE') WHERE NEW.revision !=
    COALESCE((SELECT MAX(revision) FROM staff_roster_events WHERE assignment_id = NEW.assignment_id), 0) + 1;
  SELECT RAISE(ABORT, 'ROSTER_DATE_REQUIRED') WHERE NEW.recorded_business_date IS NULL OR length(NEW.recorded_business_date) != 10;
  SELECT RAISE(ABORT, 'ROSTER_SCOPE') WHERE NEW.revision = 1 AND NOT EXISTS (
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
  SELECT RAISE(ABORT, 'ROSTER_DEPARTED') WHERE NEW.revision > 1 AND NEW.status = 'PLANNED'
    AND NOT EXISTS (SELECT 1 FROM employees WHERE id = NEW.employee_id AND shop_id = NEW.shop_id AND active = 1)
    AND (NEW.shift_date > NEW.recorded_business_date OR EXISTS (
      SELECT 1 FROM staff_roster_events previous WHERE previous.assignment_id = NEW.assignment_id
        AND previous.revision = NEW.revision - 1 AND previous.shift_date > NEW.recorded_business_date
    ));
  SELECT RAISE(ABORT, 'ROSTER_OVERLAP') WHERE NEW.status = 'PLANNED' AND EXISTS (
    SELECT 1 FROM staff_roster_events other WHERE other.employee_id = NEW.employee_id
      AND other.assignment_id != NEW.assignment_id AND other.status = 'PLANNED'
      AND julianday(other.shift_date || ' ' || other.starts_at) <
        julianday(NEW.shift_date || ' ' || NEW.ends_at) + CASE WHEN NEW.ends_at < NEW.starts_at THEN 1 ELSE 0 END
      AND julianday(other.shift_date || ' ' || other.ends_at) + CASE WHEN other.ends_at < other.starts_at THEN 1 ELSE 0 END >
        julianday(NEW.shift_date || ' ' || NEW.starts_at)
      AND other.revision = (SELECT MAX(revision) FROM staff_roster_events WHERE assignment_id = other.assignment_id)
  );
END;

CREATE TRIGGER staff_roster_no_update BEFORE UPDATE ON staff_roster_events
BEGIN SELECT RAISE(ABORT, 'ROSTER_APPEND_ONLY'); END;
CREATE TRIGGER staff_roster_no_delete BEFORE DELETE ON staff_roster_events
BEGIN SELECT RAISE(ABORT, 'ROSTER_APPEND_ONLY'); END;
