import { existsSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { BaseAdapter, asRecord, toIsoTimestamp } from './base.js';
import { num, resolveScanTargets, safeJsonParse, statStamp, str } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const CURSOR_KV_PREFIX = 'opencode.cursor';

interface OpenCodeCursor {
  sortTime: number;
  id: string;
}

function cursorKvKey(ctx: ScanContext, parserVersion: number): string {
  // Scope the incremental cursor to one database file (and its identity / parser version) so
  // multiple databases or a replaced / re-created DB never share or inherit a stale cursor.
  return `${CURSOR_KV_PREFIX}:${ctx.fileKey}:${ctx.file.inode}:${parserVersion}`;
}

function readCursor(ctx: ScanContext, key: string): OpenCodeCursor | null {
  const raw = ctx.kv.get(key);
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (Array.isArray(parsed) && parsed.length >= 2) {
      const sortTime = Number(parsed[0]);
      if (Number.isFinite(sortTime)) return { sortTime, id: String(parsed[1]) };
    }
  } catch {
    /* corrupted cursor → full scan */
  }
  return null;
}

function defaultCandidates(homeDir: string, env: NodeJS.ProcessEnv): string[] {
  const out: string[] = [];
  const xdg = typeof env.XDG_DATA_HOME === 'string' ? env.XDG_DATA_HOME.trim() : '';
  if (xdg) out.push(path.join(xdg, 'opencode', 'opencode.db'));
  out.push(path.join(homeDir, '.local', 'share', 'opencode', 'opencode.db'));
  out.push(path.join(homeDir, 'Library', 'Application Support', 'opencode', 'opencode.db'));
  return out;
}

