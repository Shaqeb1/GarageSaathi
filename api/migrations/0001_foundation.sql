-- 0001_foundation.sql
-- Phase 0 foundation schema for Classic Automotive (Cloudflare D1 / SQLite)
-- Currency values are stored as integer paise (INR * 100).
-- Business dates use Asia/Kolkata (YYYY-MM-DD); timestamps are UTC ISO-8601.

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS shops (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  city TEXT NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'Asia/Kolkata',
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS users_profiles (
  id TEXT PRIMARY KEY,
  firebase_uid TEXT UNIQUE,
  display_name TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('OWNER_ADMIN', 'SHOP_MANAGER')),
  assigned_shop_id TEXT REFERENCES shops(id),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL,
  CHECK (
    (role = 'OWNER_ADMIN' AND assigned_shop_id IS NULL) OR
    (role = 'SHOP_MANAGER' AND assigned_shop_id IS NOT NULL)
  )
);

CREATE TABLE IF NOT EXISTS customers (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  phone_last4 TEXT CHECK (phone_last4 IS NULL OR length(phone_last4) = 4),
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS vehicles (
  id TEXT PRIMARY KEY,
  customer_id TEXT NOT NULL REFERENCES customers(id),
  registration_display TEXT NOT NULL,
  registration_normalized TEXT NOT NULL UNIQUE,
  make_model TEXT NOT NULL,
  segment TEXT NOT NULL CHECK (
    segment IN ('TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY')
  ),
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_vehicles_reg_norm ON vehicles(registration_normalized);

CREATE TABLE IF NOT EXISTS job_cards (
  id TEXT PRIMARY KEY,
  job_number INTEGER NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  customer_id TEXT NOT NULL REFERENCES customers(id),
  business_date TEXT NOT NULL,
  stage TEXT NOT NULL CHECK (
    stage IN (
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
  complaint_summary TEXT NOT NULL,
  promised_at TEXT,
  is_overdue INTEGER NOT NULL DEFAULT 0 CHECK (is_overdue IN (0, 1)),
  estimated_total_paise INTEGER NOT NULL DEFAULT 0 CHECK (estimated_total_paise >= 0),
  created_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (shop_id, job_number)
);

CREATE INDEX IF NOT EXISTS idx_job_cards_shop_stage ON job_cards(shop_id, stage);
CREATE INDEX IF NOT EXISTS idx_job_cards_shop_date ON job_cards(shop_id, business_date);

CREATE TABLE IF NOT EXISTS wash_orders (
  id TEXT PRIMARY KEY,
  wash_number INTEGER NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  registration_display TEXT NOT NULL,
  registration_normalized TEXT NOT NULL,
  package_name TEXT NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise >= 0),
  stage TEXT NOT NULL CHECK (
    stage IN ('WAITING', 'WASHING_AND_DRYING', 'READY_FOR_PICKUP', 'DELIVERED')
  ),
  business_date TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE (shop_id, wash_number)
);

CREATE INDEX IF NOT EXISTS idx_wash_orders_shop_stage ON wash_orders(shop_id, stage);

CREATE TABLE IF NOT EXISTS cash_register_summaries (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  business_date TEXT NOT NULL,
  opening_paise INTEGER NOT NULL DEFAULT 0 CHECK (opening_paise >= 0),
  cash_collected_paise INTEGER NOT NULL DEFAULT 0 CHECK (cash_collected_paise >= 0),
  upi_collected_paise INTEGER NOT NULL DEFAULT 0 CHECK (upi_collected_paise >= 0),
  cash_expenses_paise INTEGER NOT NULL DEFAULT 0 CHECK (cash_expenses_paise >= 0),
  pending_dues_paise INTEGER NOT NULL DEFAULT 0 CHECK (pending_dues_paise >= 0),
  counted_closing_paise INTEGER CHECK (counted_closing_paise IS NULL OR counted_closing_paise >= 0),
  closed_by_user_id TEXT REFERENCES users_profiles(id),
  closed_at TEXT,
  UNIQUE (shop_id, business_date)
);

CREATE TABLE IF NOT EXISTS idempotency_keys (
  id TEXT PRIMARY KEY,
  idempotency_key TEXT NOT NULL,
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  route_key TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  response_status INTEGER NOT NULL,
  response_body TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE (idempotency_key, actor_user_id, route_key)
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  request_id TEXT NOT NULL,
  shop_id TEXT REFERENCES shops(id),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  payload_json TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_shop_created ON audit_logs(shop_id, created_at);
CREATE INDEX IF NOT EXISTS idx_audit_logs_entity ON audit_logs(entity_type, entity_id);
