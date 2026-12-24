-- 0002_customers_vehicles_jobs.sql
-- Upgrade migration: multi-brand vehicle attributes, odometer tracking, and job stage history.
-- Safe to apply on both a clean store (after 0001) and an existing populated 0001 store.

PRAGMA foreign_keys = ON;

ALTER TABLE vehicles ADD COLUMN fuel_type TEXT NOT NULL DEFAULT 'PETROL'
  CHECK (fuel_type IN ('PETROL', 'DIESEL', 'CNG', 'HYBRID', 'EV'));

ALTER TABLE vehicles ADD COLUMN transmission TEXT NOT NULL DEFAULT 'MANUAL'
  CHECK (transmission IN ('MANUAL', 'AUTOMATIC'));

ALTER TABLE vehicles ADD COLUMN last_odometer_km INTEGER
  CHECK (last_odometer_km IS NULL OR last_odometer_km >= 0);

ALTER TABLE job_cards ADD COLUMN odometer_km INTEGER
  CHECK (odometer_km IS NULL OR odometer_km >= 0);

ALTER TABLE job_cards ADD COLUMN assigned_staff_name TEXT;

CREATE TABLE IF NOT EXISTS job_stage_history (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id) ON DELETE CASCADE,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  from_stage TEXT,
  to_stage TEXT NOT NULL CHECK (
    to_stage IN (
      'CHECKED_IN',
      'INSPECTION_AND_ESTIMATE',
      'WAITING_APPROVAL',
      'WORK_IN_PROGRESS',
      'WAITING_FOR_PARTS',
      'QUALITY_CHECK_AND_WASH',
      'READY_FOR_DELIVERY',
      'DELIVERED_AND_CLOSED'
    )
  ),
  note TEXT,
  changed_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_job_stage_history_job ON job_stage_history(job_id, created_at);
