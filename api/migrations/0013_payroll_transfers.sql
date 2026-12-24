CREATE TABLE employee_transfers (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  from_shop_id TEXT NOT NULL REFERENCES shops(id),
  to_shop_id TEXT NOT NULL REFERENCES shops(id),
  transferred_at TEXT NOT NULL,
  transferred_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX employee_transfers_employee ON employee_transfers(employee_id, transferred_at);

ALTER TABLE employee_money_entries ADD COLUMN payment_mode TEXT;
ALTER TABLE employee_money_entries ADD COLUMN reversal_of TEXT REFERENCES employee_money_entries(id);
CREATE UNIQUE INDEX employee_money_reversal ON employee_money_entries(reversal_of) WHERE reversal_of IS NOT NULL;

CREATE TABLE employee_cash_movements (
  id TEXT PRIMARY KEY,
  payroll_entry_id TEXT NOT NULL UNIQUE REFERENCES employee_money_entries(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise != 0),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX employee_cash_register ON employee_cash_movements(shop_id, business_date);
CREATE TRIGGER employee_cash_day_guard BEFORE INSERT ON employee_cash_movements
BEGIN
  SELECT RAISE(ABORT, 'CASH_DAY_CLOSED') WHERE EXISTS (
    SELECT 1 FROM closed_cash_days WHERE shop_id = NEW.shop_id AND business_date = NEW.business_date
  );
END;

CREATE TABLE employee_payslips (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  salary_month TEXT NOT NULL,
  revision INTEGER NOT NULL,
  employee_name TEXT NOT NULL,
  role_title TEXT NOT NULL,
  base_paise INTEGER NOT NULL,
  advances_paise INTEGER NOT NULL,
  salary_payments_paise INTEGER NOT NULL,
  additions_paise INTEGER NOT NULL,
  deductions_paise INTEGER NOT NULL,
  remaining_paise INTEGER NOT NULL,
  issued_at TEXT NOT NULL,
  issued_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (employee_id, salary_month, revision)
);
CREATE INDEX employee_payslips_period ON employee_payslips(employee_id, salary_month, revision);

CREATE TRIGGER employee_attendance_branch_guard BEFORE INSERT ON employee_attendance
WHEN EXISTS (
  SELECT 1 FROM employee_attendance WHERE employee_id = NEW.employee_id
    AND business_date = NEW.business_date AND shop_id != NEW.shop_id
)
BEGIN
  SELECT RAISE(ABORT, 'ATTENDANCE_BRANCH_CONFLICT');
END;
CREATE TABLE employee_pay_term_corrections (
  id TEXT PRIMARY KEY,
  pay_term_id TEXT NOT NULL REFERENCES employee_pay_terms(id),
  previous_paise INTEGER NOT NULL,
  corrected_paise INTEGER NOT NULL CHECK (corrected_paise >= 0),
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX pay_term_corrections_term ON employee_pay_term_corrections(pay_term_id);
CREATE TRIGGER employee_pay_term_correction_guard BEFORE INSERT ON employee_pay_term_corrections
WHEN NEW.previous_paise != COALESCE(
  (SELECT corrected_paise FROM employee_pay_term_corrections WHERE pay_term_id = NEW.pay_term_id ORDER BY rowid DESC LIMIT 1),
  (SELECT monthly_paise FROM employee_pay_terms WHERE id = NEW.pay_term_id)
)
BEGIN
  SELECT RAISE(ABORT, 'PAY_TERMS_STALE');
END;
