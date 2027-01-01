import { randomUUID } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { gzipSync } from 'node:zlib';
import { parseCatalogConfig, parseIngestBatchResponse } from '@token-pulse/shared';
import type { CatalogConfig, IngestBatchRequest, IngestBatchResponse, UsageEvent } from '@token-pulse/shared';
import { normalizeServerUrl } from './config.js';
import { VERSION } from './version.js';

export const CLOUD_SYNC_ENV = {
  url: 'TOKEN_PULSE_CLOUD_SYNC_URL',
  token: 'TOKEN_PULSE_CLOUD_SYNC_TOKEN',
  deviceId: 'TOKEN_PULSE_CLOUD_SYNC_DEVICE_ID',
  deviceName: 'TOKEN_PULSE_CLOUD_SYNC_DEVICE_NAME',
} as const;

const HEX64_RE = /^[a-f0-9]{64}$/i;
const STALE_SOCKET_CODES = new Set(['ECONNRESET', 'UND_ERR_SOCKET', 'EPIPE', 'UND_ERR_CLOSE']);
const MAX_BATCHES_PER_ROUND = 100;

/** Cloud target used for hybrid mirroring; kept in local.json when passed explicitly. */
export interface CloudSyncConfig {
  server_url: string;
  device_token: string;
  device_id?: string;
  device_name?: string;
}

export type CloudSyncSource = 'explicit' | 'env' | 'stored' | 'cloud-config' | 'none';

export interface CloudCatalogSyncResult {
  updated: boolean;
  cloud_version?: number;
  local_version?: number;
  error?: string;
}

export interface CloudSyncResult {
  configured: boolean;
  batches: number;
  attempted: number;
  inserted: number;
  deduplicated: number;
  rejected: number;
  pending: number;
  retries: number;
  heartbeat?: boolean;
  heartbeat_error?: string;
  rejected_reason?: string;
  catalog?: CloudCatalogSyncResult;
  error?: string;
}

/** Blank result used when the sync round itself throws before it can report progress. */
export function cloudSyncFailure(error: unknown): CloudSyncResult {
  return {
    configured: true,
    batches: 0,
    attempted: 0,
    inserted: 0,
    deduplicated: 0,
    rejected: 0,
    pending: 0,
    retries: 0,
    error: error instanceof Error ? error.message : String(error),
  };
}

/** Validate and normalize a cloud sync target; null when URL or token is missing/invalid. */
export function normalizeCloudSyncConfig(raw: unknown): CloudSyncConfig | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const obj = raw as Record<string, unknown>;
  const urlRaw = typeof obj.server_url === 'string' ? obj.server_url.trim() : '';
  const token = typeof obj.device_token === 'string' ? obj.device_token.trim() : '';
  if (!urlRaw || !token) return null;
  let server_url: string;
  try {
    server_url = normalizeServerUrl(urlRaw);
  } catch {
    return null;
  }
  if (!/^https?:\/\//i.test(server_url)) return null;
  const out: CloudSyncConfig = { server_url, device_token: token };
  const deviceId = typeof obj.device_id === 'string' ? obj.device_id.trim() : '';
  if (HEX64_RE.test(deviceId)) out.device_id = deviceId.toLowerCase();
  const deviceName = typeof obj.device_name === 'string' ? obj.device_name.trim().slice(0, 128) : '';
  if (deviceName) out.device_name = deviceName;
  return out;
}

function sameTarget(a: CloudSyncConfig, b: CloudSyncConfig): boolean {
  return a.server_url === b.server_url && a.device_token === b.device_token;
}

/**
 * When the target uses the same cloud server and device token as an existing cloud-mode config, reuse
 * its bound device id/name so the cloud device token does not reject events as device_mismatch.
 */
export function enrichCloudSyncIdentity(config: CloudSyncConfig, baseRaw: unknown): CloudSyncConfig {
  if (config.device_id) return config;
  const base = normalizeCloudSyncConfig(baseRaw);
  if (base && base.device_id && sameTarget(base, config)) {
    return { ...config, device_id: base.device_id, device_name: config.device_name ?? base.device_name };
  }
  return config;
}

export interface ResolveCloudSyncInput {
  /** Explicit target; when hasExplicit is true this is used exclusively (null disables sync). */
  explicit?: unknown;
  hasExplicit?: boolean;
  stored?: unknown;
  env?: NodeJS.ProcessEnv;
  /** Raw contents of the base cloud-mode config.json, when present. */
  baseRaw?: unknown;
}

