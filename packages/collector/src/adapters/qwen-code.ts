import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { rawSnapshotTotal, resolveVendorForRaw } from '../pipeline.js';
import { BaseAdapter, asRecord, jsonlStart, stableStringify, toIsoTimestamp } from './base.js';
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

type QwenAuthKind = 'openai' | 'gemini' | 'anthropic' | 'unknown';

interface QwenState {
  authType: string;
  model: string;
}

interface QwenLocalConfig {
  selectedAuth: string;
  env: NodeJS.ProcessEnv;
  settingsEnv: Record<string, unknown>;
}

interface QwenMappedUsage {
  input: number;
  output: number;
  cacheRead: number;
  cacheWrite: number;
  reasoning: number;
  unclassified: boolean;
  total: number;
}

/** Read only whitelisted local routing fields from Qwen settings.json (never API keys / tokens). */
function readQwenLocalConfig(env: NodeJS.ProcessEnv, homeDir: string): QwenLocalConfig {
  const qwenHome = str(env.QWEN_HOME).trim() || path.join(homeDir, '.qwen');
  let selectedAuth = '';
  let settingsEnv: Record<string, unknown> = {};
  try {
    const raw = readFileSync(path.join(qwenHome, 'settings.json'), 'utf8');
    const settings = asRecord(safeJsonParse(raw));
    const security = asRecord(settings?.security);
    const auth = asRecord(security?.auth);
    selectedAuth = str(auth?.selectedType).trim().toLowerCase();
    settingsEnv = asRecord(settings?.env) ?? {};
  } catch {
    /* missing or unreadable settings: use defaults */
  }
  return { selectedAuth, env, settingsEnv };
}

function qwenAuthKind(authType: string): QwenAuthKind {
  const auth = authType.trim().toLowerCase();
  if (auth === 'openai' || auth === 'openai-responses' || auth === 'qwen-oauth' || auth === 'qwen-subscription') return 'openai';
  if (auth === 'gemini' || auth === 'vertex-ai') return 'gemini';
  if (auth === 'anthropic') return 'anthropic';
  return 'unknown';
}

function qwenVendorHint(authType: string): string | undefined {
  switch (authType.trim().toLowerCase()) {
    case 'openai':
    case 'openai-responses':
      return 'openai';
    case 'qwen-oauth':
    case 'qwen-subscription':
      return 'qwen';
    case 'gemini':
      return 'gemini';
    case 'vertex-ai':
      return 'vertex';
    case 'anthropic':
      return 'anthropic';
    default:
      return undefined;
  }
}

function qwenBaseUrl(cfg: QwenLocalConfig, authType: string): string {
  const auth = authType.trim().toLowerCase();
  let keys: string[] = [];
  if (auth === 'openai' || auth === 'openai-responses') keys = ['OPENAI_BASE_URL', 'OPENAI_API_BASE'];
  else if (auth === 'anthropic') keys = ['ANTHROPIC_BASE_URL'];
  else if (auth === 'gemini' || auth === 'vertex-ai') keys = ['GOOGLE_GEMINI_BASE_URL', 'GEMINI_BASE_URL'];
  for (const key of keys) {
    const fromEnv = str(cfg.env[key]).trim();
    if (fromEnv) return fromEnv;
    const fromSettings = str(cfg.settingsEnv[key]).trim();
    if (fromSettings) return fromSettings;
  }
  return '';
}

/**
 * Map Qwen Code's persisted usageMetadata. The meaning of prompt/candidates counters depends on
 * the authType recorded in executionContext (see qwen-code chatRecordingService / converters):
 * - OpenAI / Qwen OAuth: prompt includes cached; candidates includes reasoning;
 * - Gemini / Vertex: prompt includes cached; candidates excludes thoughts;
 * - Anthropic: prompt includes cacheRead (and cacheCreation, which is only kept in memory);
 *   cacheCreation is never written to disk, so the breakdown is marked unclassified.
 */
