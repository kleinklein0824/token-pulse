import type { ProviderType, TimeRange, TokenKind } from './constants.js';
import type { BudgetStatusResponse } from './budget.js';

/** Resolved query range returned alongside every read response. Dates are inclusive local dates (YYYY-MM-DD). */
export interface RangeInfo {
  preset: TimeRange;
  from_date: string;
  to_date: string;
  tz_offset_minutes: number;
}

/** Aggregated metrics shared by summary, matrix and overview endpoints. */
export interface Aggregates {
  total_tokens: number;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  /** Sum of total_tokens over events flagged is_unclassified_breakdown. */
  unclassified_tokens: number;
  event_count: number;
  /** Authoritative server-side cost using the current catalog (USD). */
  estimated_cost_usd: number;
  /** Number of events whose model had a priced rate row. */
  priced_event_count: number;
  /** cache_read / (input + cache_read + cache_write); null when the denominator is 0. */
  cache_hit_rate: number | null;
  /** Net USD saved by prompt caching versus paying the input rate for cache-read tokens. */
  cache_savings_usd: number;
  /** input / output; null when output is 0. */
  input_output_ratio: number | null;
}

export interface TrendPoint {
  /** Daily: 'YYYY-MM-DD'; hourly: 'YYYY-MM-DDTHH' in the request timezone offset. */
  key: string;
  total_tokens: number;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  estimated_cost_usd: number;
  event_count: number;
}

/** Query parameters accepted by GET /api/v1/summary. */
export interface SummaryQuery {
  range?: TimeRange;
  /** Required when range=custom: inclusive local dates YYYY-MM-DD. */
  from?: string;
  to?: string;
  /** Timezone offset used for range resolution and hourly buckets; default 0 (UTC). */
  tz_offset_minutes?: number;
  harness?: string;
  model?: string;
  vendor?: string;
  device?: string;
}

