import { describe, expect, it } from 'vitest';
import {
  DEFAULT_CATALOG,
  DEFAULT_PRICING,
  cacheHitRate,
  calculateTokenCost,
  effectiveCostPerMillion,
  estimateUsageCost,
  inputOutputRatio,
  normalizeTokenCounts,
  resolveRates,
  validateCatalogConfig,
} from '../src/index';
import type { CatalogConfig, TokenTotals } from '../src/index';

const tokens: TokenTotals = {
  input_tokens: 12400,
  output_tokens: 1850,
  cache_read_tokens: 9600,
  cache_write_tokens: 1200,
  reasoning_tokens: 0,
  total_tokens: 25050,
  is_unclassified_breakdown: false,
};

describe('pricing resolution', () => {
  it('uses the model default row and supports vendor overrides', () => {
    const base = resolveRates(DEFAULT_CATALOG, 'claude-sonnet-4', 'openrouter');
    expect(base?.basis).toBe('model_default');
    expect(base?.rates.input_per_mtok).toBe(3);

    const custom: CatalogConfig = structuredClone(DEFAULT_CATALOG);
    custom.pricing['claude-sonnet-4']!.vendors = {
      openrouter: { input_per_mtok: 3.3, output_per_mtok: 16.5, cache_read_per_mtok: 0.33, cache_write_per_mtok: 4.125 },
    };
    const override = resolveRates(custom, 'claude-sonnet-4', 'openrouter');
    expect(override?.basis).toBe('vendor_override');
    expect(override?.rates.input_per_mtok).toBe(3.3);
    expect(resolveRates(custom, 'claude-sonnet-4', 'anthropic')?.basis).toBe('model_default');
    expect(resolveRates(custom, 'no-such-model', 'anthropic')).toBeNull();
  });
});

describe('cost calculation', () => {
  it('applies the 4-component formula and rounds to 6 decimals', () => {
    const rates = DEFAULT_PRICING['claude-sonnet-4']!.default;
    // 12400*3 + 1850*15 + 9600*0.3 + 1200*3.75 = 72330 → /1e6
    expect(calculateTokenCost(rates, tokens)).toBe(0.07233);
    expect(estimateUsageCost(DEFAULT_CATALOG, 'claude-sonnet-4', 'anthropic', tokens)).toEqual({
      estimated_cost_usd: 0.07233,
      pricing_matched: true,
      pricing_basis: 'model_default',
    });
  });

  it('applies a collector-side multiplier', () => {
    const r = estimateUsageCost(DEFAULT_CATALOG, 'claude-sonnet-4', 'relay-a', tokens, { multiplier: 1.2 });
    expect(r.estimated_cost_usd).toBe(0.086796);
    expect(r.pricing_matched).toBe(true);
  });

  it('unmatched models cost 0 and pricing_matched=false', () => {
    expect(estimateUsageCost(DEFAULT_CATALOG, 'mimo-v2.5-free', 'unknown', tokens)).toEqual({
      estimated_cost_usd: 0,
      pricing_matched: false,
      pricing_basis: 'unmatched',
    });
  });

  it('unclassified events are approximated at the input rate on total_tokens', () => {
    const unclassified = normalizeTokenCounts({ unclassified: true, reportedTotal: 1_000_000 });
    const r = estimateUsageCost(DEFAULT_CATALOG, 'claude-sonnet-4', 'anthropic', unclassified);
    expect(r.estimated_cost_usd).toBe(3);
    expect(r.pricing_matched).toBe(true);
    expect(r.pricing_basis).toBe('unclassified_approx');
  });

  it('vendor-specific override is used by estimateUsageCost', () => {
    const custom: CatalogConfig = structuredClone(DEFAULT_CATALOG);
    custom.pricing['gpt-4o']!.vendors = { openrouter: { input_per_mtok: 5, output_per_mtok: 20, cache_read_per_mtok: 2.5, cache_write_per_mtok: 5 } };
    const t = normalizeTokenCounts({ input: 1_000_000, output: 0 });
    expect(estimateUsageCost(custom, 'gpt-4o', 'openrouter', t)).toEqual({
      estimated_cost_usd: 5,
      pricing_matched: true,
      pricing_basis: 'vendor_override',
    });
    expect(estimateUsageCost(custom, 'gpt-4o', 'openai', t).estimated_cost_usd).toBe(2.5);
  });
});

describe('derived metrics', () => {
  it('effectiveCostPerMillion', () => {
    expect(effectiveCostPerMillion(0.07233, 25050)).toBe(2.887425);
    expect(effectiveCostPerMillion(1, 0)).toBeNull();
  });

  it('cacheHitRate = cache_read / (input + cache_read + cache_write)', () => {
    expect(cacheHitRate(12400, 9600, 1200)).toBeCloseTo(9600 / 23200, 12);
    expect(cacheHitRate(0, 0, 0)).toBeNull();
  });

  it('inputOutputRatio = input / output', () => {
    expect(inputOutputRatio(12400, 1850)).toBeCloseTo(12400 / 1850, 12);
    expect(inputOutputRatio(12400, 0)).toBeNull();
  });
});

describe('catalog validation', () => {
  it('DEFAULT_CATALOG is valid', () => {
    expect(validateCatalogConfig(DEFAULT_CATALOG)).toEqual({ ok: true, errors: [] });
  });

  it('reports invalid rates, regexes and duplicate rules', () => {
    const bad: CatalogConfig = structuredClone(DEFAULT_CATALOG);
    bad.pricing['claude-sonnet-4']!.default.input_per_mtok = -1;
    bad.normalization.rules.push({
      id: 'broken',
      priority: 999,
      pattern: '([',
      canonical_model: 'broken',
      model_family: 'broken',
    });
    const result = validateCatalogConfig(bad);
    expect(result.ok).toBe(false);
    expect(result.errors.some((e) => e.includes('input_per_mtok'))).toBe(true);
    expect(result.errors.some((e) => e.includes('invalid regex'))).toBe(true);
  });
});
