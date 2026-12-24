-- A staff-reported communication may refer to a specific revision. This is
-- context only; it neither records an estimate decision nor proves delivery.
ALTER TABLE job_communication_outcomes ADD COLUMN estimate_revision_id TEXT REFERENCES job_estimate_revisions(id);
CREATE TRIGGER communication_estimate_context_guard BEFORE INSERT ON job_communication_outcomes
WHEN NEW.estimate_revision_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT,'COMMUNICATION_ESTIMATE_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_estimate_revisions e WHERE e.id=NEW.estimate_revision_id
      AND e.job_id=NEW.job_id AND e.shop_id=NEW.shop_id
  );
END;
