import type { CatalogConfig, CostEstimate, ModelPricing, ModelRates, PricingTimeTier, TokenTotals } from './types.js';

const RATE_KEYS = ['input_per_mtok', 'output_per_mtok', 'cache_read_per_mtok', 'cache_write_per_mtok'] as const;

function round6(value: number): number {
  return Math.round((value + Number.EPSILON) * 1_000_000) / 1_000_000;
}

/** Resolved rate row for a canonical model under a given vendor. */
export interface ResolvedRates {
  rates: ModelRates;
  basis: 'vendor_override' | 'model_default';
}

/** Resolved rates plus the time tier that produced them ("default" when no time tier applies). */
export interface ResolvedRatesAt extends ResolvedRates {
  tier_id: string;
}

/** Parse a UTC "HH:MM" (or "24:00") clock value into minutes after midnight. */
export function utcClockMinutes(value: string): number | null {
  const match = /^(\d{1,2}):(\d{2})$/.exec(value);
  if (!match) return null;
  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  if (hours === 24 && minutes === 0) return 1440;
  if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
  return hours * 60 + minutes;
}

/** Whether any window of `tier` matches the given instant (UTC weekday + minute-of-day). */
export function tierMatchesInstant(tier: PricingTimeTier, at: Date): boolean {
  if (!Number.isFinite(at.getTime())) return false;
  const date = at.toISOString().slice(0, 10);
  if (tier.excluded_dates?.includes(date)) return false;
  const isoWeekday = at.getUTCDay() === 0 ? 7 : at.getUTCDay();
  const minute = at.getUTCHours() * 60 + at.getUTCMinutes();
  for (const window of tier.windows) {
    if (!window.days.includes(isoWeekday)) continue;
    const start = utcClockMinutes(window.start_utc);
    const end = utcClockMinutes(window.end_utc);
    if (start === null || end === null) continue;
    if (minute >= start && minute < end) return true;
  }
  return false;
}

/** Id of the first matching time tier for `at`, or "default" when none matches. */
export function activePricingTier(entry: ModelPricing, at: string | Date): string {
  const tiers = entry.time_tiers;
  if (!tiers || tiers.length === 0) return 'default';
  const date = at instanceof Date ? at : new Date(at);
  if (!Number.isFinite(date.getTime())) return 'default';
  for (const tier of tiers) {
    if (tierMatchesInstant(tier, date)) return tier.id;
  }
  return 'default';
}

/**
 * Resolve rates for an explicit time tier id. Vendor overrides always win and are flat
 * (no time tiers); an unknown tier id falls back to the model default row.
 */
export function resolveRatesForTier(
  catalog: CatalogConfig,
  canonicalModel: string,
  vendor: string | null | undefined,
  tierId?: string | null,
): ResolvedRates | null {
  const entry = catalog.pricing[canonicalModel];
  if (!entry || !entry.default) return null;
  if (vendor && entry.vendors) {
    const override = entry.vendors[vendor];
    if (override) return { rates: override, basis: 'vendor_override' };
  }
  if (tierId && tierId !== 'default' && entry.time_tiers) {
    const tier = entry.time_tiers.find((candidate) => candidate.id === tierId);
    if (tier) return { rates: tier.rates, basis: 'model_default' };
  }
  return { rates: entry.default, basis: 'model_default' };
}

/**
 * Resolve rates for a usage event at a given instant: vendor override first, then the first matching
 * time tier, then the model default row. Returns null when the model has no pricing.
 */
export function resolveRatesAt(
  catalog: CatalogConfig,
  canonicalModel: string,
  vendor: string | null | undefined,
  at: string | Date,
): ResolvedRatesAt | null {
  const entry = catalog.pricing[canonicalModel];
  if (!entry || !entry.default) return null;
  if (vendor && entry.vendors) {
    const override = entry.vendors[vendor];
    if (override) return { rates: override, basis: 'vendor_override', tier_id: 'default' };
  }
  const tierId = activePricingTier(entry, at);
  const resolved = resolveRatesForTier(catalog, canonicalModel, vendor, tierId);
  if (!resolved) return null;
  return { ...resolved, tier_id: tierId === 'default' ? 'default' : tierId };
}

/**
 * Resolve pricing rates for `(canonicalModel, vendor)` from the catalog:
 * vendor-specific override first, then the model's default row; null when the model has no pricing.
 */
export function resolveRates(
  catalog: CatalogConfig,
  canonicalModel: string,
  vendor?: string | null,
): ResolvedRates | null {
  const entry = catalog.pricing[canonicalModel];
  if (!entry || !entry.default) return null;
  if (vendor && entry.vendors) {
    const override = entry.vendors[vendor];
    if (override) return { rates: override, basis: 'vendor_override' };
  }
  return { rates: entry.default, basis: 'model_default' };
}

/** Format a rates row for diagnostics / display. */
export function describeRates(rates: ModelRates): string {
  return RATE_KEYS.map((key) => `${key}=${rates[key]}`).join(', ');
}

