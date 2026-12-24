CREATE TABLE job_estimate_revisions (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  lines_json TEXT NOT NULL CHECK (json_valid(lines_json)),
  total_paise INTEGER NOT NULL CHECK (total_paise >= 0),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE (job_id, revision)
);
CREATE TABLE job_estimate_decisions (
  id TEXT PRIMARY KEY,
  estimate_id TEXT NOT NULL UNIQUE REFERENCES job_estimate_revisions(id),
  decisions_json TEXT NOT NULL CHECK (json_valid(decisions_json)),
  approved_total_paise INTEGER NOT NULL CHECK (approved_total_paise >= 0),
  customer_name TEXT NOT NULL,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TABLE job_quality_checks (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  checks_json TEXT NOT NULL CHECK (json_valid(checks_json)),
  note TEXT NOT NULL,
  checked_at TEXT NOT NULL,
  checked_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TABLE job_handovers (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL UNIQUE REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  recipient TEXT NOT NULL,
  old_parts_outcome TEXT NOT NULL CHECK (old_parts_outcome IN ('RETURNED', 'DECLINED', 'NOT_APPLICABLE')),
  note TEXT NOT NULL,
  handed_over_at TEXT NOT NULL,
  handed_over_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX estimate_revisions_job ON job_estimate_revisions(job_id, revision);
CREATE INDEX quality_checks_job ON job_quality_checks(job_id, checked_at);

ALTER TABLE invoices ADD COLUMN estimate_revision_id TEXT REFERENCES job_estimate_revisions(id);
CREATE TRIGGER estimate_revision_guard BEFORE INSERT ON job_estimate_revisions
BEGIN
  SELECT RAISE(ABORT, 'ESTIMATE_REVISION_CONFLICT') WHERE NEW.revision !=
    COALESCE((SELECT MAX(revision) FROM job_estimate_revisions WHERE job_id = NEW.job_id), 0) + 1;
  SELECT RAISE(ABORT, 'INVOICE_ALREADY_ISSUED') WHERE EXISTS (SELECT 1 FROM invoices WHERE job_id = NEW.job_id);
END;
CREATE TRIGGER estimate_decision_guard BEFORE INSERT ON job_estimate_decisions
BEGIN
  SELECT RAISE(ABORT, 'ESTIMATE_REVISION_CONFLICT') WHERE NOT EXISTS (
    SELECT 1 FROM job_estimate_revisions e WHERE e.id = NEW.estimate_id AND
      e.revision = (SELECT MAX(revision) FROM job_estimate_revisions WHERE job_id = e.job_id)
      AND NOT EXISTS (SELECT 1 FROM invoices WHERE job_id = e.job_id)
  );
END;
CREATE TRIGGER invoice_estimate_guard BEFORE INSERT ON invoices
WHEN EXISTS (SELECT 1 FROM job_estimate_revisions WHERE job_id = NEW.job_id)
BEGIN
  SELECT RAISE(ABORT, 'ESTIMATE_APPROVAL_REQUIRED') WHERE NOT EXISTS (
    SELECT 1 FROM job_estimate_revisions e JOIN job_estimate_decisions d ON d.estimate_id = e.id
    WHERE e.job_id = NEW.job_id AND e.revision = (SELECT MAX(revision) FROM job_estimate_revisions WHERE job_id = NEW.job_id)
      AND NEW.estimate_revision_id = e.id AND NEW.total_paise = d.approved_total_paise
  );
END;
