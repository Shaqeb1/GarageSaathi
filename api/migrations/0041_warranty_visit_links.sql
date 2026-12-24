-- Warranty visit links are manually recorded, append-only, and can be corrected
-- by adding a newer link/unlink event. They do not establish coverage or billing.
CREATE TABLE job_warranty_link_events (
  id TEXT PRIMARY KEY,
  warranty_record_id TEXT NOT NULL REFERENCES job_warranty_records(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  expected_event_id TEXT NOT NULL DEFAULT '',
  action TEXT NOT NULL CHECK (action IN ('LINK', 'UNLINK')),
  visit_job_id TEXT REFERENCES job_cards(id),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  CHECK ((action = 'LINK' AND visit_job_id IS NOT NULL) OR (action = 'UNLINK' AND visit_job_id IS NULL))
);
CREATE INDEX job_warranty_link_events_record ON job_warranty_link_events(warranty_record_id, created_at);

CREATE TRIGGER job_warranty_link_event_guard BEFORE INSERT ON job_warranty_link_events
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_LINK_STALE') WHERE
    COALESCE((SELECT id FROM job_warranty_link_events WHERE warranty_record_id = NEW.warranty_record_id ORDER BY rowid DESC LIMIT 1), '')
      != NEW.expected_event_id;
  SELECT RAISE(ABORT, 'WARRANTY_LINK_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id = w.original_job_id
    WHERE w.id = NEW.warranty_record_id AND w.shop_id = NEW.shop_id AND original.shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'WARRANTY_LINK_INVALID_VISIT') WHERE NEW.action = 'LINK' AND NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id = w.original_job_id
    JOIN job_cards visit ON visit.id = NEW.visit_job_id
    WHERE w.id = NEW.warranty_record_id AND w.shop_id = NEW.shop_id
      AND visit.shop_id = NEW.shop_id AND visit.vehicle_id = original.vehicle_id
      AND visit.created_at > original.created_at
  );
  SELECT RAISE(ABORT, 'WARRANTY_LINK_NOT_LINKED') WHERE NEW.action = 'UNLINK' AND NOT EXISTS (
    SELECT 1 FROM job_warranty_link_events e
    WHERE e.warranty_record_id = NEW.warranty_record_id AND e.action = 'LINK'
      AND e.id = (SELECT id FROM job_warranty_link_events WHERE warranty_record_id = NEW.warranty_record_id ORDER BY rowid DESC LIMIT 1)
  );
END;
CREATE TRIGGER job_warranty_link_event_no_update BEFORE UPDATE ON job_warranty_link_events
BEGIN SELECT RAISE(ABORT, 'WARRANTY_LINK_APPEND_ONLY'); END;
CREATE TRIGGER job_warranty_link_event_no_delete BEFORE DELETE ON job_warranty_link_events
BEGIN SELECT RAISE(ABORT, 'WARRANTY_LINK_APPEND_ONLY'); END;
