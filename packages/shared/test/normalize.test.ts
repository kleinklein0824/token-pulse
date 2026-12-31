import { describe, expect, it } from 'vitest';
import {
  DEFAULT_CATALOG,
  DEFAULT_NORMALIZATION,
  DEFAULT_PRICING,
  cleanModelName,
  compileNormalization,
  deriveModelFamily,
  normalizeModel,
  resolveModel,
} from '../src/index';
import type { NormalizationConfig } from '../src/index';

const cfg = DEFAULT_CATALOG.normalization;

describe('cleanModelName', () => {
  it('strips wrappers, prefixes, suffixes and snapshot dates', () => {
    expect(cleanModelName('anthropic/claude-sonnet-4-20250514')).toBe('claude-sonnet-4');
    expect(cleanModelName('us.anthropic.claude-sonnet-4-20250514-v1:0')).toBe('claude-sonnet-4');
    expect(cleanModelName('claude-sonnet-4-20250514[1m]')).toBe('claude-sonnet-4');
    expect(cleanModelName('openrouter/anthropic/claude-sonnet-4:free')).toBe('claude-sonnet-4');
    expect(cleanModelName('custom_provider:magpie/workbuddy~minimax-m4')).toBe('minimax-m4');
    expect(cleanModelName('opendesign-go/deepseek-v4.1-flash-1214')).toBe('deepseek-v4.1-flash');
    expect(cleanModelName('gpt-4o-2024-08-06')).toBe('gpt-4o');
    expect(cleanModelName('gemini-4-neon-high')).toBe('gemini-4-neon');
    expect(cleanModelName('gemini-4-hydrogen-tiered-high')).toBe('gemini-4-hydrogen');
    expect(cleanModelName('claude-sonnet-5-5-low')).toBe('claude-sonnet-5-5');
    expect(cleanModelName('kimi-k2-thinking')).toBe('kimi-k2-thinking');
    expect(cleanModelName('  ')).toBe('');
  });
});

