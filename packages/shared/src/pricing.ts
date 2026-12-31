import type { CatalogConfig, CostEstimate, ModelRates, TokenTotals } from './types.js';

const RATE_KEYS = ['input_per_mtok', 'output_per_mtok', 'cache_read_per_mtok', 'cache_write_per_mtok'] as const;

function round6(value: number): number {
  return Math.round((value + Number.EPSILON) * 1_000_000) / 1_000_000;
}

/** Resolved rate row for a canonical model under a given vendor. */
export interface ResolvedRates {
  rates: ModelRates;
  basis: 'vendor_override' | 'model_default';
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
  options: { multiplier?: number } = {},
): CostEstimate {
  const resolved = resolveRates(catalog, canonicalModel, vendor);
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

/** Input/output ratio = input / output; null when output is 0. */
export function inputOutputRatio(input: number, output: number): number | null {
  if (output <= 0) return null;
  return input / output;
}
