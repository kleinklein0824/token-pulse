import { accessSync, constants as fsConstants, existsSync, statSync } from 'node:fs';
import { createHash, randomUUID } from 'node:crypto';
import path from 'node:path';
import { gzipSync } from 'node:zlib';
import {
  DEFAULT_CATALOG,
  computeEventId,
  parseIngestBatchResponse,
  resolveHarnessId,
} from '@token-pulse/shared';
import type { IngestBatchRequest, IngestBatchResponse, VendorMapEntry } from '@token-pulse/shared';
import {
  ConfigError,
  DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
  DEFAULT_INTERVAL_SECONDS,
  DEFAULT_LOOKBACK_DAYS,
  inspectDirPermissions,
  inspectFilePermissions,
  maskToken,
} from './config.js';
import type { CollectorConfig, ResolvedPaths } from './config.js';
import { loadCachedCatalog, refreshCatalog } from './catalog.js';
import type { CatalogCacheInfo } from './catalog.js';
import { buildEventFromRaw, digestEvent, localOffsetMinutes, rawSnapshotTotal, serializeUsageEvent } from './pipeline.js';
import type { EventDigest } from './pipeline.js';
import { CollectorState } from './state.js';
import { createAdapter, enabledHarnessIds, listHarnessBindings } from './adapters/registry.js';
import type { HarnessBinding } from './adapters/registry.js';
import type { DetectResult, FileCursor, HarnessCollector, RawUsageRecord, ScanContext, ScanResult } from './adapters/types.js';
import { VERSION } from './version.js';
import type { CloudSyncResult } from './local-sync.js';

/** Files modified less than this many ms before scan start are treated as hot and re-parsed next round. */
export const HOT_FILE_WINDOW_MS = 2000;
const MAX_SYNC_BATCHES_PER_ROUND = 100;
const MAX_DRY_RUN_DIGESTS = 200;

export class EngineError extends Error {
  readonly code: string;
  constructor(code: string, message: string) {
    super(message);
    this.name = 'EngineError';
    this.code = code;
  }
}

export interface EngineOptions {
  paths: ResolvedPaths;
  config: CollectorConfig;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  /** Override OS home for adapter default paths (tests use isolated fixtures). */
  homeDir?: string;
  fetchImpl?: typeof fetch;
  now?: () => number;
  /** Reuse an existing state handle (caller keeps ownership). */
  state?: CollectorState;
  log?: (line: string) => void;
}

export interface HarnessScanReport {
  harness_id: string;
  base_adapter: string;
  status: DetectResult['status'] | 'error' | 'disabled';
  files_found: number;
  files_scanned: number;
  files_skipped: number;
  roots: string[];
  warnings: string[];
  message?: string;
  latest_mtime?: string;
  records: number;
  enqueued: number;
  duplicates: number;
  parse_errors: number;
  skipped_lines: number;
  degraded: boolean;
  error?: string;
}

export interface ScanTotals {
  files_found: number;
  files_scanned: number;
  files_skipped: number;
  records: number;
  enqueued: number;
  duplicates: number;
  parse_errors: number;
  skipped_lines: number;
}

export interface ScanReport {
  scanned_at: string;
  duration_ms: number;
  dry_run: boolean;
  harnesses: HarnessScanReport[];
  totals: ScanTotals;
  events?: EventDigest[];
}

export interface SyncResult {
  attempted: number;
  inserted: number;
  deduplicated: number;
  quarantined: number;
  retried: number;
  batches: number;
  skipped?: 'no_server_url' | 'no_device_token' | 'nothing_pending';
  error?: string;
}

export interface HeartbeatResult {
  sent: boolean;
  skipped?: 'no_server_url' | 'no_device_token' | 'not_due' | 'backoff';
  error?: string;
}

export interface RoundResult {
  scan: ScanReport;
  sync?: SyncResult;
  heartbeat?: HeartbeatResult;
  catalog?: { updated: boolean; version: number; error?: string };
  /** Present in hybrid local mode when a cloud sync target is configured. */
  cloud_sync?: CloudSyncResult;
}