export function resolveCloudSyncConfig(input: ResolveCloudSyncInput): { config: CloudSyncConfig | null; source: CloudSyncSource } {
  const env = input.env ?? process.env;
  if (input.hasExplicit) {
    const config = normalizeCloudSyncConfig(input.explicit);
    if (!config) return { config: null, source: 'none' };
    return { config: enrichCloudSyncIdentity(config, input.baseRaw), source: 'explicit' };
  }
  const envUrl = (env[CLOUD_SYNC_ENV.url] ?? '').trim();
  const envToken = (env[CLOUD_SYNC_ENV.token] ?? '').trim();
  if (envUrl && envToken) {
    const config = normalizeCloudSyncConfig({
      server_url: envUrl,
      device_token: envToken,
      device_id: env[CLOUD_SYNC_ENV.deviceId],
      device_name: env[CLOUD_SYNC_ENV.deviceName],
    });
    if (config) return { config: enrichCloudSyncIdentity(config, input.baseRaw), source: 'env' };
  }
  const stored = normalizeCloudSyncConfig(input.stored);
  if (stored) return { config: enrichCloudSyncIdentity(stored, input.baseRaw), source: 'stored' };
  const base = normalizeCloudSyncConfig(input.baseRaw);
  if (base) return { config: base, source: 'cloud-config' };
  return { config: null, source: 'none' };
}

export interface LocalCloudSyncOptions extends CloudSyncConfig {
  /** Path of the local server SQLite database hosting usage_events. */
  localDbPath: string;
  localServerUrl: string;
  /** Per-process admin key of the local server (used only for catalog pull). */
  adminKey: string;
  localDeviceId: string;
  localDeviceName: string;
  batchSize?: number;
  maxBatches?: number;
  fetchImpl?: typeof fetch;
  now?: () => number;
  log?: (line: string) => void;
}

interface UsageEventRow {
  event_id: string;
  source_key_hash: string | null;
  device_id: string;
  device_name: string;
  timestamp_utc: string;
  local_date: string;
  harness_id: string;
  harness_version: string;
  session_hash: string;
  project_hash: string;
  raw_model: string;
  canonical_model: string;
  model_family: string;
  provider_vendor: string;
  provider_type: string;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  is_unclassified_breakdown: number;
  estimated_cost_usd: number;
  pricing_matched: number;
}

const EVENT_COLUMNS = [
  'event_id',
  'source_key_hash',
  'device_id',
  'device_name',
  'timestamp_utc',
  'local_date',
  'harness_id',
  'harness_version',
  'session_hash',
  'project_hash',
  'raw_model',
  'canonical_model',
  'model_family',
  'provider_vendor',
  'provider_type',
  'input_tokens',
  'output_tokens',
  'cache_read_tokens',
  'cache_write_tokens',
  'reasoning_tokens',
  'total_tokens',
  'is_unclassified_breakdown',
  'estimated_cost_usd',
  'pricing_matched',
] as const;

