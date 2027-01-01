import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { sha256Hex } from '@token-pulse/shared';
import { BaseAdapter, asRecord, jsonlStart, toIsoTimestamp } from './base.js';
import {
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

const MAX_DEPTH = 8;

export interface CodexConfigSummary {
  modelProvider?: string;
  providerBaseUrls: Record<string, string>;
}

function stripTomlComment(line: string): string {
  let quote: string | null = null;
  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i] as string;
    if (quote) {
      if (ch === '\\' && quote === '"') {
        i += 1;
        continue;
      }
      if (ch === quote) quote = null;
    } else if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (ch === '#') {
      return line.slice(0, i);
    }
  }
  return line;
}

function parseTomlString(raw: string): string | undefined {
  const value = raw.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    try {
      const parsed = JSON.parse(value) as unknown;
      return typeof parsed === 'string' ? parsed : undefined;
    } catch {
      return value.slice(1, -1);
    }
  }
  if (value.length >= 2 && value.startsWith("'") && value.endsWith("'")) return value.slice(1, -1);
  return undefined;
}

/**
 * Minimal TOML reader for ~/.codex/config.toml: ONLY `model_provider` and
 * `[model_providers.<id>].base_url` are extracted. Every other key (tokens, headers, keys) is ignored.
 */
export function parseCodexConfigToml(text: string): CodexConfigSummary {
  const summary: CodexConfigSummary = { providerBaseUrls: {} };
  let currentProvider: string | null = null;
  let inProviderSection = false;
  for (const rawLine of text.split(/\r?\n/)) {
    const line = stripTomlComment(rawLine).trim();
    if (!line) continue;
    if (line.startsWith('[')) {
      const match = /^\[\s*([^\]]+?)\s*\]$/.exec(line);
      inProviderSection = false;
      currentProvider = null;
      if (match) {
        const header = match[1] as string;
        const parts = header.split('.');
        if (parts.length === 2 && parts[0] === 'model_providers') {
          const id = parts[1]!.replace(/^["']|["']$/g, '');
          if (id) {
            currentProvider = id;
            inProviderSection = true;
          }
        }
      }
      continue;
    }
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const key = line.slice(0, eq).trim();
    const valueRaw = line.slice(eq + 1).trim();
    if (!inProviderSection) {
      if (key === 'model_provider') {
        const value = parseTomlString(valueRaw);
        if (value) summary.modelProvider = value;
      }
      continue;
    }
    if (inProviderSection && currentProvider && key === 'base_url') {
      const value = parseTomlString(valueRaw);
      if (value) summary.providerBaseUrls[currentProvider] = value;
    }
  }
  return summary;
}

function readCodexConfig(homeDir: string): CodexConfigSummary {
  const file = path.join(homeDir, '.codex', 'config.toml');
  if (!existsSync(file)) return { providerBaseUrls: {} };
  try {
    return parseCodexConfigToml(readFileSync(file, 'utf8'));
  } catch {
    return { providerBaseUrls: {} };
  }
}

interface SessionMeta {
  sessionId?: string;
  cwd?: string;
  cliVersion?: string;
  modelProvider?: string;
  model?: string;
}

function extractSessionMeta(payload: Record<string, unknown> | undefined): SessionMeta {
  if (!payload) return {};
  const meta: SessionMeta = {};
  const id = str(payload.id) || str(payload.session_id);
  if (id) meta.sessionId = id;
  const cwd = str(payload.cwd);
  if (cwd) meta.cwd = cwd;
  const version = str(payload.cli_version);
  if (version) meta.cliVersion = version;
  const provider = str(payload.model_provider);
  if (provider) meta.modelProvider = provider;
  const provenance = asRecord(payload.provenance);
  const model = str(payload.model) || str(provenance?.model);
  if (model) meta.model = model;
  return meta;
}

/** Read only non-content metadata from the head of a rollout file (session_meta / turn_context). */
function readHeadMetadata(filePath: string): { meta: SessionMeta; turnModel?: string; turnProvider?: string } {
  const out: { meta: SessionMeta; turnModel?: string; turnProvider?: string } = { meta: {} };
  let head = '';
  try {
    head = readHeadText(filePath, 512 * 1024);
  } catch {
    return out;
  }
  for (const line of head.split('\n')) {
    if (!line.trim()) continue;
    if (!line.includes('session_meta') && !line.includes('turn_context')) continue;
    const obj = asRecord(safeJsonParse(line));
    if (!obj) continue;
    const payload = asRecord(obj.payload);
    if (obj.type === 'session_meta' && payload) {
      const meta = extractSessionMeta(payload);
      if (meta.sessionId) out.meta.sessionId = meta.sessionId;
      if (meta.cwd) out.meta.cwd = meta.cwd;
      if (meta.cliVersion) out.meta.cliVersion = meta.cliVersion;
      if (meta.modelProvider) out.meta.modelProvider = meta.modelProvider;
      if (meta.model) out.meta.model = meta.model;
    } else if (obj.type === 'turn_context' && payload) {
      const model = str(payload.model);
      if (model) out.turnModel = model;
      const provider = str(payload.model_provider);
      if (provider) out.turnProvider = provider;
    }
  }
  return out;
}

interface UsageMapping {
  input: number;
  output: number;
  cacheRead: number;
  cacheWrite: number;
  reasoning: number;
  unclassified: boolean;
  reportedTotal?: number;
}

function mapCodexUsage(usage: Record<string, unknown>): UsageMapping | null {
  const inputRaw = num(usage.input_tokens);
  const output = num(usage.output_tokens);
  const cached = num(usage.cached_input_tokens);
  const cacheWrite = num(usage.cache_write_input_tokens);
  const reasoning = num(usage.reasoning_output_tokens);
  const totalReported = num(usage.total_tokens);
  const input = Math.max(0, inputRaw - cached - cacheWrite);
  if (input + output + cached + cacheWrite <= 0) return null;
  const detailsPresent =
    cached > 0 ||
    cacheWrite > 0 ||
    usage.output_tokens_details !== undefined ||
    usage.input_tokens_details !== undefined ||
    reasoning > 0;
  const unclassified = totalReported > 0 && totalReported !== inputRaw + output && !detailsPresent;
  const mapping: UsageMapping = {
    input,
    output,
    cacheRead: cached,
    cacheWrite,
    reasoning,
    unclassified,
  };
  if (unclassified) mapping.reportedTotal = totalReported;
  return mapping;
}

export class CodexAdapter extends BaseAdapter {
  override readonly baseAdapter = 'codex';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const codexHome = path.join(ctx.homeDir, '.codex');
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [path.join(codexHome, 'sessions'), path.join(codexHome, 'archived_sessions')],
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
    return { status: files.length > 0 || rootExists ? 'available' : 'not_found', files, roots: targets.display, warnings: [] };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const { startOffset, startLine } = jsonlStart(cursor, ctx);
    const chunk = readJsonlChunk(ctx.file.path, startOffset, startLine);
    const head = readHeadMetadata(ctx.file.path);
    const meta = head.meta;
    let turnModel = head.turnModel;
    let turnProvider = head.turnProvider;
    const codexConfig = readCodexConfig(ctx.homeDir);
    const records: RawUsageRecord[] = [];
    const fallbackCandidates: Array<{ record: RawUsageRecord; responseId: string }> = [];
    // response_ids that have a richer token_usage_record in this chunk. A token_count
    // carrying one of these ids would duplicate that record and must be skipped.
    const recordResponseIds = new Set<string>();
    // Remember across chunks / scans that this rollout file uses the richer
    // token_usage_record form, so a later chunk carrying only token_count events
    // does not re-emit the same turns through the fallback path.
    const recordSeenKey = `codex.record_seen:${ctx.fileKey}`;
    let sawTokenUsageRecord = ctx.kv.get(recordSeenKey) === '1';
    let parseErrors = 0;

    const buildRecord = (
      sourceKey: string,
      timestamp: string,
      usage: Record<string, unknown>,
      payload: Record<string, unknown>,
    ): RawUsageRecord | null => {
      const mapped = mapCodexUsage(usage);
      if (!mapped) return null;
      const model = str(payload.model) || turnModel || meta.model || 'unknown';
      const sessionId = str(payload.session_id) || str(payload.thread_id) || meta.sessionId;
      const providerHint = str(payload.model_provider) || meta.modelProvider || turnProvider;
      const providerId = providerHint || codexConfig.modelProvider;
      const baseUrl = providerId ? codexConfig.providerBaseUrls[providerId] : undefined;
      const record: RawUsageRecord = {
        source_key: sourceKey,
        timestamp_utc: timestamp,
        model_raw: model,
        input_tokens: mapped.input,
        output_tokens: mapped.output,
        cache_read_tokens: mapped.cacheRead,
        cache_write_tokens: mapped.cacheWrite,
        reasoning_tokens: mapped.reasoning,
        is_unclassified_breakdown: mapped.unclassified,
      };
      if (mapped.reportedTotal !== undefined) record.total_tokens = mapped.reportedTotal;
      if (sessionId) record.session_raw = sessionId;
      if (meta.cwd) record.project_raw = meta.cwd;
      if (meta.cliVersion) record.harness_version = meta.cliVersion;
      if (providerHint) record.vendor_hint = providerHint;
      if (baseUrl) record.vendor_base_url = baseUrl;
      if (!providerHint && !baseUrl) record.vendor_hint = 'openai';
      return record;
    };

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
      const payload = asRecord(obj.payload);
      const timestamp = toIsoTimestamp(obj.timestamp);
      if (obj.type === 'session_meta' && payload) {
        const next = extractSessionMeta(payload);
        if (next.sessionId) meta.sessionId = next.sessionId;
        if (next.cwd) meta.cwd = next.cwd;
        if (next.cliVersion) meta.cliVersion = next.cliVersion;
        if (next.modelProvider) meta.modelProvider = next.modelProvider;
        if (next.model) meta.model = next.model;
        continue;
      }
      if (obj.type === 'turn_context' && payload) {
        const model = str(payload.model);
        if (model) turnModel = model;
        const provider = str(payload.model_provider);
        if (provider) turnProvider = provider;
        continue;
      }
      if (!payload) continue;
      const isTokenUsageRecord = obj.type === 'token_usage_record' || (obj.type === 'event_msg' && payload.type === 'token_usage_record');
      if (isTokenUsageRecord) {
        const usage = asRecord(payload.usage);
        const responseId = str(payload.response_id);
        if (!usage || !responseId || !timestamp) {
          if (usage) parseErrors += 1;
          continue;
        }
        sawTokenUsageRecord = true;
        recordResponseIds.add(responseId);
        const record = buildRecord(responseId, timestamp, usage, payload);
        if (record) records.push(record);
        continue;
      }
      if (obj.type === 'event_msg' && payload.type === 'token_count') {
        const info = asRecord(payload.info);
        const lastUsage = asRecord(info?.last_token_usage);
        if (!lastUsage || !timestamp) continue;
        const sessionId = str(payload.session_id) || meta.sessionId || 'unknown';
        const hash16 = sha256Hex(JSON.stringify(lastUsage)).slice(0, 16);
        const responseId = str(payload.response_id);
        // A token_count that carries the same response_id as a token_usage_record must map
        // to the same event id (the record uses response_id verbatim), otherwise the same
        // response would be counted twice; without a response_id fall back to the composite key.
        const sourceKey = responseId || `token_count:${sessionId}:${timestamp}:${hash16}`;
        const record = buildRecord(sourceKey, timestamp, lastUsage, payload);
        if (record) fallbackCandidates.push({ record, responseId });
      }
    }

    for (const candidate of fallbackCandidates) {
      if (candidate.responseId) {
        // A new response_id that has no token_usage_record yet (or ever) is still real
        // usage; emit it so its own event id can be deduplicated / corrected later.
        if (!recordResponseIds.has(candidate.responseId)) records.push(candidate.record);
      } else if (!sawTokenUsageRecord) {
        // Without a response_id there is no way to tell which turn a token_count row
        // belongs to, so keep suppressing fallbacks once this file uses the rich form.
        records.push(candidate.record);
      }
    }
    const kvUpdates: Record<string, string> = {};
    if (sawTokenUsageRecord) kvUpdates[recordSeenKey] = '1';
    return {
      records,
      nextByteOffset: chunk.nextByteOffset,
      nextLineOffset: chunk.nextLineOffset,
      parseErrors,
      ...(sawTokenUsageRecord ? { kvUpdates } : {}),
    };
  }
}
