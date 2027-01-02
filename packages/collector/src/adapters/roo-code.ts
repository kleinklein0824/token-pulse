import { readFileSync } from 'node:fs';
import path from 'node:path';
import { rawSnapshotTotal } from '../pipeline.js';
import { BaseAdapter, asRecord, toIsoTimestamp } from './base.js';
import { detectUiMessageTasks, parseUiMessageUsage, taskIdFromUiPath, taskSourceKey } from './cline.js';
import { safeJsonParse, str } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const ROO_EXTENSION_ID = 'rooveterinaryinc.roo-cline';

/** Read only the whitelisted `workspace` field from Roo task files (never the `task` prompt). */
function readRooWorkspace(taskDir: string): string {
  for (const name of ['history_item.json', 'task_metadata.json']) {
    let raw: string;
    try {
      raw = readFileSync(path.join(taskDir, name), 'utf8');
    } catch {
      continue;
    }
    const obj = asRecord(safeJsonParse(raw));
    const workspace = str(obj?.workspace).trim();
    if (workspace) return workspace;
  }
  return '';
}

export class RooCodeAdapter extends BaseAdapter {
  override readonly baseAdapter = 'roo-code';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const found = detectUiMessageTasks(ctx, ROO_EXTENSION_ID);
    return {
      status: found.files.length > 0 || found.rootExists ? 'available' : 'not_found',
      files: found.files,
      roots: found.roots,
      warnings: [],
    };
  }

  override async scanIncremental(_cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const parsed = parseUiMessageUsage(ctx.file.path);
    const taskDir = path.dirname(ctx.file.path);
    const taskId = taskIdFromUiPath(ctx.file.path);
    const workspace = readRooWorkspace(taskDir);
    const chosen = new Map<string, { record: RawUsageRecord; snapshot: number }>();
    let parseErrors = parsed.parseErrors;
    for (const entry of parsed.entries) {
      const timestamp = toIsoTimestamp(entry.ts);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      // Roo Code's tokensIn is the total prompt input INCLUDING cache writes and cache reads.
      const input = Math.max(0, entry.tokensIn - entry.cacheReads - entry.cacheWrites);
      const total = input + entry.tokensOut + entry.cacheReads + entry.cacheWrites;
      if (total <= 0) continue;
      const record: RawUsageRecord = {
        source_key: taskSourceKey('roo-code', taskId, entry.ts),
        timestamp_utc: timestamp,
        // Roo stores provider/model settings in VS Code SecretStorage, not in plaintext task logs.
        model_raw: 'unknown',
        harness_version: 'unknown',
        session_raw: taskId,
        input_tokens: input,
        output_tokens: entry.tokensOut,
        cache_read_tokens: entry.cacheReads,
        cache_write_tokens: entry.cacheWrites,
        reasoning_tokens: 0,
        total_tokens: total,
        // Reasoning / cache breakdown detail is not persisted by Roo Code.
        is_unclassified_breakdown: true,
      };
      if (workspace) record.project_raw = workspace;
      const snapshot = rawSnapshotTotal(record);
      const previous = chosen.get(record.source_key);
      if (!previous || snapshot > previous.snapshot) chosen.set(record.source_key, { record, snapshot });
    }
    return {
      records: [...chosen.values()].map((item) => item.record),
      nextByteOffset: ctx.file.size,
      nextLineOffset: 0,
      parseErrors,
      warnings: parsed.warnings,
      skippedLines: 0,
    };
  }
}
