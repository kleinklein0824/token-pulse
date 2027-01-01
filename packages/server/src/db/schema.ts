import { sql } from 'drizzle-orm';
import { index, integer, real, sqliteTable, text } from 'drizzle-orm/sqlite-core';

export const usageEvents = sqliteTable(
  'usage_events',
  {
    eventId: text('event_id').primaryKey(),
    sourceKeyHash: text('source_key_hash'),
    deviceId: text('device_id').notNull(),
    deviceName: text('device_name').notNull(),
    timestampUtc: text('timestamp_utc').notNull(),
    localDate: text('local_date').notNull(),
    harnessId: text('harness_id').notNull(),
    harnessVersion: text('harness_version').notNull().default('unknown'),
    sessionHash: text('session_hash').notNull(),
    projectHash: text('project_hash').notNull(),
    rawModel: text('raw_model').notNull(),
    canonicalModel: text('canonical_model').notNull(),
    modelFamily: text('model_family').notNull(),
    providerVendor: text('provider_vendor').notNull(),
    providerType: text('provider_type').notNull().default('unknown'),
    inputTokens: integer('input_tokens').notNull().default(0),
    outputTokens: integer('output_tokens').notNull().default(0),
    cacheReadTokens: integer('cache_read_tokens').notNull().default(0),
    cacheWriteTokens: integer('cache_write_tokens').notNull().default(0),
    reasoningTokens: integer('reasoning_tokens').notNull().default(0),
    totalTokens: integer('total_tokens').notNull().default(0),
    isUnclassifiedBreakdown: integer('is_unclassified_breakdown', { mode: 'boolean' }).notNull().default(false),
    estimatedCostUsd: real('estimated_cost_usd').notNull().default(0),
    pricingMatched: integer('pricing_matched', { mode: 'boolean' }).notNull().default(false),
    pricingTier: text('pricing_tier').notNull().default('default'),
    ingestedAt: text('ingested_at')
      .notNull()
      .default(sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`),
  },
  (t) => [
    index('idx_usage_ts').on(t.timestampUtc),
    index('idx_usage_local_date').on(t.localDate),
    index('idx_usage_harness').on(t.harnessId, t.localDate),
    index('idx_usage_model_vendor').on(t.canonicalModel, t.providerVendor, t.localDate),
    index('idx_usage_device').on(t.deviceId, t.timestampUtc),
    index('idx_usage_source_key_hash').on(t.deviceId, t.harnessId, t.sourceKeyHash),
  ],
);

export const devices = sqliteTable('devices', {
  deviceId: text('device_id').primaryKey(),
  deviceName: text('device_name').notNull().default(''),
  platform: text('platform').notNull().default('unknown'),
  collectorVersion: text('collector_version').notNull().default('unknown'),
  enabledHarnesses: text('enabled_harnesses').notNull().default('[]'),
  tokenId: text('token_id'),
  lastHeartbeatAt: text('last_heartbeat_at'),
  lastSyncAt: text('last_sync_at'),
  createdAt: text('created_at')
    .notNull()
    .default(sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`),
  updatedAt: text('updated_at')
    .notNull()
    .default(sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`),
});

export const apiTokens = sqliteTable(
  'api_tokens',
  {
    tokenId: text('token_id').primaryKey(),
    kind: text('kind').notNull(),
    tokenHash: text('token_hash').notNull().unique(),
    label: text('label'),
    deviceId: text('device_id'),
    deviceNameHint: text('device_name_hint'),
    createdAt: text('created_at')
      .notNull()
      .default(sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`),
    revokedAt: text('revoked_at'),
    lastUsedAt: text('last_used_at'),
  },
  (t) => [index('idx_api_tokens_hash').on(t.tokenHash)],
);

export const catalogConfig = sqliteTable('catalog_config', {
  id: integer('id').primaryKey(),
  version: integer('version').notNull(),
  catalogJson: text('catalog_json').notNull(),
  updatedAt: text('updated_at').notNull(),
});

export const ingestLog = sqliteTable(
  'ingest_log',
  {
    id: integer('id').primaryKey({ autoIncrement: true }),
    deviceId: text('device_id').notNull(),
    receivedAt: text('received_at')
      .notNull()
      .default(sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`),
    eventCount: integer('event_count').notNull(),
    insertedCount: integer('inserted_count').notNull(),
    deduplicatedCount: integer('deduplicated_count').notNull(),
    rejectedCount: integer('rejected_count').notNull().default(0),
    batchId: text('batch_id'),
    catalogVersion: integer('catalog_version'),
    requestBytes: integer('request_bytes'),
    durationMs: integer('duration_ms'),
  },
  (t) => [index('idx_ingest_log_device').on(t.deviceId, t.receivedAt)],
);

export type UsageEventRow = typeof usageEvents.$inferInsert;
