-- New roster events record the server business date used to distinguish
-- historical corrections from new/future plans for departed staff.
ALTER TABLE staff_roster_events ADD COLUMN recorded_business_date TEXT;

DROP TRIGGER staff_roster_event_guard;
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
  -- A departed/inactive employee may have historical plans corrected, but a
  -- correction may neither move an old plan into the future nor reschedule a
  -- future plan. Cancelling an existing plan is always permitted.
  SELECT RAISE(ABORT, 'ROSTER_DEPARTED') WHERE NEW.revision > 1 AND NEW.status = 'PLANNED'
    AND NOT EXISTS (SELECT 1 FROM employees WHERE id = NEW.employee_id AND shop_id = NEW.shop_id AND active = 1)
    AND (NEW.shift_date > NEW.recorded_business_date OR EXISTS (
      SELECT 1 FROM staff_roster_events previous WHERE previous.assignment_id = NEW.assignment_id
        AND previous.revision = NEW.revision - 1 AND previous.shift_date > NEW.recorded_business_date
    ));
  SELECT RAISE(ABORT, 'ROSTER_OVERLAP') WHERE NEW.status = 'PLANNED' AND EXISTS (
    SELECT 1 FROM staff_roster_events other WHERE other.employee_id = NEW.employee_id
      AND other.assignment_id != NEW.assignment_id AND other.status = 'PLANNED'
      AND other.shift_date = NEW.shift_date AND other.starts_at < NEW.ends_at AND other.ends_at > NEW.starts_at
      AND other.revision = (SELECT MAX(revision) FROM staff_roster_events WHERE assignment_id = other.assignment_id)
  );
END;
