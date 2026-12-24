CREATE TABLE deferred_work_links (
  id TEXT PRIMARY KEY,
  estimate_id TEXT NOT NULL REFERENCES job_estimate_revisions(id),
  line_index INTEGER NOT NULL CHECK (line_index >= 0),
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  linked_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  UNIQUE (estimate_id, line_index)
);

CREATE INDEX deferred_work_links_job ON deferred_work_links(job_id, created_at);

CREATE TRIGGER deferred_work_links_scope_guard BEFORE INSERT ON deferred_work_links
WHEN NOT EXISTS (
  SELECT 1 FROM job_estimate_revisions e
  JOIN job_cards source_job ON source_job.id=e.job_id
  JOIN job_cards target_job ON target_job.id=NEW.job_id
  JOIN job_estimate_decisions d ON d.estimate_id=e.id
  WHERE e.id=NEW.estimate_id AND e.shop_id=NEW.shop_id
    AND source_job.shop_id=NEW.shop_id AND target_job.shop_id=NEW.shop_id
    AND source_job.vehicle_id=target_job.vehicle_id
    AND target_job.created_at > d.recorded_at
    AND json_array_length(e.lines_json)>NEW.line_index
    AND json_extract(d.decisions_json, '$[' || NEW.line_index || ']')='DEFERRED'
)
BEGIN
  SELECT RAISE(ABORT, 'deferred work link scope or source mismatch');
END;

CREATE TRIGGER deferred_work_links_no_update BEFORE UPDATE ON deferred_work_links
BEGIN SELECT RAISE(ABORT, 'deferred work links are immutable'); END;
CREATE TRIGGER deferred_work_links_no_delete BEFORE DELETE ON deferred_work_links
BEGIN SELECT RAISE(ABORT, 'deferred work links are immutable'); END;
