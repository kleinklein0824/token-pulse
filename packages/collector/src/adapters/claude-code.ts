import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { sha256Hex } from '@token-pulse/shared';
import { BaseAdapter, asRecord, jsonlStart, toIsoTimestamp } from './base.js';
import {
  isRecord,
  num,
  readHeadText,
  readJsonlChunk,
  resolveScanTargets,
  safeJsonParse,
  statStamp,
  str,
  walkFiles,
} from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const MAX_DEPTH = 6;

function stripContextSuffix(model: string): string {
  return model.replace(/\[1m\]$/i, '').trim();
}

/** Read only env.ANTHROPIC_BASE_URL from ~/.claude/settings*.json; every other key is ignored. */
function readClaudeBaseUrl(homeDir: string, env: NodeJS.ProcessEnv): string | undefined {
  const fromEnv = typeof env.ANTHROPIC_BASE_URL === 'string' ? env.ANTHROPIC_BASE_URL.trim() : '';
  if (fromEnv) return fromEnv;
  const dir = path.join(homeDir, '.claude');
  for (const name of ['settings.local.json', 'settings.json']) {
    const file = path.join(dir, name);
    if (!existsSync(file)) continue;
    try {
      const parsed = safeJsonParse(readFileSync(file, 'utf8'));
      const settings = asRecord(parsed);
      const envObj = asRecord(settings?.env);
      const value = str(envObj?.ANTHROPIC_BASE_URL).trim();
      if (value) return value;
    } catch {
      /* unreadable settings are ignored */
    }
  }
  return undefined;
}

/** Find the last non-sensitive `api-request-route` provider in the head of the log. */
function readRouteProvider(filePath: string): string | undefined {
  let head = '';
  try {
    head = readHeadText(filePath, 256 * 1024);
  } catch {
    return undefined;
  }
  let provider: string | undefined;
  for (const line of head.split('\n')) {
    if (!line.includes('api-request-route')) continue;
    const obj = asRecord(safeJsonParse(line));
    if (!obj || obj.type !== 'api-request-route') continue;
    const value = str(obj.provider).trim();
    if (value) provider = value;
  }
  return provider;
}

export class ClaudeCodeAdapter extends BaseAdapter {
  override readonly baseAdapter = 'claude-code';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [path.join(ctx.homeDir, '.claude', 'projects')],
      homeDir: ctx.homeDir,
    });
    const paths = new Set<string>();
    let rootExists = false;
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      rootExists = true;
      const stamp = statStamp(literal);
      if (stamp) {
        if (literal.toLowerCase().endsWith('.jsonl')) paths.add(literal);
        continue;
      }
      for (const file of walkFiles(literal, { maxDepth: MAX_DEPTH, fileFilter: (_p, name) => name.endsWith('.jsonl') })) {
        paths.add(file);
      }
    }
    for (const file of targets.globFiles) paths.add(file);
    const files = [];
    for (const file of paths) {
      const stamp = statStamp(file);
      if (!stamp) continue;
      files.push({ path: file, kind: 'jsonl' as const, ...stamp });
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
    const { startOffset, startLine } = jsonlStart(cursor, ctx);
    const chunk = readJsonlChunk(ctx.file.path, startOffset, startLine);
    const baseUrl = readClaudeBaseUrl(ctx.homeDir, ctx.env);
    const routeProvider = readRouteProvider(ctx.file.path);
    // Claude Code emits one assistant JSONL row per content block with the same message.id.
    // Early blocks can carry output_tokens=0 while the final block carries the complete usage.
    // Collapse by source_key within the chunk and keep the snapshot with the largest total
    // (earliest timestamp stays, because it marks when the request started). A later chunk
    // that sees a larger snapshot for an already-sent event is corrected server-side.
    const pending = new Map<string, { index: number; total: number; record: RawUsageRecord }>();
    let parseErrors = 0;

    for (const line of chunk.lines) {
      if (!line.text.trim()) continue;
      const parsed = safeJsonParse(line.text);
      if (parsed === undefined) {
        parseErrors += 1;
        continue;
      }
      const obj = asRecord(parsed);
      if (!obj) {
        parseErrors += 1;
        continue;
      }
      if (obj.type !== 'assistant') continue;
      const message = asRecord(obj.message);
      const usage = asRecord(message?.usage);
      if (!message || !usage) continue;
      const model = stripContextSuffix(str(message.model) || str(obj.requestedModel));
      if (!model || model === '<synthetic>') continue;
      const input = num(usage.input_tokens);
      const output = num(usage.output_tokens);
      const cacheWrite = num(usage.cache_creation_input_tokens);
      const cacheRead = num(usage.cache_read_input_tokens);
      const details = asRecord(usage.output_tokens_details);
      const reasoning = num(details?.thinking_tokens);
      const total = input + output + cacheWrite + cacheRead;
      if (total <= 0) continue;
      const timestamp = toIsoTimestamp(obj.timestamp);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      const sessionId = str(obj.sessionId);
      const messageId = str(message.id);
      const uuid = str(obj.uuid);
      const sourceKey = messageId || sha256Hex(`${sessionId}:${uuid || `line-${line.lineNumber}`}`);
      const record: RawUsageRecord = {
        source_key: sourceKey,
        timestamp_utc: timestamp,
        model_raw: model,
        input_tokens: input,
        output_tokens: output,
        cache_read_tokens: cacheRead,
        cache_write_tokens: cacheWrite,
        reasoning_tokens: reasoning,
        is_unclassified_breakdown: false,
      };
      if (sessionId) record.session_raw = sessionId;
      const cwd = str(obj.cwd);
      if (cwd) record.project_raw = cwd;
      const version = str(obj.version);
      if (version) record.harness_version = version;
      if (baseUrl) record.vendor_base_url = baseUrl;
      if (routeProvider) record.vendor_hint = routeProvider;
      // No endpoint and no route hint → built-in provider hint 'anthropic' (vendor-map aliases still win first).
      if (!baseUrl && !routeProvider) record.vendor_hint = 'anthropic';
      const existing = pending.get(sourceKey);
      if (!existing) {
        pending.set(sourceKey, { index: pending.size, total, record });
      } else if (total > existing.total) {
        record.timestamp_utc = existing.record.timestamp_utc;
        pending.set(sourceKey, { index: existing.index, total, record });
      }
    }

    const records: RawUsageRecord[] = Array.from(pending.values())
      .sort((a, b) => a.index - b.index)
      .map((item) => item.record);

    const result: ScanResult = {
      records,
      nextByteOffset: chunk.nextByteOffset,
      nextLineOffset: chunk.nextLineOffset,
      parseErrors,
    };
    return result;
  }
}