/**
 * Cost formula (USD):
 *   (input*input_rate + output*output_rate + cache_read*cache_read_rate + cache_write*cache_write_rate) / 1e6 * multiplier
 * `reasoning_tokens` is already included in `output_tokens` and is never billed twice.
 * Result is rounded to 6 decimal places.
 */
export function calculateTokenCost(rates: ModelRates, tokens: TokenTotals, multiplier = 1): number {
  const safeMultiplier = Number.isFinite(multiplier) && multiplier > 0 ? multiplier : 1;
  const usd =
    (tokens.input_tokens * rates.input_per_mtok +
      tokens.output_tokens * rates.output_per_mtok +
      tokens.cache_read_tokens * rates.cache_read_per_mtok +
      tokens.cache_write_tokens * rates.cache_write_per_mtok) /
    1_000_000;
  return round6(Math.max(0, usd * safeMultiplier));
}

/**
 * Estimate the cost of one token breakdown using the catalog.
 * - Unmatched canonical model → { estimated_cost_usd: 0, pricing_matched: false, pricing_basis: 'unmatched' }.
 * - Unclassified breakdown → `total_tokens` priced at the input rate (documented approximation; basis
 *   'unclassified_approx'); `pricing_basis` then reflects the approximation, and matched is true when the model is priced.
 * - `options.multiplier` applies a collector-side vendor-map multiplier.
 */
export function estimateUsageCost(
  catalog: CatalogConfig,
  canonicalModel: string,
  vendor: string | null | undefined,
  tokens: TokenTotals,
  options: { multiplier?: number; at?: string | Date; tierId?: string } = {},
): CostEstimate {
  let resolved: ResolvedRates | null;
  if (options.tierId !== undefined) {
    resolved = resolveRatesForTier(catalog, canonicalModel, vendor, options.tierId);
  } else if (options.at !== undefined) {
    resolved = resolveRatesAt(catalog, canonicalModel, vendor, options.at);
  } else {
    resolved = resolveRates(catalog, canonicalModel, vendor);
  }
  if (!resolved) {
    return { estimated_cost_usd: 0, pricing_matched: false, pricing_basis: 'unmatched' };
  }
  const multiplier = options.multiplier;
  if (tokens.is_unclassified_breakdown) {
    const approxTokens: TokenTotals = {
      input_tokens: tokens.total_tokens,
      output_tokens: 0,
      cache_read_tokens: 0,
      cache_write_tokens: 0,
      reasoning_tokens: 0,
      total_tokens: tokens.total_tokens,
      is_unclassified_breakdown: false,
    };
    return {
      estimated_cost_usd: calculateTokenCost(resolved.rates, approxTokens, multiplier),
      pricing_matched: true,
      pricing_basis: 'unclassified_approx',
    };
  }
  return {
    estimated_cost_usd: calculateTokenCost(resolved.rates, tokens, multiplier),
    pricing_matched: true,
    pricing_basis: resolved.basis,
  };
}

/** Authoritative per-million-token cost derived from a cost estimate and token total (used by matrix APIs). */
export function effectiveCostPerMillion(costUsd: number, totalTokens: number): number | null {
  if (!Number.isFinite(costUsd) || !Number.isFinite(totalTokens) || totalTokens <= 0) return null;
  return round6((costUsd / totalTokens) * 1_000_000);
}

/** Cache hit rate = cache_read / (input + cache_read + cache_write); null when denominator is 0. */
export function cacheHitRate(input: number, cacheRead: number, cacheWrite: number): number | null {
  const denominator = input + cacheRead + cacheWrite;
  if (denominator <= 0) return null;
  return cacheRead / denominator;
}

/** Minimal rate shape needed to audit cache savings; cache_read rate may be absent on custom rows. */
export interface CacheSavingsRates {
  input_per_mtok?: number | null;
  cache_read_per_mtok?: number | null;
}

/**
 * Net USD saved by prompt caching for `cacheReadTokens` read tokens:
 *   max(0, cache_read_tokens * (input_rate - cache_read_rate) / 1_000_000)
 * Returns 0 when no rate row matched (rates null/undefined), when `cache_read_per_mtok` is
 * missing or non-finite, or when the cache-read rate is not cheaper than the input rate.
 * Result is rounded to 6 decimal places.
 */
export function cacheSavingsUsd(rates: CacheSavingsRates | null | undefined, cacheReadTokens: number): number {
  if (!rates) return 0;
  const inputRate = rates.input_per_mtok;
  const cacheReadRate = rates.cache_read_per_mtok;
  if (typeof inputRate !== 'number' || typeof cacheReadRate !== 'number') return 0;
  if (!Number.isFinite(inputRate) || !Number.isFinite(cacheReadRate)) return 0;
  if (!Number.isFinite(cacheReadTokens) || cacheReadTokens <= 0) return 0;
  const delta = inputRate - cacheReadRate;
  if (delta <= 0) return 0;
  return round6(Math.max(0, (cacheReadTokens * delta) / 1_000_000));
}

/** Input/output ratio = input / output; null when output is 0. */
export function inputOutputRatio(input: number, output: number): number | null {
  if (output <= 0) return null;
  return input / output;
}