export class OpenCodeAdapter extends BaseAdapter {
  override readonly baseAdapter = 'opencode';
  override readonly parserVersion = 2;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: defaultCandidates(ctx.homeDir, ctx.env),
      homeDir: ctx.homeDir,
    });
    const candidates: string[] = [];
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      const stamp = statStamp(literal);
      if (stamp) {
        candidates.push(literal);
      } else {
        candidates.push(path.join(literal, 'opencode.db'));
      }
    }
    for (const file of targets.globFiles) candidates.push(file);
    const files = [];
    for (const candidate of candidates) {
      if (!existsSync(candidate)) continue;
      const stamp = statStamp(candidate);
      if (!stamp) continue;
      files.push({ path: candidate, kind: 'sqlite' as const, ...stamp });
    }
    return {
      status: files.length > 0 ? 'available' : 'not_found',
      files,
      roots: targets.display,
      warnings: [],
    };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const db = new DatabaseSync(ctx.file.path, { readOnly: true });
    try {
      db.exec('PRAGMA busy_timeout = 2000');
      const tables = new Set(
        (db.prepare("SELECT name FROM sqlite_master WHERE type IN ('table','view')").all() as Array<Record<string, unknown>>).map((r) => str(r.name)),
      );
      if (!tables.has('message')) {
        return { records: [], nextByteOffset: ctx.file.size, nextLineOffset: 0, warnings: ['opencode schema mismatch'], degraded: true };
      }
      const hasSession = tables.has('session');
      const kvKey = cursorKvKey(ctx, this.parserVersion);
      const saved = readCursor(ctx, kvKey);
      const lookbackMs = ctx.initialLookbackDays.opencode * 24 * 60 * 60 * 1000;
      const since = ctx.nowMs - lookbackMs;

      // OpenCode updates a message row in place until the turn completes (usage grows
      // while time_created and id stay fixed). Track time_updated when the schema has
      // it so later snapshots of the same message are re-read and upgraded.
      const messageCols = new Set(
        (db.prepare('PRAGMA table_info(message)').all() as Array<Record<string, unknown>>).map((r) => str(r.name)),
      );
      const hasTimeUpdated = messageCols.has('time_updated');
      const sortExpr = hasTimeUpdated ? 'COALESCE(m.time_updated, m.time_created)' : 'm.time_created';
      const selectCols = hasSession
        ? `m.id AS id, m.session_id AS session_id, ${sortExpr} AS sort_time, m.time_created AS time_created, m.data AS data, s.version AS version, s.project_id AS project_id`
        : `m.id AS id, m.session_id AS session_id, ${sortExpr} AS sort_time, m.time_created AS time_created, m.data AS data, NULL AS version, NULL AS project_id`;
      const fromJoin = hasSession ? 'FROM message m LEFT JOIN session s ON s.id = m.session_id' : 'FROM message m';

      let rows: Array<Record<string, unknown>>;
      if (saved) {
        rows = db
          .prepare(
            `SELECT ${selectCols} ${fromJoin} WHERE (${sortExpr} > ? OR (${sortExpr} = ? AND m.id > ?)) ORDER BY ${sortExpr} ASC, m.id ASC`,
          )
          .all(saved.sortTime, saved.sortTime, saved.id) as Array<Record<string, unknown>>;
      } else {
        rows = db
          .prepare(`SELECT ${selectCols} ${fromJoin} WHERE ${sortExpr} >= ? ORDER BY ${sortExpr} ASC, m.id ASC`)
          .all(since) as Array<Record<string, unknown>>;
      }

      const records: RawUsageRecord[] = [];
      let parseErrors = 0;
      let maxTime: number | null = saved ? saved.sortTime : null;
      let maxId: string | null = saved ? saved.id : null;
      for (const row of rows) {
        const timeCreated = Number(row.time_created);
        const sortTime = Number(row.sort_time ?? row.time_created);
        const id = String(row.id);
        if (maxTime === null || sortTime > maxTime || (sortTime === maxTime && id > (maxId ?? ''))) {
          maxTime = sortTime;
          maxId = id;
        }
        const data = asRecord(safeJsonParse(str(row.data)));
        if (!data) {
          parseErrors += 1;
          continue;
        }
        if (data.role !== 'assistant') continue;
        const tokens = asRecord(data.tokens);
        if (!tokens) continue;
        const cache = asRecord(tokens.cache);
        const input = num(tokens.input);
        const outputRaw = num(tokens.output);
        const reasoning = num(tokens.reasoning);
        const cacheRead = num(cache?.read);
        const cacheWrite = num(cache?.write);
        if (input + outputRaw + reasoning + cacheRead + cacheWrite <= 0) continue;
        const timestamp = toIsoTimestamp(timeCreated);
        if (!timestamp) {
          parseErrors += 1;
          continue;
        }
        const model = str(data.modelID) || 'unknown';
        const providerId = str(data.providerID);
        const sessionId = str(row.session_id);
        const projectId = row.project_id === null || row.project_id === undefined ? '' : String(row.project_id);
        const record: RawUsageRecord = {
          source_key: id,
          timestamp_utc: timestamp,
          model_raw: model,
          input_tokens: input,
          output_tokens: outputRaw + reasoning,
          cache_read_tokens: cacheRead,
          cache_write_tokens: cacheWrite,
          reasoning_tokens: reasoning,
          is_unclassified_breakdown: false,
          model_prefix: model,
        };
        if (sessionId) record.session_raw = sessionId;
        if (projectId) record.project_raw = projectId;
        record.harness_version = str(row.version) || 'unknown';
        if (providerId) record.vendor_hint = providerId;
        records.push(record);
      }
      const kvUpdates: Record<string, string> = {};
      if (maxTime !== null && maxId !== null) kvUpdates[kvKey] = JSON.stringify([maxTime, maxId]);
      return {
        records,
        nextByteOffset: ctx.file.size,
        nextLineOffset: 0,
        parseErrors,
        kvUpdates,
      };
    } finally {
      try {
        db.close();
      } catch {
        /* ignore */
      }
    }
  }
}
