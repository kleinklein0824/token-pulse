import { buildUsageEvent, inferVendorContext, saltedSha256, UsageEventSchema } from '@token-pulse/shared';
import type { CatalogConfig, UsageEvent, VendorMapEntry } from '@token-pulse/shared';
import type { RawUsageRecord, VendorAttribution } from './adapters/types.js';

/** Exact 23-field UsageEvent whitelist (DESIGN §4.1). Payload JSON keys must equal this set. */
export const USAGE_EVENT_KEYS = [
  'event_id',
  'source_key_hash',
  'device_id',
  'device_name',
  'timestamp_utc',
  'local_date',
  'harness_id',
  'harness_version',
  'session_hash',
  'project_hash',
  'raw_model',
  'canonical_model',
  'model_family',
  'provider_vendor',
  'provider_type',
  'input_tokens',
  'output_tokens',
  'cache_read_tokens',
  'cache_write_tokens',
  'reasoning_tokens',
  'total_tokens',
  'is_unclassified_breakdown',
  'estimated_cost_usd',
  'pricing_matched',
] as const;

export function localOffsetMinutes(now: Date = new Date()): number {
  return -now.getTimezoneOffset();
}

/** Timezone offset (minutes east of UTC) at an event's own timestamp, not the scan time. */
export function offsetMinutesAt(timestampUtc: string | number, fallback: number): number {
  const date = new Date(timestampUtc);
  if (Number.isNaN(date.getTime())) return fallback;
  return -date.getTimezoneOffset();
}

/**
 * Monotonic raw snapshot size used for cross-scan dedupe of the same source_key.
 * Every adapter canonicalizes output as inclusive of reasoning (shared builder
 * sets reasoningIncludedInOutput = true), so reasoning is a subset of output and
 * must not be added on top: the score is the same canonical total the builder
 * produces (sum of classified components, or the reported total when larger).
 * A later streaming snapshot with more usage scores higher while a retry of the
 * same snapshot scores equal and stays a duplicate.
 */
export function rawSnapshotTotal(
  raw: Pick<RawUsageRecord, 'input_tokens' | 'output_tokens' | 'cache_read_tokens' | 'cache_write_tokens' | 'reasoning_tokens' | 'total_tokens'>,
): number {
  const n = (value: unknown): number => (typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.floor(value)) : 0);
  const output = Math.max(n(raw.output_tokens), n(raw.reasoning_tokens));
  const sum = n(raw.input_tokens) + output + n(raw.cache_read_tokens) + n(raw.cache_write_tokens);
  return Math.max(sum, n(raw.total_tokens));
}

/**
 * Normalize a raw project path before hashing: forward slashes, collapsed separators, no trailing
 * slash, lowercase on Windows. The normalized value is only fed to the salted hash, never stored.
 */
export function normalizePathForHash(input: string, platform: NodeJS.Platform = process.platform): string {
  let value = String(input ?? '').trim().replace(/\\/g, '/').replace(/\/{2,}/g, '/');
  if (value.length > 1 && value.endsWith('/')) value = value.replace(/\/+$/, '');
  if (value === '') value = 'unknown';
  return platform === 'win32' ? value.toLowerCase() : value;
}

/** Compute salted hashes for the session / project identifiers (DESIGN §4.4). */
export function hashIdentity(
  salt: string,
  raw: { session_raw?: string; project_raw?: string },
  platform: NodeJS.Platform = process.platform,
): { sessionHash: string; projectHash: string } {
  const sessionRaw = (raw.session_raw ?? '').trim() || 'unknown';
  const projectRaw = normalizePathForHash((raw.project_raw ?? '').trim() || 'unknown', platform);
  return {
    sessionHash: saltedSha256(salt, `session:${sessionRaw}`),
    projectHash: saltedSha256(salt, `project:${projectRaw}`),
  };
}

