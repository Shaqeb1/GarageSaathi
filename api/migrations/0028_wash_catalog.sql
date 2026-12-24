CREATE TABLE IF NOT EXISTS wash_pricing_catalog (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  package_name TEXT NOT NULL COLLATE NOCASE,
  segment TEXT NOT NULL CHECK (segment IN ('TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  version INTEGER NOT NULL DEFAULT 0 CHECK (version >= 0),
  write_token TEXT,
  created_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  updated_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (shop_id, segment, package_name)
);
CREATE INDEX IF NOT EXISTS idx_wash_pricing_shop_segment ON wash_pricing_catalog(shop_id, segment, is_active, package_name);
