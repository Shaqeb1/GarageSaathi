-- Employee leave requests are operational records; payroll does not read this table.
CREATE TABLE employee_leave_requests (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  start_date TEXT NOT NULL CHECK (length(start_date) = 10),
  end_date TEXT NOT NULL CHECK (length(end_date) = 10 AND end_date >= start_date),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 500),
  status TEXT NOT NULL CHECK (status IN ('REQUESTED', 'APPROVED', 'REJECTED')),
  revision INTEGER NOT NULL DEFAULT 0 CHECK (revision >= 0),
  decision_note TEXT NOT NULL DEFAULT '' CHECK (length(decision_note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  decided_at TEXT,
  decided_by TEXT REFERENCES users_profiles(id)
);
CREATE INDEX employee_leave_requests_shop_dates ON employee_leave_requests(shop_id, start_date, end_date);
CREATE INDEX employee_leave_requests_employee ON employee_leave_requests(employee_id, created_at DESC);

CREATE TABLE employee_leave_decisions (
  id TEXT PRIMARY KEY,
  leave_request_id TEXT NOT NULL UNIQUE REFERENCES employee_leave_requests(id),
  expected_revision INTEGER NOT NULL CHECK (expected_revision >= 0),
  action TEXT NOT NULL CHECK (action IN ('APPROVED', 'REJECTED')),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE TRIGGER employee_leave_scope_guard BEFORE INSERT ON employee_leave_requests
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_EMPLOYEE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM employees e WHERE e.id = NEW.employee_id AND e.shop_id = NEW.shop_id AND e.active = 1
  );
  SELECT RAISE(ABORT, 'LEAVE_INITIAL_STATE') WHERE NEW.status != 'REQUESTED' OR NEW.revision != 0;
END;

CREATE TRIGGER employee_leave_decision_guard BEFORE INSERT ON employee_leave_decisions
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM employee_leave_requests l WHERE l.id = NEW.leave_request_id
      AND l.status = 'REQUESTED' AND l.revision = NEW.expected_revision
  );
  SELECT RAISE(ABORT, 'LEAVE_OWNER_REQUIRED') WHERE NOT EXISTS (
    SELECT 1 FROM users_profiles u WHERE u.id = NEW.created_by AND u.role = 'OWNER_ADMIN' AND u.is_active = 1
  );
END;

CREATE TRIGGER employee_leave_decision_apply AFTER INSERT ON employee_leave_decisions
BEGIN
  UPDATE employee_leave_requests SET status = NEW.action, revision = revision + 1,
    decision_note = NEW.note, decided_at = NEW.created_at, decided_by = NEW.created_by
  WHERE id = NEW.leave_request_id;
END;

CREATE TRIGGER employee_leave_update_guard BEFORE UPDATE ON employee_leave_requests
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_APPEND_ONLY') WHERE
    NOT EXISTS (SELECT 1 FROM employee_leave_decisions d WHERE d.leave_request_id = OLD.id
      AND d.action = NEW.status AND d.expected_revision = OLD.revision
      AND d.note = NEW.decision_note AND d.created_at = NEW.decided_at AND d.created_by = NEW.decided_by) OR
    NEW.employee_id != OLD.employee_id OR NEW.shop_id != OLD.shop_id OR
    NEW.start_date != OLD.start_date OR NEW.end_date != OLD.end_date OR NEW.reason != OLD.reason OR
    NEW.created_at != OLD.created_at OR NEW.created_by != OLD.created_by OR
    NEW.status != (SELECT d.action FROM employee_leave_decisions d WHERE d.leave_request_id = OLD.id) OR
    NEW.revision != OLD.revision + 1 OR NEW.decision_note != (SELECT d.note FROM employee_leave_decisions d WHERE d.leave_request_id = OLD.id) OR
    NEW.decided_at != (SELECT d.created_at FROM employee_leave_decisions d WHERE d.leave_request_id = OLD.id) OR
    NEW.decided_by != (SELECT d.created_by FROM employee_leave_decisions d WHERE d.leave_request_id = OLD.id);
END;
CREATE TRIGGER employee_leave_no_delete BEFORE DELETE ON employee_leave_requests
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_APPEND_ONLY');
END;
CREATE TRIGGER employee_leave_decision_no_update BEFORE UPDATE ON employee_leave_decisions
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_APPEND_ONLY');
END;
CREATE TRIGGER employee_leave_decision_no_delete BEFORE DELETE ON employee_leave_decisions
BEGIN
  SELECT RAISE(ABORT, 'LEAVE_APPEND_ONLY');
END;