function errorCode(error: unknown): string {
  if (error instanceof Error) {
    if (error.name === 'TimeoutError' || error.name === 'AbortError') return 'timeout';
    const cause = (error as Error & { cause?: { code?: unknown } }).cause;
    if (cause && typeof cause.code === 'string') return cause.code;
    const code = (error as { code?: unknown }).code;
    if (typeof code === 'string') return code;
    return error.name || 'network_error';
  }
  return 'network_error';
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function clampInt(value: number | undefined, fallback: number, min: number, max: number): number {
  if (value === undefined || !Number.isFinite(value)) return fallback;
  return Math.max(min, Math.min(max, Math.floor(value)));
}

/**
 * Hybrid-mode mirror: the local server database stays the primary store. This helper mirrors
 * usage_events rows that have not yet reached the configured cloud server (idempotent by event_id),
 * sends a heartbeat and pulls newer catalog normalization/pricing back into the local server.
 * Failures never touch local data; unsynced rows are retried on the next round.
 */
export class LocalCloudSync {
  private readonly opts: LocalCloudSyncOptions;
  private readonly db: DatabaseSync;
  private readonly fetchImpl: typeof fetch;
  private readonly now: () => number;
  private readonly batchSize: number;
  private readonly maxBatches: number;
  private readonly identityDeviceId: string;
  private readonly identityDeviceName: string;
  private closed = false;

  constructor(opts: LocalCloudSyncOptions) {
    this.opts = opts;
    this.fetchImpl = opts.fetchImpl ?? fetch;
    this.now = opts.now ?? (() => Date.now());
    this.batchSize = clampInt(opts.batchSize, 200, 1, 1000);
    this.maxBatches = clampInt(opts.maxBatches, MAX_BATCHES_PER_ROUND, 1, 1000);
    this.identityDeviceId = (opts.device_id ?? opts.localDeviceId).toLowerCase();
    this.identityDeviceName = (opts.device_name ?? opts.localDeviceName).trim().slice(0, 128) || 'token-pulse-local';
    this.db = new DatabaseSync(opts.localDbPath);
    try {
      this.db.exec('PRAGMA busy_timeout = 5000');
    } catch {
      /* pragma is best effort */
    }
    this.db.exec(
      'CREATE TABLE IF NOT EXISTS local_cloud_sync (' +
        'event_id TEXT PRIMARY KEY, ' +
        'status TEXT NOT NULL, ' +
        'synced_at TEXT, ' +
        'error TEXT' +
      ')',
    );
  }

  get target(): CloudSyncConfig {
    return {
      server_url: this.opts.server_url,
      device_token: this.opts.device_token,
      ...(this.opts.device_id ? { device_id: this.opts.device_id } : {}),
      ...(this.opts.device_name ? { device_name: this.opts.device_name } : {}),
    };
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    try {
      this.db.close();
    } catch {
      /* best effort */
    }
  }

  private log(line: string): void {
    this.opts.log?.(line);
  }

  private pendingCount(): number {
    const row = this.db
      .prepare(
        'SELECT COUNT(*) AS n FROM usage_events u LEFT JOIN local_cloud_sync s ON s.event_id = u.event_id WHERE s.event_id IS NULL',
      )
      .get() as { n: number | bigint } | undefined;
    return Number(row?.n ?? 0);
  }

  private fetchPending(limit: number): UsageEventRow[] {
    const columns = EVENT_COLUMNS.map((name) => 'u.' + name).join(', ');
    const stmt = this.db.prepare(
      'SELECT ' + columns + ' FROM usage_events u ' +
        'LEFT JOIN local_cloud_sync s ON s.event_id = u.event_id ' +
        'WHERE s.event_id IS NULL ORDER BY u.timestamp_utc ASC, u.event_id ASC LIMIT ?',
    );
    return stmt.all(limit) as unknown as UsageEventRow[];
  }

  private markRows(ids: string[], status: 'synced' | 'rejected', atIso: string, error: string | null): void {
    if (ids.length === 0) return;
    const stmt = this.db.prepare(
      'INSERT INTO local_cloud_sync (event_id, status, synced_at, error) VALUES (?, ?, ?, ?) ' +
        'ON CONFLICT(event_id) DO UPDATE SET status = excluded.status, synced_at = excluded.synced_at, error = excluded.error',
    );
    this.db.exec('BEGIN IMMEDIATE');
    try {
      for (const id of ids) stmt.run(id, status, atIso, error);
      this.db.exec('COMMIT');
    } catch (error) {
      try {
        this.db.exec('ROLLBACK');
      } catch {
        /* ignore */
      }
      throw error;
    }
  }

  private toUsageEvent(row: UsageEventRow): UsageEvent {
    return {
      event_id: row.event_id,
      ...(row.source_key_hash ? { source_key_hash: row.source_key_hash } : {}),
      device_id: this.opts.device_id ?? row.device_id,
      device_name: this.opts.device_name ?? row.device_name,
      timestamp_utc: row.timestamp_utc,
      local_date: row.local_date,
      harness_id: row.harness_id,
      harness_version: row.harness_version,
      session_hash: row.session_hash,
      project_hash: row.project_hash,
      raw_model: row.raw_model,
      canonical_model: row.canonical_model,
      model_family: row.model_family,
      provider_vendor: row.provider_vendor,
      provider_type: row.provider_type as UsageEvent['provider_type'],
      input_tokens: Number(row.input_tokens),
      output_tokens: Number(row.output_tokens),
      cache_read_tokens: Number(row.cache_read_tokens),
      cache_write_tokens: Number(row.cache_write_tokens),
      reasoning_tokens: Number(row.reasoning_tokens),
      total_tokens: Number(row.total_tokens),
      is_unclassified_breakdown: Boolean(row.is_unclassified_breakdown),
      estimated_cost_usd: Number(row.estimated_cost_usd),
      pricing_matched: Boolean(row.pricing_matched),
    };
  }

  private async syncCatalog(): Promise<CloudCatalogSyncResult> {
    try {
      let localVersion: number | undefined;
      try {
        const localRes = await this.fetchImpl(`${this.opts.localServerUrl}/api/v1/config/catalog`, {
          headers: { Accept: 'application/json', 'X-Admin-Key': this.opts.adminKey },
          signal: AbortSignal.timeout(5000),
        });
        if (!localRes.ok) return { updated: false, error: `local_http_${localRes.status}` };
        const localCatalog = parseCatalogConfig((await localRes.json()) as unknown);
        localVersion = localCatalog.version;
      } catch (error) {
        return { updated: false, error: `local_${errorCode(error)}` };
      }
      let cloudRes: Response;
      try {
        cloudRes = await this.fetchImpl(`${this.opts.server_url}/api/v1/config/catalog`, {
          headers: { Accept: 'application/json', Authorization: `Bearer ${this.opts.device_token}` },
          signal: AbortSignal.timeout(10000),
        });
      } catch (error) {
        return { updated: false, local_version: localVersion, error: errorCode(error) };
      }
      if (!cloudRes.ok) {
        await cloudRes.text().catch(() => '');
        return { updated: false, local_version: localVersion, error: `http_${cloudRes.status}` };
      }
      let cloudCatalog: CatalogConfig;
      try {
        cloudCatalog = parseCatalogConfig((await cloudRes.json()) as unknown);
      } catch {
        return { updated: false, local_version: localVersion, error: 'invalid_response' };
      }
      if (cloudCatalog.version <= localVersion) {
        return { updated: false, cloud_version: cloudCatalog.version, local_version: localVersion };
      }
      try {
        const putRes = await this.fetchImpl(`${this.opts.localServerUrl}/api/v1/config/catalog`, {
          method: 'PUT',
          headers: {
            'X-Admin-Key': this.opts.adminKey,
            'Content-Type': 'application/json',
            Accept: 'application/json',
            'If-Match': `"${localVersion}"`,
          },
          body: JSON.stringify({ normalization: cloudCatalog.normalization, pricing: cloudCatalog.pricing }),
          signal: AbortSignal.timeout(10000),
        });
        if (!putRes.ok) {
          await putRes.text().catch(() => '');
          return {
            updated: false,
            cloud_version: cloudCatalog.version,
            local_version: localVersion,
            error: `local_http_${putRes.status}`,
          };
        }
        const updated = parseCatalogConfig((await putRes.json()) as unknown);
        return { updated: true, cloud_version: cloudCatalog.version, local_version: updated.version };
      } catch (error) {
        return { updated: false, cloud_version: cloudCatalog.version, local_version: localVersion, error: errorCode(error) };
      }
    } catch (error) {
      return { updated: false, error: errorCode(error) };
    }
  }

  private async sendHeartbeat(): Promise<{ ok: boolean; error?: string }> {
    let harnesses: string[] = [];
    try {
      const rows = this.db.prepare('SELECT DISTINCT harness_id FROM usage_events LIMIT 64').all() as Array<{ harness_id: string }>;
      harnesses = rows.map((row) => row.harness_id);
    } catch {
      /* heartbeat can still run without a harness summary */
    }
    try {
      const res = await this.fetchImpl(`${this.opts.server_url}/api/v1/devices/heartbeat`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.opts.device_token}`,
          'Content-Type': 'application/json',
          'X-Client-Version': VERSION,
          'X-Device-Id': this.identityDeviceId,
        },
        body: JSON.stringify({
          harnesses,
          device_name: this.identityDeviceName,
          collector_version: VERSION,
          platform: `${process.platform}-${process.arch}`,
        }),
        signal: AbortSignal.timeout(10000),
      });
      if (res.ok) {
        await res.text().catch(() => '');
        return { ok: true };
      }
      await res.text().catch(() => '');
      return { ok: false, error: `http_${res.status}` };
    } catch (error) {
      return { ok: false, error: errorCode(error) };
    }
  }

  async runRound(): Promise<CloudSyncResult> {
    const result: CloudSyncResult = {
      configured: true,
      batches: 0,
      attempted: 0,
      inserted: 0,
      deduplicated: 0,
      rejected: 0,
      pending: 0,
      retries: 0,
    };

    // Pull newer catalog rules/pricing first so subsequent local scans match the cloud.
    result.catalog = await this.syncCatalog();

    const rejectedReasons = new Set<string>();
    for (let i = 0; i < this.maxBatches; i += 1) {
      const rows = this.fetchPending(this.batchSize);
      if (rows.length === 0) break;
      result.batches += 1;
      const ids = rows.map((row) => row.event_id);
      result.attempted += ids.length;
      const events = rows.map((row) => this.toUsageEvent(row));
      const body: IngestBatchRequest = { schema_version: 1, batch_id: randomUUID(), events };
      const compressed = gzipSync(Buffer.from(JSON.stringify(body), 'utf8'));
      const headers: Record<string, string> = {
        Authorization: `Bearer ${this.opts.device_token}`,
        'Content-Type': 'application/json',
        'Content-Encoding': 'gzip',
        'X-Client-Version': VERSION,
        'X-Device-Id': this.identityDeviceId,
      };
      const nowIso = new Date(this.now()).toISOString();
      let response: Response | null = null;
      let lastCode = '';
      for (let attempt = 0; attempt < 2; attempt += 1) {
        try {
          response = await this.fetchImpl(`${this.opts.server_url}/api/v1/ingest/batch`, {
            method: 'POST',
            headers,
            body: compressed,
            signal: AbortSignal.timeout(30000),
          });
          break;
        } catch (error) {
          lastCode = errorCode(error);
          if (attempt === 0 && STALE_SOCKET_CODES.has(lastCode)) {
            await sleep(150);
            continue;
          }
          break;
        }
      }
      if (response === null) {
        result.retries += ids.length;
        result.error = lastCode || 'network_error';
        break;
      }
      if (response.status >= 200 && response.status < 300) {
        let parsed: IngestBatchResponse;
        try {
          parsed = parseIngestBatchResponse((await response.json()) as unknown);
        } catch {
          result.retries += ids.length;
          result.error = 'invalid_response';
          break;
        }
        // Older cloud servers (<= 0.3.0) reject the newer source_key_hash field with validation_error.
        // Retry the same batch without the optional hash so upgrades can be rolled out server-first;
        // `local resync-cloud --yes` re-uploads the hashes once the cloud understands them.
        const legacyHashRejected =
          parsed.inserted === 0 &&
          parsed.deduplicated === 0 &&
          parsed.rejected.length === ids.length &&
          parsed.rejected.every((rej) => rej.code === 'validation_error') &&
          events.some((event) => event.source_key_hash !== undefined);
        if (legacyHashRejected) {
          const legacyEvents = events.map(({ source_key_hash: _hash, ...rest }) => rest);
          const legacyBody: IngestBatchRequest = { schema_version: 1, batch_id: randomUUID(), events: legacyEvents };
          try {
            const legacyResponse = await this.fetchImpl(`${this.opts.server_url}/api/v1/ingest/batch`, {
              method: 'POST',
              headers,
              body: gzipSync(Buffer.from(JSON.stringify(legacyBody), 'utf8')),
              signal: AbortSignal.timeout(30000),
            });
            if (legacyResponse.ok) {
              parsed = parseIngestBatchResponse((await legacyResponse.json()) as unknown);
            } else {
              await legacyResponse.text().catch(() => '');
            }
          } catch {
            /* keep the original rejection result below */
          }
        }
        const rejectedByIndex = new Map<number, string>();
        for (const rej of parsed.rejected) rejectedByIndex.set(rej.index, rej.code);
        const acceptedIds: string[] = [];
        const rejectedIds: string[] = [];
        rows.forEach((row, index) => {
          const code = rejectedByIndex.get(index);
          if (code === undefined) acceptedIds.push(row.event_id);
          else {
            rejectedIds.push(row.event_id);
            rejectedReasons.add(code);
          }
        });
        this.markRows(acceptedIds, 'synced', nowIso, null);
        this.markRows(rejectedIds, 'rejected', nowIso, rejectedIds.length > 0 ? 'rejected:' + [...rejectedReasons].join(',') : null);
        result.inserted += parsed.inserted;
        result.deduplicated += parsed.deduplicated;
        result.rejected += rejectedIds.length;
        if (acceptedIds.length === 0 && rejectedIds.length === 0) break;
        if (rows.length < this.batchSize) break;
        continue;
      }
      const status = response.status;
      const code = `http_${status}`;
      await response.text().catch(() => '');
      if (status === 400 || status === 413 || status === 422) {
        // Permanent payload failure: record as rejected so a bad batch never blocks later events.
        this.markRows(ids, 'rejected', nowIso, code);
        result.rejected += ids.length;
        result.error = code;
        if (rows.length < this.batchSize) break;
        continue;
      }
      // 401/403 (auth or device binding), 429, 5xx and other errors: retry next round.
      result.retries += ids.length;
      result.error = code;
      break;
    }
    if (rejectedReasons.size > 0) result.rejected_reason = [...rejectedReasons].join(',');

    const hb = await this.sendHeartbeat();
    result.heartbeat = hb.ok;
    if (!hb.ok && hb.error) result.heartbeat_error = hb.error;

    try {
      result.pending = this.pendingCount();
    } catch {
      /* pending count is informational */
    }
    this.log(
      `cloud sync: attempted=${result.attempted} inserted=${result.inserted} dedup=${result.deduplicated} rejected=${result.rejected} pending=${result.pending}` +
        (result.error ? ` error=${result.error}` : ''),
    );
    return result;
  }
}
