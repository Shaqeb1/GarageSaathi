-- Existing orders retain their historical total and package name; their source
-- and base price cannot be reconstructed reliably.
ALTER TABLE wash_orders ADD COLUMN package_catalog_item_id TEXT REFERENCES wash_pricing_catalog(id);
ALTER TABLE wash_orders ADD COLUMN package_catalog_version INTEGER;
ALTER TABLE wash_orders ADD COLUMN package_amount_paise INTEGER CHECK (package_amount_paise IS NULL OR package_amount_paise >= 0);
