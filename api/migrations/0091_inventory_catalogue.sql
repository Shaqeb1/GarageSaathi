ALTER TABLE inventory_items ADD COLUMN barcode TEXT NOT NULL DEFAULT '';
ALTER TABLE inventory_items ADD COLUMN fitment TEXT NOT NULL DEFAULT '';
CREATE UNIQUE INDEX inventory_items_shop_barcode ON inventory_items(shop_id, barcode) WHERE barcode <> '';
CREATE INDEX inventory_items_search ON inventory_items(shop_id, sku, barcode, name);
