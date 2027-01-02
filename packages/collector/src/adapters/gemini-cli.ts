import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { resolveVendorForRaw } from '../pipeline.js';
import { BaseAdapter, asRecord, jsonlStart, toIsoTimestamp } from './base.js';
import { num, readHeadText, readJsonlChunk, resolveScanTargets, safeJsonParse, statStamp, str, walkFiles } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
  VendorAttribution,
  VendorInferContext,
} from './types.js';

interface GeminiLocalConfig {
  baseUrl: string;
  hint: string;
}

/** Read only whitelisted local routing fields from ~/.gemini/settings.json (never API keys / tokens). */
function readGeminiLocalConfig(env: NodeJS.ProcessEnv, homeDir: string): GeminiLocalConfig {
  let selectedType = '';
  let settingsBaseUrl = '';
  try {
    const raw = readFileSync(path.join(homeDir, '.gemini', 'settings.json'), 'utf8');
    const settings = asRecord(safeJsonParse(raw));
    const security = asRecord(settings?.security);
    const auth = asRecord(security?.auth);
    selectedType = str(auth?.selectedType).trim().toLowerCase();
    const settingsEnv = asRecord(settings?.env);
    settingsBaseUrl = str(settingsEnv?.GOOGLE_GEMINI_BASE_URL).trim();
  } catch {
    /* missing or unreadable settings: use defaults */
  }
  const baseUrl = str(env.GOOGLE_GEMINI_BASE_URL).trim() || settingsBaseUrl;
  const hint = selectedType === 'vertex-ai' || selectedType === 'vertex' ? 'vertex' : 'google';
  return { baseUrl, hint };
}

function geminiTmpRoots(env: NodeJS.ProcessEnv, homeDir: string): string[] {
  const sandboxed = str(env.SANDBOX).trim() === 'sandbox-exec';
  const runtimeDir = sandboxed ? path.join(homeDir, '.cache', '.gemini') : path.join(homeDir, '.gemini');
  return [path.join(runtimeDir, 'tmp')];
}

function underChatsDir(filePath: string, literal: string): boolean {
  const rel = path.relative(literal, filePath);
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) return false;
  const segments = rel.split(/[\\/]+/).filter(Boolean);
  if (segments.length <= 1) {
    return path.basename(literal) === 'chats' || literal.replace(/\\/g, '/').split('/').includes('chats');
  }
  return segments.slice(0, -1).includes('chats');
}

function isJsonl(name: string): boolean {
  return name.toLowerCase().endsWith('.jsonl');
}