export interface StatusReport {
  config: {
    config_path: string;
    data_dir: string;
    server_url: string;
    device_name: string;
    device_id: string;
    device_token: string;
    salt_present: boolean;
    interval_seconds: number;
    batch_size: number;
  };
  outbox: { pending: number; sent: number; quarantined: number };
  last_error: string | null;
  last_sync_at: string | null;
  last_scan_at: string | null;
  last_heartbeat_at: string | null;
  last_heartbeat_error: string | null;
  catalog: CatalogCacheInfo;
  cursors: Array<{ harness_id: string; files: number; last_scan_at: string | null }>;
  quarantine_recent: Array<{ event_id: string; reason: string; quarantined_at: string }>;
}

export interface DoctorHarnessReport {
  id: string;
  display_name: string;
  base_adapter: string;
  enabled: boolean;
  origin: string;
  kind: string;
  builtin: boolean;
  custom: boolean;
  scan_paths: string[];
  status: string;
  roots: string[];
  files_found: number;
  readable: boolean;
  latest_mtime?: string;
  warnings: string[];
  message?: string;
}

export interface DoctorReport {
  version: string;
  config: {
    path: string;
    exists: boolean;
    valid: boolean;
    server_url: string;
    device_name: string;
    device_id: string;
    device_token: string;
    salt_present: boolean;
    interval_seconds: number;
    batch_size: number;
  };
  permissions: {
    data_dir: ReturnType<typeof inspectDirPermissions>;
    config_file: ReturnType<typeof inspectFilePermissions>;
  };
  harnesses: DoctorHarnessReport[];
  vendor_map: Array<{ match: 'host' | 'alias'; value: string; vendor: string; provider_type: string; multiplier?: number }>;
  catalog: CatalogCacheInfo;
  outbox: { pending: number; sent: number; quarantined: number };
  last_error: string | null;
  connectivity: { ok: boolean; status?: number; error?: string; latency_ms?: number } | null;
}

function errorCode(error: unknown): string {
  if (error instanceof EngineError) return error.code;
  if (error instanceof Error) {
    if (error.name === 'TimeoutError' || error.name === 'AbortError') return 'timeout';
    const cause = (error as Error & { cause?: { code?: string } }).cause;
    if (cause && typeof cause.code === 'string') return cause.code;
    if (error.name) return error.name;
  }
  return 'error';
}

function fileKeyFor(harnessId: string, filePath: string): string {
  return createHash('sha256').update(`${harnessId}|${filePath}`).digest('hex');
}

export class Engine {
  readonly paths: ResolvedPaths;
  readonly config: CollectorConfig;
  readonly state: CollectorState;
  private readonly ownsState: boolean;
  private readonly env: NodeJS.ProcessEnv;
  private readonly platform: NodeJS.Platform;
  private readonly homeDir: string;
  private readonly fetchImpl: typeof fetch;
  private readonly now: () => number;
  private readonly log: (line: string) => void;

  constructor(opts: EngineOptions) {
    this.paths = opts.paths;
    this.config = opts.config;
    this.env = opts.env ?? process.env;
    this.platform = opts.platform ?? process.platform;
    this.homeDir = opts.homeDir ?? opts.paths.userHome;
    this.fetchImpl = opts.fetchImpl ?? fetch;
    this.now = opts.now ?? (() => Date.now());
    this.log = opts.log ?? (() => {});
    if (opts.state) {
      this.state = opts.state;
      this.ownsState = false;
    } else {
      this.state = new CollectorState(opts.paths.statePath);
      this.ownsState = true;
    }
  }

  close(): void {
    if (this.ownsState) this.state.close();
  }

  /** Current clock value (ms) using the engine's injectable clock. */
  nowForHook(): number {
    return this.now();
  }

  private bindings(): HarnessBinding[] {
    return listHarnessBindings(this.config);
  }

  private adapterFor(binding: HarnessBinding): HarnessCollector {
    return createAdapter(binding.base_adapter, {
      id: binding.id,
      displayName: binding.display_name,
      scanPaths: binding.scan_paths,
    });
  }

  private lookbackDays(): { opencode: number; minimax: number } {
    const cfg = this.config.initial_lookback_days;
    return {
      opencode: cfg?.opencode ?? DEFAULT_LOOKBACK_DAYS.opencode,
      minimax: cfg?.minimax ?? DEFAULT_LOOKBACK_DAYS.minimax,
    };
  }

  // ————————————————————————— scan —————————————————————————

