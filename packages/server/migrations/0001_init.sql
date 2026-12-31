-- TokenPulse 0001_init.sql — SQLite WAL schema (see docs/DESIGN.md §8.2)
CREATE TABLE IF NOT EXISTS usage_events (
  event_id                TEXT PRIMARY KEY CHECK (length(event_id) = 64),
  device_id               TEXT NOT NULL CHECK (length(device_id) = 64),
  device_name             TEXT NOT NULL CHECK (length(device_name) BETWEEN 1 AND 128),
  timestamp_utc           TEXT NOT NULL,
  local_date              TEXT NOT NULL,
  harness_id              TEXT NOT NULL,
  harness_version         TEXT NOT NULL DEFAULT 'unknown',
  session_hash            TEXT NOT NULL CHECK (length(session_hash) = 64),
  project_hash            TEXT NOT NULL CHECK (length(project_hash) = 64),
  raw_model               TEXT NOT NULL,
  canonical_model         TEXT NOT NULL,
  model_family            TEXT NOT NULL,
  provider_vendor         TEXT NOT NULL,
  provider_type           TEXT NOT NULL DEFAULT 'unknown'
                          CHECK (provider_type IN ('official','cloud_platform','aggregator','relay','local','unknown')),
  input_tokens            INTEGER NOT NULL DEFAULT 0 CHECK (input_tokens >= 0),
  output_tokens           INTEGER NOT NULL DEFAULT 0 CHECK (output_tokens >= 0),
  cache_read_tokens       INTEGER NOT NULL DEFAULT 0 CHECK (cache_read_tokens >= 0),
  cache_write_tokens      INTEGER NOT NULL DEFAULT 0 CHECK (cache_write_tokens >= 0),
  reasoning_tokens        INTEGER NOT NULL DEFAULT 0 CHECK (reasoning_tokens >= 0),
  total_tokens            INTEGER NOT NULL DEFAULT 0 CHECK (total_tokens >= 0),
  is_unclassified_breakdown INTEGER NOT NULL DEFAULT 0 CHECK (is_unclassified_breakdown IN (0,1)),
  estimated_cost_usd      REAL NOT NULL DEFAULT 0,
  pricing_matched         INTEGER NOT NULL DEFAULT 0 CHECK (pricing_matched IN (0,1)),
  ingested_at             TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (is_unclassified_breakdown = 1 OR total_tokens = input_tokens + output_tokens + cache_read_tokens + cache_write_tokens),
  CHECK (reasoning_tokens <= output_tokens)
);

CREATE INDEX IF NOT EXISTS idx_usage_ts           ON usage_events (timestamp_utc);
CREATE INDEX IF NOT EXISTS idx_usage_local_date   ON usage_events (local_date);
CREATE INDEX IF NOT EXISTS idx_usage_harness      ON usage_events (harness_id, local_date);
CREATE INDEX IF NOT EXISTS idx_usage_model_vendor ON usage_events (canonical_model, provider_vendor, local_date);
CREATE INDEX IF NOT EXISTS idx_usage_device       ON usage_events (device_id, timestamp_utc);

CREATE TABLE IF NOT EXISTS devices (
  device_id          TEXT PRIMARY KEY,
  device_name        TEXT NOT NULL DEFAULT '',
  platform           TEXT NOT NULL DEFAULT 'unknown',
  collector_version  TEXT NOT NULL DEFAULT 'unknown',
  enabled_harnesses  TEXT NOT NULL DEFAULT '[]',
  token_id           TEXT,
  last_heartbeat_at  TEXT,
  last_sync_at       TEXT,
  created_at         TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at         TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE IF NOT EXISTS api_tokens (
  token_id      TEXT PRIMARY KEY,
  kind          TEXT NOT NULL CHECK (kind IN ('device','read')),
  token_hash    TEXT NOT NULL UNIQUE,
  label         TEXT,
  device_id     TEXT,
  created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  revoked_at    TEXT,
  last_used_at  TEXT
);
CREATE INDEX IF NOT EXISTS idx_api_tokens_hash ON api_tokens (token_hash);

CREATE TABLE IF NOT EXISTS catalog_config (
  id            INTEGER PRIMARY KEY CHECK (id = 1),
  version       INTEGER NOT NULL,
  catalog_json  TEXT NOT NULL,
  updated_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS ingest_log (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  device_id             TEXT NOT NULL,
  received_at           TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  event_count           INTEGER NOT NULL,
  inserted_count        INTEGER NOT NULL,
  deduplicated_count    INTEGER NOT NULL,
  rejected_count        INTEGER NOT NULL DEFAULT 0,
  batch_id              TEXT,
  catalog_version       INTEGER,
  request_bytes         INTEGER,
  duration_ms           INTEGER
);
CREATE INDEX IF NOT EXISTS idx_ingest_log_device ON ingest_log (device_id, received_at);
