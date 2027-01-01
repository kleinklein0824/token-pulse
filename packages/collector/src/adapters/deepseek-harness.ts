import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { zstdDecompressSync } from 'node:zlib';
import { extractModelPrefix } from '@token-pulse/shared';
import { rawSnapshotTotal } from '../pipeline.js';
import { BaseAdapter, asRecord, toIsoTimestamp } from './base.js';
import { num, readHeadText, readJsonlChunk, resolveScanTargets, safeJsonParse, statStamp, str, walkFiles } from './fsutil.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  RawUsageRecord,
  ScanContext,
  ScanResult,
} from './types.js';

const ZSTD_MAGIC = Buffer.from([0x28, 0xb5, 0x2f, 0xfd]);
const SESSION_FILE_RE = /^session\.v\d+\.jsonl(\.zstd)?$/;

interface ZstdFrame {
  start: number;
  end: number;
  text: string;
}

function splitFrames(buf: Buffer): Array<{ start: number; end: number }> {
  const starts: number[] = [];
  let idx = buf.indexOf(ZSTD_MAGIC, 0);
  while (idx !== -1) {
    starts.push(idx);
    idx = buf.indexOf(ZSTD_MAGIC, idx + 4);
  }
  if (starts.length === 0 || starts[0] !== 0) return [{ start: 0, end: buf.length }];
  return starts.map((start, i) => ({ start, end: i + 1 < starts.length ? starts[i + 1]! : buf.length }));
}

/** Decode consecutive zstd frames from byte 0; stops at the first frame that fails to decompress. */
function decodeFrames(buf: Buffer): { frames: ZstdFrame[]; failedAt: number | null } {
  const frames: ZstdFrame[] = [];
  for (const seg of splitFrames(buf)) {
    try {
      const out = zstdDecompressSync(buf.subarray(seg.start, seg.end));
      frames.push({ start: seg.start, end: seg.end, text: out.toString('utf8') });
    } catch {
      return { frames, failedAt: seg.start };
    }
  }
  return { frames, failedAt: null };
}

function countNewlines(text: string): number {
  let n = 0;
  for (let i = 0; i < text.length; i += 1) if (text.charCodeAt(i) === 10) n += 1;
  return n;
}

/** Drop the first `n` complete lines from a frame's text (used to resume a retained frame). */
function skipLines(text: string, n: number): string {
  if (n <= 0) return text;
  let pos = 0;
  let skipped = 0;
  while (skipped < n) {
    const nl = text.indexOf('\n', pos);
    if (nl === -1) return '';
    pos = nl + 1;
    skipped += 1;
  }
  return text.slice(pos);
}

interface DshUsage {
  input: number;
  output: number;
  cacheRead: number;
  cacheWrite: number;
  reasoning: number;
  total: number;
}

function mapUsage(usage: Record<string, unknown>): DshUsage {
  const input = num(usage.inputTokens ?? usage.input_tokens);
  const output = num(usage.outputTokens ?? usage.output_tokens);
  const cacheRead = num(usage.cacheReadTokens ?? usage.cache_read_tokens);
  const cacheWrite = num(usage.cacheWriteTokens ?? usage.cache_write_tokens);
  const reasoning = num(usage.reasoningTokens ?? usage.reasoning_tokens);
  return { input, output, cacheRead, cacheWrite, reasoning, total: input + output + cacheRead + cacheWrite };
}

function extractUsage(data: Record<string, unknown>): { usage: DshUsage; raw: Record<string, unknown> } | null {
  let raw = asRecord(data.usage);
  if (!raw) {
    const stream = data.stream;
    if (Array.isArray(stream)) {
      for (let i = stream.length - 1; i >= 0; i -= 1) {
        const chunk = asRecord(stream[i]);
        if (!chunk) continue;
        if (chunk.type === 'usage' || chunk.kind === 'usage') {
          const candidate = asRecord(chunk.usage);
          if (candidate) {
            raw = candidate;
            break;
          }
        }
      }
    }
  }
  if (!raw) return null;
  const usage = mapUsage(raw);
  if (usage.total <= 0) return null;
  return { usage, raw };
}

