import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  HarnessCollector,
  RawUsageRecord,
  ScanContext,
  ScanResult,
  VendorAttribution,
  VendorInferContext,
} from './types.js';
import { resolveVendorForRaw } from '../pipeline.js';

/** Shared adapter base: vendor inference delegates to the shared vendor resolver. */
export abstract class BaseAdapter implements HarnessCollector {
  readonly id: string;
  readonly displayName: string;
  abstract readonly baseAdapter: string;
  abstract readonly parserVersion: number;

  constructor(binding: AdapterBinding) {
    this.id = binding.id;
    this.displayName = binding.displayName;
  }

  abstract detect(ctx: DetectContext): Promise<DetectResult>;
  abstract scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult>;

  async inferVendorContext(raw: RawUsageRecord, ctx: VendorInferContext): Promise<VendorAttribution> {
    return resolveVendorForRaw(raw, ctx.vendorMap);
  }
}

/** Start offset for a JSONL scan; resets to 0 if the file shrank (truncation / rotation). */
export function jsonlStart(cursor: FileCursor | null, ctx: ScanContext): { startOffset: number; startLine: number } {
  let startOffset = cursor?.byte_offset ?? 0;
  if (ctx.file.size < startOffset) startOffset = 0;
  const startLine = startOffset === 0 ? 0 : (cursor?.line_offset ?? 0);
  return { startOffset, startLine };
}

/** Normalize an untrusted timestamp (ISO string or epoch ms) to ISO-8601 UTC; null when invalid. */
export function toIsoTimestamp(value: unknown): string | null {
  if (typeof value === 'number' && Number.isFinite(value) && value > 0) {
    const d = new Date(value);
    return Number.isNaN(d.getTime()) ? null : d.toISOString();
  }
  if (typeof value === 'string' && value.trim() !== '') {
    const d = new Date(value.trim());
    return Number.isNaN(d.getTime()) ? null : d.toISOString();
  }
  return null;
}

/** Safe JSON object field access on untrusted parsed JSON. */
export function asRecord(value: unknown): Record<string, unknown> | undefined {
  return typeof value === 'object' && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined;
}

/** Stable JSON stringify (sorted object keys) for hashing untrusted objects. */
export function stableStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value) ?? 'null';
  if (Array.isArray(value)) return `[${value.map((v) => stableStringify(v)).join(',')}]`;
  const obj = value as Record<string, unknown>;
  const keys = Object.keys(obj).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${stableStringify(obj[k])}`).join(',')}}`;
}

export function uniqueRecords(records: RawUsageRecord[]): RawUsageRecord[] {
  const seen = new Set<string>();
  const out: RawUsageRecord[] = [];
  for (const record of records) {
    if (seen.has(record.source_key)) continue;
    seen.add(record.source_key);
    out.push(record);
  }
  return out;
}
