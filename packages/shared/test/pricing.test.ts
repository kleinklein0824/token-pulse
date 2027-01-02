import { describe, expect, it } from 'vitest';
import {
  DEFAULT_CATALOG,
  DEFAULT_PRICING,
  cacheHitRate,
  cacheSavingsUsd,
  calculateTokenCost,
  effectiveCostPerMillion,
  estimateUsageCost,
  inputOutputRatio,
  normalizeTokenCounts,
  resolveRatesAt,
  resolveRatesForTier,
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

describe('official price rows synced 2026-12-31', () => {
  const million = (input: number, output: number, cacheRead: number, cacheWrite: number): TokenTotals => ({
    input_tokens: input,
    output_tokens: output,
    cache_read_tokens: cacheRead,
    cache_write_tokens: cacheWrite,
    reasoning_tokens: 0,
    total_tokens: input + output + cacheRead + cacheWrite,
    is_unclassified_breakdown: false,
  });

  it('prices OpenAI GPT-6.3 Astra standard short-context rates (8/40/0.4/10)', () => {
    const cost = estimateUsageCost(DEFAULT_CATALOG, 'gpt-6.3-astra', 'd1', million(1_000_000, 1_000_000, 1_000_000, 1_000_000));
    expect(cost).toEqual({ estimated_cost_usd: 58.4, pricing_matched: true, pricing_basis: 'model_default' });
    expect(DEFAULT_PRICING['gpt-6.3-astra']!.default).toEqual({
      input_per_mtok: 8,
      output_per_mtok: 40,
      cache_read_per_mtok: 0.4,
      cache_write_per_mtok: 10,
    });
  });

  it('prices xAI Grok 4.7 and Tencent Hunyuan official rows', () => {
    const grok = estimateUsageCost(DEFAULT_CATALOG, 'grok-4.7', 'xai', million(1_000_000, 1_000_000, 1_000_000, 0));
    expect(grok.estimated_cost_usd).toBe(8.5);
    const hy = estimateUsageCost(DEFAULT_CATALOG, 'hy4-flash', 'tencent', million(1_000_000, 1_000_000, 1_000_000, 0));
    expect(hy.pricing_matched).toBe(true);
    // (0.5 + 2 + 0.02) CNY / 6.6988 CFETS rate
    expect(Math.abs(hy.estimated_cost_usd - 2.52 / 6.6988)).toBeLessThan(1e-6);
  });
});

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

describe('time-of-day pricing tiers', () => {
  it('DeepSeek Flash uses off-peak default and peak tier in the official UTC windows', () => {
    const peak = resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-12-31T02:00:00.000Z');
    expect(peak?.tier_id).toBe('peak');
    expect(peak?.rates).toMatchObject({ input_per_mtok: 0.3, output_per_mtok: 1.2, cache_read_per_mtok: 0.006, cache_write_per_mtok: 0 });

    const gap = resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-12-31T05:00:00.000Z');
    expect(gap?.tier_id).toBe('default');
    expect(gap?.rates).toMatchObject({ input_per_mtok: 0.15, output_per_mtok: 0.6, cache_read_per_mtok: 0.003 });

    const peak2 = resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-12-31T09:59:00.000Z');
    expect(peak2?.tier_id).toBe('peak');
    const after = resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-12-31T10:00:00.000Z');
    expect(after?.tier_id).toBe('default');
  });

  it('DeepSeek weekdays, weekends and China public holidays select the right tier', () => {
    // 2026-12-31 is Thursday; 2027-01-04 is Monday, 2027-01-02 Saturday.
    expect(resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2027-01-04T02:00:00.000Z')?.tier_id).toBe('peak');
    expect(resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2027-01-02T02:00:00.000Z')?.tier_id).toBe('default');
    // 2026-10-01 (Thursday) is China National Day; 2026-02-17 (Tuesday) is Spring Festival.
    expect(resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-10-01T02:00:00.000Z')?.tier_id).toBe('default');
    expect(resolveRatesAt(DEFAULT_CATALOG, 'deepseek-flash', 'deepseek', '2026-02-17T09:00:00.000Z')?.tier_id).toBe('default');
  });

  it('DeepSeek V4 Pro has its own peak/off-peak rates; explicit tierId and estimateUsageCost agree', () => {
    const peak = resolveRatesAt(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', '2026-12-31T02:00:00.000Z');
    expect(peak?.tier_id).toBe('peak');
    expect(peak?.rates.input_per_mtok).toBe(1.32);
    expect(resolveRatesForTier(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', 'peak')?.rates.output_per_mtok).toBe(3.96);
    const t = normalizeTokenCounts({ input: 1_000_000, output: 1_000_000 });
    expect(estimateUsageCost(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', t, { tierId: 'peak' }).estimated_cost_usd).toBe(5.28);
    expect(estimateUsageCost(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', t, { at: '2026-12-31T05:00:00.000Z' }).estimated_cost_usd).toBe(2.64);
  });

  it('vendor overrides beat time tiers and invalid tier ids fall back to default', () => {
    const custom: CatalogConfig = structuredClone(DEFAULT_CATALOG);
    custom.pricing['deepseek-flash']!.vendors = {
      relaycustom: { input_per_mtok: 9, output_per_mtok: 9, cache_read_per_mtok: 9, cache_write_per_mtok: 9 },
    };
    const over = resolveRatesAt(custom, 'deepseek-flash', 'relaycustom', '2026-12-31T02:00:00.000Z');
    expect(over?.basis).toBe('vendor_override');
    expect(over?.tier_id).toBe('default');
    expect(over?.rates.input_per_mtok).toBe(9);
    expect(resolveRatesForTier(custom, 'deepseek-flash', 'deepseek', 'no-such-tier')?.rates.input_per_mtok).toBe(0.15);
  });

  it('official catalog sanity: new models and approximate Qwen cache rates are present', () => {
    expect(DEFAULT_PRICING['claude-opus-5.6']?.default).toMatchObject({ input_per_mtok: 4, output_per_mtok: 20, cache_read_per_mtok: 0.2, cache_write_per_mtok: 5 });
    expect(DEFAULT_PRICING['gemini-4-carbon']?.default).toMatchObject({ input_per_mtok: 4, output_per_mtok: 20, cache_read_per_mtok: 0.2, cache_write_per_mtok: 0 });
    expect(DEFAULT_PRICING['qwen4-max']?.default.input_per_mtok).toBeCloseTo(1.4928, 4);
    expect(DEFAULT_PRICING['kimi-k3.2-flash']?.default).toMatchObject({ input_per_mtok: 0.3, output_per_mtok: 1.2, cache_read_per_mtok: 0.006, cache_write_per_mtok: 0.3 });
    expect(DEFAULT_PRICING['glm-5.4']?.default.cache_write_per_mtok).toBe(0);
    expect(DEFAULT_PRICING['minimax-m4']?.default).toMatchObject({ input_per_mtok: 0.8, output_per_mtok: 3.1, cache_read_per_mtok: 0.05 });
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

describe('cache savings audit', () => {
  it('computes net savings from the default rate row (3 -> 0.3 per MTok)', () => {
    const rates = resolveRates(DEFAULT_CATALOG, 'claude-sonnet-4', 'anthropic')!.rates;
    expect(cacheSavingsUsd(rates, 1_000_000)).toBe(2.7);
    expect(cacheSavingsUsd(rates, 250_000)).toBe(0.675);
  });

  it('uses vendor override and time-tier rates when resolved', () => {
    const custom: CatalogConfig = structuredClone(DEFAULT_CATALOG);
    custom.pricing['claude-sonnet-4']!.vendors = {
      relay: { input_per_mtok: 3.3, output_per_mtok: 16.5, cache_read_per_mtok: 0.33, cache_write_per_mtok: 4.125 },
    };
    const override = resolveRatesForTier(custom, 'claude-sonnet-4', 'relay')!.rates;
    expect(cacheSavingsUsd(override, 1_000_000)).toBe(2.97);

    const peak = resolveRatesForTier(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', 'peak')!.rates;
    const offPeak = resolveRatesForTier(DEFAULT_CATALOG, 'deepseek-v4-pro', 'deepseek', 'off-peak')!.rates;
    expect(peak.input_per_mtok).toBe(1.32);
    expect(cacheSavingsUsd(peak, 1_000_000)).toBeCloseTo(1.32 - peak.cache_read_per_mtok, 6);
    expect(cacheSavingsUsd(offPeak, 1_000_000)).toBeLessThan(cacheSavingsUsd(peak, 1_000_000));
  });

  it('returns 0 when no rate row matches or cache_read_rate is undefined', () => {
    expect(resolveRates(DEFAULT_CATALOG, 'no-such-model', 'anthropic')).toBeNull();
    expect(cacheSavingsUsd(null, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd(undefined, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3 }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: undefined }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: null }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: Number.NaN, cache_read_per_mtok: 0.3 }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: Number.POSITIVE_INFINITY }, 1_000_000)).toBe(0);
  });

  it('clamps at 0 when cache reads are not cheaper than input and handles invalid tokens', () => {
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 3 }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 4 }, 1_000_000)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 0.3 }, 0)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 0.3 }, -100)).toBe(0);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 0.3 }, Number.NaN)).toBe(0);
  });

  it('rounds to 6 decimals and stays finite at very high cache hit volumes', () => {
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 0.3 }, 1)).toBe(0.000003);
    expect(cacheSavingsUsd({ input_per_mtok: 3, cache_read_per_mtok: 0.3 }, 1_234_567)).toBe(3.333331);
    const rates = resolveRates(DEFAULT_CATALOG, 'claude-sonnet-4', 'anthropic')!.rates;
    // 99.9% of prompt-side traffic served from cache.
    const highHit = cacheSavingsUsd(rates, 999_000_000);
    expect(highHit).toBe(2_697.3);
    expect(Number.isFinite(highHit)).toBe(true);
  });
});