  async scanOnce(opts: { harnessId?: string; dryRun?: boolean } = {}): Promise<ScanReport> {
    const scanStartMs = this.now();
    const scanIso = new Date(scanStartMs).toISOString();
    const dryRun = Boolean(opts.dryRun);
    const { catalog } = loadCachedCatalog(this.paths);
    const offsetMinutes = localOffsetMinutes(new Date(scanStartMs));
    const lookback = this.lookbackDays();

    const allBindings = this.bindings();
    let bindings = allBindings;
    let requestedId: string | undefined;
    if (opts.harnessId) {
      requestedId = resolveHarnessId(opts.harnessId);
      bindings = allBindings.filter((b) => b.id === requestedId);
    }

    const harnessReports: HarnessScanReport[] = [];
    const dryRunDigests: EventDigest[] = [];
    const totals: ScanTotals = {
      files_found: 0,
      files_scanned: 0,
      files_skipped: 0,
      records: 0,
      enqueued: 0,
      duplicates: 0,
      parse_errors: 0,
      skipped_lines: 0,
    };

    if (requestedId && bindings.length === 0) {
      throw new EngineError('unknown_harness', `unknown harness id: ${opts.harnessId}`);
    }

    for (const binding of bindings) {
      if (opts.harnessId) {
        if (!binding.enabled) {
          harnessReports.push({
            harness_id: binding.id,
            base_adapter: binding.base_adapter,
            status: 'disabled',
            files_found: 0,
            files_scanned: 0,
            files_skipped: 0,
            roots: [],
            warnings: [],
            message: 'harness is disabled or has no file adapter; enable it with `token-pulse harness add`',
            records: 0,
            enqueued: 0,
            duplicates: 0,
            parse_errors: 0,
            skipped_lines: 0,
            degraded: false,
          });
          continue;
        }
      } else if (!binding.enabled) {
        continue;
      }

      const adapter = this.adapterFor(binding);
      const report: HarnessScanReport = {
        harness_id: binding.id,
        base_adapter: binding.base_adapter,
        status: 'not_found',
        files_found: 0,
        files_scanned: 0,
        files_skipped: 0,
        roots: [],
        warnings: [],
        records: 0,
        enqueued: 0,
        duplicates: 0,
        parse_errors: 0,
        skipped_lines: 0,
        degraded: false,
      };
      harnessReports.push(report);

      const scanRoot = this.config.scan_roots[binding.id] ?? this.config.scan_roots[binding.base_adapter];
      let detected: DetectResult;
      try {
        detected = await adapter.detect({
          harnessId: binding.id,
          baseAdapter: binding.base_adapter,
          scanPaths: binding.scan_paths,
          scanRoot,
          homeDir: this.homeDir,
          env: this.env,
          platform: this.platform,
          nowMs: scanStartMs,
        });
      } catch (error) {
        report.status = 'error';
        report.error = errorCode(error);
        continue;
      }
      report.status = detected.status;
      report.roots = detected.roots;
      report.warnings = [...detected.warnings];
      report.files_found = detected.files.length;
      if (detected.message) report.message = detected.message;
      if (detected.files.length > 0) {
        const latest = Math.max(...detected.files.map((f) => f.mtimeMs));
        report.latest_mtime = new Date(latest).toISOString();
      }
      totals.files_found += detected.files.length;
      if (detected.status !== 'available') continue;

      for (const file of detected.files) {
        const fileKey = fileKeyFor(binding.id, file.path);
        const cursor = this.state.getCursor(fileKey);
        // SQLite changes often live in the WAL first; the main DB file's size/mtime can
        // stay unchanged between scans. Include the WAL stamp so new rows are not skipped.
        let effectiveSize = file.size;
        let effectiveMtime = file.mtimeMs;
        if (file.kind === 'sqlite') {
          try {
            const walPath = `${file.path}-wal`;
            if (existsSync(walPath)) {
              const wal = statSync(walPath);
              effectiveSize += wal.size;
              effectiveMtime = Math.max(effectiveMtime, wal.mtimeMs);
            }
          } catch {
            /* WAL rotated concurrently; fall back to the main database stamp */
          }
        }
        const stampSame =
          cursor !== null &&
          cursor.file_size === effectiveSize &&
          cursor.mtime_ms === effectiveMtime &&
          cursor.inode === file.inode;
        const parserSame = cursor !== null && cursor.parser_version === adapter.parserVersion;
        const hot = scanStartMs - effectiveMtime < HOT_FILE_WINDOW_MS;
        if (stampSame && parserSame && cursor.hot_on_last_scan === 0 && !hot) {
          report.files_skipped += 1;
          totals.files_skipped += 1;
          continue;
        }

        // Truncation, rotation (inode change) or parser upgrade → restart from the beginning of the file.
        let effectiveCursor: FileCursor | null = cursor;
        if (cursor && (!parserSame || file.size < cursor.byte_offset || cursor.inode !== file.inode)) {
          effectiveCursor = { ...cursor, byte_offset: 0, line_offset: 0 };
        }

        const scanCtx: ScanContext = {
          harnessId: binding.id,
          baseAdapter: binding.base_adapter,
          fileKey,
          file,
          cursor: effectiveCursor,
          homeDir: this.homeDir,
          env: this.env,
          platform: this.platform,
          kv: { get: (key: string) => this.state.getKv(key) },
          nowMs: scanStartMs,
          scanStartMs,
          vendorMap: this.config.vendor_map,
          initialLookbackDays: lookback,
        };

        let result: ScanResult;
        try {
          result = await adapter.scanIncremental(effectiveCursor, scanCtx);
        } catch (error) {
          report.error = errorCode(error);
          report.warnings.push(`scan failed: ${report.error}`);
          continue;
        }
        report.files_scanned += 1;
        totals.files_scanned += 1;
        if (result.warnings) report.warnings.push(...result.warnings);
        if (result.degraded) report.degraded = true;
        const parseErrors = result.parseErrors ?? 0;
        const skippedLines = result.skippedLines ?? 0;
        report.parse_errors += parseErrors;
        report.skipped_lines += skippedLines;
        totals.parse_errors += parseErrors;
        totals.skipped_lines += skippedLines;

        // Build events through the shared pipeline; raw identifiers are hashed and never persisted.
        const prepared: Array<{ eventId: string; payloadJson: string; sourceKey: string; digest: EventDigest; snapshotTotal: number }> = [];
        // Collapse repeated snapshots of the same source_key inside one chunk: the largest
        // snapshot wins and keeps the earliest timestamp (matching the server-side correction
        // path), while the superseded rows still count as duplicates.
        const chosenInFile = new Map<string, { raw: RawUsageRecord; snapshotTotal: number; order: number }>();
        for (const raw of result.records as RawUsageRecord[]) {
          report.records += 1;
          totals.records += 1;
          const snapshotTotal = rawSnapshotTotal(raw);
          const previous = chosenInFile.get(raw.source_key);
          if (previous) {
            report.duplicates += 1;
            totals.duplicates += 1;
            if (snapshotTotal > previous.snapshotTotal) {
              const earliest =
                String(previous.raw.timestamp_utc) <= String(raw.timestamp_utc) ? previous.raw.timestamp_utc : raw.timestamp_utc;
              const merged: RawUsageRecord = { ...raw, timestamp_utc: earliest };
              if (previous.raw.local_date !== undefined && String(previous.raw.timestamp_utc) <= String(raw.timestamp_utc)) {
                merged.local_date = previous.raw.local_date;
              }
              chosenInFile.set(raw.source_key, { raw: merged, snapshotTotal, order: previous.order });
            }
            continue;
          }
          chosenInFile.set(raw.source_key, { raw, snapshotTotal, order: chosenInFile.size });
        }
        const chosenRecords = Array.from(chosenInFile.values()).sort((a, b) => a.order - b.order);
        for (const { raw, snapshotTotal } of chosenRecords) {
          const seenMax = this.state.getSeenSourceMaxTotal(binding.id, raw.source_key);
          if (seenMax !== undefined) {
            // Legacy rows (no recorded size) fall back to the outbox payload; if that is
            // unknown too, keep the historical behaviour and treat it as a duplicate.
            const known = seenMax ?? this.state.getOutboxTotalTokens(computeEventId(this.config.device_id, binding.id, raw.source_key));
            if (known === null || snapshotTotal <= known) {
              report.duplicates += 1;
              totals.duplicates += 1;
              continue;
            }
          }
          try {
            const vendor = await adapter.inferVendorContext(raw, { vendorMap: this.config.vendor_map });
            const event = buildEventFromRaw(raw, {
              salt: this.config.salt,
              deviceId: this.config.device_id,
              deviceName: this.config.device_name,
              harnessId: binding.id,
              catalog,
              vendor,
              localOffsetMinutes: offsetMinutes,
              platform: this.platform,
            });
            prepared.push({
              eventId: event.event_id,
              payloadJson: serializeUsageEvent(event),
              sourceKey: raw.source_key,
              digest: digestEvent(event),
              snapshotTotal,
            });
          } catch (error) {
            report.parse_errors += 1;
            totals.parse_errors += 1;
            this.log(`scan ${binding.id}: event build skipped (${errorCode(error)})`);
          }
        }

        if (dryRun) {
          for (const item of prepared) {
            if (dryRunDigests.length < MAX_DRY_RUN_DIGESTS) dryRunDigests.push(item.digest);
            report.enqueued += 1;
            totals.enqueued += 1;
          }
          continue;
        }

        const nextCursor: FileCursor = {
          file_key: fileKey,
          harness_id: binding.id,
          file_size: effectiveSize,
          mtime_ms: effectiveMtime,
          inode: file.inode,
          parser_version: adapter.parserVersion,
          byte_offset: result.nextByteOffset ?? effectiveCursor?.byte_offset ?? 0,
          line_offset: result.nextLineOffset ?? effectiveCursor?.line_offset ?? 0,
          hot_on_last_scan: hot ? 1 : 0,
          last_scan_at: scanIso,
        };
        const kvUpdates = result.kvUpdates ?? {};
        try {
          const applied = this.state.transaction(() => {
            let enqueued = 0;
            let duplicates = 0;
            for (const item of prepared) {
              // A larger streaming snapshot of the same event upgrades the queued (or
              // already-sent) outbox row; equal / stale snapshots stay duplicates.
              if (this.state.upsertEventSnapshot(item.eventId, item.payloadJson, scanIso) === 'duplicate') duplicates += 1;
              else enqueued += 1;
              this.state.markSeenSource(binding.id, item.sourceKey, scanIso, item.snapshotTotal);
            }
            for (const [key, value] of Object.entries(kvUpdates)) this.state.setKv(key, value, scanIso);
            this.state.putCursor(nextCursor);
            return { enqueued, duplicates };
          });
          report.enqueued += applied.enqueued;
          report.duplicates += applied.duplicates;
          totals.enqueued += applied.enqueued;
          totals.duplicates += applied.duplicates;
        } catch (error) {
          report.error = errorCode(error);
          report.warnings.push(`commit failed: ${report.error}`);
        }
      }
    }

    if (!dryRun) this.state.setKv('last_scan_at', scanIso, scanIso);
    const report: ScanReport = {
      scanned_at: scanIso,
      duration_ms: Math.max(0, this.now() - scanStartMs),
      dry_run: dryRun,
      harnesses: harnessReports,
      totals,
    };
    if (dryRun) report.events = dryRunDigests;
    return report;
  }