/** Resolve vendor attribution for a raw record: explicit vendor first, otherwise shared inference. */
export function resolveVendorForRaw(raw: RawUsageRecord, vendorMap: VendorMapEntry[]): VendorAttribution {
  if (raw.vendor) {
    return { provider_vendor: raw.vendor.provider_vendor, provider_type: raw.vendor.provider_type };
  }
  const resolved = inferVendorContext({
    endpointUrl: raw.vendor_base_url,
    providerHint: raw.vendor_hint,
    modelPrefix: raw.model_prefix,
    vendorMap,
  });
  const attribution: VendorAttribution = {
    provider_vendor: resolved.provider_vendor,
    provider_type: resolved.provider_type,
  };
  if (resolved.multiplier !== undefined) attribution.multiplier = resolved.multiplier;
  return attribution;
}

export interface BuildEventOptions {
  salt: string;
  deviceId: string;
  deviceName: string;
  harnessId: string;
  catalog: CatalogConfig;
  vendor: VendorAttribution;
  localOffsetMinutes: number;
  platform?: NodeJS.Platform;
}

/**
 * Convert an adapter RawUsageRecord into a validated 23-field UsageEvent via the shared builder.
 * Raw session / project identifiers are salted-hashed here and never leave this function.
 */
export function buildEventFromRaw(raw: RawUsageRecord, opts: BuildEventOptions): UsageEvent {
  const { sessionHash, projectHash } = hashIdentity(opts.salt, raw, opts.platform ?? process.platform);
  // local_date belongs to the event's local calendar day at the event timestamp; using the
  // scan-time offset misdates events around DST changes or older logs scanned later.
  const eventOffset =
    raw.local_date !== undefined ? opts.localOffsetMinutes : offsetMinutesAt(raw.timestamp_utc, opts.localOffsetMinutes);
  const event = buildUsageEvent({
    deviceId: opts.deviceId,
    deviceName: opts.deviceName,
    harnessId: opts.harnessId,
    harnessVersion: raw.harness_version ?? 'unknown',
    timestamp: raw.timestamp_utc,
    localDate: raw.local_date,
    utcOffsetMinutes: eventOffset,
    sessionHash,
    projectHash,
    rawModel: raw.model_raw,
    sourceKey: raw.source_key,
    tokens: {
      input: raw.input_tokens,
      output: raw.output_tokens,
      cacheRead: raw.cache_read_tokens,
      cacheWrite: raw.cache_write_tokens,
      reasoning: raw.reasoning_tokens,
      unclassified: raw.is_unclassified_breakdown,
      reportedTotal: raw.total_tokens,
    },
    vendor: {
      provider_vendor: opts.vendor.provider_vendor,
      provider_type: opts.vendor.provider_type,
      multiplier: opts.vendor.multiplier,
    },
    catalog: opts.catalog,
  });
  // UsageEventSchema is .strict() with the 23-field whitelist; parse strips nothing and rejects extras.
  return UsageEventSchema.parse(event) as UsageEvent;
}

/** Serialize a UsageEvent through the shared strict schema: exactly the 23 whitelisted keys. */
export function serializeUsageEvent(event: UsageEvent): string {
  const parsed = UsageEventSchema.parse(event) as UsageEvent;
  return JSON.stringify(parsed);
}

/** Field summary used by `scan --dry-run` (never includes raw identifiers or payload content). */
export interface EventDigest {
  event_id: string;
  harness_id: string;
  timestamp_utc: string;
  model_raw: string;
  canonical_model: string;
  provider_vendor: string;
  provider_type: string;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  is_unclassified_breakdown: boolean;
  estimated_cost_usd: number;
  pricing_matched: boolean;
  session_hash: string;
  project_hash: string;
}

export function digestEvent(event: UsageEvent): EventDigest {
  return {
    event_id: event.event_id,
    harness_id: event.harness_id,
    timestamp_utc: event.timestamp_utc,
    model_raw: event.raw_model,
    canonical_model: event.canonical_model,
    provider_vendor: event.provider_vendor,
    provider_type: event.provider_type,
    input_tokens: event.input_tokens,
    output_tokens: event.output_tokens,
    cache_read_tokens: event.cache_read_tokens,
    cache_write_tokens: event.cache_write_tokens,
    reasoning_tokens: event.reasoning_tokens,
    total_tokens: event.total_tokens,
    is_unclassified_breakdown: event.is_unclassified_breakdown,
    estimated_cost_usd: event.estimated_cost_usd,
    pricing_matched: event.pricing_matched,
    session_hash: event.session_hash,
    project_hash: event.project_hash,
  };
}
