import { existsSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { BaseAdapter, toIsoTimestamp } from './base.js';
import { resolveScanTargets, statStamp, str, walkFiles } from './fsutil.js';
import { decodeGenMetadata, decodeProto, parseStepMetadata } from './protobuf.js';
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
  override readonly parserVersion = 3;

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
      // Generation indices start at 0; -1 means nothing has been scanned yet.
      const lastIdx = savedRaw !== null && Number.isFinite(Number(savedRaw)) ? Number(savedRaw) : -1;
      const genCols = tableColumns(db, 'gen_metadata');
      const tsColumn = ['timestamp', 'created_at', 'ts', 'create_time', 'time'].find((c) => genCols.has(c));
      // One row per real model generation. `idx` is the generation index; newer
      // rows are appended in order, so it doubles as the incremental cursor.
      const genRows = (tsColumn
        ? db.prepare(`SELECT idx, data, ${tsColumn} AS ts FROM gen_metadata WHERE idx > ? ORDER BY idx ASC`).all(lastIdx)
        : db.prepare('SELECT idx, data FROM gen_metadata WHERE idx > ? ORDER BY idx ASC').all(lastIdx)) as Array<Record<string, unknown>>;
      // Every step_type=15 row is a model generation step (status 3/5/6/7 all
      // consumed tokens). Field 20.3 links it to gen_metadata.idx; a few
      // cancelled steps omit that link and are matched via trajectory_id +
      // last_step_index from the generation metadata.
      const stepRows = db
        .prepare('SELECT idx, metadata FROM steps WHERE step_type = 15 ORDER BY idx ASC')
        .all() as Array<Record<string, unknown>>;

      const uuid = path.basename(ctx.file.path).replace(/\.db$/i, '');
      const records: RawUsageRecord[] = [];
      let maxIdx = lastIdx;
      let degraded = false;
      let parseErrors = 0;
      interface StepInfo {
        idx: number;
        timestampMs: number | null;
        trajectoryId: string | null;
        stepIndex: number | null;
        generationIdx: number | null;
      }
      const steps: StepInfo[] = [];
      for (const row of stepRows) {
        const metadata = readBlob(row.metadata);
        if (!metadata) {
          degraded = true;
          continue;
        }
        const parsed = parseStepMetadata(metadata);
        if (!parsed) {
          degraded = true;
          continue;
        }
        steps.push({ idx: Number(row.idx), ...parsed });
      }
      const stepByGen = new Map<number, StepInfo>();
      const stepByTrajectoryIndex = new Map<string, StepInfo>();
      const stepsByTrajectory = new Map<string, StepInfo[]>();
      for (const step of steps) {
        if (step.generationIdx !== null && !stepByGen.has(step.generationIdx)) stepByGen.set(step.generationIdx, step);
        if (step.trajectoryId && step.stepIndex !== null) {
          stepByTrajectoryIndex.set(`${step.trajectoryId}:${step.stepIndex}`, step);
        }
        if (step.trajectoryId) {
          const list = stepsByTrajectory.get(step.trajectoryId);
          if (list) list.push(step);
          else stepsByTrajectory.set(step.trajectoryId, [step]);
        }
      }
      for (const list of stepsByTrajectory.values()) list.sort((a, b) => (a.stepIndex ?? a.idx) - (b.stepIndex ?? b.idx));

      for (const genRow of genRows) {
        const genIdx = Number(genRow.idx);
        if (!Number.isFinite(genIdx)) {
          degraded = true;
          continue;
        }
        const data = readBlob(genRow.data);
        if (!data) {
          degraded = true;
          continue;
        }
        if (!decodeProto(data)) {
          degraded = true;
          continue;
        }
        const decoded = decodeGenMetadata(data);
        // Rows without usage are normal (cancelled/empty generations); leave the
        // cursor before them so a still-streaming generation can be retried.
        if (!decoded.usage) continue;
        const u = decoded.usage;
        const output =
          u.visibleOutput !== undefined ? u.visibleOutput + u.reasoning : (u.billedOutput ?? 0);
        if (u.input + output + u.cacheRead + u.cacheWrite <= 0) continue;
        let step = stepByGen.get(genIdx);
        if (!step && decoded.trajectoryId && decoded.lastStepIndex !== null) {
          const candidate = stepByTrajectoryIndex.get(`${decoded.trajectoryId}:${decoded.lastStepIndex + 1}`);
          if (candidate && (candidate.generationIdx === null || candidate.generationIdx === genIdx)) step = candidate;
        }
        let timestampMs = step?.timestampMs ?? null;
        if (timestampMs === null && decoded.trajectoryId && decoded.lastStepIndex !== null) {
          const list = stepsByTrajectory.get(decoded.trajectoryId) ?? [];
          let best: StepInfo | null = null;
          for (const candidate of list) {
            if (candidate.timestampMs === null) continue;
            const at = candidate.stepIndex ?? candidate.idx;
            if (at <= decoded.lastStepIndex + 1) best = candidate;
            else break;
          }
          if (best) timestampMs = best.timestampMs;
        }
        if (timestampMs === null && tsColumn) timestampMs = typeof genRow.ts === 'number' ? genRow.ts : null;
        const timestamp = toIsoTimestamp(timestampMs ?? ctx.file.mtimeMs);
        if (!timestamp) {
          parseErrors += 1;
          continue;
        }
        const record: RawUsageRecord = {
          source_key: `${uuid}:${genIdx}`,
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
        if (genIdx > maxIdx) maxIdx = genIdx;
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
