import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { rawSnapshotTotal } from '../pipeline.js';
import { BaseAdapter, asRecord, toIsoTimestamp } from './base.js';
import { num, resolveScanTargets, safeJsonParse, statStamp, str, walkFiles } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

/** VS Code-family editors whose globalStorage may carry Cline / Roo Code tasks. */
export const EXTENSION_EDITORS = ['Code', 'Code - Insiders', 'VSCodium', 'Cursor', 'Windsurf'] as const;

const PROVIDER_HINT_MAP: Record<string, string> = {
  openrouter: 'openrouter',
  anthropic: 'anthropic',
  'openai-native': 'openai',
  'openai-codex': 'openai',
  openai: 'openai',
  bedrock: 'bedrock',
  vertex: 'vertex',
  gemini: 'gemini',
  'gemini-cli': 'gemini',
  google: 'gemini',
  deepseek: 'deepseek',
  xai: 'xai',
  together: 'together',
  fireworks: 'fireworks',
  groq: 'groq',
  mistral: 'mistral',
  ollama: 'local-ollama',
  lmstudio: 'local-lmstudio',
  zai: 'zhipu',
  'qwen-code': 'qwen',
  qwen: 'qwen',
  moonshot: 'moonshot',
  'kimi-code': 'moonshot',
};

/** Map a Cline model_provider_id to a vendor hint; unknown providers stay unattributed. */
export function mapProviderHint(providerId: string): string | undefined {
  const key = providerId.trim().toLowerCase();
  if (!key) return undefined;
  return PROVIDER_HINT_MAP[key];
}

/** Resolve the per-editor globalStorage `<extensionId>/tasks` directories for the current platform. */
export function editorTasksDirs(platform: NodeJS.Platform, homeDir: string, env: NodeJS.ProcessEnv, extensionId: string): string[] {
  const out: string[] = [];
  if (platform === 'win32') {
    const appData = (env.APPDATA ?? '').trim() || path.join(homeDir, 'AppData', 'Roaming');
    for (const editor of EXTENSION_EDITORS) {
      out.push(path.join(appData, editor, 'User', 'globalStorage', extensionId, 'tasks'));
    }
    return out;
  }
  if (platform === 'darwin') {
    const appSupport = path.join(homeDir, 'Library', 'Application Support');
    for (const editor of EXTENSION_EDITORS) {
      out.push(path.join(appSupport, editor, 'User', 'globalStorage', extensionId, 'tasks'));
    }
    return out;
  }
  const xdgConfig = (env.XDG_CONFIG_HOME ?? '').trim() || path.join(homeDir, '.config');
  for (const editor of EXTENSION_EDITORS) {
    out.push(path.join(xdgConfig, editor, 'User', 'globalStorage', extensionId, 'tasks'));
  }
  return out;
}

export interface TaskUiScan {
  files: Array<{ path: string; kind: 'jsonl'; size: number; mtimeMs: number; inode: string }>;
  roots: string[];
  rootExists: boolean;
}

/** Detect `tasks/<taskId>/ui_messages.json` files under the editor globalStorage roots or custom scan paths. */
export function detectUiMessageTasks(ctx: DetectContext, extensionId: string): TaskUiScan {
  const targets = resolveScanTargets({
    scanPaths: ctx.scanPaths,
    scanRoot: ctx.scanRoot,
    defaults: editorTasksDirs(ctx.platform, ctx.homeDir, ctx.env, extensionId),
    homeDir: ctx.homeDir,
  });
  const files: TaskUiScan['files'] = [];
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
      if (path.basename(literal) === 'ui_messages.json') addFile(literal);
      continue;
    }
    for (const file of walkFiles(literal, { maxDepth: 4, fileFilter: (_abs, name) => name === 'ui_messages.json' })) {
      addFile(file);
    }
  }
  for (const file of targets.globFiles) {
    if (path.basename(file) === 'ui_messages.json') addFile(file);
  }
  files.sort((a, b) => b.mtimeMs - a.mtimeMs);
  return { files, roots: targets.display, rootExists };
}

export interface TaskUiUsage {
  ts: number;
  tokensIn: number;
  tokensOut: number;
  cacheReads: number;
  cacheWrites: number;
}

export interface TaskUiParseResult {
  entries: TaskUiUsage[];
  parseErrors: number;
  warnings: string[];
  unreadable: boolean;
}

/**
 * Read a Cline/Roo `ui_messages.json` array and whitelist-extract ONLY the usage counters of
 * completed `api_req_started` messages. Prompt / request text, replies and images are ignored.
 */