export class GeminiCliAdapter extends BaseAdapter {
  override readonly baseAdapter = 'gemini-cli';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: geminiTmpRoots(ctx.env, ctx.homeDir),
      homeDir: ctx.homeDir,
    });
    const files: Array<{ path: string; kind: 'jsonl'; size: number; mtimeMs: number; inode: string }> = [];
    const seen = new Set<string>();
    let rootExists = false;
    const addFile = (filePath: string): void => {
      if (seen.has(filePath)) return;
      const stamp = statStamp(filePath);
      if (!stamp) return;
      seen.add(filePath);
      files.push({ path: filePath, kind: 'jsonl', ...stamp });
    };
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      rootExists = true;
      const direct = statStamp(literal);
      if (direct) {
        if (isJsonl(literal)) addFile(literal);
        continue;
      }
      for (const file of walkFiles(literal, {
        maxDepth: 6,
        fileFilter: (abs, name) => isJsonl(name) && underChatsDir(abs, literal),
      })) {
        addFile(file);
      }
    }
    for (const file of targets.globFiles) {
      if (isJsonl(file)) addFile(file);
    }
    files.sort((a, b) => b.mtimeMs - a.mtimeMs);
    return {
      status: files.length > 0 || rootExists ? 'available' : 'not_found',
      files,
      roots: targets.display,
      warnings: [],
    };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const start = jsonlStart(cursor, ctx);
    const chunk = readJsonlChunk(ctx.file.path, start.startOffset, start.startLine);
    const local = readGeminiLocalConfig(ctx.env, ctx.homeDir);
    const kvKey = `gemini_model:${ctx.fileKey}`;
    const kvModel = str(ctx.kv.get(kvKey)).trim();
    let carriedModel = kvModel;

    // The session header (metadata line) is only at the top of the file; read it on demand.
    let sessionId = '';
    try {
      const head = readHeadText(ctx.file.path, 128 * 1024);
      for (const line of head.split(/\r?\n/)) {
        if (!line.trim()) continue;
        const obj = asRecord(safeJsonParse(line));
        if (!obj) continue;
        if (!sessionId) sessionId = str(obj.sessionId);
        if (!carriedModel && obj.type === 'gemini') carriedModel = str(obj.model);
      }
    } catch {
      /* best-effort header read */
    }
    if (!sessionId) sessionId = path.basename(ctx.file.path).replace(/\.jsonl$/i, '');

    let parseErrors = 0;
    const records: RawUsageRecord[] = [];
    for (const line of chunk.lines) {
      if (!line.text.trim()) continue;
      const obj = asRecord(safeJsonParse(line.text));
      if (!obj) {
        parseErrors += 1;
        continue;
      }
      // Control records ($set / $patch / $rewindTo) carry no billable usage.
      if ('$set' in obj || '$patch' in obj || '$rewindTo' in obj) continue;
      if (!sessionId) sessionId = str(obj.sessionId);
      if (obj.type === 'gemini') {
        const model = str(obj.model).trim();
        if (model) carriedModel = model;
      }
      const tokens = asRecord(obj.tokens);
      if (!tokens) continue;
      const timestamp = toIsoTimestamp(obj.timestamp);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      const inputRaw = num(tokens.input);
      const candidates = num(tokens.output);
      const cached = num(tokens.cached);
      const thoughts = num(tokens.thoughts);
      const tool = num(tokens.tool);
      const reportedTotal = num(tokens.total);
      if (inputRaw + candidates + cached + thoughts + tool + reportedTotal <= 0) continue;
      // Gemini promptTokenCount includes cached content; candidates excludes thoughts.
      const input = Math.max(0, inputRaw - cached);
      const output = candidates + thoughts;
      const reasoning = Math.min(thoughts, output);
      const computed = input + output + cached;
      const unclassified = tool > 0;
      const total = reportedTotal > 0 ? Math.max(reportedTotal, computed) : computed;
      const model = carriedModel || 'unknown';
      const messageId = str(obj.id);
      const sourceKey =
        messageId || createHash('sha256').update(`gemini:${sessionId}:${line.lineNumber}`).digest('hex').slice(0, 32);
      const record: RawUsageRecord = {
        source_key: sourceKey,
        timestamp_utc: timestamp,
        model_raw: model,
        harness_version: 'unknown',
        input_tokens: input,
        output_tokens: output,
        cache_read_tokens: cached,
        cache_write_tokens: 0,
        reasoning_tokens: reasoning,
        total_tokens: total,
        is_unclassified_breakdown: unclassified,
      };
      if (sessionId) record.session_raw = sessionId;
      if (local.baseUrl) record.vendor_base_url = local.baseUrl;
      else record.vendor_hint = local.hint;
      records.push(record);
    }

    const kvUpdates: Record<string, string> = {};
    if (carriedModel && carriedModel !== kvModel) kvUpdates[kvKey] = carriedModel;
    return {
      records,
      nextByteOffset: chunk.nextByteOffset,
      nextLineOffset: chunk.nextLineOffset,
      parseErrors,
      skippedLines: chunk.truncatedLine ? 1 : 0,
      kvUpdates,
    };
  }

  override async inferVendorContext(raw: RawUsageRecord, ctx: VendorInferContext): Promise<VendorAttribution> {
    return resolveVendorForRaw(raw, ctx.vendorMap);
  }
}
