-- 0004_source_key_hash.sql — device-independent logical identity of a metered record.
-- Older rows keep NULL; the unique index ignores them and new rows are deduplicated
-- by (device_id, harness_id, source_key_hash) even when event_id differs.
ALTER TABLE usage_events ADD COLUMN source_key_hash TEXT;
CREATE INDEX IF NOT EXISTS idx_usage_source_key_hash
  ON usage_events (device_id, harness_id, source_key_hash);
CREATE UNIQUE INDEX IF NOT EXISTS idx_usage_logical_key
  ON usage_events (device_id, harness_id, source_key_hash)
  WHERE source_key_hash IS NOT NULL;
