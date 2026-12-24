CREATE TABLE pricing_catalog (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  type TEXT NOT NULL CHECK (type IN ('LABOUR', 'SERVICE')),
  segment TEXT NOT NULL CHECK (segment IN ('TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY')),
  unit_paise INTEGER NOT NULL CHECK (unit_paise >= 0),
  active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX pricing_catalog_segment ON pricing_catalog(segment, active, name);

CREATE TRIGGER job_delivery_guard BEFORE UPDATE OF stage ON job_cards
WHEN NEW.stage = 'DELIVERED_AND_CLOSED' AND OLD.stage != 'DELIVERED_AND_CLOSED'
BEGIN
  SELECT RAISE(ABORT, 'DELIVERY_QUALITY_REQUIRED') WHERE NOT EXISTS (
    SELECT 1 FROM job_quality_checks q WHERE q.id = (
      SELECT id FROM job_quality_checks WHERE job_id = NEW.id ORDER BY rowid DESC LIMIT 1
    ) AND json_array_length(q.checks_json) > 0
      AND NOT EXISTS (SELECT 1 FROM json_each(q.checks_json) c WHERE json_extract(c.value, '$.passed') IS NOT 1)
  );
  SELECT RAISE(ABORT, 'DELIVERY_HANDOVER_REQUIRED') WHERE NOT EXISTS (
    SELECT 1 FROM job_handovers WHERE job_id = NEW.id
  );
END;