function isSessionFile(name: string): boolean {
  return SESSION_FILE_RE.test(name);
}

export class DeepSeekHarnessAdapter extends BaseAdapter {
  override readonly baseAdapter = 'deepseek-harness';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    const targets = resolveScanTargets({
      scanPaths: ctx.scanPaths,
      scanRoot: ctx.scanRoot,
      defaults: [path.join(ctx.homeDir, '.dsh', 'sessions')],
      homeDir: ctx.homeDir,
    });
    const paths = new Set<string>();
    let rootExists = false;
    for (const literal of targets.literalPaths) {
      if (!existsSync(literal)) continue;
      rootExists = true;
      const stamp = statStamp(literal);
      if (stamp) {
        paths.add(literal);
        continue;
      }
      for (const file of walkFiles(literal, { maxDepth: 8, fileFilter: (_p, name) => isSessionFile(name) })) paths.add(file);
    }
    for (const file of targets.globFiles) paths.add(file);
    const files = [];
    for (const file of paths) {
      const stamp = statStamp(file);
      if (!stamp) continue;
      const kind = file.toLowerCase().endsWith('.zstd') ? ('zstd' as const) : ('jsonl' as const);
      files.push({ path: file, kind, ...stamp });
    }
    files.sort((a, b) => b.mtimeMs - a.mtimeMs);
    return { status: files.length > 0 || rootExists ? 'available' : 'not_found', files, roots: targets.display, warnings: [] };
  }

  override async scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    if (ctx.file.kind === 'jsonl') return this.scanPlainJsonl(cursor, ctx);
    return this.scanZstd(cursor, ctx);
  }

  private async scanPlainJsonl(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    let startOffset = cursor?.byte_offset ?? 0;
    let startLine = cursor?.line_offset ?? 0;
    if (ctx.file.size < startOffset) {
      startOffset = 0;
      startLine = 0;
    }
    let header: Record<string, unknown> | null = null;
    try {
      const head = readHeadText(ctx.file.path, 64 * 1024);
      const firstNl = head.indexOf('\n');
      const firstLine = firstNl === -1 ? head : head.slice(0, firstNl);
      const obj = asRecord(safeJsonParse(firstLine.replace(/\r$/, '')));
      header = obj && obj.type === 'session' ? obj : null;
    } catch {
      header = null;
    }
    const chunk = readJsonlChunk(ctx.file.path, startOffset, startLine);
    const result = parseDshLines(chunk.lines.map((l) => l.text), header, ctx);
    return {
      records: result.records,
      nextByteOffset: chunk.nextByteOffset,
      nextLineOffset: chunk.nextLineOffset,
      parseErrors: result.parseErrors,
      warnings: result.warnings,
      kvUpdates: result.kvUpdates,
      degraded: header === null,
    };
  }

  private async scanZstd(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult> {
    let buf: Buffer;
    try {
      buf = readFileSync(ctx.file.path);
    } catch {
      return { records: [], nextByteOffset: cursor?.byte_offset ?? 0, nextLineOffset: 0, warnings: ['unreadable'] };
    }
    if (buf.length === 0) {
      return { records: [], nextByteOffset: 0, nextLineOffset: 0 };
    }
    const { frames, failedAt } = decodeFrames(buf);
    const decodedEnd = failedAt !== null ? failedAt : buf.length;
    if (frames.length === 0) {
      return { records: [], nextByteOffset: 0, nextLineOffset: 0, warnings: ['zstd frame incomplete'], parseErrors: 1 };
    }
    // Header line: first complete line of the decompressed stream.
    const firstText = frames[0]!.text;
    const nl = firstText.indexOf('\n');
    let headerLine = nl === -1 ? '' : firstText.slice(0, nl);
    if (nl === -1) {
      // Header may span frames (unlikely): join until newline.
      let joined = firstText;
      for (let i = 1; i < frames.length && !joined.includes('\n'); i += 1) joined += frames[i]!.text;
      const j = joined.indexOf('\n');
      headerLine = j === -1 ? '' : joined.slice(0, j);
    }
    const headerObj = asRecord(safeJsonParse(headerLine));
    const header = headerObj && headerObj.type === 'session' ? headerObj : null;
    if (!header) {
      return { records: [], nextByteOffset: 0, nextLineOffset: 0, warnings: ['session header missing'], degraded: true, parseErrors: 1 };
    }

    let retainedOffset = cursor?.byte_offset ?? 0;
    let retainedLine = cursor?.line_offset ?? 0;
    if (ctx.file.size < retainedOffset) {
      retainedOffset = 0;
      retainedLine = 0;
    }
    let startIdx = frames.findIndex((f) => f.start === retainedOffset);
    if (startIdx === -1) {
      if (retainedOffset >= decodedEnd) {
        // Nothing new (cursor at the end of decoded frames / EOF).
        return { records: [], nextByteOffset: retainedOffset, nextLineOffset: 0 };
      }
      // Cursor does not align to a frame boundary → rescan from 0 (event_id dedupe keeps this safe).
      retainedOffset = 0;
      retainedLine = 0;
      startIdx = 0;
    }

    const active = frames.slice(startIdx);
    const texts = active.map((f, i) => (i === 0 ? skipLines(f.text, retainedLine) : f.text));
    const concatenated = texts.join('');
    const lines: string[] = [];
    let consumedEnd = 0;
    for (let i = 0; i < concatenated.length; i += 1) {
      if (concatenated.charCodeAt(i) === 10) {
        lines.push(concatenated.slice(consumedEnd, i).replace(/\r$/, ''));
        consumedEnd = i + 1;
      }
    }
    const result = parseDshLines(lines, header, ctx);

    // Next cursor: advance past fully consumed frames; retain the frame holding a partial trailing line.
    let nextByteOffset: number;
    let nextLineOffset: number;
    if (consumedEnd >= concatenated.length) {
      nextByteOffset = decodedEnd;
      nextLineOffset = 0;
    } else {
      let cum = 0;
      let frameIdx = texts.length - 1;
      let offsetInFrame = 0;
      for (let i = 0; i < texts.length; i += 1) {
        const len = texts[i]!.length;
        if (consumedEnd < cum + len) {
          frameIdx = i;
          offsetInFrame = consumedEnd - cum;
          break;
        }
        cum += len;
      }
      const frame = active[frameIdx]!;
      nextByteOffset = frame.start;
      const original = frame.text;
      const posInOriginal = (frameIdx === 0 ? findOffsetAfterLines(original, retainedLine) : 0) + offsetInFrame;
      nextLineOffset = countNewlines(original.slice(0, posInOriginal));
    }
    return {
      records: result.records,
      nextByteOffset,
      nextLineOffset,
      parseErrors: result.parseErrors,
      warnings: result.warnings,
      kvUpdates: result.kvUpdates,
    };
  }
}