function mapQwenUsage(usage: Record<string, unknown>, authType: string): QwenMappedUsage | null {
  const prompt = num(usage.promptTokenCount);
  const candidates = num(usage.candidatesTokenCount);
  const thoughts = num(usage.thoughtsTokenCount);
  const cached = num(usage.cachedContentTokenCount);
  const reportedTotal = num(usage.totalTokenCount);
  if (prompt + candidates + thoughts + cached + reportedTotal <= 0) return null;
  const input = Math.max(0, prompt - cached);
  const kind = qwenAuthKind(authType);
  if (kind === 'openai') {
    const output = candidates;
    const reasoning = Math.min(thoughts, output);
    return {
      input,
      output,
      cacheRead: cached,
      cacheWrite: 0,
      reasoning,
      unclassified: false,
      total: Math.max(reportedTotal, input + output + cached),
    };
  }
  if (kind === 'gemini') {
    const output = candidates + thoughts;
    return {
      input,
      output,
      cacheRead: cached,
      cacheWrite: 0,
      reasoning: thoughts,
      unclassified: false,
      total: Math.max(reportedTotal, input + output + cached),
    };
  }
  if (kind === 'anthropic') {
    const output = candidates;
    return {
      input,
      output,
      cacheRead: cached,
      cacheWrite: 0,
      reasoning: Math.min(thoughts, output),
      unclassified: true,
      total: Math.max(reportedTotal, input + output + cached),
    };
  }
  if (thoughts > 0) {
    if (reportedTotal > 0) {
      const derived = Math.max(0, reportedTotal - prompt);
      const separate = candidates + thoughts;
      if (Math.abs(derived - separate) <= Math.abs(derived - candidates)) {
        return {
          input,
          output: separate,
          cacheRead: cached,
          cacheWrite: 0,
          reasoning: thoughts,
          unclassified: false,
          total: Math.max(reportedTotal, input + separate + cached),
        };
      }
      return {
        input,
        output: candidates,
        cacheRead: cached,
        cacheWrite: 0,
        reasoning: Math.min(thoughts, candidates),
        unclassified: false,
        total: Math.max(reportedTotal, input + candidates + cached),
      };
    }
    // No reported total and no authType: cannot tell whether candidates already includes thoughts.
    return {
      input,
      output: candidates,
      cacheRead: cached,
      cacheWrite: 0,
      reasoning: Math.min(thoughts, candidates),
      unclassified: true,
      total: input + candidates + cached,
    };
  }
  return {
    input,
    output: candidates,
    cacheRead: cached,
    cacheWrite: 0,
    reasoning: 0,
    unclassified: false,
    total: Math.max(reportedTotal, input + candidates + cached),
  };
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

function applyQwenState(state: QwenState, obj: Record<string, unknown>): void {
  const ec = asRecord(obj.executionContext);
  if (ec) {
    const auth = str(ec.authType).trim();
    if (auth) state.authType = auth;
  }
  const model = str(obj.model).trim();
  if (model) state.model = model;
  else if (ec) {
    const modelId = str(ec.modelId).trim();
    if (modelId) state.model = modelId;
  }
}

function qwenSessionIdFromFile(filePath: string): string {
  return path.basename(filePath).replace(/\.jsonl$/i, '');
}

export class QwenCodeAdapter extends BaseAdapter {
  override readonly baseAdapter = 'qwen-code';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const qwenHome = str(ctx.env.QWEN_HOME).trim() || path.join(ctx.homeDir, '.qwen');
    const runtimeBase = str(ctx.env.QWEN_RUNTIME_DIR).trim() || qwenHome;
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [path.join(runtimeBase, 'projects'), path.join(runtimeBase, 'tmp')],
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
    const local = readQwenLocalConfig(ctx.env, ctx.homeDir);
    const kvKey = `qwen_state:${ctx.fileKey}`;
    const kvRaw = ctx.kv.get(kvKey);
    const kvState = asRecord(safeJsonParse(kvRaw ?? ''));
    const state: QwenState = {
      authType: str(kvState?.authType).trim(),
      model: str(kvState?.model).trim(),
    };

    let sessionId = '';
    try {
      const head = readHeadText(ctx.file.path, 128 * 1024);
      for (const line of head.split(/\r?\n/)) {
        if (!line.trim()) continue;
        const obj = asRecord(safeJsonParse(line));
        if (!obj) continue;
        if (!sessionId) sessionId = str(obj.sessionId).trim();
        if (!state.authType || !state.model) {
          const before = { ...state };
          applyQwenState(state, obj);
          if (before.authType && state.authType !== before.authType) state.authType = before.authType;
          if (before.model && state.model !== before.model) state.model = before.model;
        }
      }
    } catch {
      /* best-effort header read */
    }
    const fallbackSessionId = qwenSessionIdFromFile(ctx.file.path);
    const effectiveAuth = (authType: string): string => authType || local.selectedAuth;

    const records: RawUsageRecord[] = [];
    let parseErrors = 0;
    for (const line of chunk.lines) {
      if (!line.text.trim()) continue;
      const obj = asRecord(safeJsonParse(line.text));
      if (!obj) {
        parseErrors += 1;
        continue;
      }
      if (!sessionId) sessionId = str(obj.sessionId).trim();
      applyQwenState(state, obj);
      const usage = asRecord(obj.usageMetadata);
      if (!usage) continue;
      const timestamp = toIsoTimestamp(obj.timestamp);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      const authType = effectiveAuth(state.authType);
      const mapped = mapQwenUsage(usage, authType);
      if (!mapped) continue;
      if (mapped.input + mapped.output + mapped.cacheRead + mapped.cacheWrite <= 0) continue;
      const model = state.model || 'unknown';
      const session = sessionId || fallbackSessionId;
      const uuid = str(obj.uuid).trim();
      const sourceKey =
        uuid ||
        createHash('sha256')
          .update(`qwen:${session}:${String(obj.timestamp)}:${model}:${stableStringify(usage)}`)
          .digest('hex')
          .slice(0, 32);
      const record: RawUsageRecord = {
        source_key: sourceKey,
        timestamp_utc: timestamp,
        model_raw: model,
        harness_version: 'unknown',
        input_tokens: mapped.input,
        output_tokens: mapped.output,
        cache_read_tokens: mapped.cacheRead,
        cache_write_tokens: mapped.cacheWrite,
        reasoning_tokens: mapped.reasoning,
        total_tokens: mapped.total,
        is_unclassified_breakdown: mapped.unclassified,
      };
      if (session) record.session_raw = session;
      const baseUrl = qwenBaseUrl(local, authType);
      if (baseUrl) record.vendor_base_url = baseUrl;
      else {
        const hint = qwenVendorHint(authType);
        if (hint) record.vendor_hint = hint;
      }
      records.push(record);
    }

    const nextRaw = JSON.stringify(state);
    const kvUpdates: Record<string, string> = {};
    if (state.authType || state.model) {
      if (kvRaw !== nextRaw) kvUpdates[kvKey] = nextRaw;
    }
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
