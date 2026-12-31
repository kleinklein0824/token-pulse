/** Minimal protobuf wire-format reader (no schema) used by the experimental Antigravity adapter. */

export interface ProtoField {
  field: number;
  wire: 0 | 1 | 2 | 5;
  varint?: bigint;
  bytes?: Buffer;
}

export function decodeProto(buf: Buffer): ProtoField[] | null {
  const fields: ProtoField[] = [];
  let pos = 0;
  const readVarint = (): bigint | null => {
    let result = 0n;
    let shift = 0n;
    for (let i = 0; i < 10; i += 1) {
      if (pos >= buf.length) return null;
      const byte = buf[pos] as number;
      pos += 1;
      result |= BigInt(byte & 0x7f) << shift;
      if ((byte & 0x80) === 0) return result;
      shift += 7n;
    }
    return null;
  };
  while (pos < buf.length) {
    const tag = readVarint();
    if (tag === null) return null;
    const field = Number(tag >> 3n);
    const wire = Number(tag & 7n);
    if (field <= 0) return null;
    if (wire === 0) {
      const v = readVarint();
      if (v === null) return null;
      fields.push({ field, wire: 0, varint: v });
    } else if (wire === 1) {
      if (pos + 8 > buf.length) return null;
      fields.push({ field, wire: 1 });
      pos += 8;
    } else if (wire === 2) {
      const len = readVarint();
      if (len === null) return null;
      const n = Number(len);
      if (!Number.isSafeInteger(n) || n < 0 || pos + n > buf.length) return null;
      fields.push({ field, wire: 2, bytes: buf.subarray(pos, pos + n) });
      pos += n;
    } else if (wire === 5) {
      if (pos + 4 > buf.length) return null;
      fields.push({ field, wire: 5 });
      pos += 4;
    } else {
      return null;
    }
  }
  return fields;
}

export function toSafeNumber(value: bigint | undefined): number {
  if (value === undefined) return 0;
  if (value > BigInt(Number.MAX_SAFE_INTEGER)) return Number.MAX_SAFE_INTEGER;
  return Number(value);
}

function nestedMessages(fields: ProtoField[], maxDepth: number, depth = 0): ProtoField[][] {
  const out: ProtoField[][] = [];
  if (depth >= maxDepth) return out;
  for (const f of fields) {
    if (f.wire !== 2 || !f.bytes || f.bytes.length === 0) continue;
    const decoded = decodeProto(f.bytes);
    if (!decoded) continue;
    out.push(decoded);
    out.push(...nestedMessages(decoded, maxDepth, depth + 1));
  }
  return out;
}

function stringFields(fields: ProtoField[]): string[] {
  const out: string[] = [];
  for (const f of fields) {
    if (f.wire !== 2 || !f.bytes) continue;
    // Printable UTF-8 ASCII only (model identifiers); binary sub-messages are ignored.
    const text = f.bytes.toString('utf8');
    if (text.length === 0) continue;
    if (!/^[\x20-\x7e]+$/.test(text)) continue;
    out.push(text);
  }
  return out;
}

/** Locate the generation index from `steps.metadata` (nested message field 3). */
export function findGenerationIdx(metadata: Buffer): number | null {
  const top = decodeProto(metadata);
  if (!top) return null;
  for (const nested of nestedMessages(top, 2)) {
    const hit = nested.find((f) => f.field === 3 && f.wire === 0);
    if (hit && hit.varint !== undefined) return toSafeNumber(hit.varint);
  }
  const direct = top.find((f) => f.field === 3 && f.wire === 0);
  if (direct && direct.varint !== undefined) return toSafeNumber(direct.varint);
  return null;
}

export interface ProtoUsage {
  input: number;
  billedOutput: number | undefined;
  cacheWrite: number;
  cacheRead: number;
  reasoning: number;
  visibleOutput: number | undefined;
}

export interface ProtoGenMetadata {
  usage: ProtoUsage | null;
  model: string;
}

const USAGE_TAGS = [2, 3, 4, 5, 9, 10] as const;

function usageScore(fields: ProtoField[]): number {
  let score = 0;
  for (const tag of USAGE_TAGS) {
    if (fields.some((f) => f.field === tag && f.wire === 0)) score += 1;
  }
  return score;
}

function extractUsage(fields: ProtoField[]): ProtoUsage {
  const get = (tag: number): number | undefined => {
    const hit = fields.find((f) => f.field === tag && f.wire === 0);
    return hit ? toSafeNumber(hit.varint) : undefined;
  };
  return {
    input: get(2) ?? 0,
    billedOutput: get(3),
    cacheWrite: get(4) ?? 0,
    cacheRead: get(5) ?? 0,
    reasoning: get(9) ?? 0,
    visibleOutput: get(10),
  };
}

const MODEL_RE = /^[A-Za-z][A-Za-z0-9._/:\-]{1,79}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function looksLikeModel(value: string): boolean {
  if (!MODEL_RE.test(value)) return false;
  if (UUID_RE.test(value)) return false;
  if (/^(true|false|null)$/i.test(value)) return false;
  return /[-_/.]/.test(value) || /gemini|claude|gpt|model/i.test(value);
}

/** Best-effort extraction of StepUsage and model from `gen_metadata.data`. */
export function decodeGenMetadata(data: Buffer): ProtoGenMetadata {
  const top = decodeProto(data);
  if (!top) return { usage: null, model: '' };
  const all: ProtoField[][] = [top, ...nestedMessages(top, 3)];
  let best: ProtoField[] | null = null;
  let bestScore = 0;
  for (const candidate of all) {
    const score = usageScore(candidate);
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  let usage: ProtoUsage | null = null;
  if (best && bestScore >= 1) {
    const parsed = extractUsage(best);
    const hasAny =
      parsed.input > 0 ||
      (parsed.billedOutput ?? 0) > 0 ||
      parsed.cacheWrite > 0 ||
      parsed.cacheRead > 0 ||
      parsed.reasoning > 0 ||
      (parsed.visibleOutput ?? 0) > 0;
    if (hasAny) usage = parsed;
  }
  let model = '';
  for (const candidate of all) {
    for (const s of stringFields(candidate)) {
      if (looksLikeModel(s)) {
        model = s;
        break;
      }
    }
    if (model) break;
  }
  return { usage, model };
}
