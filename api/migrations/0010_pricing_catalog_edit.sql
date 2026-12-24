ALTER TABLE pricing_catalog ADD COLUMN version INTEGER NOT NULL DEFAULT 0;
ALTER TABLE pricing_catalog ADD COLUMN write_token TEXT;
CREATE TRIGGER estimate_catalog_freshness BEFORE INSERT ON job_estimate_revisions
BEGIN
  SELECT RAISE(ABORT, 'PRICING_CHANGED') WHERE EXISTS (
    SELECT 1 FROM json_each(NEW.lines_json) line
    WHERE json_extract(line.value, '$.catalogId') IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM pricing_catalog p WHERE p.id = json_extract(line.value, '$.catalogId')
        AND p.active = 1 AND p.version = json_extract(line.value, '$.catalogVersion')
    )
  );
END;
