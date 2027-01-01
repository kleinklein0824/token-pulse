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

export interface ProtoStepMetadata {
  timestampMs: number | null;
  trajectoryId: string | null;
  stepIndex: number | null;
  generationIdx: number | null;
}

function epochMessageMs(fields: ProtoField[] | null): number | null {
  if (!fields) return null;
  const seconds = fields.find((f) => f.field === 1 && f.wire === 0);
  if (!seconds || seconds.varint === undefined) return null;
  const nanos = fields.find((f) => f.field === 2 && f.wire === 0);
  const sec = toSafeNumber(seconds.varint);
  if (!Number.isFinite(sec) || sec <= 0) return null;
  const ns = nanos && nanos.varint !== undefined ? toSafeNumber(nanos.varint) : 0;
  return sec * 1000 + Math.floor(ns / 1_000_000);
}

/**
 * Decode the fields of `steps.metadata` that tie a step to its generation.
 *
 * Real Antigravity builds keep the step timing in top-level field 1 and the
 * trajectory/step/generation identity in top-level field 20:
 *   20.1 trajectory_id (string), 20.2 step index, 20.3 generation index.
 * Older readers recursively picked any nested field 3 varint, which is usually
 * a token counter, not a generation index.
 */
export function parseStepMetadata(metadata: Buffer): ProtoStepMetadata | null {
  const top = decodeProto(metadata);
  if (!top) return null;
  const timeField = top.find((f) => f.field === 1 && f.wire === 2 && f.bytes && f.bytes.length > 0)
    ?? top.find((f) => f.field === 6 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  const timestampMs = timeField?.bytes ? epochMessageMs(decodeProto(timeField.bytes)) : null;
  const identity = top.find((f) => f.field === 20 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  let trajectoryId: string | null = null;
  let stepIndex: number | null = null;
  let generationIdx: number | null = null;
  if (identity?.bytes) {
    const sub = decodeProto(identity.bytes);
    if (sub) {
      const traj = sub.find((f) => f.field === 1 && f.wire === 2 && f.bytes && f.bytes.length > 0);
      if (traj?.bytes) {
        const text = traj.bytes.toString('utf8');
        if (/^[\x20-\x7e]+$/.test(text)) trajectoryId = text;
      }
      const step = sub.find((f) => f.field === 2 && f.wire === 0);
      if (step && step.varint !== undefined) stepIndex = toSafeNumber(step.varint);
      const gen = sub.find((f) => f.field === 3 && f.wire === 0);
      if (gen && gen.varint !== undefined) generationIdx = toSafeNumber(gen.varint);
    }
  }
  return { timestampMs, trajectoryId, stepIndex, generationIdx };
}

/** Locate the generation index from `steps.metadata` (top-level field 20.3). */
export function findGenerationIdx(metadata: Buffer): number | null {
  return parseStepMetadata(metadata)?.generationIdx ?? null;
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
  trajectoryId: string | null;
  lastStepIndex: number | null;
  requestId: string | null;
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
// Real Antigravity model ids start with a known model family; field names such as
// `trajectory_source` or enum placeholders (`MODEL_PLACEHOLDER_M532`) must never
// be mistaken for models.
const MODEL_FAMILY_RE =
  /^(?:gemini|gemma|claude|gpt|chatgpt|o[1-9]|deepseek|kimi|moonshot|qwen|qwq|glm|chatglm|minimax|abab|grok|llama|mistral|mixtral|codestral|command|ernie|doubao|hunyuan|hy[0-9]|step|seed|nova|sonar|atria|apodex|magpie)/i;

function looksLikeModel(value: string): boolean {
  if (!MODEL_RE.test(value)) return false;
  if (UUID_RE.test(value)) return false;
  if (/^(true|false|null)$/i.test(value)) return false;
  return MODEL_FAMILY_RE.test(value);
}

function printableString(fields: ProtoField[], fieldNo: number): string | null {
  const hit = fields.find((f) => f.field === fieldNo && f.wire === 2 && f.bytes && f.bytes.length > 0);
  if (!hit?.bytes) return null;
  const text = hit.bytes.toString('utf8');
  return /^[\x20-\x7e]+$/.test(text) ? text : null;
}

function isUsageCandidate(fields: ProtoField[]): boolean {
  // limit/config messages carry varint field 8 (max output tokens); real StepUsage
  // only ever has wire-type 2 at field 8 (metadata string).
  if (fields.some((f) => f.field === 8 && f.wire === 0)) return false;
  const has = (tag: number): boolean => fields.some((f) => f.field === tag && f.wire === 0);
  return has(2) && has(3) && (has(4) || has(5) || has(9) || has(10));
}

function pickUsageCandidate(candidates: ProtoField[][]): ProtoField[] | null {
  let best: ProtoField[] | null = null;
  let bestScore = 0;
  for (const candidate of candidates) {
    if (!isUsageCandidate(candidate)) continue;
    const score = usageScore(candidate);
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  return best;
}

/**
 * Locate StepUsage inside `gen_metadata.data`.
 *
 * Real builds nest the generation record in top-level field 1 and the actual
 * usage counters in its field 4 (`top.1.4`). Some rows also carry a step config
 * under top-level field 3 that happens to look like usage counters (input=1018,
 * max_output=200000, ...); scanning the whole tree blindly picked that config and
 * produced absurd costs. Prefer the real path and reject limit messages.
 */
function extractUsageMessage(top: ProtoField[]): ProtoField[] | null {
  const generation = top.find((f) => f.field === 1 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  if (generation?.bytes) {
    const outer = decodeProto(generation.bytes);
    if (outer) {
      const direct = outer.find((f) => f.field === 4 && f.wire === 2 && f.bytes && f.bytes.length > 0);
      if (direct?.bytes) {
        const inner = decodeProto(direct.bytes);
        if (inner && isUsageCandidate(inner)) return inner;
      }
      if (isUsageCandidate(outer)) return outer;
      const nested = pickUsageCandidate(nestedMessages(outer, 3));
      if (nested) return nested;
    }
  }
  // Legacy / test layouts: search the whole message, still rejecting config shapes.
  const legacy = pickUsageCandidate([top, ...nestedMessages(top, 3)]);
  return legacy;
}

function extractModel(top: ProtoField[]): string {
  // Per-step metadata (top-level field 3) carries the exact served variant in
  // field 28; top-level field 19 is the base model; field 2 is the legacy/test shape.
  const step = top.find((f) => f.field === 3 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  if (step?.bytes) {
    const decoded = decodeProto(step.bytes);
    const variant = decoded ? printableString(decoded, 28) : null;
    if (variant && looksLikeModel(variant)) return variant;
  }
  const generation = top.find((f) => f.field === 1 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  if (generation?.bytes) {
    const outer = decodeProto(generation.bytes);
    if (outer) {
      const nested = printableString(outer, 19) ?? printableString(outer, 28);
      if (nested && looksLikeModel(nested)) return nested;
    }
  }
  const direct = printableString(top, 19) ?? printableString(top, 2);
  if (direct && looksLikeModel(direct)) return direct;
  for (const f of top) {
    if (f.field === 4 || f.field === 3 || f.wire !== 2 || !f.bytes || f.bytes.length === 0) continue;
    const text = f.bytes.toString('utf8');
    if (/^[\x20-\x7e]+$/.test(text) && looksLikeModel(text)) return text;
  }
  return '';
}

function extractGenIdentity(top: ProtoField[]): { trajectoryId: string | null; lastStepIndex: number | null; requestId: string | null } {
  let trajectoryId: string | null = null;
  let lastStepIndex: number | null = null;
  let requestId: string | null = null;
  const generation = top.find((f) => f.field === 1 && f.wire === 2 && f.bytes && f.bytes.length > 0);
  const outer = generation?.bytes ? decodeProto(generation.bytes) : null;
  if (!outer) return { trajectoryId, lastStepIndex, requestId };
  for (const entryField of outer) {
    if (entryField.field !== 20 || entryField.wire !== 2 || !entryField.bytes) continue;
    const entry = decodeProto(entryField.bytes);
    if (!entry) continue;
    const keyField = entry.find((f) => f.field === 1 && f.wire === 2 && f.bytes);
    const valField = entry.find((f) => f.field === 2 && f.wire === 2 && f.bytes);
    if (!keyField?.bytes || !valField?.bytes) continue;
    const key = keyField.bytes.toString('utf8');
    const raw = valField.bytes;
    const text = raw.toString('utf8');
    if (key === 'trajectory_id' && /^[\x20-\x7e]+$/.test(text)) trajectoryId = text;
    else if (key === 'request_id' && /^[\x20-\x7e]+$/.test(text)) requestId = text;
    else if (key === 'last_step_index') {
      if (/^\d+$/.test(text)) lastStepIndex = Number(text);
      else if (raw.length > 0 && raw.length <= 6) {
        // Older builds may store the number as raw little-endian/varint bytes.
        let value = 0n;
        for (let i = 0; i < raw.length; i += 1) value |= BigInt(raw[i] as number) << BigInt(7 * i);
        const n = toSafeNumber(value);
        if (Number.isFinite(n)) lastStepIndex = n;
      }
    }
  }
  return { trajectoryId, lastStepIndex, requestId };
}

/** Best-effort extraction of StepUsage, model and identity from `gen_metadata.data`. */
export function decodeGenMetadata(data: Buffer): ProtoGenMetadata {
  const top = decodeProto(data);
  if (!top) return { usage: null, model: '', trajectoryId: null, lastStepIndex: null, requestId: null };
  const best = extractUsageMessage(top);
  let usage: ProtoUsage | null = null;
  if (best) {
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
  return { usage, model: extractModel(top), ...extractGenIdentity(top) };
}
