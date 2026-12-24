-- Editable identity fields keep the values that were presented at job intake.
ALTER TABLE customers ADD COLUMN profile_revision INTEGER NOT NULL DEFAULT 0 CHECK (profile_revision >= 0);
ALTER TABLE customers ADD COLUMN profile_write_token TEXT;
ALTER TABLE vehicles ADD COLUMN profile_revision INTEGER NOT NULL DEFAULT 0 CHECK (profile_revision >= 0);
ALTER TABLE vehicles ADD COLUMN profile_write_token TEXT;
ALTER TABLE job_cards ADD COLUMN customer_name_snapshot TEXT;
ALTER TABLE job_cards ADD COLUMN registration_display_snapshot TEXT;
ALTER TABLE job_cards ADD COLUMN make_model_snapshot TEXT;
UPDATE job_cards SET customer_name_snapshot=(SELECT name FROM customers WHERE id=job_cards.customer_id),
  registration_display_snapshot=(SELECT registration_display FROM vehicles WHERE id=job_cards.vehicle_id),
  make_model_snapshot=(SELECT make_model FROM vehicles WHERE id=job_cards.vehicle_id);
CREATE TRIGGER job_profile_snapshot_insert AFTER INSERT ON job_cards
BEGIN
  UPDATE job_cards SET customer_name_snapshot=(SELECT name FROM customers WHERE id=NEW.customer_id),
    registration_display_snapshot=(SELECT registration_display FROM vehicles WHERE id=NEW.vehicle_id),
    make_model_snapshot=(SELECT make_model FROM vehicles WHERE id=NEW.vehicle_id) WHERE id=NEW.id;
END;