export interface SummaryResponse {
  range: RangeInfo;
  totals: Aggregates;
  trend: {
    daily: TrendPoint[];
    hourly: TrendPoint[];
  };
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/matrix/model-vendors. */
export interface ModelVendorsQuery {
  canonical_model: string;
  range?: TimeRange;
  from?: string;
  to?: string;
  tz_offset_minutes?: number;
  harness?: string;
  device?: string;
}

/** One vendor cell of the canonical-model x vendor comparison matrix. */
export interface ModelVendorCell extends Aggregates {
  provider_vendor: string;
  provider_type: ProviderType;
  /** Cell total_tokens / overall total_tokens (0..1). */
  token_share: number;
  /** effective cost in USD per one million tokens; null when total_tokens is 0. */
  effective_cost_per_mtok: number | null;
  /** Harnesses that routed this model through this vendor within the range. */
  harnesses: string[];
}

export interface ModelVendorsResponse {
  canonical_model: string;
  model_family: string | null;
  range: RangeInfo;
  overall: Aggregates;
  vendors: ModelVendorCell[];
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/matrix/model-overview. */
export interface ModelOverviewQuery {
  range?: TimeRange;
  from?: string;
  to?: string;
  tz_offset_minutes?: number;
  harness?: string;
  model?: string;
  vendor?: string;
  device?: string;
}

/** One vendor's share of a single canonical model (breakdown inside ModelOverviewItem). */
export interface ModelVendorBreakdown extends Aggregates {
  provider_vendor: string;
  provider_type: ProviderType;
  /** This vendor's total_tokens / the model's total_tokens (0..1). */
  token_share: number;
  effective_cost_per_mtok: number | null;
  harnesses: string[];
}

/** One canonical model aggregated across every vendor, with its exact vendor breakdown. */
export interface ModelOverviewItem extends Aggregates {
  canonical_model: string;
  model_family: string | null;
  /** This model's total_tokens / overall total_tokens (0..1). */
  token_share: number;
  /** Number of distinct vendors that served this model (equals vendors.length). */
  vendor_count: number;
  vendors: ModelVendorBreakdown[];
}

export interface ModelOverviewResponse {
  range: RangeInfo;
  overall: Aggregates;
  models: ModelOverviewItem[];
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/matrix/vendor-overview. */
export interface VendorOverviewQuery {
  range?: TimeRange;
  from?: string;
  to?: string;
  tz_offset_minutes?: number;
  harness?: string;
  model?: string;
  vendor?: string;
  device?: string;
}

/** One model's share of a single vendor (breakdown inside VendorOverviewItem). */
export interface VendorModelBreakdown extends Aggregates {
  canonical_model: string;
  model_family: string | null;
  /** This model's total_tokens / the vendor's total_tokens (0..1). */
  token_share: number;
  effective_cost_per_mtok: number | null;
  harnesses: string[];
}

/** One vendor aggregated across every model, with its exact model breakdown. */
export interface VendorOverviewItem extends Aggregates {
  provider_vendor: string;
  provider_type: ProviderType;
  /** This vendor's total_tokens / overall total_tokens (0..1). */
  token_share: number;
  /** Number of distinct canonical models served by this vendor (equals models.length). */
  model_count: number;
  models: VendorModelBreakdown[];
}

export interface VendorOverviewResponse {
  range: RangeInfo;
  overall: Aggregates;
  vendors: VendorOverviewItem[];
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/matrix/harness-overview. */
export interface HarnessOverviewQuery {
  range?: TimeRange;
  from?: string;
  to?: string;
  tz_offset_minutes?: number;
  device?: string;
}

export interface HarnessModelUsage {
  canonical_model: string;
  model_family: string;
  total_tokens: number;
  token_share: number;
  estimated_cost_usd: number;
  event_count: number;
}

export interface HarnessVendorUsage {
  provider_vendor: string;
  provider_type: ProviderType;
  total_tokens: number;
  token_share: number;
  estimated_cost_usd: number;
  event_count: number;
}

export interface HarnessOverviewItem extends Aggregates {
  harness_id: string;
  /** harness total_tokens / overall total_tokens (0..1). */
  token_share: number;
  models: HarnessModelUsage[];
  vendors: HarnessVendorUsage[];
}

export interface HarnessOverviewResponse {
  range: RangeInfo;
  overall: Aggregates;
  harnesses: HarnessOverviewItem[];
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/matrix/projects. */
export interface ProjectOverviewQuery {
  range?: TimeRange;
  from?: string;
  to?: string;
  tz_offset_minutes?: number;
  harness?: string;
  model?: string;
  vendor?: string;
  device?: string;
  /** Maximum projects to return (1..100, default 20). */
  limit?: number;
}

/** One anonymized project (salted project_hash) ranked by total tokens. */
export interface ProjectUsageItem extends Aggregates {
  /** Salted SHA-256 of the project / working directory; never a path. */
  project_hash: string;
  /** Anonymous short label derived from the hash, e.g. "PRJ · a3f9c1". */
  short_label: string;
  /** Project total_tokens / overall total_tokens (0..1). */
  token_share: number;
  /** Average total tokens per call/event. */
  avg_tokens_per_call: number;
  /** Distinct session hashes seen for this project (count only). */
  session_count: number;
  /** Average total tokens per distinct session. */
  avg_tokens_per_session: number;
  /** Harness id with the largest token total for this project. */
  primary_harness: string;
  /** Canonical model with the largest token total for this project. */
  primary_model: string;
  /** Provider vendor with the largest token total for this project. */
  primary_vendor: string;
}

export interface ProjectOverviewResponse {
  range: RangeInfo;
  overall: Aggregates;
  projects: ProjectUsageItem[];
  /** Distinct projects in the range before the limit is applied. */
  total_projects: number;
  generated_at: string;
}

/** Query parameters accepted by GET /api/v1/heatmap. */
export interface HeatmapQuery {
  year: number;
  /** Viewer's UTC offset in minutes; shifts date buckets to the viewer's natural days. */
  tz_offset_minutes?: number;
  harness?: string;
  model?: string;
  vendor?: string;
  device?: string;
}

export interface HeatmapDay {
  /** Natural day (YYYY-MM-DD). */
  date: string;
  total_tokens: number;
  estimated_cost_usd: number;
  event_count: number;
}

export interface HeatmapResponse {
  year: number;
  /** Largest daily total_tokens in the year (0 when empty); used for intensity scaling. */
  max_tokens: number;
  days: HeatmapDay[];
}

/** Query parameters accepted by GET /api/v1/heatmap/years. */
export interface HeatmapYearsQuery {
  /** Viewer's UTC offset in minutes (-720..840, default 0 = UTC); selects the current-year boundary. */
  tz_offset_minutes?: number;
}

/** GET /api/v1/heatmap/years response: every year that has usage (in the requested offset) plus the current year, ascending. */
export interface HeatmapYearsResponse {
  years: number[];
}

export interface DeviceInfo {
  device_id: string;
  device_name: string;
  online: boolean;
  last_sync_at: string | null;
  last_heartbeat_at: string | null;
  collector_version: string | null;
  platform: string | null;
  /** Distinct harness ids seen on this device in the last 30 days. */
  harnesses: string[];
  /** Harness ids enabled on the device according to its latest heartbeat (empty when never reported). */
  enabled_harnesses: string[];
  event_count_30d: number;
  created_at: string;
}

export interface DevicesResponse {
  devices: DeviceInfo[];
  online_window_seconds: number;
  generated_at: string;
}

export interface DeviceHeartbeatRequest {
  harnesses: string[];
  /** Optional friendly device name; a non-empty value updates devices.device_name (falls back to the token device_name hint). */
  device_name?: string;
  collector_version?: string;
  platform?: string;
}

export interface DeviceHeartbeatResponse {
  ok: true;
  device_id: string;
  server_time: string;
}

/** Payload of an SSE `usage` event on GET /api/v1/stream/live. */
export interface LiveUsageEvent {
  type: 'usage';
  at: string;
  date: string;
  device_id: string;
  device_name: string;
  inserted: number;
  deduplicated: number;
  harness_ids: string[];
  summary: {
    today_total_tokens: number;
    today_estimated_cost_usd: number;
    today_event_count: number;
  };
}

export interface LiveHeartbeatEvent {
  type: 'heartbeat';
  at: string;
}

export interface LiveBudgetEvent {
  type: 'budget';
  at: string;
  /** Sanitized status for the subscriber's timezone offset (never includes webhook URLs/secrets). */
  status: BudgetStatusResponse;
}

export type LiveStreamEvent = LiveUsageEvent | LiveHeartbeatEvent | LiveBudgetEvent;

/** Admin token management. */
export interface CreateTokenRequest {
  kind: TokenKind;
  label?: string;
  /** Optional friendly name hint stored with the token. It never pre-registers or binds a device: the collector binds its salt-derived device_id on first heartbeat/ingest and adopts this hint as the initial display name. */
  device_name?: string;
}

export interface ApiTokenInfo {
  id: string;
  kind: TokenKind;
  label: string | null;
  device_id: string | null;
  created_at: string;
  revoked_at: string | null;
  last_used_at: string | null;
}

export interface CreateTokenResponse {
  /** Raw token; returned exactly once at creation time. */
  token: string;
  token_info: ApiTokenInfo;
}

export interface TokenListResponse {
  tokens: ApiTokenInfo[];
}

/** Standard error envelope for every non-2xx API response. */
export interface ApiErrorResponse {
  error: {
    code: string;
    message: string;
    details?: unknown;
  };
}