function findOffsetAfterLines(text: string, n: number): number {
  let pos = 0;
  let skipped = 0;
  while (skipped < n) {
    const nl = text.indexOf('\n', pos);
    if (nl === -1) return text.length;
    pos = nl + 1;
    skipped += 1;
  }
  return pos;
}

function parseHeader(completeLines: string[]): Record<string, unknown> | null {
  const first = completeLines[0];
  if (!first) return null;
  const obj = asRecord(safeJsonParse(first.replace(/\r$/, '')));
  return obj && obj.type === 'session' ? obj : null;
}

interface DshParseResult {
  records: RawUsageRecord[];
  parseErrors: number;
  warnings: string[];
  kvUpdates: Record<string, string>;
}

function parseDshLines(lines: string[], header: Record<string, unknown> | null, ctx: ScanContext): DshParseResult {
  const out: DshParseResult = { records: [], parseErrors: 0, warnings: [], kvUpdates: {} };
  if (!header) {
    out.warnings.push('session header missing');
    out.parseErrors = 1;
    return out;
  }
  const sessionId = str(header.id);
  const cwd = str(header.cwd);
  const versionRaw = header.version;
  const harnessVersion = typeof versionRaw === 'number' && Number.isFinite(versionRaw) ? `v${versionRaw}` : str(versionRaw) ? `v${str(versionRaw)}` : undefined;

  // First pass: parse JSON objects and locate inherited seed boundary + assistant/message keys.
  const events: Array<{ obj: Record<string, unknown>; data: Record<string, unknown>; type: string; seq: number }> = [];
  let inheritedBeforeSeq = -1;
  let lastProvider: string | undefined;
  for (const raw of lines) {
    if (!raw.trim()) continue;
    const parsed = safeJsonParse(raw);
    if (parsed === undefined) {
      out.parseErrors += 1;
      continue;
    }
    const obj = asRecord(parsed);
    if (!obj) {
      out.parseErrors += 1;
      continue;
    }
    const type = str(obj.type);
    const data = asRecord(obj.data) ?? {};
    const seqNum = typeof obj.seq === 'number' && Number.isFinite(obj.seq) ? obj.seq : -1;
    if (type === 'session' ) continue;
    if (type === 'session/end-seed' && data.inherited === true) {
      if (seqNum > inheritedBeforeSeq) inheritedBeforeSeq = seqNum;
      continue;
    }
    if (type === 'request/context') {
      const p = str(data.provider) || str(asRecord(data.request)?.provider);
      if (p) lastProvider = p;
    }
    if (!type) continue;
    events.push({ obj, data, type, seq: seqNum });
  }

  const assistantKey = (turnStep: string): string => `dsh.assistant:${ctx.fileKey}:${turnStep}`;
  const sourceKeyKey = (turnStep: string): string => `dsh.key:${ctx.fileKey}:${turnStep}`;
  // turn/step are numeric in real DSH logs; `str` only accepts strings, so normalize numbers first.
  const ident = (value: unknown): string => (typeof value === 'number' && Number.isFinite(value) ? String(value) : str(value));
  const turnStepOf = (data: Record<string, unknown>): string => {
    const turn = ident(data.turn) || ident(data.turnId);
    const step = ident(data.step) || ident(data.stepId);
    return turn || step ? `${turn}:${step}` : '';
  };
  const isInherited = (ev: { seq: number }): boolean => inheritedBeforeSeq >= 0 && ev.seq >= 0 && ev.seq < inheritedBeforeSeq;
  // Mark only assistant/message events that are usable metering records (non-inherited, with
  // usage and a valid timestamp); a message row without usage must not suppress a countable
  // assistant/attempt for the same turn/step.
  const messageKeys = new Set<string>();
  for (const ev of events) {
    if (ev.type !== 'assistant/message' || isInherited(ev)) continue;
    if (!extractUsage(ev.data) || !toIsoTimestamp(ev.obj.time)) continue;
    const key = turnStepOf(ev.data);
    if (!key) continue;
    messageKeys.add(key);
    out.kvUpdates[assistantKey(key)] = '1';
  }

  // Chosen source_key per (turn, step), persisted so an attempt parsed in an earlier chunk and
  // the final assistant/message in a later chunk resolve to the same event id instead of
  // double-counting the same LLM call.
  const localKeys = new Map<string, string>();
  const chooseSourceKey = (turnStep: string, fallback: string): string => {
    if (!turnStep) return fallback;
    const existing = localKeys.get(turnStep) ?? ctx.kv.get(sourceKeyKey(turnStep)) ?? undefined;
    const key = existing || fallback;
    localKeys.set(turnStep, key);
    out.kvUpdates[sourceKeyKey(turnStep)] = key;
    return key;
  };
  const attempts = new Map<string, { record: RawUsageRecord; snapshot: number; order: number }>();
  // Use the canonical snapshot size (reasoning is already a subset of output) so an assistant
  // message and a same-turn attempt are compared on the same scale as cross-scan dedupe.
  const recordSnapshot = (record: RawUsageRecord): number => rawSnapshotTotal(record);
  for (const ev of events) {
    if (isInherited(ev)) continue;
    const timestamp = toIsoTimestamp(ev.obj.time);
    const data = ev.data;
    if (ev.type === 'assistant/message' || ev.type === 'assistant/attempt') {
      const extracted = extractUsage(data);
      if (!extracted) continue;
      if (!timestamp) {
        out.parseErrors += 1;
        continue;
      }
      const message = asRecord(data.message);
      const source = asRecord(message?.source);
      const model = str(source?.model) || str(data.model) || 'unknown';
      const provider = str(source?.provider) || str(data.provider) || lastProvider;
      const messageId = str(message?.id);
      const turn = ident(data.turn) || ident(data.turnId);
      const step = ident(data.step) || ident(data.stepId);
      const turnStep = turnStepOf(data);
      const record: RawUsageRecord = {
        source_key: '',
        timestamp_utc: timestamp,
        model_raw: model,
        input_tokens: extracted.usage.input,
        output_tokens: extracted.usage.output,
        cache_read_tokens: extracted.usage.cacheRead,
        cache_write_tokens: extracted.usage.cacheWrite,
        reasoning_tokens: extracted.usage.reasoning,
        is_unclassified_breakdown: false,
        vendor_hint: provider || 'deepseek',
        model_prefix: extractModelPrefix(model) || undefined,
      };
      if (sessionId) record.session_raw = sessionId;
      if (cwd) record.project_raw = cwd;
      if (harnessVersion) record.harness_version = harnessVersion;
      if (ev.type === 'assistant/message') {
        record.source_key = chooseSourceKey(turnStep, messageId || `${sessionId}:${turn}:${step}:assistant`);
        if (turnStep) out.kvUpdates[assistantKey(turnStep)] = '1';
        out.records.push(record);
      } else {
        if (!turnStep) {
          record.source_key = messageId || `attempt:${turn}:${step}:${timestamp}`;
          out.records.push(record);
          continue;
        }
        const known = messageKeys.has(turnStep) || ctx.kv.get(assistantKey(turnStep)) === '1';
        if (known) continue;
        record.source_key = chooseSourceKey(turnStep, messageId || `attempt:${turn}:${step}:${timestamp}`);
        const snapshot = recordSnapshot(record);
        const previous = attempts.get(turnStep);
        if (!previous) {
          attempts.set(turnStep, { record, snapshot, order: attempts.size });
        } else if (snapshot > previous.snapshot) {
          // Multiple attempts in one chunk: keep the largest snapshot and the earliest time.
          const earliest = String(previous.record.timestamp_utc) <= String(record.timestamp_utc) ? previous.record.timestamp_utc : record.timestamp_utc;
          attempts.set(turnStep, { record: { ...record, timestamp_utc: earliest }, snapshot, order: previous.order });
        }
      }
    } else if (ev.type === 'compaction/summary') {
      if (data.llmStreamCall === false) continue;
      const extracted = extractUsage(data);
      if (!extracted || !timestamp) continue;
      const message = asRecord(data.message);
      const source = asRecord(message?.source);
      const model = str(source?.model) || str(data.model) || 'unknown';
      const provider = str(source?.provider) || str(data.provider) || lastProvider;
      const compactionId = str(data.compactionId);
      const suffix = compactionId || `${timestamp}:${model}:${extracted.usage.total}`;
      const record: RawUsageRecord = {
        source_key: `summary:${suffix}`,
        timestamp_utc: timestamp,
        model_raw: model,
        input_tokens: extracted.usage.input,
        output_tokens: extracted.usage.output,
        cache_read_tokens: extracted.usage.cacheRead,
        cache_write_tokens: extracted.usage.cacheWrite,
        reasoning_tokens: extracted.usage.reasoning,
        is_unclassified_breakdown: false,
        vendor_hint: provider || 'deepseek',
        model_prefix: extractModelPrefix(model) || undefined,
      };
      if (sessionId) record.session_raw = sessionId;
      if (cwd) record.project_raw = cwd;
      if (harnessVersion) record.harness_version = harnessVersion;
      out.records.push(record);
    }
  }
  const orderedAttempts = Array.from(attempts.values()).sort((a, b) => a.order - b.order);
  for (const attempt of orderedAttempts) out.records.push(attempt.record);
  return out;
}
