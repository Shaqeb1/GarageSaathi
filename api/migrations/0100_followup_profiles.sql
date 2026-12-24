-- Keep the original reminder text as a snapshot. Older manual callbacks have
-- no verified profile association, so do not infer one from a name or plate.
ALTER TABLE followups ADD COLUMN customer_id TEXT REFERENCES customers(id);
ALTER TABLE followups ADD COLUMN vehicle_id TEXT REFERENCES vehicles(id);