  // ————————————————————————— sync —————————————————————————

  async syncOutbox(): Promise<SyncResult> {
    const result: SyncResult = { attempted: 0, inserted: 0, deduplicated: 0, quarantined: 0, retried: 0, batches: 0 };
    if (!this.config.server_url) {
      result.skipped = 'no_server_url';
      return result;
    }
    if (!this.config.device_token) {
      result.skipped = 'no_device_token';
      return result;
    }
    const batchSize = Math.max(1, Math.min(1000, Math.floor(this.config.batch_size || 200)));
    let first = true;
    for (let i = 0; i < MAX_SYNC_BATCHES_PER_ROUND; i += 1) {
      const nowMs = this.now();
      const nowIso = new Date(nowMs).toISOString();
      const rows = this.state.pendingEvents(nowIso, batchSize);
      if (rows.length === 0) {
        if (first) result.skipped = 'nothing_pending';
        break;
      }
      first = false;
      result.batches += 1;
      const ids = rows.map((r) => r.event_id);
      result.attempted += ids.length;
      const events = rows.map((r) => JSON.parse(r.payload_json) as unknown);
      const body: IngestBatchRequest = { schema_version: 1, batch_id: randomUUID(), events: events as IngestBatchRequest['events'] };
      const compressed = gzipSync(Buffer.from(JSON.stringify(body), 'utf8'));
      const headers: Record<string, string> = {
        Authorization: `Bearer ${this.config.device_token}`,
        'Content-Type': 'application/json',
        'Content-Encoding': 'gzip',
        'X-Client-Version': VERSION,
        'X-Device-Id': this.config.device_id,
      };
      // A POST is not retried by fetch(), and a pooled keep-alive socket may
      // be closed by the server during a long local scan. Retrying once is
      // safe because ingest is idempotent on event_id.
      let response: Response | null = null;
      for (let attempt = 0; attempt < 2; attempt += 1) {
        try {
          response = await this.fetchImpl(`${this.config.server_url}/api/v1/ingest/batch`, {
            method: 'POST',
            headers,
            body: compressed,
            signal: AbortSignal.timeout(15000),
          });
          break;
        } catch (error) {
          const code = errorCode(error);
          const staleSocket =
            code === 'ECONNRESET' || code === 'UND_ERR_SOCKET' || code === 'EPIPE' || code === 'UND_ERR_CLOSE';
          if (attempt === 0 && staleSocket) {
            await new Promise((resolve) => setTimeout(resolve, 150));
            continue;
          }
          this.state.markRetry(ids, code, this.now());
          result.retried += ids.length;
          result.error = code;
          break;
        }
      }
      if (response === null) break;

      if (response.status >= 200 && response.status < 300) {
        let parsed: IngestBatchResponse;
        try {
          parsed = parseIngestBatchResponse((await response.json()) as unknown);
        } catch {
          this.state.markRetry(ids, 'invalid_response', this.now());
          result.retried += ids.length;
          result.error = 'invalid_response';
          break;
        }
        const rejectedByIndex = new Map<number, string>();
        for (const rej of parsed.rejected) rejectedByIndex.set(rej.index, rej.code);
        const acceptedIds: string[] = [];
        const rejectedIds: string[] = [];
        const reasons = new Set<string>();
        rows.forEach((row, index) => {
          const code = rejectedByIndex.get(index);
          if (code === undefined) {
            acceptedIds.push(row.event_id);
          } else {
            rejectedIds.push(row.event_id);
            reasons.add(`rejected:${code}`);
          }
        });
        const reason = rejectedIds.length > 0 ? [...reasons].join(',').slice(0, 100) : '';
        this.state.transaction(() => {
          if (acceptedIds.length > 0) this.state.markSent(acceptedIds, nowIso);
          if (rejectedIds.length > 0) this.state.quarantine(rejectedIds, reason, nowIso);
          this.state.setKv('last_sync_at', nowIso, nowIso);
          this.state.deleteKv('last_sync_error');
        });
        result.inserted += parsed.inserted;
        result.deduplicated += parsed.deduplicated;
        result.quarantined += rejectedIds.length;
        if (acceptedIds.length === 0 && rejectedIds.length === 0) break;
        if (rows.length < batchSize) break;
        continue;
      }

      const status = response.status;
      const code = `http_${status}`;
      if (status === 400 || status === 413 || status === 422) {
        // Permanent validation / payload failures: quarantine so they never loop.
        this.state.quarantine(ids, code, nowIso);
        this.state.setKv('last_sync_error', code, nowIso);
        result.quarantined += ids.length;
        result.error = code;
        if (rows.length < batchSize) break;
        continue;
      }
      if (status === 429 || status >= 500 || (status >= 400 && status < 500)) {
        this.state.markRetry(ids, code, this.now());
        this.state.setKv('last_sync_error', code, nowIso);
        result.retried += ids.length;
        result.error = code;
        break;
      }
      this.state.markRetry(ids, code, this.now());
      result.retried += ids.length;
      result.error = code;
      break;
    }
    return result;
  }

