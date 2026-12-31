import {
  DEFAULT_CATALOG,
  parseCatalogConfig,
  parseCatalogUpdateRequest,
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
    sqlite
      .prepare('UPDATE catalog_config SET version = ?, catalog_json = ?, updated_at = ? WHERE id = 1')
      .run(DEFAULT_CATALOG.version, JSON.stringify(DEFAULT_CATALOG), DEFAULT_CATALOG.updated_at);
  }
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
    return next;
  });
  return apply();
}
