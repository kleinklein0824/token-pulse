-- 0003_pricing_tier.sql — remember which time tier (e.g. DeepSeek peak / off-peak) an event was ingested under,
-- so aggregates can group by it and recompute cost from the current catalog rates.
ALTER TABLE usage_events ADD COLUMN pricing_tier TEXT NOT NULL DEFAULT 'default';
