CREATE TABLE job_inspections (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  items_json TEXT NOT NULL CHECK (json_valid(items_json)),
  note TEXT NOT NULL,
  inspected_at TEXT NOT NULL,
  inspected_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_inspections_job ON job_inspections(job_id, inspected_at);
