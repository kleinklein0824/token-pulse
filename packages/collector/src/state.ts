import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { sha256Hex } from '@token-pulse/shared';
import type { FileCursor } from './adapters/types.js';

export interface OutboxRow {
  event_id: string;
  payload_json: string;
  created_at: string;
  attempts: number;
  next_retry_at: string | null;
  sent_at: string | null;
  last_error: string | null;
}

export interface QuarantineRow {
  event_id: string;
  payload_json: string;
  created_at: string;
  reason: string;
  quarantined_at: string;
}

export interface OutboxCounts {
  pending: number;
  sent: number;
  quarantined: number;
}

export interface CursorSummaryRow {
  harness_id: string;
  files: number;
  last_scan_at: string | null;
}

const SCHEMA_SQL = `
PRAGMA journal_mode = WAL;
PRAGMA busy_timeout = 3000;
CREATE TABLE IF NOT EXISTS file_cursors (
  file_key          TEXT PRIMARY KEY,
  harness_id        TEXT NOT NULL,
  file_size         INTEGER NOT NULL DEFAULT 0,
  mtime_ms          INTEGER NOT NULL DEFAULT 0,
  inode             TEXT NOT NULL DEFAULT '',
  parser_version    INTEGER NOT NULL DEFAULT 0,
  byte_offset       INTEGER NOT NULL DEFAULT 0,
  line_offset       INTEGER NOT NULL DEFAULT 0,
  hot_on_last_scan  INTEGER NOT NULL DEFAULT 0,
  last_scan_at      TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_cursors_harness ON file_cursors (harness_id);
CREATE TABLE IF NOT EXISTS outbox (
  event_id      TEXT PRIMARY KEY,
  payload_json  TEXT NOT NULL,
  created_at    TEXT NOT NULL,
  attempts      INTEGER NOT NULL DEFAULT 0,
  next_retry_at TEXT,
  sent_at       TEXT,
  last_error    TEXT
);
CREATE INDEX IF NOT EXISTS idx_outbox_pending ON outbox (sent_at, next_retry_at, created_at);
CREATE TABLE IF NOT EXISTS kv (
  key        TEXT PRIMARY KEY,
  value      TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS seen_sources (
  harness_id  TEXT NOT NULL,
  source_key  TEXT NOT NULL,
  first_seen  TEXT NOT NULL,
  max_total_tokens INTEGER,
  PRIMARY KEY (harness_id, source_key)
);
CREATE TABLE IF NOT EXISTS quarantine (
  event_id      TEXT PRIMARY KEY,
  payload_json  TEXT NOT NULL,
  created_at    TEXT NOT NULL,
  reason        TEXT NOT NULL,
  quarantined_at TEXT NOT NULL
);
`;

function asNumber(value: unknown): number {
  return typeof value === 'number' ? value : Number(value ?? 0);
}

function asString(value: unknown): string {
  return typeof value === 'string' ? value : String(value ?? '');
}

function asNullableString(value: unknown): string | null {
  return value === null || value === undefined ? null : String(value);
}

/** Retry delay (ms) per DESIGN §11.3 step 9: min(300, 5 * 2^attempts) seconds + 0..1000ms jitter. */
export function computeRetryDelayMs(newAttempts: number, jitterMs: number = Math.floor(Math.random() * 1001)): number {
  const seconds = Math.min(300, 5 * 2 ** Math.max(0, newAttempts));
  return seconds * 1000 + Math.max(0, Math.min(1000, jitterMs));
}

/** Extracts total_tokens from a stored outbox event payload; null when unparseable or absent. */
function payloadTotalTokens(payloadJson: string): number | null {
  try {
    const parsed = JSON.parse(payloadJson) as { total_tokens?: unknown } | null;
    const value = parsed?.total_tokens;
    return typeof value === 'number' && Number.isFinite(value) ? value : null;
  } catch {
    return null;
  }
}

export class CollectorState {
  private readonly db: DatabaseSync;
  private closed = false;

  constructor(dbPath: string) {
    mkdirSync(path.dirname(dbPath), { recursive: true, mode: 0o700 });
    this.db = new DatabaseSync(dbPath);
    this.db.exec(SCHEMA_SQL);
    // Migration for state DBs created before max_total_tokens existed: legacy
    // rows keep NULL (unknown) and are backfilled lazily from the outbox payload.
    const seenColumns = this.db.prepare('PRAGMA table_info(seen_sources)').all() as Array<Record<string, unknown>>;
    if (!seenColumns.some((col) => asString(col.name) === 'max_total_tokens')) {
      this.db.exec('ALTER TABLE seen_sources ADD COLUMN max_total_tokens INTEGER');
    }
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    try {
      this.db.close();
    } catch {
      /* ignore */
    }
  }

