ALTER TABLE wash_orders ADD COLUMN segment TEXT NOT NULL DEFAULT 'HATCHBACK';
ALTER TABLE wash_orders ADD COLUMN assigned_washer TEXT NOT NULL DEFAULT 'Unassigned';
ALTER TABLE wash_orders ADD COLUMN payment_mode TEXT NOT NULL DEFAULT 'PENDING';
ALTER TABLE wash_orders ADD COLUMN is_paid INTEGER NOT NULL DEFAULT 0 CHECK (is_paid IN (0, 1));
ALTER TABLE wash_orders ADD COLUMN stage_write_token TEXT;