describe('normalizeModel with DEFAULT_CATALOG', () => {
  const cases: Array<[string, string, string]> = [
    ['claude-sonnet-4-20250514', 'claude-sonnet-4', 'claude-4'],
    ['anthropic/claude-sonnet-4', 'claude-sonnet-4', 'claude-4'],
    ['us.anthropic.claude-sonnet-4-20250514-v1:0', 'claude-sonnet-4', 'claude-4'],
    ['us.anthropic.claude-sonnet-4-5-20250929-v1:0', 'claude-sonnet-4.5', 'claude-4'],
    ['claude-opus-4-1-20250805', 'claude-opus-4.1', 'claude-4'],
    ['claude-opus-4-5-20251101', 'claude-opus-4.5', 'claude-4'],
    ['claude-haiku-4-5-20251001', 'claude-haiku-4.5', 'claude-4'],
    ['claude-3-5-sonnet-20241022', 'claude-3.5-sonnet', 'claude-3.5'],
    ['claude-3.7-sonnet', 'claude-3.7-sonnet', 'claude-3.7'],
    ['claude-3-opus-20240229', 'claude-3-opus', 'claude-3'],
    ['openrouter/openai/gpt-4o-2024-08-06', 'gpt-4o', 'gpt-4o'],
    ['azure/gpt-4o-mini', 'gpt-4o-mini', 'gpt-4o'],
    ['gpt-4.1-2025-04-14', 'gpt-4.1', 'gpt-4.1'],
    ['gpt-4.1-nano', 'gpt-4.1-nano', 'gpt-4.1'],
    ['gpt-5-codex', 'gpt-5-codex', 'gpt-5'],
    ['gpt-5-2025-08-07', 'gpt-5', 'gpt-5'],
    ['o3-2025-04-16', 'o3', 'o-series'],
    ['o4-mini', 'o4-mini', 'o-series'],
    ['o3-mini', 'o3-mini', 'o-series'],
    ['vertex_ai/gemini-2.5-pro-preview-05-06', 'gemini-2.5-pro', 'gemini-2.5'],
    ['models/gemini-2.5-flash', 'gemini-2.5-flash', 'gemini-2.5'],
    ['gemini-2.0-flash-001', 'gemini-2.0-flash', 'gemini-2.0'],
    ['DeepSeek/deepseek-chat', 'deepseek-chat', 'deepseek-v3'],
    ['DeepSeek/deepseek-reasoner', 'deepseek-reasoner', 'deepseek-r1'],
    ['deepseek-r1', 'deepseek-reasoner', 'deepseek-r1'],
    ['deepseek-ai/DeepSeek-V3', 'deepseek-v3', 'deepseek-v3'],
    ['deepseek-v3.1-20250821', 'deepseek-v3.1', 'deepseek-v3'],
    ['opendesign-go/deepseek-v4.1-flash-1214', 'deepseek-flash', 'deepseek-v4'],
    ['DeepSeek/deepseek-flash', 'deepseek-flash', 'deepseek-v4'],
    ['deepseek-v4.1-flash-1017', 'deepseek-flash', 'deepseek-v4'],
    ['deepseek-v4-flash', 'deepseek-flash', 'deepseek-v4'],
    ['deepseek-v4-pro', 'deepseek-v4-pro', 'deepseek-v4'],
    ['claude-opus-5-6', 'claude-opus-5.6', 'claude-5'],
    ['claude-sonnet-5.6', 'claude-sonnet-5.6', 'claude-5'],
    ['claude-haiku-5.5', 'claude-haiku-5.5', 'claude-5'],
    ['claude-fable-5.2', 'claude-fable-5.2', 'claude-5'],
    ['claude-opus-5', 'claude-opus-5', 'claude-5'],
    ['gemini-4-neon', 'gemini-4-neon', 'gemini-4'],
    ['gemini-4-hydrogen', 'gemini-4-hydrogen', 'gemini-4'],
    ['gemini-helium', 'gemini-helium', 'gemini-4'],
    ['gemini-4-carbon', 'gemini-4-carbon', 'gemini-4'],
    ['gemini-4-neon-high', 'gemini-4-neon', 'gemini-4'],
    ['gemini-4-neon-xhigh', 'gemini-4-neon', 'gemini-4'],
    ['gemini-4-hydrogen-medium', 'gemini-4-hydrogen', 'gemini-4'],
    ['gemini-4-hydrogen-tiered-high', 'gemini-4-hydrogen', 'gemini-4'],
    ['gemini-4-helium', 'gemini-helium', 'gemini-4'],
    ['gemini-helium-xhigh', 'gemini-helium', 'gemini-4'],
    ['claude-sonnet-5-5-low', 'claude-sonnet-5.5', 'claude-5'],
    ['claude-opus-5-5-high', 'claude-opus-5.5', 'claude-5'],
    ['qwen4_max', 'qwen4-max', 'qwen4'],
    ['Qwen/Qwen3.8-Max', 'qwen3.8-max', 'qwen3'],
    ['kimi-k3.1-pro-highspeed', 'kimi-k3.1-pro-highspeed', 'kimi-k3'],
    ['kimi-k3.1-pro', 'kimi-k3.1-pro', 'kimi-k3'],
    ['Kimi-K3', 'kimi-k3', 'kimi-k3'],
    ['glm-5.4', 'glm-5.4', 'glm-5'],
    ['zai/GLM-5.3-Flash', 'glm-5.3-flash', 'glm-5'],
    ['MiniMaxAI/MiniMax-M4', 'minimax-m4', 'minimax-m4'],
    ['minimax/minimax-m3.1-flash:free', 'minimax-m3.1-flash', 'minimax-m3'],
    ['deepseek/deepseek-flash', 'deepseek-flash', 'deepseek-v4'],
    ['magpie/workbuddy~minimax-m4', 'minimax-m4', 'minimax-m4'],
    ['custom_provider:magpie/workbuddy~minimax-m4', 'minimax-m4', 'minimax-m4'],
    ['MiniMaxAI/MiniMax-M2', 'minimax-m2', 'minimax-m2'],
    ['Qwen/Qwen3-Coder-480B-A35B-Instruct', 'qwen3-coder', 'qwen3'],
    ['qwen3-max-2026-01-01', 'qwen3-max', 'qwen3'],
    ['kimi-k2-0905-preview', 'kimi-k2', 'kimi-k2'],
    ['moonshotai/Kimi-K2-Thinking', 'kimi-k2-thinking', 'kimi-k2'],
    ['kimi-k3.2-flash', 'kimi-k3.2-flash', 'kimi-k3'],
    ['zai/glm-4.6', 'glm-4.6', 'glm-4'],
    ['xai/grok-4', 'grok-4', 'grok-4'],
    ['d1-gpt/gpt-6.3-astra', 'gpt-6.3-astra', 'gpt-6.3'],
    ['gpt-6.2-astra', 'gpt-6.2-astra', 'gpt-6.2'],
    ['gpt-5.6-terra', 'gpt-5.6-terra', 'gpt-5'],
    ['grok-4.7', 'grok-4.7', 'grok-4'],
    ['xai/grok-4.20-0309-reasoning', 'grok-4.20-0309-reasoning', 'grok-4'],
    ['hy4-flash', 'hy4-flash', 'hy4'],
    ['hy4', 'hy4', 'hy4'],
    ['mimo-v2.5-free', 'mimo-v2.5-free', 'mimo-v2.5'],
    ['', 'unknown', 'unknown'],
  ];

  it.each(cases)('%s → %s (%s)', (raw, canonical, family) => {
    expect(normalizeModel(raw, cfg)).toEqual({ canonical_model: canonical, model_family: family });
  });

  it('reports match provenance', () => {
    expect(resolveModel('deepseek-chat', cfg)).toMatchObject({ matched: 'exact' });
    expect(resolveModel('claude-sonnet-4-20250514', cfg)).toMatchObject({ matched: 'rule', rule_id: 'claude-sonnet-4' });
    expect(resolveModel('mimo-v2.5-free', cfg).matched).toBe('fallback');
  });

  it('every priced canonical model self-normalizes to itself', () => {
    for (const canonical of Object.keys(DEFAULT_PRICING)) {
      const resolved = normalizeModel(canonical, cfg);
      expect(resolved.canonical_model, canonical).toBe(canonical);
      expect(resolved.model_family.length).toBeGreaterThan(0);
    }
  });

  it('deriveModelFamily handles unknown variants heuristically', () => {
    expect(deriveModelFamily('claude-sonnet-4-6')).toBe('claude-4');
    expect(deriveModelFamily('gpt-4o-realtime')).toBe('gpt-4o');
    expect(deriveModelFamily('unknown')).toBe('unknown');
  });
});

