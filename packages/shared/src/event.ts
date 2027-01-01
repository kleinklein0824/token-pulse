import type { ProviderType } from './constants.js';
import type { CatalogConfig, UsageEvent, VendorMapEntry } from './types.js';
import type { TokenCountInput } from './usage.js';
import { DEFAULT_CATALOG } from './catalog.js';
import { computeEventId, computeSourceKeyHash } from './ids.js';
import { normalizeModel } from './normalize.js';
import { estimateUsageCost } from './pricing.js';
import { normalizeTokenCounts } from './usage.js';
import { extractModelPrefix, inferVendorContext } from './vendors.js';

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export interface BuildUsageEventInput {
  deviceId: string;
  deviceName: string;
  harnessId: string;
  harnessVersion?: string;
  /** UTC instant: ISO string, epoch milliseconds or Date. */
  timestamp: string | number | Date;
  /** Natural day in the collector's timezone (YYYY-MM-DD). Derived from timestamp + utcOffsetMinutes when omitted. */
  localDate?: string;
  /** Collector timezone offset in minutes east of UTC (e.g. +480 for UTC+8); default 0. */
  utcOffsetMinutes?: number;
  sessionHash: string;
  projectHash: string;
  rawModel: string;
  /** Adapter-provided stable identity of the metered request/record (used for event_id). */
  sourceKey: string;
  tokens: TokenCountInput;
  /** Pre-resolved vendor attribution; when omitted, vendor inference inputs below are used. */
  vendor?: { provider_vendor: string; provider_type: ProviderType; multiplier?: number };
  endpointUrl?: string | null;
  providerHint?: string | null;
  modelPrefix?: string | null;
  vendorMap?: VendorMapEntry[] | null;
  /** Pre-resolved canonical model; otherwise normalized with the catalog. */
  canonicalModel?: { canonical_model: string; model_family: string };
  catalog?: CatalogConfig;
}

function toDate(timestamp: string | number | Date): Date {
  const date = timestamp instanceof Date ? timestamp : new Date(timestamp);
  if (Number.isNaN(date.getTime())) throw new Error(`Invalid timestamp: ${String(timestamp)}`);
  return date;
}

function deriveLocalDate(date: Date, utcOffsetMinutes: number): string {
  const shifted = new Date(date.getTime() + utcOffsetMinutes * 60_000);
  return shifted.toISOString().slice(0, 10);
}

function requireNonEmpty(value: string, label: string): string {
  if (typeof value !== 'string' || !value.trim()) throw new Error(`${label} is required`);
  return value.trim();
}

/**
 * Assemble a canonical UsageEvent from adapter output:
 * - normalizes token counters (`normalizeTokenCounts`),
 * - resolves canonical model / family from the catalog,
 * - resolves vendor attribution (provided or inferred from non-sensitive hints),
 * - computes `event_id = sha256(device_id:harness_id:source_key)`,
 * - computes the collector-side reference cost.
 * Throws on invalid timestamp or missing required identifiers.
 */
export function buildUsageEvent(input: BuildUsageEventInput): UsageEvent {
  const deviceId = requireNonEmpty(input.deviceId, 'deviceId');
  const harnessId = requireNonEmpty(input.harnessId, 'harnessId');
  const sourceKey = requireNonEmpty(input.sourceKey, 'sourceKey');
  const deviceName = requireNonEmpty(input.deviceName, 'deviceName').slice(0, 128);
  const date = toDate(input.timestamp);
  const timestampUtc = date.toISOString();
  const utcOffsetMinutes = Number.isFinite(input.utcOffsetMinutes) ? (input.utcOffsetMinutes as number) : 0;
  const localDate = input.localDate ?? deriveLocalDate(date, utcOffsetMinutes);
  if (!DATE_RE.test(localDate)) throw new Error(`Invalid localDate: ${localDate}`);
  const catalog = input.catalog ?? DEFAULT_CATALOG;
  const tokens = normalizeTokenCounts(input.tokens);
  const rawModel = (input.rawModel ?? '').trim().slice(0, 200) || 'unknown';
  const model = input.canonicalModel ?? normalizeModel(rawModel, catalog.normalization);
  const suppliedPrefix = typeof input.modelPrefix === 'string' ? input.modelPrefix.trim() : '';
  // Only a routing separator in the raw model is evidence of an upstream channel prefix; a bare
  // unknown model name must not turn an otherwise unknown vendor into relay-custom.
  const derivedPrefix = /[/~]/.test(rawModel) ? extractModelPrefix(rawModel) : '';
  const modelPrefix = suppliedPrefix || derivedPrefix || null;
  const vendor =
    input.vendor ??
    inferVendorContext({
      endpointUrl: input.endpointUrl,
      providerHint: input.providerHint,
      modelPrefix,
      vendorMap: input.vendorMap,
    });
  const cost = estimateUsageCost(catalog, model.canonical_model, vendor.provider_vendor, tokens, {
    multiplier: vendor.multiplier,
    at: date,
  });
  return {
    event_id: computeEventId(deviceId, harnessId, sourceKey),
    source_key_hash: computeSourceKeyHash(sourceKey),
    device_id: deviceId,
    device_name: deviceName,
    timestamp_utc: timestampUtc,
    local_date: localDate,
    harness_id: harnessId,
    harness_version: (input.harnessVersion ?? 'unknown').trim().slice(0, 64) || 'unknown',
    session_hash: requireNonEmpty(input.sessionHash, 'sessionHash'),
    project_hash: requireNonEmpty(input.projectHash, 'projectHash'),
    raw_model: rawModel,
    canonical_model: model.canonical_model,
    model_family: model.model_family,
    provider_vendor: vendor.provider_vendor,
    provider_type: vendor.provider_type,
    input_tokens: tokens.input_tokens,
    output_tokens: tokens.output_tokens,
    cache_read_tokens: tokens.cache_read_tokens,
    cache_write_tokens: tokens.cache_write_tokens,
    reasoning_tokens: tokens.reasoning_tokens,
    total_tokens: tokens.total_tokens,
    is_unclassified_breakdown: tokens.is_unclassified_breakdown,
    estimated_cost_usd: cost.estimated_cost_usd,
    pricing_matched: cost.pricing_matched,
  };
}
