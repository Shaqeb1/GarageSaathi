-- Visit-side recording may require the exact active link the staff reviewed.
-- Older outcomes and original-job entries can remain unlinked to a context.
ALTER TABLE job_warranty_outcome_events ADD COLUMN context_link_event_id TEXT REFERENCES job_warranty_link_events(id);
CREATE TRIGGER warranty_outcome_context_guard BEFORE INSERT ON job_warranty_outcome_events
WHEN NEW.context_link_event_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT,'WARRANTY_OUTCOME_LINK_CHANGED') WHERE NOT EXISTS (
    SELECT 1 FROM job_warranty_link_events e
    WHERE e.id=NEW.context_link_event_id AND e.warranty_record_id=NEW.warranty_record_id
      AND e.shop_id=NEW.shop_id AND e.action='LINK' AND e.visit_job_id=NEW.visit_job_id
      AND e.id=(SELECT latest.id FROM job_warranty_link_events latest
        WHERE latest.warranty_record_id=NEW.warranty_record_id ORDER BY latest.rowid DESC LIMIT 1)
  );
END;
