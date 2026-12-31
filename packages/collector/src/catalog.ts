import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CATALOG, parseCatalogConfig } from '@token-pulse/shared';
import type { CatalogConfig } from '@token-pulse/shared';
import type { CollectorConfig, ResolvedPaths } from './config.js';

export interface CatalogCacheInfo {
  source: 'cache' | 'default';
  version: number;
  updated_at: string;
  fetched_at?: string;
}

/** Read the cached catalog (cache/catalog.json); falls back to the bundled DEFAULT_CATALOG. */
export function loadCachedCatalog(paths: ResolvedPaths): { catalog: CatalogConfig; info: CatalogCacheInfo } {
  if (existsSync(paths.catalogPath)) {
    try {
      const parsed = parseCatalogConfig(JSON.parse(readFileSync(paths.catalogPath, 'utf8')) as unknown);
      return {
        catalog: parsed,
        info: { source: 'cache', version: parsed.version, updated_at: parsed.updated_at },
      };
    } catch {
      /* corrupted cache → fall back to bundled default */
    }
  }
  return {
    catalog: DEFAULT_CATALOG,
    info: { source: 'default', version: DEFAULT_CATALOG.version, updated_at: DEFAULT_CATALOG.updated_at },
  };
}

export function saveCachedCatalog(paths: ResolvedPaths, catalog: CatalogConfig): void {
  mkdirSync(path.dirname(paths.catalogPath), { recursive: true, mode: 0o700 });
  const validated = parseCatalogConfig(catalog);
  const tmp = `${paths.catalogPath}.${process.pid}.tmp`;
  writeFileSync(tmp, `${JSON.stringify(validated, null, 2)}\n`, { encoding: 'utf8', mode: 0o600 });
  renameSync(tmp, paths.catalogPath);
}

export interface RefreshCatalogResult {
  updated: boolean;
  not_modified?: boolean;
  version: number;
  error?: string;
  catalog?: CatalogConfig;
}

function errorCode(error: unknown): string {
  if (error instanceof Error) {
    if (error.name === 'TimeoutError' || error.name === 'AbortError') return 'timeout';
    const cause = (error as Error & { cause?: { code?: string } }).cause;
    if (cause && typeof cause.code === 'string') return cause.code;
    return error.name || 'network_error';
  }
  return 'network_error';
}

/**
 * GET {server_url}/api/v1/config/catalog with If-None-Match. The only network target is config.server_url.
 * Never throws; errors are reduced to a short code (no response bodies, no token).
 */
export async function refreshCatalog(opts: {
  config: CollectorConfig;
  paths: ResolvedPaths;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
}): Promise<RefreshCatalogResult> {
  const { config, paths } = opts;
  const current = loadCachedCatalog(paths);
  if (!config.server_url) return { updated: false, version: current.catalog.version, error: 'no_server_url' };
  const fetchFn = opts.fetchImpl ?? fetch;
  const headers: Record<string, string> = { Accept: 'application/json' };
  if (config.device_token) headers.Authorization = `Bearer ${config.device_token}`;
  headers['If-None-Match'] = `"${current.catalog.version}"`;
  try {
    const response = await fetchFn(`${config.server_url}/api/v1/config/catalog`, {
      method: 'GET',
      headers,
      signal: AbortSignal.timeout(opts.timeoutMs ?? 10000),
    });
    if (response.status === 304) {
      return { updated: false, not_modified: true, version: current.catalog.version };
    }
    if (!response.ok) {
      return { updated: false, version: current.catalog.version, error: `http_${response.status}` };
    }
    const json = (await response.json()) as unknown;
    const catalog = parseCatalogConfig(json);
    saveCachedCatalog(paths, catalog);
    return { updated: true, version: catalog.version, catalog };
  } catch (error) {
    return { updated: false, version: current.catalog.version, error: errorCode(error) };
  }
}
