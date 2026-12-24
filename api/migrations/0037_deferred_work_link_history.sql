DROP TRIGGER deferred_work_links_scope_guard;
DROP TRIGGER deferred_work_links_no_update;
DROP TRIGGER deferred_work_links_no_delete;
ALTER TABLE deferred_work_links RENAME TO deferred_work_links_legacy;
CREATE TABLE deferred_work_links (
  id TEXT PRIMARY KEY,
  estimate_id TEXT NOT NULL REFERENCES job_estimate_revisions(id),
  line_index INTEGER NOT NULL CHECK (line_index >= 0),
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  linked_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  unlinked_at TEXT,
  unlinked_by_user_id TEXT REFERENCES users_profiles(id),
  unlink_write_token TEXT,
  CHECK ((is_active=1 AND unlinked_at IS NULL AND unlinked_by_user_id IS NULL AND unlink_write_token IS NULL) OR
         (is_active=0 AND unlinked_at IS NOT NULL AND unlinked_by_user_id IS NOT NULL AND unlink_write_token IS NOT NULL))
);
INSERT INTO deferred_work_links (id,estimate_id,line_index,job_id,shop_id,linked_by_user_id,created_at)
SELECT id,estimate_id,line_index,job_id,shop_id,linked_by_user_id,created_at FROM deferred_work_links_legacy;
DROP TABLE deferred_work_links_legacy;
CREATE UNIQUE INDEX deferred_work_links_one_active ON deferred_work_links(estimate_id,line_index) WHERE is_active=1;
CREATE INDEX deferred_work_links_job ON deferred_work_links(job_id,created_at);
CREATE INDEX deferred_work_links_history ON deferred_work_links(shop_id,estimate_id,line_index,created_at);
CREATE TRIGGER deferred_work_links_scope_guard BEFORE INSERT ON deferred_work_links
WHEN NEW.is_active != 1 OR NOT EXISTS (
 SELECT 1 FROM job_estimate_revisions e JOIN job_cards s ON s.id=e.job_id
 JOIN job_cards t ON t.id=NEW.job_id JOIN job_estimate_decisions d ON d.estimate_id=e.id
 WHERE e.id=NEW.estimate_id AND e.shop_id=NEW.shop_id AND s.shop_id=NEW.shop_id AND t.shop_id=NEW.shop_id
 AND s.vehicle_id=t.vehicle_id AND t.created_at>d.recorded_at AND json_array_length(e.lines_json)>NEW.line_index
 AND json_extract(d.decisions_json,'$['||NEW.line_index||']')='DEFERRED'
)
BEGIN SELECT RAISE(ABORT,'deferred work link scope or source mismatch'); END;
CREATE TRIGGER deferred_work_links_unlink_guard BEFORE UPDATE ON deferred_work_links
WHEN NOT (OLD.is_active=1 AND NEW.is_active=0 AND NEW.id=OLD.id AND NEW.estimate_id=OLD.estimate_id
 AND NEW.line_index=OLD.line_index AND NEW.job_id=OLD.job_id AND NEW.shop_id=OLD.shop_id
 AND NEW.linked_by_user_id=OLD.linked_by_user_id AND NEW.created_at=OLD.created_at
 AND NEW.unlinked_at IS NOT NULL AND NEW.unlinked_by_user_id IS NOT NULL AND NEW.unlink_write_token IS NOT NULL)
BEGIN SELECT RAISE(ABORT,'deferred work link history is immutable'); END;
CREATE TRIGGER deferred_work_links_no_delete BEFORE DELETE ON deferred_work_links
BEGIN SELECT RAISE(ABORT,'deferred work link history is immutable'); END;