  async heartbeat(force: boolean = false): Promise<HeartbeatResult> {
    if (!this.config.server_url) return { sent: false, skipped: 'no_server_url' };
    if (!this.config.device_token) return { sent: false, skipped: 'no_device_token' };
    const nowMs = this.now();
    const nowIso = new Date(nowMs).toISOString();
    const intervalMs = (this.config.heartbeat_interval_seconds ?? DEFAULT_HEARTBEAT_INTERVAL_SECONDS) * 1000;
    const lastSuccess = this.state.getKv('last_heartbeat_at');
    const lastAttempt = this.state.getKv('last_heartbeat_attempt_at');
    if (!force && lastSuccess) {
      const t = Date.parse(lastSuccess);
      if (Number.isFinite(t) && nowMs - t < intervalMs) return { sent: false, skipped: 'not_due' };
    }
    if (!force && lastAttempt) {
      const t = Date.parse(lastAttempt);
      if (Number.isFinite(t) && nowMs - t < intervalMs) return { sent: false, skipped: 'backoff' };
    }
    this.state.setKv('last_heartbeat_attempt_at', nowIso, nowIso);
    const body = {
      harnesses: enabledHarnessIds(this.config),
      collector_version: VERSION,
      platform: `${this.platform}-${process.arch}`,
      device_name: this.config.device_name,
    };
    try {
      const response = await this.fetchImpl(`${this.config.server_url}/api/v1/devices/heartbeat`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.config.device_token}`,
          'Content-Type': 'application/json',
          'X-Client-Version': VERSION,
          'X-Device-Id': this.config.device_id,
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(10000),
      });
      if (response.status >= 200 && response.status < 300) {
        this.state.setKv('last_heartbeat_at', nowIso, nowIso);
        this.state.deleteKv('last_heartbeat_error');
        return { sent: true };
      }
      const code = `http_${response.status}`;
      this.state.setKv('last_heartbeat_error', code, nowIso);
      return { sent: false, error: code };
    } catch (error) {
      const code = errorCode(error);
      this.state.setKv('last_heartbeat_error', code, nowIso);
      return { sent: false, error: code };
    }
  }

  async runRound(opts: { harnessId?: string; noSync?: boolean; dryRun?: boolean; catalogTimeoutMs?: number } = {}): Promise<RoundResult> {
    const round: RoundResult = {
      scan: { scanned_at: new Date(this.now()).toISOString(), duration_ms: 0, dry_run: Boolean(opts.dryRun), harnesses: [], totals: { files_found: 0, files_scanned: 0, files_skipped: 0, records: 0, enqueued: 0, duplicates: 0, parse_errors: 0, skipped_lines: 0 } },
    };
    if (opts.dryRun) {
      round.scan = await this.scanOnce({ harnessId: opts.harnessId, dryRun: true });
      return round;
    }
    if (!opts.noSync && this.config.server_url && this.config.device_token) {
      const refreshed = await refreshCatalog({ config: this.config, paths: this.paths, fetchImpl: this.fetchImpl, timeoutMs: opts.catalogTimeoutMs ?? 10000 });
      round.catalog = { updated: refreshed.updated, version: refreshed.version };
      if (refreshed.error) round.catalog.error = refreshed.error;
      if (refreshed.catalog) {
        this.config.catalog = { version: refreshed.catalog.version, fetched_at: new Date(this.now()).toISOString() };
      }
    }
    round.scan = await this.scanOnce({ harnessId: opts.harnessId });
    if (!opts.noSync) {
      round.sync = await this.syncOutbox();
      round.heartbeat = await this.heartbeat();
    }
    return round;
  }

  // ————————————————————————— status / doctor —————————————————————————

  status(): StatusReport {
    const catalogInfo = loadCachedCatalog(this.paths).info;
    return {
      config: {
        config_path: this.paths.configPath,
        data_dir: this.paths.dataDir,
        server_url: this.config.server_url,
        device_name: this.config.device_name,
        device_id: this.config.device_id,
        device_token: maskToken(this.config.device_token),
        salt_present: Boolean(this.config.salt),
        interval_seconds: this.config.interval_seconds ?? DEFAULT_INTERVAL_SECONDS,
        batch_size: this.config.batch_size,
      },
      outbox: this.state.outboxCounts(),
      last_error: this.state.lastPendingError() ?? this.state.getKv('last_sync_error'),
      last_sync_at: this.state.getKv('last_sync_at'),
      last_scan_at: this.state.getKv('last_scan_at'),
      last_heartbeat_at: this.state.getKv('last_heartbeat_at'),
      last_heartbeat_error: this.state.getKv('last_heartbeat_error'),
      catalog: catalogInfo,
      cursors: this.state.cursorSummary(),
      quarantine_recent: this.state.listQuarantine(5),
    };
  }

  async doctor(): Promise<DoctorReport> {
    const dirPerms = inspectDirPermissions(this.paths);
    const filePerms = inspectFilePermissions(this.paths.configPath);
    const catalogInfo = loadCachedCatalog(this.paths).info;
    const harnesses: DoctorHarnessReport[] = [];
    for (const binding of this.bindings()) {
      const report: DoctorHarnessReport = {
        id: binding.id,
        display_name: binding.display_name,
        base_adapter: binding.base_adapter,
        enabled: binding.enabled,
        origin: binding.origin,
        kind: binding.kind,
        builtin: binding.builtin,
        custom: binding.catalog_adapter === 'custom',
        scan_paths: [...binding.scan_paths],
        status: 'disabled',
        roots: [],
        files_found: 0,
        readable: true,
        warnings: [],
      };
      harnesses.push(report);
      const shouldDetect = binding.enabled || binding.catalog_adapter === 'custom' || binding.catalog_adapter === 'builtin' || binding.catalog_adapter === 'generic';
      if (!shouldDetect) continue;
      if (!binding.enabled) {
        report.status = 'disabled';
        continue;
      }
      const adapter = this.adapterFor(binding);
      const scanRoot = this.config.scan_roots[binding.id] ?? this.config.scan_roots[binding.base_adapter];
      try {
        const detected = await adapter.detect({
          harnessId: binding.id,
          baseAdapter: binding.base_adapter,
          scanPaths: binding.scan_paths,
          scanRoot,
          homeDir: this.homeDir,
          env: this.env,
          platform: this.platform,
          nowMs: this.now(),
        });
        report.status = detected.status;
        report.roots = detected.roots;
        report.files_found = detected.files.length;
        report.warnings = [...detected.warnings];
        if (detected.message) report.message = detected.message;
        if (detected.files.length > 0) {
          const latest = Math.max(...detected.files.map((f) => f.mtimeMs));
          report.latest_mtime = new Date(latest).toISOString();
          let readable = true;
          for (const file of detected.files) {
            try {
              accessSync(file.path, fsConstants.R_OK);
            } catch {
              readable = false;
            }
          }
          report.readable = readable;
        }
      } catch (error) {
        report.status = 'error';
        report.warnings.push(`detect failed: ${errorCode(error)}`);
      }
    }
    const vendorMapPreview = this.config.vendor_map.map((entry: VendorMapEntry) => ({
      match: entry.host ? ('host' as const) : ('alias' as const),
      value: entry.host ?? entry.alias ?? '',
      vendor: entry.vendor,
      provider_type: entry.provider_type,
      ...(entry.multiplier !== undefined ? { multiplier: entry.multiplier } : {}),
    }));
    let connectivity: DoctorReport['connectivity'] = null;
    if (this.config.server_url) {
      const started = this.now();
      try {
        const response = await this.fetchImpl(`${this.config.server_url}/health`, {
          method: 'GET',
          headers: { Accept: 'application/json' },
          signal: AbortSignal.timeout(2500),
        });
        connectivity = { ok: response.ok, status: response.status, latency_ms: Math.max(0, this.now() - started) };
      } catch (error) {
        connectivity = { ok: false, error: errorCode(error), latency_ms: Math.max(0, this.now() - started) };
      }
    }
    return {
      version: VERSION,
      config: {
        path: this.paths.configPath,
        exists: existsSync(this.paths.configPath),
        valid: true,
        server_url: this.config.server_url,
        device_name: this.config.device_name,
        device_id: this.config.device_id,
        device_token: maskToken(this.config.device_token),
        salt_present: Boolean(this.config.salt),
        interval_seconds: this.config.interval_seconds ?? DEFAULT_INTERVAL_SECONDS,
        batch_size: this.config.batch_size,
      },
      permissions: { data_dir: dirPerms, config_file: filePerms },
      harnesses,
      vendor_map: vendorMapPreview,
      catalog: catalogInfo,
      outbox: this.state.outboxCounts(),
      last_error: this.state.lastPendingError() ?? this.state.getKv('last_sync_error'),
      connectivity,
    };
  }
}

export { DEFAULT_CATALOG, ConfigError };
export type { CatalogCacheInfo };
