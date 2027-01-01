import {
  DEFAULT_CATALOG,
  estimateUsageCost,
  parseCatalogConfig,
  parseCatalogUpdateRequest,
  resolveRatesAt,
  validateCatalogConfig,
  type CatalogConfig,
  type CatalogUpdateRequest,
} from '@token-pulse/shared';
import type Database from 'better-sqlite3';
import { ZodError } from 'zod';
import { ApiError, zodIssueDetails } from './errors.js';

/** Timestamp of the catalog bundled before the 2026-12-31 pricing/channel sync. */
const LEGACY_DEFAULT_UPDATED_AT = '2026-01-01T00:00:00.000Z';

/**
 * Insert the default catalog row when the single-row table is empty, and upgrade
 * the untouched original bundled default (version 1, legacy timestamp) to the
 * current bundled catalog. Catalogs edited through the API carry a newer
 * updated_at and are always preserved.
 */
export function ensureDefaultCatalog(sqlite: Database.Database): void {
  const row = sqlite
    .prepare('SELECT version, updated_at FROM catalog_config WHERE id = 1')
    .get() as { version: number; updated_at: string } | undefined;
  if (!row) {
    sqlite
      .prepare('INSERT INTO catalog_config (id, version, catalog_json, updated_at) VALUES (1, ?, ?, ?)')
      .run(DEFAULT_CATALOG.version, JSON.stringify(DEFAULT_CATALOG), DEFAULT_CATALOG.updated_at);
    return;
  }
  const untouchedLegacyDefault =
    row.version === DEFAULT_CATALOG.version &&
    row.updated_at === LEGACY_DEFAULT_UPDATED_AT &&
    DEFAULT_CATALOG.updated_at !== LEGACY_DEFAULT_UPDATED_AT;
  if (untouchedLegacyDefault) {
    sqlite.transaction(() => {
      sqlite
        .prepare('UPDATE catalog_config SET version = ?, catalog_json = ?, updated_at = ? WHERE id = 1')
        .run(DEFAULT_CATALOG.version, JSON.stringify(DEFAULT_CATALOG), DEFAULT_CATALOG.updated_at);
      // The upgraded bundled catalog can add time tiers or prices; refresh stored events so
      // their pricing_tier / cost stay aligned with the catalog now in effect.
      repriceEventsForCatalog(sqlite, DEFAULT_CATALOG);
    })();
  }
}

interface StoredUsageRow {
  event_id: string;
  canonical_model: string;
  provider_vendor: string;
  timestamp_utc: string;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  is_unclassified_breakdown: number | boolean;
  pricing_tier: string;
  estimated_cost_usd: number;
  pricing_matched: number | boolean;
}

function hasUsageEventsTable(sqlite: Database.Database): boolean {
  const row = sqlite
    .prepare("SELECT 1 AS present FROM sqlite_master WHERE type = 'table' AND name = 'usage_events'")
    .get() as { present: number } | undefined;
  return row !== undefined;
}

/**
 * Recompute the persisted pricing tier and estimated cost of every usage event under `catalog`.
 * The tier is a function of the event timestamp and the catalog's time windows, so without this
 * a catalog update that adds/removes tiers (or an unmatched model that later gains pricing)
 * would leave historical rows grouped under a stale tier. Returns the number of updated rows.
 */
export function repriceEventsForCatalog(sqlite: Database.Database, catalog: CatalogConfig): number {
  if (!hasUsageEventsTable(sqlite)) return 0;
  const rows = sqlite
    .prepare(
      `SELECT event_id, canonical_model, provider_vendor, timestamp_utc, input_tokens, output_tokens,
              cache_read_tokens, cache_write_tokens, reasoning_tokens, total_tokens,
              is_unclassified_breakdown, pricing_tier, estimated_cost_usd, pricing_matched
         FROM usage_events`,
    )
    .all() as StoredUsageRow[];
  if (rows.length === 0) return 0;
  const update = sqlite.prepare(
    'UPDATE usage_events SET estimated_cost_usd = ?, pricing_matched = ?, pricing_tier = ? WHERE event_id = ?',
  );
  let changed = 0;
  for (const row of rows) {
    const pricedAt = resolveRatesAt(catalog, row.canonical_model, row.provider_vendor, row.timestamp_utc);
    const tierId = pricedAt?.tier_id ?? 'default';
    const estimate = estimateUsageCost(
      catalog,
      row.canonical_model,
      row.provider_vendor,
      {
        input_tokens: row.input_tokens,
        output_tokens: row.output_tokens,
        cache_read_tokens: row.cache_read_tokens,
        cache_write_tokens: row.cache_write_tokens,
        reasoning_tokens: row.reasoning_tokens,
        total_tokens: row.total_tokens,
        is_unclassified_breakdown: Boolean(row.is_unclassified_breakdown),
      },
      { tierId },
    );
    const pricingMatched = estimate.pricing_matched ? 1 : 0;
    if (
      row.pricing_tier === tierId &&
      row.estimated_cost_usd === estimate.estimated_cost_usd &&
      Boolean(row.pricing_matched) === Boolean(pricingMatched)
    ) {
      continue;
    }
    update.run(estimate.estimated_cost_usd, pricingMatched, tierId, row.event_id);
    changed += 1;
  }
  return changed;
}

