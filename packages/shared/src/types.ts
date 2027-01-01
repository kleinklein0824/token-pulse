import type { HarnessId, ProviderType } from './constants.js';

/**
 * Canonical metering event (the single unit of truth exchanged between collector and server).
 *
 * Invariants:
 * - When `is_unclassified_breakdown === false`:
 *     total_tokens === input_tokens + output_tokens + cache_read_tokens + cache_write_tokens
 *   `reasoning_tokens` is informational and always a subset of `output_tokens` (never billed twice).
 * - When `is_unclassified_breakdown === true` the harness omitted part of the breakdown; `total_tokens`
 *   preserves its reported grand total and may exceed the sum of the (partial) component fields.
 * - `input_tokens` never includes cache_read / cache_write tokens.
 * - No prompt, response, code, absolute path, email, API key, OAuth token or cookie is ever present here.
 */
export interface UsageEvent {
  /** sha256(device_id + ':' + harness_id + ':' + source_key), lowercase hex. */
  event_id: string;
  /** sha256(source_key), lowercase hex. Device-independent logical identity used for server dedupe. */
  source_key_hash?: string;
  /** Per-install salted hash of the device UUID. */
  device_id: string;
  /** Human-friendly device alias chosen by the user (e.g. "Workstation-Win"). */
  device_name: string;
  /** UTC instant, ISO-8601 with trailing Z (e.g. "2026-12-31T08:00:00.000Z"). */
  timestamp_utc: string;
  /** Natural day in the collector's local timezone, YYYY-MM-DD. */
  local_date: string;
  harness_id: HarnessId;
  harness_version: string;
  /** Salted SHA-256 of the harness session identifier. */
  session_hash: string;
  /** Salted SHA-256 of the project / working-directory identifier. */
  project_hash: string;
  /** Model identifier exactly as reported by the harness (truncated, never a secret). */
  raw_model: string;
  /** Normalized canonical model name (e.g. "claude-sonnet-4"). */
  canonical_model: string;
  /** Model family (e.g. "claude-4"). */
  model_family: string;
  /** Normalized vendor alias (e.g. "anthropic", "openrouter", "relay-custom"). */
  provider_vendor: string;
  provider_type: ProviderType;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  is_unclassified_breakdown: boolean;
  /** Collector-side reference estimate in USD (server recomputes authoritatively from its catalog). */
  estimated_cost_usd: number;
  pricing_matched: boolean;
}

/** Token counters normalized to the canonical invariants. */
export interface TokenTotals {
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  is_unclassified_breakdown: boolean;
}

/** USD price per one million tokens. */
export interface ModelRates {
  input_per_mtok: number;
  output_per_mtok: number;
  cache_read_per_mtok: number;
  cache_write_per_mtok: number;
}

/**
 * A weekly UTC window inside a time tier. `days` uses ISO weekday numbers (1 = Monday … 7 = Sunday).
 * `start_utc` is inclusive and `end_utc` is exclusive; both are "HH:MM" in UTC ("24:00" allowed as an end).
 */
export interface PricingTimeWindow {
  days: number[];
  start_utc: string;
  end_utc: string;
}

/**
 * Time-of-day rate tier for a canonical model, e.g. DeepSeek peak vs off-peak rates.
 * Tiers are evaluated in order; the first tier with a matching window applies, `ModelPricing.default`
 * applies otherwise. `excluded_dates` lists UTC calendar dates (YYYY-MM-DD, e.g. public holidays)
 * on which none of the tier windows match.
 */
export interface PricingTimeTier {
  id: string;
  windows: PricingTimeWindow[];
  excluded_dates?: string[];
  rates: ModelRates;
}

/** Default rates for a canonical model plus optional per-vendor overrides and time-of-day tiers. */
export interface ModelPricing {
  default: ModelRates;
  vendors?: Record<string, ModelRates>;
  time_tiers?: PricingTimeTier[];
}

/** Exact-alias entry for model normalization. Key is the cleaned raw model name. */
export interface NormalizationAlias {
  canonical_model: string;
  model_family: string;
}

/** Regex rule evaluated (after cleaning) in ascending priority order. First match wins. */
export interface NormalizationRule {
  id: string;
  pattern: string;
  flags?: string;
  canonical_model: string;
  model_family: string;
  priority: number;
  enabled?: boolean;
  notes?: string;
}

/** Hot-updatable model normalization configuration. */
export interface NormalizationConfig {
  exact: Record<string, NormalizationAlias>;
  rules: NormalizationRule[];
}

/** Hot-updatable catalog shared by collector and server. */
export interface CatalogConfig {
  version: number;
  updated_at: string;
  normalization: NormalizationConfig;
  pricing: Record<string, ModelPricing>;
}

/** Body of PUT /api/v1/config/catalog (server assigns version / updated_at). */
export interface CatalogUpdateRequest {
  normalization: NormalizationConfig;
  pricing: Record<string, ModelPricing>;
}

/** Body of POST /api/v1/ingest/batch. */
export interface IngestBatchRequest {
  schema_version?: number;
  batch_id?: string;
  events: UsageEvent[];
}

export interface IngestRejectedEvent {
  index: number;
  code: string;
  message: string;
}

/** Response of POST /api/v1/ingest/batch. */
export interface IngestBatchResponse {
  inserted: number;
  deduplicated: number;
  rejected: IngestRejectedEvent[];
  /** Events that already existed with a smaller usage snapshot and were upgraded (e.g. Claude Code content-block rows carrying partial output_tokens). Present only when > 0. */
  corrected?: number;
}

/** Local vendor-map entry (stored in collector config only, never uploaded). */
export interface VendorMapEntry {
  /** Hostname (optionally with port) of a custom relay / aggregator endpoint. */
  host?: string;
  /** Provider hint / model-alias prefix (e.g. "magpie"). */
  alias?: string;
  /** Friendly vendor name shown in dashboards (e.g. "relay-a"). */
  vendor: string;
  provider_type: ProviderType;
  /** Optional cost multiplier applied to the collector-side reference estimate. */
  multiplier?: number;
}

/** Resolved vendor attribution for one event. Never carries raw URLs or credentials. */
export interface VendorContext {
  provider_vendor: string;
  provider_type: ProviderType;
}

/** Result of pricing a token breakdown. */
export interface CostEstimate {
  estimated_cost_usd: number;
  pricing_matched: boolean;
  /** Which rate row was used, if any. */
  pricing_basis: 'vendor_override' | 'model_default' | 'unclassified_approx' | 'unmatched';
}