describe('custom normalization config', () => {
  it('exact aliases win over rules; rule priority orders evaluation; disabled rules are skipped', () => {
    const custom: NormalizationConfig = {
      exact: { 'shared-name': { canonical_model: 'exact-wins', model_family: 'fam-x' } },
      rules: [
        { id: 'low', priority: 20, pattern: '^shared-name$|^my-model$', canonical_model: 'low-priority', model_family: 'fam-l' },
        { id: 'high', priority: 5, pattern: '^my-model$', canonical_model: 'high-priority', model_family: 'fam-h' },
        { id: 'off', priority: 1, pattern: '^disabled-model$', canonical_model: 'nope', model_family: 'nope', enabled: false },
        { id: 'upper', priority: 30, pattern: '^UPPER-MODEL$', flags: 'i', canonical_model: 'upper-model', model_family: 'fam-u' },
      ],
    };
    expect(normalizeModel('shared-name', custom).canonical_model).toBe('exact-wins');
    expect(normalizeModel('my-model', custom).canonical_model).toBe('high-priority');
    expect(normalizeModel('disabled-model', custom).canonical_model).toBe('disabled-model');
    expect(normalizeModel('upper-model', custom).canonical_model).toBe('upper-model');
  });

  it('compileNormalization rejects invalid regex, duplicate ids, bad flags and oversized patterns', () => {
    const bad = (rules: NormalizationConfig['rules']) => () => compileNormalization({ exact: {}, rules });
    expect(bad([{ id: 'x', priority: 1, pattern: '([', canonical_model: 'a', model_family: 'b' }])).toThrow(/invalid regex/);
    expect(bad([
      { id: 'dup', priority: 1, pattern: '^a$', canonical_model: 'a', model_family: 'b' },
      { id: 'dup', priority: 2, pattern: '^b$', canonical_model: 'b', model_family: 'b' },
    ])).toThrow(/duplicate/);
    expect(bad([{ id: 'f', priority: 1, pattern: '^a$', flags: 'g', canonical_model: 'a', model_family: 'b' }])).toThrow(/flags/);
    expect(bad([{ id: 'long', priority: 1, pattern: 'a'.repeat(301), canonical_model: 'a', model_family: 'b' }])).toThrow(/exceeds/);
  });

  it('DEFAULT_NORMALIZATION compiles cleanly', () => {
    expect(() => compileNormalization(DEFAULT_NORMALIZATION)).not.toThrow();
  });
});
