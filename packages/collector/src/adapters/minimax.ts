import { existsSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { BaseAdapter, toIsoTimestamp } from './base.js';
import { num, resolveScanTargets, statStamp, str } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const LAST_ID_KV_PREFIX = 'minimax.last_id';

function defaultDbPath(homeDir: string): string {
  return path.join(homeDir, '.minimax', 'v2', 'sqlite', 'runtime-state.sqlite');
}

function parseModel(rawModel: string): { model: string; vendorHint?: string; modelPrefix?: string } {
  const value = rawModel.trim();
  const custom = /^custom_provider:(.*)$/i.exec(value);
  if (custom) {
    const rest = (custom[1] ?? '').trim();
    const slash = rest.indexOf('/');
    if (slash > 0) {
      const first = rest.slice(0, slash);
      const remainder = rest.slice(slash + 1);
      // Magpie style: custom_provider:magpie/workbuddy~minimax-m4 → gateway magpie, upstream
      // channel workbuddy, model minimax-m4. Keeping the upstream channel as modelPrefix is what
      // lets the shared vendor resolver distinguish it from the gateway itself.
      if (/^(magpie|local-magpie)$/i.test(first)) {
        const tilde = remainder.indexOf('~');
        if (tilde > 0) {
          return {
            model: remainder.slice(tilde + 1) || remainder,
            vendorHint: first,
            modelPrefix: remainder.slice(0, tilde) || undefined,
          };
        }
        const second = remainder.indexOf('/');
        if (second > 0) {
          return {
            model: remainder.slice(second + 1) || remainder,
            vendorHint: first,
            modelPrefix: remainder.slice(0, second) || undefined,
          };
        }
        return { model: remainder || rest, vendorHint: first };
      }
      return { model: remainder || rest, modelPrefix: first };
    }
    return { model: rest || 'unknown', modelPrefix: rest || undefined };
  }
  const builtin = /^builtin:([^/]+)\/(.*)$/i.exec(value);
  if (builtin) {
    return { model: (builtin[2] ?? '').trim() || value, vendorHint: (builtin[1] ?? '').trim() || undefined };
  }
  // Plain model name: treat as MiniMax CLI default vendor (vendor-map aliases still win via model prefix).
  return { model: value || 'unknown', vendorHint: 'minimax', modelPrefix: value || undefined };
}

export class MiniMaxAdapter extends BaseAdapter {
  override readonly baseAdapter = 'minimax';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [defaultDbPath(ctx.homeDir)],
      homeDir: ctx.homeDir,
    });
    const candidates: string[] = [];
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      const stamp = statStamp(literal);
      if (stamp) candidates.push(literal);
      else candidates.push(path.join(literal, 'runtime-state.sqlite'));
    }
    for (const file of targets.globFiles) candidates.push(file);
    const files = [];
    for (const candidate of candidates) {
      if (!existsSync(candidate)) continue;
      const stamp = statStamp(candidate);
      if (!stamp) continue;
      files.push({ path: candidate, kind: 'sqlite' as const, ...stamp });
    }
    if (files.length > 0) return { status: 'available', files, roots: targets.display, warnings: [] };
    const minimaxDir = path.join(ctx.homeDir, '.minimax');
    if (!ctx.scanPaths?.length && !ctx.scanRoot && existsSync(minimaxDir)) {
      return {
        status: 'degraded',
        files: [],
        roots: targets.display,
        warnings: ['minimax runtime-state.sqlite not found'],
        message: 'minimax directory exists but runtime-state.sqlite is missing',
      };
    }
    return { status: 'not_found', files: [], roots: targets.display, warnings: [] };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const db = new DatabaseSync(ctx.file.path, { readOnly: true });
    try {
      db.exec('PRAGMA busy_timeout = 2000');
      const tables = new Set(
        (db.prepare("SELECT name FROM sqlite_master WHERE type IN ('table','view')").all() as Array<Record<string, unknown>>).map((r) => str(r.name)),
      );
      if (!tables.has('local_runtime_token_usage')) {
        return { records: [], nextByteOffset: ctx.file.size, nextLineOffset: 0, warnings: ['minimax schema mismatch'], degraded: true };
      }
      // One cursor per database file/identity/parser version: sharing a single last_id across
      // several DBs would skip rows whose id is below another DB's high-water mark.
      const lastIdKv = `${LAST_ID_KV_PREFIX}:${ctx.fileKey}:${ctx.file.inode}:${this.parserVersion}`;
      const savedRaw = ctx.kv.get(lastIdKv);
      const savedId = savedRaw !== null && Number.isFinite(Number(savedRaw)) ? Number(savedRaw) : 0;
      const firstScan = savedRaw === null;
      const lookbackMs = ctx.initialLookbackDays.minimax * 24 * 60 * 60 * 1000;
      const cutoff = ctx.nowMs - lookbackMs;
      // Only the whitelisted metering columns are selected; `raw` and `cost_usd` are never read.
      const rows = db
        .prepare(
          'SELECT id, session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens FROM local_runtime_token_usage WHERE id > ? ORDER BY id ASC',
        )
        .all(savedId) as Array<Record<string, unknown>>;
      const records: RawUsageRecord[] = [];
      let maxId = savedId;
      let parseErrors = 0;
      for (const row of rows) {
        const id = Number(row.id);
        if (!Number.isFinite(id)) {
          parseErrors += 1;
          continue;
        }
        const timestamp = toIsoTimestamp(row.ts);
        if (!timestamp) {
          parseErrors += 1;
          continue;
        }
        const tsMs = new Date(timestamp).getTime();
        if (firstScan && tsMs < cutoff) {
          if (id > maxId) maxId = id;
          continue;
        }
        let output = num(row.output_tokens);
        const reasoning = num(row.reasoning_tokens);
        if (output === 0 && reasoning > 0) output = reasoning;
        const input = num(row.input_tokens);
        const cacheRead = num(row.cache_read_tokens);
        const cacheWrite = num(row.cache_write_tokens);
        if (input + output + cacheRead + cacheWrite <= 0) {
          if (id > maxId) maxId = id;
          continue;
        }
        const parsedModel = parseModel(str(row.model));
        const sessionId = row.session_id === null || row.session_id === undefined ? '' : String(row.session_id);
        const turnId = row.turn_id === null || row.turn_id === undefined ? '' : String(row.turn_id);
        const record: RawUsageRecord = {
          source_key: `${sessionId}:${turnId}:${id}`,
          timestamp_utc: timestamp,
          model_raw: parsedModel.model,
          harness_version: str(row.framework_type) || 'unknown',
          input_tokens: input,
          output_tokens: output,
          cache_read_tokens: cacheRead,
          cache_write_tokens: cacheWrite,
          reasoning_tokens: reasoning,
          is_unclassified_breakdown: false,
        };
        if (sessionId) record.session_raw = sessionId;
        if (parsedModel.vendorHint) record.vendor_hint = parsedModel.vendorHint;
        if (parsedModel.modelPrefix) record.model_prefix = parsedModel.modelPrefix;
        records.push(record);
        if (id > maxId) maxId = id;
      }
      return {
        records,
        nextByteOffset: ctx.file.size,
        nextLineOffset: 0,
        parseErrors,
        kvUpdates: maxId > savedId || firstScan ? { [lastIdKv]: String(maxId) } : {},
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
