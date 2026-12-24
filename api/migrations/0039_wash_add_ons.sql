ALTER TABLE wash_pricing_catalog ADD COLUMN item_type TEXT NOT NULL DEFAULT 'SERVICE'
  CHECK (item_type IN ('SERVICE', 'ADD_ON'));

CREATE TABLE wash_order_add_ons (
  id TEXT PRIMARY KEY,
  wash_id TEXT NOT NULL REFERENCES wash_orders(id),
  catalog_item_id TEXT REFERENCES wash_pricing_catalog(id),
  name_snapshot TEXT NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  created_at TEXT NOT NULL,
  UNIQUE (wash_id, catalog_item_id)
);
CREATE INDEX idx_wash_order_add_ons_wash ON wash_order_add_ons(wash_id);