/** Load the currently active catalog from the database. */
export function loadCatalog(sqlite: Database.Database): CatalogConfig {
  ensureDefaultCatalog(sqlite);
  const row = sqlite.prepare('SELECT catalog_json FROM catalog_config WHERE id = 1').get() as { catalog_json: string } | undefined;
  if (!row) {
    return DEFAULT_CATALOG;
  }
  try {
    return parseCatalogConfig(JSON.parse(row.catalog_json));
  } catch {
    // A corrupted catalog row should not take the whole server down permanently;
    // fall back to the bundled default and re-persist it as the same version.
    const fallback = DEFAULT_CATALOG;
    sqlite
      .prepare('UPDATE catalog_config SET version = ?, catalog_json = ?, updated_at = ? WHERE id = 1')
      .run(fallback.version, JSON.stringify(fallback), fallback.updated_at);
    return fallback;
  }
}

/** Parse an ETag / If-Match header value ("3", 3, W/"3"); null when absent, NaN when malformed. */
export function parseVersionHeader(header: string | null | undefined): number | null {
  if (header === null || header === undefined) return null;
  let value = header.trim();
  if (value.startsWith('W/')) value = value.slice(2).trim();
  if (value.startsWith('"') && value.endsWith('"') && value.length >= 2) value = value.slice(1, -1);
  if (!/^\d+$/.test(value)) return Number.NaN;
  return Number(value);
}

export function etagForVersion(version: number): string {
  return `"${version}"`;
}

/**
 * Apply a catalog update atomically. Validates schema with the shared Zod
 * schema, enforces optional optimistic locking (If-Match) and semantic rules
 * with validateCatalogConfig. Returns the newly persisted catalog.
 */
export function applyCatalogUpdate(
  sqlite: Database.Database,
  rawBody: unknown,
  ifMatchHeader?: string | null,
  now: Date = new Date(),
): CatalogConfig {
  let parsed: CatalogUpdateRequest;
  try {
    parsed = parseCatalogUpdateRequest(rawBody);
  } catch (err) {
    if (err instanceof ZodError) {
      throw new ApiError(422, 'validation_error', 'Invalid catalog update request', zodIssueDetails(err));
    }
    throw err;
  }
  const expected = parseVersionHeader(ifMatchHeader);
  const apply = sqlite.transaction((): CatalogConfig => {
    const row = sqlite.prepare('SELECT version FROM catalog_config WHERE id = 1').get() as { version: number } | undefined;
    if (!row) throw new Error('catalog_config row is missing');
    if (expected !== null && (Number.isNaN(expected) || expected !== row.version)) {
      throw new ApiError(409, 'conflict', 'Catalog version conflict: If-Match does not match the current version', {
        current_version: row.version,
      });
    }
    const next: CatalogConfig = {
      version: row.version + 1,
      updated_at: now.toISOString(),
      normalization: parsed.normalization,
      pricing: parsed.pricing,
    };
    const validation = validateCatalogConfig(next);
    if (!validation.ok) {
      throw new ApiError(422, 'validation_error', 'Catalog failed semantic validation', {
        ok: false,
        errors: validation.errors,
      });
    }
    sqlite
      .prepare('UPDATE catalog_config SET version = ?, catalog_json = ?, updated_at = ? WHERE id = 1')
      .run(next.version, JSON.stringify(next), next.updated_at);
    repriceEventsForCatalog(sqlite, next);
    return next;
  });
  return apply();
}