  /** Run a function inside one IMMEDIATE transaction; rolls back on throw. */
  transaction<T>(fn: () => T): T {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const result = fn();
      this.db.exec('COMMIT');
      return result;
    } catch (error) {
      try {
        this.db.exec('ROLLBACK');
      } catch {
        /* ignore */
      }
      throw error;
    }
  }

  // ——— file cursors ———

  getCursor(fileKey: string): FileCursor | null {
    const row = this.db.prepare('SELECT * FROM file_cursors WHERE file_key = ?').get(fileKey) as Record<string, unknown> | undefined;
    if (!row) return null;
    return {
      file_key: asString(row.file_key),
      harness_id: asString(row.harness_id),
      file_size: asNumber(row.file_size),
      mtime_ms: asNumber(row.mtime_ms),
      inode: asString(row.inode),
      parser_version: asNumber(row.parser_version),
      byte_offset: asNumber(row.byte_offset),
      line_offset: asNumber(row.line_offset),
      hot_on_last_scan: asNumber(row.hot_on_last_scan),
      last_scan_at: asString(row.last_scan_at),
    };
  }

  putCursor(cursor: FileCursor): void {
    this.db
      .prepare(
        `INSERT INTO file_cursors (file_key, harness_id, file_size, mtime_ms, inode, parser_version, byte_offset, line_offset, hot_on_last_scan, last_scan_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(file_key) DO UPDATE SET
           harness_id = excluded.harness_id, file_size = excluded.file_size, mtime_ms = excluded.mtime_ms,
           inode = excluded.inode, parser_version = excluded.parser_version, byte_offset = excluded.byte_offset,
           line_offset = excluded.line_offset, hot_on_last_scan = excluded.hot_on_last_scan, last_scan_at = excluded.last_scan_at`,
      )
      .run(
        cursor.file_key,
        cursor.harness_id,
        cursor.file_size,
        cursor.mtime_ms,
        cursor.inode,
        cursor.parser_version,
        cursor.byte_offset,
        cursor.line_offset,
        cursor.hot_on_last_scan,
        cursor.last_scan_at,
      );
  }

  listCursors(harnessId?: string): FileCursor[] {
    const rows = harnessId
      ? (this.db.prepare('SELECT * FROM file_cursors WHERE harness_id = ? ORDER BY last_scan_at DESC').all(harnessId) as Array<Record<string, unknown>>)
      : (this.db.prepare('SELECT * FROM file_cursors ORDER BY last_scan_at DESC').all() as Array<Record<string, unknown>>);
    return rows.map((row) => ({
      file_key: asString(row.file_key),
      harness_id: asString(row.harness_id),
      file_size: asNumber(row.file_size),
      mtime_ms: asNumber(row.mtime_ms),
      inode: asString(row.inode),
      parser_version: asNumber(row.parser_version),
      byte_offset: asNumber(row.byte_offset),
      line_offset: asNumber(row.line_offset),
      hot_on_last_scan: asNumber(row.hot_on_last_scan),
      last_scan_at: asString(row.last_scan_at),
    }));
  }

  cursorSummary(): CursorSummaryRow[] {
    const rows = this.db
      .prepare('SELECT harness_id, COUNT(*) AS files, MAX(last_scan_at) AS last_scan_at FROM file_cursors GROUP BY harness_id ORDER BY harness_id')
      .all() as Array<Record<string, unknown>>;
    return rows.map((row) => ({
      harness_id: asString(row.harness_id),
      files: asNumber(row.files),
      last_scan_at: asNullableString(row.last_scan_at),
    }));
  }

  // ——— kv ———

  getKv(key: string): string | null {
    const row = this.db.prepare('SELECT value FROM kv WHERE key = ?').get(key) as Record<string, unknown> | undefined;
    return row ? asString(row.value) : null;
  }

  setKv(key: string, value: string, nowIso: string = new Date().toISOString()): void {
    this.db
      .prepare('INSERT INTO kv (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at')
      .run(key, value, nowIso);
  }

  deleteKv(key: string): void {
    this.db.prepare('DELETE FROM kv WHERE key = ?').run(key);
  }

  // ——— seen sources (cross-file dedupe) ———

  hasSeenSource(harnessId: string, sourceKey: string): boolean {
    const hashed = sha256Hex(sourceKey);
    const row = this.db.prepare('SELECT 1 AS hit FROM seen_sources WHERE harness_id = ? AND source_key = ?').get(harnessId, hashed);
    return Boolean(row);
  }

  /**
   * Returns undefined when the source key was never seen, null when it was seen
   * by an older schema version (no recorded snapshot size), or the largest raw
   * token snapshot enqueued so far. Lets a later, larger streaming snapshot of
   * the same message be re-enqueued and corrected server-side.
   */
  getSeenSourceMaxTotal(harnessId: string, sourceKey: string): number | null | undefined {
    const hashed = sha256Hex(sourceKey);
    const row = this.db
      .prepare('SELECT max_total_tokens FROM seen_sources WHERE harness_id = ? AND source_key = ?')
      .get(harnessId, hashed) as Record<string, unknown> | undefined;
    if (!row) return undefined;
    if (row.max_total_tokens === null || row.max_total_tokens === undefined) return null;
    return asNumber(row.max_total_tokens);
  }

  /** Stores only sha256(source_key): raw session / response identifiers never reach the state DB. */
  markSeenSource(harnessId: string, sourceKey: string, nowIso: string, maxTotalTokens?: number): void {
    const total = typeof maxTotalTokens === 'number' && Number.isFinite(maxTotalTokens) ? Math.max(0, Math.floor(maxTotalTokens)) : null;
    this.db
      .prepare(
        `INSERT INTO seen_sources (harness_id, source_key, first_seen, max_total_tokens) VALUES (?, ?, ?, ?)
         ON CONFLICT(harness_id, source_key) DO UPDATE SET max_total_tokens = CASE
           WHEN excluded.max_total_tokens IS NULL THEN seen_sources.max_total_tokens
           WHEN seen_sources.max_total_tokens IS NULL THEN excluded.max_total_tokens
           WHEN excluded.max_total_tokens > seen_sources.max_total_tokens THEN excluded.max_total_tokens
           ELSE seen_sources.max_total_tokens END`,
      )
      .run(harnessId, sha256Hex(sourceKey), nowIso, total);
  }

  // ——— outbox ———

  /** INSERT OR IGNORE by event_id; returns true when a new row was queued. */
  enqueueEvent(eventId: string, payloadJson: string, nowIso: string): boolean {
    const res = this.db
      .prepare('INSERT OR IGNORE INTO outbox (event_id, payload_json, created_at) VALUES (?, ?, ?)')
      .run(eventId, payloadJson, nowIso);
    return Number(res.changes) > 0;
  }

  /**
   * Queues an event snapshot, upgrading an existing outbox row when the new
   * snapshot carries a larger total_tokens. An already-sent row is reset to
   * pending so the server can apply its larger-snapshot correction; a stale or
   * equal snapshot is a no-op. Returns 'inserted' | 'upgraded' | 'duplicate'.
   */
  upsertEventSnapshot(eventId: string, payloadJson: string, nowIso: string): 'inserted' | 'upgraded' | 'duplicate' {
    const existing = this.db
      .prepare('SELECT payload_json FROM outbox WHERE event_id = ?')
      .get(eventId) as Record<string, unknown> | undefined;
    if (!existing) {
      this.db.prepare('INSERT OR IGNORE INTO outbox (event_id, payload_json, created_at) VALUES (?, ?, ?)').run(eventId, payloadJson, nowIso);
      return 'inserted';
    }
    const existingTotal = payloadTotalTokens(asString(existing.payload_json));
    const newTotal = payloadTotalTokens(payloadJson);
    if (existingTotal === null || newTotal === null || newTotal <= existingTotal) return 'duplicate';
    this.db
      .prepare(
        'UPDATE outbox SET payload_json = ?, sent_at = NULL, attempts = 0, next_retry_at = NULL, last_error = NULL WHERE event_id = ?',
      )
      .run(payloadJson, eventId);
    return 'upgraded';
  }

  /** total_tokens recorded in the outbox payload for an event, or null when unknown/absent. */
  getOutboxTotalTokens(eventId: string): number | null {
    const row = this.db.prepare('SELECT payload_json FROM outbox WHERE event_id = ?').get(eventId) as Record<string, unknown> | undefined;
    if (!row) return null;
    return payloadTotalTokens(asString(row.payload_json));
  }

  pendingEvents(nowIso: string, limit: number): OutboxRow[] {
    const safeLimit = Math.max(1, Math.min(1000, Math.floor(limit)));
    const rows = this.db
      .prepare(
        'SELECT event_id, payload_json, created_at, attempts, next_retry_at, sent_at, last_error FROM outbox WHERE sent_at IS NULL AND (next_retry_at IS NULL OR next_retry_at <= ?) ORDER BY created_at ASC, rowid ASC LIMIT ?',
      )
      .all(nowIso, safeLimit) as Array<Record<string, unknown>>;
    return rows.map((row) => ({
      event_id: asString(row.event_id),
      payload_json: asString(row.payload_json),
      created_at: asString(row.created_at),
      attempts: asNumber(row.attempts),
      next_retry_at: asNullableString(row.next_retry_at),
      sent_at: asNullableString(row.sent_at),
      last_error: asNullableString(row.last_error),
    }));
  }

  getOutboxRow(eventId: string): OutboxRow | null {
    const row = this.db
      .prepare('SELECT event_id, payload_json, created_at, attempts, next_retry_at, sent_at, last_error FROM outbox WHERE event_id = ?')
      .get(eventId) as Record<string, unknown> | undefined;
    if (!row) return null;
    return {
      event_id: asString(row.event_id),
      payload_json: asString(row.payload_json),
      created_at: asString(row.created_at),
      attempts: asNumber(row.attempts),
      next_retry_at: asNullableString(row.next_retry_at),
      sent_at: asNullableString(row.sent_at),
      last_error: asNullableString(row.last_error),
    };
  }

  markSent(eventIds: string[], nowIso: string): void {
    const stmt = this.db.prepare('UPDATE outbox SET sent_at = ?, last_error = NULL, next_retry_at = NULL WHERE event_id = ? AND sent_at IS NULL');
    for (const id of eventIds) stmt.run(nowIso, id);
  }

  /** Increment attempts and schedule exponential backoff. Only error codes / status lines are stored. */
  markRetry(eventIds: string[], errorCode: string, nowMs: number, jitterMs?: number): void {
    const select = this.db.prepare('SELECT attempts FROM outbox WHERE event_id = ?');
    const update = this.db.prepare('UPDATE outbox SET attempts = ?, next_retry_at = ?, last_error = ? WHERE event_id = ? AND sent_at IS NULL');
    const safeCode = String(errorCode).slice(0, 120);
    for (const id of eventIds) {
      const row = select.get(id) as Record<string, unknown> | undefined;
      if (!row) continue;
      const attempts = asNumber(row.attempts) + 1;
      const delay = computeRetryDelayMs(attempts, jitterMs);
      const nextRetry = new Date(nowMs + delay).toISOString();
      update.run(attempts, nextRetry, safeCode, id);
    }
  }

  /** Move permanently rejected events out of the outbox so they never loop. */
  quarantine(eventIds: string[], reason: string, nowIso: string): void {
    const select = this.db.prepare('SELECT event_id, payload_json, created_at FROM outbox WHERE event_id = ?');
    const insert = this.db.prepare('INSERT OR REPLACE INTO quarantine (event_id, payload_json, created_at, reason, quarantined_at) VALUES (?, ?, ?, ?, ?)');
    const del = this.db.prepare('DELETE FROM outbox WHERE event_id = ?');
    const safeReason = String(reason).slice(0, 160);
    for (const id of eventIds) {
      const row = select.get(id) as Record<string, unknown> | undefined;
      if (!row) continue;
      insert.run(id, asString(row.payload_json), asString(row.created_at), safeReason, nowIso);
      del.run(id);
    }
  }

  outboxCounts(): OutboxCounts {
    const row = this.db
      .prepare(
        `SELECT
           SUM(CASE WHEN sent_at IS NULL THEN 1 ELSE 0 END) AS pending,
           SUM(CASE WHEN sent_at IS NOT NULL THEN 1 ELSE 0 END) AS sent
         FROM outbox`,
      )
      .get() as Record<string, unknown> | undefined;
    const q = this.db.prepare('SELECT COUNT(*) AS n FROM quarantine').get() as Record<string, unknown> | undefined;
    return {
      pending: asNumber(row?.pending ?? 0),
      sent: asNumber(row?.sent ?? 0),
      quarantined: asNumber(q?.n ?? 0),
    };
  }

  listQuarantine(limit = 50): Array<{ event_id: string; reason: string; quarantined_at: string }> {
    const rows = this.db
      .prepare('SELECT event_id, reason, quarantined_at FROM quarantine ORDER BY quarantined_at DESC LIMIT ?')
      .all(Math.max(1, Math.min(500, limit))) as Array<Record<string, unknown>>;
    return rows.map((row) => ({
      event_id: asString(row.event_id),
      reason: asString(row.reason),
      quarantined_at: asString(row.quarantined_at),
    }));
  }

  /** Last error recorded on any pending outbox row (code only). */
  lastPendingError(): string | null {
    const row = this.db
      .prepare('SELECT last_error FROM outbox WHERE sent_at IS NULL AND last_error IS NOT NULL ORDER BY created_at DESC, rowid DESC LIMIT 1')
      .get() as Record<string, unknown> | undefined;
    return row ? asString(row.last_error) : null;
  }
}
