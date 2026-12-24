-- The check executes inside the intake write batch, before customer creation.
-- Its row is removed immediately; historical identity is kept on the job.
CREATE TABLE job_intake_identity_checks (
  id TEXT PRIMARY KEY,
  registration_normalized TEXT NOT NULL,
  customer_name TEXT NOT NULL,
  confirmed_owner_id TEXT
);
CREATE TRIGGER job_intake_identity_check BEFORE INSERT ON job_intake_identity_checks
BEGIN
  SELECT RAISE(ABORT, 'JOB_CUSTOMER_CONFIRMATION_REQUIRED')
  WHERE EXISTS (
    SELECT 1 FROM vehicles v JOIN customers c ON c.id = v.customer_id
    WHERE v.registration_normalized = NEW.registration_normalized
      AND NEW.customer_name != '' AND lower(NEW.customer_name) != 'walk-in customer'
      AND lower(c.name) != lower(NEW.customer_name)
      AND COALESCE(NEW.confirmed_owner_id, '') != c.id
  );
  SELECT RAISE(ABORT, 'JOB_VEHICLE_OWNER_CHANGED')
  WHERE NEW.confirmed_owner_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM vehicles v WHERE v.registration_normalized = NEW.registration_normalized
      AND v.customer_id = NEW.confirmed_owner_id
  );
END;
CREATE TRIGGER job_intake_identity_check_cleanup AFTER INSERT ON job_intake_identity_checks
BEGIN
  DELETE FROM job_intake_identity_checks WHERE id = NEW.id;
END;
