CREATE TABLE followups (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  customer_name TEXT NOT NULL,
  phone_last4 TEXT CHECK (phone_last4 IS NULL OR length(phone_last4) = 4),
  registration TEXT,
  due_date TEXT NOT NULL,
  note TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'DONE')),
  outcome TEXT CHECK (outcome IN ('CONTACTED', 'NO_ANSWER', 'RESCHEDULED', 'DECLINED', 'OTHER')),
  outcome_note TEXT,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  completed_by TEXT REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  completed_at TEXT,
  write_token TEXT
);
CREATE INDEX followups_shop_status_due ON followups(shop_id, status, due_date);
