CREATE TABLE IF NOT EXISTS appointments (
  id TEXT PRIMARY KEY,
  appointment_number INTEGER NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  customer_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  registration_display TEXT NOT NULL,
  scheduled_at TEXT NOT NULL,
  concern TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'BOOKED' CHECK (status IN ('BOOKED', 'ARRIVED', 'CANCELLED')),
  status_write_token TEXT,
  created_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  UNIQUE (shop_id, appointment_number)
);
CREATE INDEX IF NOT EXISTS idx_appointments_shop_time ON appointments(shop_id, scheduled_at);
