import { existsSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { BaseAdapter, toIsoTimestamp } from './base.js';
import { resolveScanTargets, statStamp, str, walkFiles } from './fsutil.js';
import { decodeGenMetadata, findGenerationIdx } from './protobuf.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  DetectedFile,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const LAST_IDX_PREFIX = 'antigravity.last_idx:';

function defaultRoots(homeDir: string): string[] {
  const roots: string[] = [];
  const names = ['antigravity', 'antigravity-cli', 'antigravity-ide', 'antigravity-insiders', 'antigravity-acp'];
  for (const name of names) roots.push(path.join(homeDir, '.gemini', name));
  for (const channel of ['userdata', 'dev']) {
    roots.push(path.join(homeDir, '.t3', channel, 'providers', 'antigravity'));
  }
  return roots;
}

function collectDbFilesFromRoot(root: string, out: Set<string>): void {
  if (!existsSync(root)) return;
  const conversations = path.join(root, 'conversations');
  if (existsSync(conversations)) {
    for (const file of walkFiles(conversations, { maxDepth: 2, fileFilter: (_abs, name) => name.toLowerCase().endsWith('.db') })) {
      out.add(file);
    }
  }
  // ~/.t3/.../antigravity/<hash>/antigravity-acp/conversations/<uuid>.db or deeper layouts.
  for (const file of walkFiles(root, {
    maxDepth: 6,
    fileFilter: (_abs, name) => name.toLowerCase().endsWith('.db'),
    dirFilter: (abs) => path.basename(abs) !== 'node_modules',
  })) {
    const posix = file.replace(/\\/g, '/').toLowerCase();
    if (posix.includes('/conversations/')) out.add(file);
  }
}

function readBlob(value: unknown): Buffer | null {
  if (value instanceof Uint8Array) return Buffer.from(value.buffer, value.byteOffset, value.byteLength);
  if (typeof value === 'string' && value.length > 0) {
    // Some builds return BLOBs as base64 text.
    try {
      return Buffer.from(value, 'base64');
    } catch {
      return null;
    }
  }
  return null;
}

function tableColumns(db: DatabaseSync, table: string): Set<string> {
  try {
    const rows = db.prepare(`PRAGMA table_info(${table})`).all() as Array<Record<string, unknown>>;
    return new Set(rows.map((r) => str(r.name)));
  } catch {
    return new Set();
  }
}

export class AntigravityAdapter extends BaseAdapter {
  override readonly baseAdapter = 'antigravity';
  override readonly parserVersion = 2;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: defaultRoots(ctx.homeDir),
      homeDir: ctx.homeDir,
    });
    const found = new Set<string>();
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      const direct = statStamp(literal);
      if (direct) {
        if (literal.toLowerCase().endsWith('.db')) found.add(literal);
        continue;
      }
      collectDbFilesFromRoot(literal, found);
    }
    for (const file of targets.globFiles) {
      if (file.toLowerCase().endsWith('.db')) found.add(file);
    }
    const files: DetectedFile[] = [];
    for (const file of [...found].sort()) {
      const stamp = statStamp(file);
      if (!stamp) continue;
      files.push({ path: file, kind: 'sqlite', ...stamp });
    }
    return {
      status: files.length > 0 ? 'available' : 'not_found',
      files,
      roots: targets.display,
      warnings: files.length > 0 ? [] : [],
    };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const db = new DatabaseSync(ctx.file.path, { readOnly: true });
    try {
      db.exec('PRAGMA busy_timeout = 2000');
      const tables = new Set(
        (db.prepare("SELECT name FROM sqlite_master WHERE type IN ('table','view')").all() as Array<Record<string, unknown>>).map((r) => str(r.name)),
      );
      if (!tables.has('steps') || !tables.has('gen_metadata')) {
        return { records: [], nextByteOffset: ctx.file.size, nextLineOffset: 0, warnings: ['antigravity schema mismatch'], degraded: true };
      }
      // Scope the cursor to this database file identity and parser version so a replaced
      // or re-created DB does not inherit a stale high-water mark.
      const kvKey = `${LAST_IDX_PREFIX}:${ctx.fileKey}:${ctx.file.inode}:${this.parserVersion}`;
      const savedRaw = ctx.kv.get(kvKey);
      const lastIdx = savedRaw !== null && Number.isFinite(Number(savedRaw)) ? Number(savedRaw) : 0;
      const genCols = tableColumns(db, 'gen_metadata');
      const tsColumn = ['timestamp', 'created_at', 'ts', 'create_time', 'time'].find((c) => genCols.has(c));
      const genStmt = tsColumn
        ? db.prepare(`SELECT data, ${tsColumn} AS ts FROM gen_metadata WHERE idx = ?`)
        : db.prepare('SELECT data FROM gen_metadata WHERE idx = ?');
      const stepRows = db
        .prepare('SELECT idx, metadata FROM steps WHERE step_type = 15 AND status = 3 ORDER BY idx ASC')
        .all() as Array<Record<string, unknown>>;

      const uuid = path.basename(ctx.file.path).replace(/\.db$/i, '');
      const records: RawUsageRecord[] = [];
      let maxIdx = lastIdx;
      let degraded = false;
      let parseErrors = 0;
      for (const row of stepRows) {
        const stepIdx = Number(row.idx);
        const metadata = readBlob(row.metadata);
        if (!metadata) {
          degraded = true;
          continue;
        }
        const genIdx = findGenerationIdx(metadata);
        if (genIdx === null) {
          degraded = true;
          continue;
        }
        if (genIdx <= lastIdx) continue;
        if (genIdx > maxIdx) maxIdx = genIdx;
        const genRow = genStmt.get(genIdx) as Record<string, unknown> | undefined;
        if (!genRow) {
          degraded = true;
          continue;
        }
        const data = readBlob(genRow.data);
        if (!data) {
          degraded = true;
          continue;
        }
        const decoded = decodeGenMetadata(data);
        if (!decoded.usage) {
          degraded = true;
          continue;
        }
        const u = decoded.usage;
        const output =
          u.visibleOutput !== undefined ? u.visibleOutput + u.reasoning : (u.billedOutput ?? 0);
        if (u.input + output + u.cacheRead + u.cacheWrite <= 0) continue;
        const timestamp = toIsoTimestamp(genRow.ts) ?? toIsoTimestamp(ctx.file.mtimeMs);
        if (!timestamp) {
          parseErrors += 1;
          continue;
        }
        const record: RawUsageRecord = {
          source_key: `${uuid}:${Number.isFinite(stepIdx) ? stepIdx : 0}:${genIdx}`,
          timestamp_utc: timestamp,
          model_raw: decoded.model || 'antigravity-unknown',
          harness_version: 'unknown',
          session_raw: uuid,
          input_tokens: u.input,
          output_tokens: output,
          cache_read_tokens: u.cacheRead,
          cache_write_tokens: u.cacheWrite,
          reasoning_tokens: u.reasoning,
          is_unclassified_breakdown: false,
          vendor_hint: 'google',
          model_prefix: decoded.model || undefined,
        };
        records.push(record);
      }
      const result: ScanResult = {
        records,
        nextByteOffset: ctx.file.size,
        nextLineOffset: 0,
        parseErrors,
        kvUpdates: maxIdx > lastIdx || savedRaw === null ? { [kvKey]: String(maxIdx) } : {},
      };
      if (degraded) {
        result.degraded = true;
        result.warnings = ['antigravity protobuf schema mismatch'];
      }
      return result;
    } finally {
      try {
        db.close();
      } catch {
        /* ignore */
      }
    }
  }
}
