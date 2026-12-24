CREATE TABLE employees (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  name TEXT NOT NULL,
  role_title TEXT NOT NULL,
  active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
  version INTEGER NOT NULL DEFAULT 0,
  write_token TEXT,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX employees_shop ON employees(shop_id, active, name);

CREATE TABLE employee_tasks (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  employee_id TEXT NOT NULL REFERENCES employees(id),
  description TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('OPEN','COMPLETED')),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  completed_at TEXT,
  completed_business_date TEXT,
  completed_by TEXT REFERENCES users_profiles(id),
  write_token TEXT
);
CREATE INDEX employee_tasks_employee ON employee_tasks(employee_id, status, completed_at);
CREATE INDEX employee_tasks_job ON employee_tasks(job_id, status);
CREATE TRIGGER employee_task_scope_guard BEFORE INSERT ON employee_tasks
BEGIN
  SELECT RAISE(ABORT, 'EMPLOYEE_TASK_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM employees e JOIN job_cards j ON j.shop_id = e.shop_id
    WHERE e.id = NEW.employee_id AND j.id = NEW.job_id AND e.shop_id = NEW.shop_id
      AND e.active = 1 AND j.stage != 'DELIVERED_AND_CLOSED'
  );
END;

CREATE TABLE employee_attendance (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('PRESENT', 'ABSENT', 'HALF_DAY', 'LEAVE', 'WEEKLY_OFF')),
  note TEXT NOT NULL DEFAULT '',
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (employee_id, business_date)
);
CREATE INDEX employee_attendance_date ON employee_attendance(shop_id, business_date);

CREATE TABLE employee_pay_terms (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  monthly_paise INTEGER NOT NULL CHECK (monthly_paise >= 0),
  effective_month TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (employee_id, effective_month)
);
CREATE TABLE employee_money_entries (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  salary_month TEXT NOT NULL,
  business_date TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('ADVANCE','SALARY_PAYMENT','ADJUSTMENT_ADD','ADJUSTMENT_DEDUCT')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  note TEXT NOT NULL,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX employee_money_period ON employee_money_entries(employee_id, salary_month);
CREATE TRIGGER employee_version_guard BEFORE UPDATE ON employees
WHEN NEW.version != OLD.version + 1
BEGIN
  SELECT RAISE(ABORT, 'EMPLOYEE_STALE');
END;
CREATE TRIGGER employee_task_completion_guard BEFORE UPDATE OF status ON employee_tasks
WHEN OLD.status != 'OPEN' OR NEW.status != 'COMPLETED'
BEGIN
  SELECT RAISE(ABORT, 'TASK_STALE');
END;
CREATE TABLE employee_attendance_history (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  status TEXT NOT NULL,
  note TEXT NOT NULL,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id)
);
