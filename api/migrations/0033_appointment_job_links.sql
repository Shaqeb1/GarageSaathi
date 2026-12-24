-- Retain every link/unlink event row while allowing only one current association
-- for either side. Unlinking is a one-way state transition; corrections create a
-- new link row after the active row is removed.
CREATE TABLE appointment_job_links (
  id TEXT PRIMARY KEY,
  appointment_id TEXT NOT NULL REFERENCES appointments(id),
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  linked_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  unlinked_at TEXT,
  unlinked_by_user_id TEXT REFERENCES users_profiles(id),
  unlink_write_token TEXT,
  CHECK ((is_active = 1 AND unlinked_at IS NULL AND unlinked_by_user_id IS NULL AND unlink_write_token IS NULL) OR
         (is_active = 0 AND unlinked_at IS NOT NULL AND unlinked_by_user_id IS NOT NULL AND unlink_write_token IS NOT NULL))
);

CREATE UNIQUE INDEX appointment_job_links_one_active_appointment
  ON appointment_job_links(appointment_id) WHERE is_active = 1;
CREATE UNIQUE INDEX appointment_job_links_one_active_job
  ON appointment_job_links(job_id) WHERE is_active = 1;
CREATE INDEX appointment_job_links_history
  ON appointment_job_links(shop_id, appointment_id, created_at);

CREATE TRIGGER appointment_job_links_scope_guard BEFORE INSERT ON appointment_job_links
WHEN NEW.is_active != 1 OR NOT EXISTS (
  SELECT 1 FROM appointments a JOIN job_cards j ON j.id = NEW.job_id
  JOIN vehicles v ON v.id = j.vehicle_id
  WHERE a.id = NEW.appointment_id AND a.shop_id = NEW.shop_id AND j.shop_id = NEW.shop_id
    AND UPPER(REPLACE(a.registration_display, ' ', '')) = v.registration_normalized
    AND a.status != 'CANCELLED'
)
BEGIN
  SELECT RAISE(ABORT, 'appointment job link scope or registration mismatch');
END;

CREATE TRIGGER appointment_job_links_unlink_guard BEFORE UPDATE ON appointment_job_links
WHEN NOT (
  OLD.is_active = 1 AND NEW.is_active = 0
  AND NEW.id = OLD.id AND NEW.appointment_id = OLD.appointment_id AND NEW.job_id = OLD.job_id
  AND NEW.shop_id = OLD.shop_id AND NEW.linked_by_user_id = OLD.linked_by_user_id
  AND NEW.created_at = OLD.created_at AND NEW.unlinked_at IS NOT NULL
  AND NEW.unlinked_by_user_id IS NOT NULL AND NEW.unlink_write_token IS NOT NULL
)
BEGIN SELECT RAISE(ABORT, 'appointment job link history is immutable'); END;

-- Keep the scope and plate match true for as long as a link is active. A staff
-- member must remove the link before correcting either side's branch or plate.
CREATE TRIGGER appointment_job_links_appointment_guard
BEFORE UPDATE OF shop_id, registration_display ON appointments
WHEN EXISTS (SELECT 1 FROM appointment_job_links l WHERE l.appointment_id=OLD.id AND l.is_active=1)
 AND NOT EXISTS (
  SELECT 1 FROM appointment_job_links l JOIN job_cards j ON j.id=l.job_id
  JOIN vehicles v ON v.id=j.vehicle_id
  WHERE l.appointment_id=NEW.id AND l.is_active=1 AND j.shop_id=NEW.shop_id
    AND UPPER(REPLACE(NEW.registration_display, ' ', ''))=v.registration_normalized
 )
BEGIN SELECT RAISE(ABORT, 'active appointment job link scope or registration mismatch'); END;

CREATE TRIGGER appointment_job_links_job_guard
BEFORE UPDATE OF shop_id, vehicle_id ON job_cards
WHEN EXISTS (SELECT 1 FROM appointment_job_links l WHERE l.job_id=OLD.id AND l.is_active=1)
 AND NOT EXISTS (
  SELECT 1 FROM appointment_job_links l JOIN appointments a ON a.id=l.appointment_id
  JOIN vehicles v ON v.id=NEW.vehicle_id
  WHERE l.job_id=NEW.id AND l.is_active=1 AND a.shop_id=NEW.shop_id
    AND UPPER(REPLACE(a.registration_display, ' ', ''))=v.registration_normalized
 )
BEGIN SELECT RAISE(ABORT, 'active appointment job link scope or registration mismatch'); END;

CREATE TRIGGER appointment_job_links_vehicle_guard
BEFORE UPDATE OF registration_normalized ON vehicles
WHEN EXISTS (
  SELECT 1 FROM appointment_job_links l JOIN job_cards j ON j.id=l.job_id
  WHERE j.vehicle_id=OLD.id AND l.is_active=1
)
 AND NOT EXISTS (
  SELECT 1 FROM appointment_job_links l JOIN job_cards j ON j.id=l.job_id
  JOIN appointments a ON a.id=l.appointment_id
  WHERE j.vehicle_id=NEW.id AND l.is_active=1 AND a.shop_id=j.shop_id
    AND UPPER(REPLACE(a.registration_display, ' ', ''))=NEW.registration_normalized
 )
BEGIN SELECT RAISE(ABORT, 'active appointment job link scope or registration mismatch'); END;

CREATE TRIGGER appointment_job_links_no_delete BEFORE DELETE ON appointment_job_links
BEGIN SELECT RAISE(ABORT, 'appointment job link history is immutable'); END;
