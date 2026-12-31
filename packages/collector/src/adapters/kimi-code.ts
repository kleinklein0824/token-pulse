import { existsSync } from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { BaseAdapter, asRecord, jsonlStart, stableStringify, toIsoTimestamp } from './base.js';
import { readHeadText, readJsonlChunk, resolveScanTargets, safeJsonParse, statStamp, str, num, walkFiles } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

interface KimiHeadMeta {
  protocolVersion: string;
  modelAlias: string;
  cwd: string;
}

function parseHeadLine(meta: KimiHeadMeta, obj: Record<string, unknown>): void {
  const type = str(obj.type);
  const data = asRecord(obj.data) ?? asRecord(obj.payload) ?? {};
  if (type === 'metadata' || type === 'meta') {
    const pv =
      str(obj.protocol_version) ||
      str(obj.protocolVersion) ||
      str(data.protocol_version) ||
      str(data.protocolVersion);
    if (pv) meta.protocolVersion = pv;
    return;
  }
  if (type === 'profile.bind' || type === 'profile_bind' || type === 'profile/bind') {
    const bind = asRecord(obj.bind) ?? asRecord(data.bind) ?? data;
    const alias =
      str(bind.modelAlias) || str(bind.model_alias) || str(obj.modelAlias) || str(data.modelAlias);
    if (alias) meta.modelAlias = alias;
    const env =
      asRecord(bind.environmentDisclosure) ??
      asRecord(obj.environmentDisclosure) ??
      asRecord(data.environmentDisclosure);
    const cwd = str(env?.cwd) || str(bind.cwd) || str(data.cwd);
    if (cwd) meta.cwd = cwd;
  }
}

interface KimiPathInfo {
  sessionDir: string;
  workspace: string;
  agent: string;
}

function parseKimiPath(filePath: string): KimiPathInfo {
  const segments = filePath.replace(/\\/g, '/').split('/').filter(Boolean);
  const agentsIdx = segments.lastIndexOf('agents');
  if (agentsIdx >= 2) {
    return {
      sessionDir: segments[agentsIdx - 1] ?? '',
      workspace: segments[agentsIdx - 2] ?? '',
      agent: segments[agentsIdx + 1] ?? '',
    };
  }
  return { sessionDir: '', workspace: '', agent: '' };
}

export class KimiCodeAdapter extends BaseAdapter {
  override readonly baseAdapter = 'kimi-code';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [path.join(ctx.homeDir, '.kimi-code', 'sessions'), path.join(ctx.homeDir, '.kimi', 'sessions')],
      homeDir: ctx.homeDir,
    });
    const files: DetectedFileLike[] = [];
    const seen = new Set<string>();
    const addFile = (filePath: string): void => {
      if (seen.has(filePath)) return;
      const stamp = statStamp(filePath);
      if (!stamp) return;
      seen.add(filePath);
      files.push({ path: filePath, kind: 'jsonl', ...stamp });
    };
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      const direct = statStamp(literal);
      if (direct) {
        if (literal.toLowerCase().endsWith('.jsonl')) addFile(literal);
        continue;
      }
      for (const file of walkFiles(literal, { maxDepth: 6, fileFilter: (_abs, name) => name === 'wire.jsonl' })) {
        addFile(file);
      }
    }
    for (const file of targets.globFiles) {
      if (file.toLowerCase().endsWith('.jsonl')) addFile(file);
    }
    files.sort((a, b) => b.mtimeMs - a.mtimeMs);
    return {
      status: files.length > 0 ? 'available' : 'not_found',
      files,
      roots: targets.display,
      warnings: [],
    };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    const start = jsonlStart(cursor, ctx);
    const chunk = readJsonlChunk(ctx.file.path, start.startOffset, start.startLine);
    const pathInfo = parseKimiPath(ctx.file.path);
    const meta: KimiHeadMeta = { protocolVersion: '', modelAlias: '', cwd: '' };

    let head = '';
    try {
      head = readHeadText(ctx.file.path, 512 * 1024);
    } catch {
      head = '';
    }
    for (const line of head.split(/\r?\n/)) {
      if (!line.trim()) continue;
      const obj = asRecord(safeJsonParse(line));
      if (obj) parseHeadLine(meta, obj);
    }

    const records: RawUsageRecord[] = [];
    let parseErrors = 0;
    for (const line of chunk.lines) {
      if (!line.text.trim()) continue;
      const obj = asRecord(safeJsonParse(line.text));
      if (!obj) {
        parseErrors += 1;
        continue;
      }
      const type = str(obj.type);
      if (type === 'metadata' || type === 'meta' || type.startsWith('profile.')) {
        parseHeadLine(meta, obj);
        continue;
      }
      if (type !== 'usage.record') continue;
      const timestamp = toIsoTimestamp(obj.time);
      if (!timestamp) {
        parseErrors += 1;
        continue;
      }
      const usage = asRecord(obj.usage);
      if (!usage) {
        parseErrors += 1;
        continue;
      }
      const input = num(usage.inputOther);
      const output = num(usage.output);
      const cacheRead = num(usage.inputCacheRead);
      const cacheWrite = num(usage.inputCacheCreation);
      if (input + output + cacheRead + cacheWrite <= 0) continue;
      const model = str(obj.model) || 'unknown';
      const sessionDir = pathInfo.sessionDir;
      const agentId = str(obj.agentId) || pathInfo.agent || 'agent';
      const timeRaw = typeof obj.time === 'number' ? String(obj.time) : str(obj.time);
      const sourceKey = createHash('sha256')
        .update(`${sessionDir}:${agentId}:${timeRaw}:${model}:${stableStringify(usage)}`)
        .digest('hex')
        .slice(0, 32);
      const record: RawUsageRecord = {
        source_key: sourceKey,
        timestamp_utc: timestamp,
        model_raw: model,
        harness_version: meta.protocolVersion || 'unknown',
        input_tokens: input,
        output_tokens: output,
        cache_read_tokens: cacheRead,
        cache_write_tokens: cacheWrite,
        reasoning_tokens: 0,
        is_unclassified_breakdown: false,
      };
      if (sessionDir) record.session_raw = sessionDir;
      const projectRaw = meta.cwd || pathInfo.workspace;
      if (projectRaw) record.project_raw = projectRaw;
      if (meta.modelAlias) {
        const first = meta.modelAlias.split('/')[0] ?? '';
        if (first) record.model_prefix = first;
      } else {
        record.model_prefix = model;
      }
      records.push(record);
    }
    return {
      records,
      nextByteOffset: chunk.nextByteOffset,
      nextLineOffset: chunk.nextLineOffset,
      parseErrors,
      skippedLines: chunk.truncatedLine ? 1 : 0,
    };
  }
}

type DetectedFileLike = { path: string; kind: 'jsonl'; size: number; mtimeMs: number; inode: string };
