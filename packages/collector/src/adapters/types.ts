import type { ProviderType, VendorMapEntry } from '@token-pulse/shared';

/** How an adapter's candidate file is read. */
export type AdapterFileKind = 'jsonl' | 'zstd' | 'sqlite';

export interface DetectedFile {
  /** Absolute path (never persisted raw; the state DB stores sha256(harness|path)). */
  path: string;
  kind: AdapterFileKind;
  size: number;
  mtimeMs: number;
  inode: string;
}

export interface DetectContext {
  harnessId: string;
  baseAdapter: string;
  /** Custom scan_paths bound to this harness (custom_harnesses[].scan_paths). */
  scanPaths: string[];
  /** Per-harness override from config.scan_roots[harnessId | baseAdapter]. */
  scanRoot: string | undefined;
  homeDir: string;
  env: NodeJS.ProcessEnv;
  platform: NodeJS.Platform;
  /** Current time in ms (injectable for tests). */
  nowMs: number;
}

export interface DetectResult {
  status: 'available' | 'not_found' | 'degraded' | 'error';
  files: DetectedFile[];
  roots: string[];
  warnings: string[];
  message?: string;
}

export interface FileCursor {
  file_key: string;
  harness_id: string;
  file_size: number;
  mtime_ms: number;
  inode: string;
  parser_version: number;
  byte_offset: number;
  line_offset: number;
  hot_on_last_scan: number;
  last_scan_at: string;
}

/**
 * Adapter-layer intermediate record. Contains only metering fields and
 * non-sensitive routing hints (provider hint / base URL / alias prefix).
 * Raw session / project identifiers are hashed by the shared pipeline and never persisted.
 */
export interface RawUsageRecord {
  source_key: string;
  /** ISO-8601 UTC string, epoch milliseconds, or any Date-parseable timestamp. */
  timestamp_utc: string | number;
  local_date?: string;
  model_raw: string;
  harness_version?: string;
  session_raw?: string;
  project_raw?: string;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens?: number;
  is_unclassified_breakdown: boolean;
  vendor_hint?: string;
  vendor_base_url?: string;
  model_prefix?: string;
  vendor?: { provider_vendor: string; provider_type: ProviderType };
}

export interface VendorAttribution {
  provider_vendor: string;
  provider_type: ProviderType;
  multiplier?: number;
}

export interface VendorInferContext {
  vendorMap: VendorMapEntry[];
}

/** Small key/value accessor backed by collector-state.sqlite `kv` (read-only during a scan). */
export interface KvReader {
  get(key: string): string | null;
}

export interface ScanContext {
  harnessId: string;
  baseAdapter: string;
  /** sha256(harness_id + '|' + absolute path); safe to use as a kv key suffix. */
  fileKey: string;
  file: DetectedFile;
  /** Effective cursor (engine already reset offsets on truncation / rotation / parser change). */
  cursor: FileCursor | null;
  homeDir: string;
  env: NodeJS.ProcessEnv;
  platform: NodeJS.Platform;
  kv: KvReader;
  nowMs: number;
  scanStartMs: number;
  vendorMap: VendorMapEntry[];
  initialLookbackDays: { opencode: number; minimax: number };
}

export interface ScanResult {
  records: RawUsageRecord[];
  nextByteOffset?: number;
  nextLineOffset?: number;
  warnings?: string[];
  parseErrors?: number;
  skippedLines?: number;
  /** Degraded adapter state (e.g. antigravity protobuf schema mismatch). */
  degraded?: boolean;
  /** kv updates that must be committed atomically with the outbox + cursor. */
  kvUpdates?: Record<string, string>;
}

/**
 * Unified adapter interface (DESIGN §10.3).
 */
export interface HarnessCollector {
  /** harness_id this adapter is bound to (built-in or custom). */
  readonly id: string;
  /** built-in adapter implementation name. */
  readonly baseAdapter: string;
  readonly displayName: string;
  readonly parserVersion: number;
  detect(ctx: DetectContext): Promise<DetectResult>;
  scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult>;
  inferVendorContext(raw: RawUsageRecord, ctx: VendorInferContext): Promise<VendorAttribution>;
}

export interface AdapterBinding {
  id: string;
  displayName: string;
  scanPaths?: string[];
}

/** Base adapters that can be bound via `harness add <id> --adapter <base>`. */
export const BUILTIN_ADAPTERS = [
  'claude-code',
  'codex',
  'deepseek-harness',
  'opencode',
  'kimi-code',
  'minimax',
  'antigravity',
  'gemini-cli',
  'cline',
  'roo-code',
  'qwen-code',
  'generic-hook',
] as const;
export type BuiltinAdapterName = (typeof BUILTIN_ADAPTERS)[number];

export function isBuiltinAdapterName(value: string): value is BuiltinAdapterName {
  return (BUILTIN_ADAPTERS as readonly string[]).includes(value);
}