export function parseUiMessageUsage(filePath: string): TaskUiParseResult {
  let raw: string;
  try {
    raw = readFileSync(filePath, 'utf8');
  } catch {
    return { entries: [], parseErrors: 0, warnings: ['unreadable'], unreadable: true };
  }
  const parsed = safeJsonParse(raw);
  if (!Array.isArray(parsed)) {
    return { entries: [], parseErrors: 1, warnings: ['invalid ui_messages.json'], unreadable: false };
  }
  const entries: TaskUiUsage[] = [];
  let parseErrors = 0;
  for (const item of parsed) {
    const msg = asRecord(item);
    if (!msg) continue;
    if (msg.type !== 'say' || msg.say !== 'api_req_started') continue;
    let info: Record<string, unknown> | undefined;
    if (typeof msg.text === 'string') {
      info = asRecord(safeJsonParse(msg.text));
      if (!info) {
        if (msg.text.trim() !== '') parseErrors += 1;
        continue;
      }
    } else {
      info = asRecord(msg.text);
    }
    if (!info) continue;
    const ts = num(msg.ts);
    if (ts <= 0) continue;
    const tokensIn = num(info.tokensIn);
    const tokensOut = num(info.tokensOut);
    const cacheReads = num(info.cacheReads);
    const cacheWrites = num(info.cacheWrites);
    if (tokensIn + tokensOut + cacheReads + cacheWrites <= 0) continue;
    entries.push({ ts, tokensIn, tokensOut, cacheReads, cacheWrites });
  }
  return { entries, parseErrors, warnings: [], unreadable: false };
}

export interface ModelUsageEntry {
  ts: number;
  modelId: string;
  providerId: string;
}

/** Read only the whitelisted `model_usage` list from Cline's task_metadata.json (never files_in_context). */
export function readModelUsage(taskDir: string): ModelUsageEntry[] {
  let raw: string;
  try {
    raw = readFileSync(path.join(taskDir, 'task_metadata.json'), 'utf8');
  } catch {
    return [];
  }
  const meta = asRecord(safeJsonParse(raw));
  const list = meta?.model_usage;
  if (!Array.isArray(list)) return [];
  const out: ModelUsageEntry[] = [];
  for (const item of list) {
    const entry = asRecord(item);
    if (!entry) continue;
    const modelId = str(entry.model_id);
    const providerId = str(entry.model_provider_id);
    if (!modelId && !providerId) continue;
    out.push({ ts: num(entry.ts), modelId, providerId });
  }
  out.sort((a, b) => a.ts - b.ts);
  return out;
}

/** Pick the model_usage entry active at a request timestamp (closest preceding; small clock skew tolerated). */
export function pickModelUsage(entries: ModelUsageEntry[], ts: number): ModelUsageEntry | null {
  if (entries.length === 0) return null;
  let chosen: ModelUsageEntry | null = null;
  for (const entry of entries) {
    if (entry.ts <= ts && (chosen === null || entry.ts >= chosen.ts)) chosen = entry;
  }
  if (chosen) return chosen;
  const soon = entries.find((entry) => entry.ts > ts && entry.ts - ts <= 60_000);
  return soon ?? entries[entries.length - 1] ?? null;
}

export function taskSourceKey(prefix: string, taskId: string, ts: number): string {
  return createHash('sha256').update(`${prefix}:${taskId}:${ts}`).digest('hex').slice(0, 32);
}

export function taskIdFromUiPath(filePath: string): string {
  return path.basename(path.dirname(filePath));
}

export class ClineAdapter extends BaseAdapter {
  override readonly baseAdapter = 'cline';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const found = detectUiMessageTasks(ctx, 'saoudrizwan.claude-dev');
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
    const modelUsages = readModelUsage(taskDir);
    const chosen = new Map<string, { record: RawUsageRecord; snapshot: number }>();
    let parseErrors = parsed.parseErrors;
    for (const entry of parsed.entries) {
      const timestamp = toIsoTimestamp(entry.ts);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      const total = entry.tokensIn + entry.tokensOut + entry.cacheReads + entry.cacheWrites;
      if (total <= 0) continue;
      const usage = pickModelUsage(modelUsages, entry.ts);
      const model = usage?.modelId || 'unknown';
      const record: RawUsageRecord = {
        source_key: taskSourceKey('cline', taskId, entry.ts),
        timestamp_utc: timestamp,
        model_raw: model,
        harness_version: 'unknown',
        session_raw: taskId,
        input_tokens: entry.tokensIn,
        output_tokens: entry.tokensOut,
        cache_read_tokens: entry.cacheReads,
        cache_write_tokens: entry.cacheWrites,
        reasoning_tokens: 0,
        total_tokens: total,
        is_unclassified_breakdown: true,
      };
      if (usage) {
        const hint = mapProviderHint(usage.providerId);
        if (hint) record.vendor_hint = hint;
      }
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
