import type { CatalogConfig, ModelPricing, NormalizationConfig, NormalizationRule } from './types.js';
import { compileNormalization, normalizeModel } from './normalize.js';

/** Baseline catalog release timestamp (server replaces this on PUT /api/v1/config/catalog). */
export const DEFAULT_CATALOG_UPDATED_AT = '2026-12-31T00:00:00.000Z';

/**
 * Default model normalization table: exact aliases first, then regex rules sorted by priority.
 * NOTE: default pricing/normalization are illustrative baselines that MUST be confirmed with the user
 * and are hot-updatable through the server catalog.
 */
export const DEFAULT_NORMALIZATION: NormalizationConfig = {
  "exact": {
    "claude-3.5-sonnet": {
      "canonical_model": "claude-3.5-sonnet",
      "model_family": "claude-3.5"
    },
    "claude-3.7-sonnet": {
      "canonical_model": "claude-3.7-sonnet",
      "model_family": "claude-3.7"
    },
    "deepseek-chat": {
      "canonical_model": "deepseek-chat",
      "model_family": "deepseek-v3"
    },
    "deepseek-reasoner": {
      "canonical_model": "deepseek-reasoner",
      "model_family": "deepseek-r1"
    }
  },
  "rules": [
    {
      "id": "claude-opus-5.6",
      "priority": 5,
      "pattern": "^claude-opus-5[.-]6$",
      "canonical_model": "claude-opus-5.6",
      "model_family": "claude-5"
    },
    {
      "id": "claude-sonnet-5.6",
      "priority": 5,
      "pattern": "^claude-sonnet-5[.-]6$",
      "canonical_model": "claude-sonnet-5.6",
      "model_family": "claude-5"
    },
    {
      "id": "claude-opus-5.5",
      "priority": 6,
      "pattern": "^claude-opus-5[.-]5$",
      "canonical_model": "claude-opus-5.5",
      "model_family": "claude-5"
    },
    {
      "id": "claude-sonnet-5.5",
      "priority": 6,
      "pattern": "^claude-sonnet-5[.-]5$",
      "canonical_model": "claude-sonnet-5.5",
      "model_family": "claude-5"
    },
    {
      "id": "claude-opus-5",
      "priority": 7,
      "pattern": "^claude-opus-5$",
      "canonical_model": "claude-opus-5",
      "model_family": "claude-5"
    },
    {
      "id": "claude-sonnet-5",
      "priority": 7,
      "pattern": "^claude-sonnet-5$",
      "canonical_model": "claude-sonnet-5",
      "model_family": "claude-5"
    },
    {
      "id": "claude-haiku-5.5",
      "priority": 8,
      "pattern": "^claude-haiku-5[.-]5$",
      "canonical_model": "claude-haiku-5.5",
      "model_family": "claude-5"
    },
    {
      "id": "claude-fable-5.2",
      "priority": 9,
      "pattern": "^claude-fable-5[.-]2$",
      "canonical_model": "claude-fable-5.2",
      "model_family": "claude-5"
    },
    {
      "id": "claude-opus-4.5",
      "priority": 10,
      "pattern": "^claude-opus-4[.-]5$",
      "canonical_model": "claude-opus-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "claude-fable-5.1",
      "priority": 10,
      "pattern": "^claude-fable-5[.-]1$",
      "canonical_model": "claude-fable-5.1",
      "model_family": "claude-5"
    },
    {
      "id": "grok-4.7",
      "priority": 10,
      "pattern": "^grok-4[.-]7$",
      "canonical_model": "grok-4.7",
      "model_family": "grok-4"
    },
    {
      "id": "grok-4.6",
      "priority": 10,
      "pattern": "^grok-4[.-]6$",
      "canonical_model": "grok-4.6",
      "model_family": "grok-4"
    },
    {
      "id": "grok-4.5",
      "priority": 10,
      "pattern": "^grok-4[.-]5$",
      "canonical_model": "grok-4.5",
      "model_family": "grok-4"
    },
    {
      "id": "grok-4.3",
      "priority": 10,
      "pattern": "^grok-4[.-]3$",
      "canonical_model": "grok-4.3",
      "model_family": "grok-4"
    },
    {
      "id": "grok-4.20-multi-agent",
      "priority": 10,
      "pattern": "^grok-4[.-]20-multi-agent(?:-0309)?$",
      "canonical_model": "grok-4.20-multi-agent",
      "model_family": "grok-4"
    },
    {
      "id": "claude-opus-4.1",
      "priority": 11,
      "pattern": "^claude-opus-4[.-]1$",
      "canonical_model": "claude-opus-4.1",
      "model_family": "claude-4"
    },
    {
      "id": "claude-fable-5",
      "priority": 11,
      "pattern": "^claude-fable-5$",
      "canonical_model": "claude-fable-5",
      "model_family": "claude-5"
    },
    {
      "id": "grok-4.20-0309-reasoning",
      "priority": 11,
      "pattern": "^grok-4[.-]20-0309-reasoning$",
      "canonical_model": "grok-4.20-0309-reasoning",
      "model_family": "grok-4"
    },
    {
      "id": "grok-4.20-0309-non-reasoning",
      "priority": 11,
      "pattern": "^grok-4[.-]20-0309-non-reasoning$",
      "canonical_model": "grok-4.20-0309-non-reasoning",
      "model_family": "grok-4"
    },
    {
      "id": "claude-opus-4",
      "priority": 12,
      "pattern": "^claude-opus-4$",
      "canonical_model": "claude-opus-4",
      "model_family": "claude-4"
    },
    {
      "id": "gpt-6.3-astra",
      "priority": 12,
      "pattern": "^gpt-6[.-]3-astra$",
      "canonical_model": "gpt-6.3-astra",
      "model_family": "gpt-6.3"
    },
    {
      "id": "gpt-6.2-astra",
      "priority": 12,
      "pattern": "^gpt-6[.-]2-astra$",
      "canonical_model": "gpt-6.2-astra",
      "model_family": "gpt-6.2"
    },
    {
      "id": "claude-sonnet-4.5",
      "priority": 13,
      "pattern": "^claude-sonnet-4[.-]5$",
      "canonical_model": "claude-sonnet-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "gpt-6.2-sol",
      "priority": 13,
      "pattern": "^gpt-6[.-]2-sol$",
      "canonical_model": "gpt-6.2-sol",
      "model_family": "gpt-6.2"
    },
    {
      "id": "gpt-6.2-cyber",
      "priority": 13,
      "pattern": "^gpt-6[.-]2-cyber$",
      "canonical_model": "gpt-6.2-cyber",
      "model_family": "gpt-6.2"
    },
    {
      "id": "claude-sonnet-4",
      "priority": 14,
      "pattern": "^claude-sonnet-4$",
      "canonical_model": "claude-sonnet-4",
      "model_family": "claude-4"
    },
    {
      "id": "gpt-6.1-sol",
      "priority": 14,
      "pattern": "^gpt-6[.-]1-sol$",
      "canonical_model": "gpt-6.1-sol",
      "model_family": "gpt-6.1"
    },
    {
      "id": "gpt-6.1-terra",
      "priority": 14,
      "pattern": "^gpt-6[.-]1-terra$",
      "canonical_model": "gpt-6.1-terra",
      "model_family": "gpt-6.1"
    },
    {
      "id": "claude-haiku-4.5",
      "priority": 15,
      "pattern": "^claude-haiku-4[.-]5$",
      "canonical_model": "claude-haiku-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "gpt-6-luna",
      "priority": 15,
      "pattern": "^gpt-6-luna$",
      "canonical_model": "gpt-6-luna",
      "model_family": "gpt-6"
    },
    {
      "id": "gpt-6-sol",
      "priority": 15,
      "pattern": "^gpt-6-sol$",
      "canonical_model": "gpt-6-sol",
      "model_family": "gpt-6"
    },
    {
      "id": "claude-3.5-sonnet",
      "priority": 16,
      "pattern": "^claude-3[.-]5-sonnet$",
      "canonical_model": "claude-3.5-sonnet",
      "model_family": "claude-3.5"
    },
    {
      "id": "gpt-6-astra",
      "priority": 16,
      "pattern": "^gpt-6-astra$",
      "canonical_model": "gpt-6-astra",
      "model_family": "gpt-6"
    },
    {
      "id": "gpt-6-cyber",
      "priority": 16,
      "pattern": "^gpt-6-cyber$",
      "canonical_model": "gpt-6-cyber",
      "model_family": "gpt-6"
    },
    {
      "id": "claude-3.7-sonnet",
      "priority": 17,
      "pattern": "^claude-3[.-]7-sonnet$",
      "canonical_model": "claude-3.7-sonnet",
      "model_family": "claude-3.7"
    },
    {
      "id": "gpt-5.6-sol",
      "priority": 17,
      "pattern": "^gpt-5[.-]6-sol$",
      "canonical_model": "gpt-5.6-sol",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.6-terra",
      "priority": 17,
      "pattern": "^gpt-5[.-]6-terra$",
      "canonical_model": "gpt-5.6-terra",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.6-luna",
      "priority": 17,
      "pattern": "^gpt-5[.-]6-luna$",
      "canonical_model": "gpt-5.6-luna",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.6-cyber",
      "priority": 17,
      "pattern": "^gpt-5[.-]6-cyber$",
      "canonical_model": "gpt-5.6-cyber",
      "model_family": "gpt-5"
    },
    {
      "id": "claude-3-opus",
      "priority": 18,
      "pattern": "^claude-3-opus$",
      "canonical_model": "claude-3-opus",
      "model_family": "claude-3"
    },
    {
      "id": "gpt-5.5",
      "priority": 18,
      "pattern": "^gpt-5[.-]5$",
      "canonical_model": "gpt-5.5",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.4-mini",
      "priority": 18,
      "pattern": "^gpt-5[.-]4-mini$",
      "canonical_model": "gpt-5.4-mini",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.4",
      "priority": 19,
      "pattern": "^gpt-5[.-]4$",
      "canonical_model": "gpt-5.4",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5.2",
      "priority": 19,
      "pattern": "^gpt-5[.-]2$",
      "canonical_model": "gpt-5.2",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-4o-mini",
      "priority": 20,
      "pattern": "^gpt-4o-mini$",
      "canonical_model": "gpt-4o-mini",
      "model_family": "gpt-4o"
    },
    {
      "id": "gpt-4o",
      "priority": 21,
      "pattern": "^gpt-4o$",
      "canonical_model": "gpt-4o",
      "model_family": "gpt-4o"
    },
    {
      "id": "gpt-4.1-nano",
      "priority": 22,
      "pattern": "^gpt-4\\.1-nano$",
      "canonical_model": "gpt-4.1-nano",
      "model_family": "gpt-4.1"
    },
    {
      "id": "gpt-4.1-mini",
      "priority": 23,
      "pattern": "^gpt-4\\.1-mini$",
      "canonical_model": "gpt-4.1-mini",
      "model_family": "gpt-4.1"
    },
    {
      "id": "gpt-4.1",
      "priority": 24,
      "pattern": "^gpt-4\\.1$",
      "canonical_model": "gpt-4.1",
      "model_family": "gpt-4.1"
    },
    {
      "id": "gpt-5-mini",
      "priority": 25,
      "pattern": "^gpt-5-mini$",
      "canonical_model": "gpt-5-mini",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5-codex",
      "priority": 26,
      "pattern": "^gpt-5-codex$",
      "canonical_model": "gpt-5-codex",
      "model_family": "gpt-5"
    },
    {
      "id": "gpt-5",
      "priority": 27,
      "pattern": "^gpt-5$",
      "canonical_model": "gpt-5",
      "model_family": "gpt-5"
    },
    {
      "id": "o3-mini",
      "priority": 28,
      "pattern": "^o3-mini$",
      "canonical_model": "o3-mini",
      "model_family": "o-series"
    },
    {
      "id": "o4-mini",
      "priority": 29,
      "pattern": "^o4-mini$",
      "canonical_model": "o4-mini",
      "model_family": "o-series"
    },
    {
      "id": "o3",
      "priority": 30,
      "pattern": "^o3$",
      "canonical_model": "o3",
      "model_family": "o-series"
    },
    {
      "id": "gemini-2.5-flash-lite",
      "priority": 31,
      "pattern": "^gemini-2\\.5-flash-lite(?:-preview.*)?$",
      "canonical_model": "gemini-2.5-flash-lite",
      "model_family": "gemini-2.5"
    },
    {
      "id": "gemini-2.5-flash",
      "priority": 32,
      "pattern": "^gemini-2\\.5-flash(?:-preview.*)?$",
      "canonical_model": "gemini-2.5-flash",
      "model_family": "gemini-2.5"
    },
    {
      "id": "gemini-2.5-pro",
      "priority": 33,
      "pattern": "^gemini-2\\.5-pro(?:-preview.*)?$",
      "canonical_model": "gemini-2.5-pro",
      "model_family": "gemini-2.5"
    },
    {
      "id": "gemini-2.0-flash",
      "priority": 34,
      "pattern": "^gemini-2\\.0-flash(?:-001)?$",
      "canonical_model": "gemini-2.0-flash",
      "model_family": "gemini-2.0"
    },
    {
      "id": "gemini-4-neon",
      "priority": 35,
      "pattern": "^gemini-4-neon$",
      "canonical_model": "gemini-4-neon",
      "model_family": "gemini-4"
    },
    {
      "id": "gemini-4-hydrogen",
      "priority": 36,
      "pattern": "^gemini-4-hydrogen$",
      "canonical_model": "gemini-4-hydrogen",
      "model_family": "gemini-4"
    },
    {
      "id": "gemini-4-carbon",
      "priority": 37,
      "pattern": "^gemini-4-carbon$",
      "canonical_model": "gemini-4-carbon",
      "model_family": "gemini-4"
    },
    {
      "id": "gemini-helium",
      "priority": 38,
    "pattern": "^gemini-helium$",
    "canonical_model": "gemini-helium",
    "model_family": "gemini-4"
  },
  {
    "id": "gemini-4-helium",
    "priority": 38,
    "pattern": "^gemini-4-helium$",
    "canonical_model": "gemini-helium",
    "model_family": "gemini-4"
  },
  {
    "id": "deepseek-v4-pro",
      "priority": 39,
      "pattern": "^deepseek-v4-pro$",
      "canonical_model": "deepseek-v4-pro",
      "model_family": "deepseek-v4"
    },
    {
      "id": "deepseek-v4.1-flash",
      "priority": 40,
      "pattern": "^(?:deepseek-v4[.-]1-flash|deepseek-v4-flash(?:-vision-exp)?|deepseek-flash)$",
      "canonical_model": "deepseek-flash",
      "model_family": "deepseek-v4"
    },
    {
      "id": "deepseek-v3.1",
      "priority": 41,
      "pattern": "^deepseek-v3\\.1$",
      "canonical_model": "deepseek-v3.1",
      "model_family": "deepseek-v3"
    },
    {
      "id": "deepseek-v3",
      "priority": 42,
      "pattern": "^deepseek-v3$",
      "canonical_model": "deepseek-v3",
      "model_family": "deepseek-v3"
    },
    {
      "id": "deepseek-r1",
      "priority": 43,
      "pattern": "^deepseek-r1$",
      "canonical_model": "deepseek-reasoner",
      "model_family": "deepseek-r1"
    },
    {
      "id": "deepseek-chat",
      "priority": 44,
      "pattern": "^deepseek-chat$",
      "canonical_model": "deepseek-chat",
      "model_family": "deepseek-v3"
    },
    {
      "id": "deepseek-reasoner",
      "priority": 45,
      "pattern": "^deepseek-reasoner$",
      "canonical_model": "deepseek-reasoner",
      "model_family": "deepseek-r1"
    },
    {
      "id": "kimi-k3.1-pro-highspeed",
      "priority": 49,
      "pattern": "^kimi-k3[.-]1-pro-highspeed$",
      "canonical_model": "kimi-k3.1-pro-highspeed",
      "model_family": "kimi-k3"
    },
    {
      "id": "kimi-k3.1-pro",
      "priority": 50,
      "pattern": "^kimi-k3[.-]1-pro$",
      "canonical_model": "kimi-k3.1-pro",
      "model_family": "kimi-k3"
    },
    {
      "id": "kimi-k3.2-flash",
      "priority": 51,
      "pattern": "^kimi-k3[.-]2-flash$",
      "canonical_model": "kimi-k3.2-flash",
      "model_family": "kimi-k3"
    },
    {
      "id": "kimi-k3",
      "priority": 52,
      "pattern": "^kimi-k3$",
      "canonical_model": "kimi-k3",
      "model_family": "kimi-k3"
    },
    {
      "id": "kimi-k2.7-code-highspeed",
      "priority": 53,
      "pattern": "^kimi-k2[.-]7-code-highspeed$",
      "canonical_model": "kimi-k2.7-code-highspeed",
      "model_family": "kimi-k2"
    },
    {
      "id": "kimi-k2.7-code",
      "priority": 54,
      "pattern": "^kimi-k2[.-]7-code$",
      "canonical_model": "kimi-k2.7-code",
      "model_family": "kimi-k2"
    },
    {
      "id": "kimi-k2.6",
      "priority": 55,
      "pattern": "^kimi-k2[.-]6$",
      "canonical_model": "kimi-k2.6",
      "model_family": "kimi-k2"
    },
    {
      "id": "kimi-k2-thinking",
      "priority": 56,
      "pattern": "^kimi-k2(?:-\\d{4})?-thinking$",
      "canonical_model": "kimi-k2-thinking",
      "model_family": "kimi-k2"
    },
    {
      "id": "kimi-k2",
      "priority": 57,
      "pattern": "^kimi-k2(?:-\\d{4})?(?:-preview)?$",
      "canonical_model": "kimi-k2",
      "model_family": "kimi-k2"
    },
    {
      "id": "qwen4-max",
      "priority": 58,
      "pattern": "^qwen4[_-]max$",
      "canonical_model": "qwen4-max",
      "model_family": "qwen4"
    },
    {
      "id": "qwen3.8-max",
      "priority": 59,
      "pattern": "^qwen3[.-]8-max$",
      "canonical_model": "qwen3.8-max",
      "model_family": "qwen3"
    },
    {
      "id": "qwen3.7-max",
      "priority": 59,
      "pattern": "^qwen3[.-]7-max$",
      "canonical_model": "qwen3.7-max",
      "model_family": "qwen3"
    },
    {
      "id": "qwen3-coder-flash",
      "priority": 59,
      "pattern": "^qwen3-coder-flash$",
      "canonical_model": "qwen3-coder-flash",
      "model_family": "qwen3"
    },
    {
      "id": "qwen3-coder",
      "priority": 60,
      "pattern": "^qwen3-coder(?:-.*)?$",
      "canonical_model": "qwen3-coder",
      "model_family": "qwen3"
    },
    {
      "id": "qwen3-max",
      "priority": 61,
      "pattern": "^qwen3-max(?:-.*)?$",
      "canonical_model": "qwen3-max",
      "model_family": "qwen3"
    },
    {
      "id": "glm-5.4",
      "priority": 68,
      "pattern": "^glm-5[.-]4$",
      "canonical_model": "glm-5.4",
      "model_family": "glm-5"
    },
    {
      "id": "glm-5.3-flash",
      "priority": 69,
      "pattern": "^glm-5[.-]3-flash$",
      "canonical_model": "glm-5.3-flash",
      "model_family": "glm-5"
    },
    {
      "id": "glm-4.6",
      "priority": 70,
      "pattern": "^glm-4[.-]6$",
      "canonical_model": "glm-4.6",
      "model_family": "glm-4"
    },
    {
      "id": "glm-4.5",
      "priority": 71,
      "pattern": "^glm-4[.-]5$",
      "canonical_model": "glm-4.5",
      "model_family": "glm-4"
    },
    {
      "id": "minimax-m4",
      "priority": 78,
      "pattern": "^minimax-m4$",
      "canonical_model": "minimax-m4",
      "model_family": "minimax-m4"
    },
    {
      "id": "minimax-m3.1-flash",
      "priority": 79,
      "pattern": "^minimax-m3[.-]1-flash$",
      "canonical_model": "minimax-m3.1-flash",
      "model_family": "minimax-m3"
    },
    {
      "id": "minimax-m2",
      "priority": 80,
      "pattern": "^minimax-m2$",
      "canonical_model": "minimax-m2",
      "model_family": "minimax-m2"
    },
    {
      "id": "hy4-flash",
      "priority": 85,
      "pattern": "^hy4-flash$",
      "canonical_model": "hy4-flash",
      "model_family": "hy4"
    },
    {
      "id": "hy4",
      "priority": 86,
      "pattern": "^hy4$",
      "canonical_model": "hy4",
      "model_family": "hy4"
    },
    {
      "id": "grok-4",
      "priority": 90,
      "pattern": "^grok-4$",
      "canonical_model": "grok-4",
      "model_family": "grok-4"
    }
  ]
};

/** Default USD rate card per canonical model (per 1M tokens), synced 2026-12-31 from official pricing pages. */
export const DEFAULT_PRICING: Record<string, ModelPricing> = {
  "claude-3-opus": {
    "default": {
      "input_per_mtok": 15,
      "output_per_mtok": 75,
      "cache_read_per_mtok": 1.5,
      "cache_write_per_mtok": 18.75
    }
  },
  "claude-3.5-sonnet": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 3.75
    }
  },
  "claude-3.7-sonnet": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 3.75
    }
  },
  "claude-fable-5": {
    "default": {
      "input_per_mtok": 10,
      "output_per_mtok": 50,
      "cache_read_per_mtok": 1,
      "cache_write_per_mtok": 12.5
    }
  },
  "claude-fable-5.1": {
    "default": {
      "input_per_mtok": 10,
      "output_per_mtok": 50,
      "cache_read_per_mtok": 0.25,
      "cache_write_per_mtok": 12.5
    }
  },
  "claude-fable-5.2": {
    "default": {
      "input_per_mtok": 8,
      "output_per_mtok": 40,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 10
    }
  },
  "claude-haiku-4.5": {
    "default": {
      "input_per_mtok": 1,
      "output_per_mtok": 5,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 1.25
    }
  },
  "claude-haiku-5.5": {
    "default": {
      "input_per_mtok": 0.1,
      "output_per_mtok": 0.5,
      "cache_read_per_mtok": 0.01,
      "cache_write_per_mtok": 0.125
    }
  },
  "claude-opus-4": {
    "default": {
      "input_per_mtok": 15,
      "output_per_mtok": 75,
      "cache_read_per_mtok": 1.5,
      "cache_write_per_mtok": 18.75
    }
  },
  "claude-opus-4.1": {
    "default": {
      "input_per_mtok": 15,
      "output_per_mtok": 75,
      "cache_read_per_mtok": 1.5,
      "cache_write_per_mtok": 18.75
    }
  },
  "claude-opus-4.5": {
    "default": {
      "input_per_mtok": 5,
      "output_per_mtok": 25,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 6.25
    }
  },
  "claude-opus-5": {
    "default": {
      "input_per_mtok": 5,
      "output_per_mtok": 25,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 6.25
    }
  },
  "claude-opus-5.5": {
    "default": {
      "input_per_mtok": 4,
      "output_per_mtok": 20,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 5
    }
  },
  "claude-opus-5.6": {
    "default": {
      "input_per_mtok": 4,
      "output_per_mtok": 20,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 5
    }
  },
  "claude-sonnet-4": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 3.75
    }
  },
  "claude-sonnet-4.5": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 3.75
    }
  },
  "claude-sonnet-5": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 2.5
    }
  },
  "claude-sonnet-5.5": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 2.5
    }
  },
  "claude-sonnet-5.6": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 2.5
    }
  },
  "deepseek-chat": {
    "default": {
      "input_per_mtok": 0.27,
      "output_per_mtok": 1.1,
      "cache_read_per_mtok": 0.07,
      "cache_write_per_mtok": 0
    }
  },
  "deepseek-flash": {
    "default": {
      "input_per_mtok": 0.15,
      "output_per_mtok": 0.6,
      "cache_read_per_mtok": 0.003,
      "cache_write_per_mtok": 0
    },
    "time_tiers": [
      {
        "id": "peak",
        "windows": [
          {
            "days": [
              1,
              2,
              3,
              4,
              5
            ],
            "start_utc": "01:00",
            "end_utc": "04:00"
          },
          {
            "days": [
              1,
              2,
              3,
              4,
              5
            ],
            "start_utc": "06:00",
            "end_utc": "10:00"
          }
        ],
        "excluded_dates": [
          "2026-01-01",
          "2026-01-02",
          "2026-01-03",
          "2026-02-15",
          "2026-02-16",
          "2026-02-17",
          "2026-02-18",
          "2026-02-19",
          "2026-02-20",
          "2026-02-21",
          "2026-02-22",
          "2026-02-23",
          "2026-04-04",
          "2026-04-05",
          "2026-04-06",
          "2026-05-01",
          "2026-05-02",
          "2026-05-03",
          "2026-05-04",
          "2026-05-05",
          "2026-06-19",
          "2026-06-20",
          "2026-06-21",
          "2026-09-25",
          "2026-09-26",
          "2026-09-27",
          "2026-10-01",
          "2026-10-02",
          "2026-10-03",
          "2026-10-04",
          "2026-10-05",
          "2026-10-06",
          "2026-10-07",
          "2027-01-01",
          "2027-01-02",
          "2027-01-03",
          "2027-02-05",
          "2027-02-06",
          "2027-02-07",
          "2027-02-08",
          "2027-02-09",
          "2027-02-10",
          "2027-02-11",
          "2027-02-12",
          "2027-02-13",
          "2027-04-03",
          "2027-04-04",
          "2027-04-05",
          "2027-05-01",
          "2027-05-02",
          "2027-05-03",
          "2027-05-04",
          "2027-05-05",
          "2027-06-09",
          "2027-09-15",
          "2027-10-01",
          "2027-10-02",
          "2027-10-03",
          "2027-10-04",
          "2027-10-05",
          "2027-10-06",
          "2027-10-07"
        ],
        "rates": {
          "input_per_mtok": 0.3,
          "output_per_mtok": 1.2,
          "cache_read_per_mtok": 0.006,
          "cache_write_per_mtok": 0
        }
      }
    ]
  },
  "deepseek-reasoner": {
    "default": {
      "input_per_mtok": 0.55,
      "output_per_mtok": 2.19,
      "cache_read_per_mtok": 0.14,
      "cache_write_per_mtok": 0
    }
  },
  "deepseek-v3": {
    "default": {
      "input_per_mtok": 0.27,
      "output_per_mtok": 1.1,
      "cache_read_per_mtok": 0.07,
      "cache_write_per_mtok": 0
    }
  },
  "deepseek-v3.1": {
    "default": {
      "input_per_mtok": 0.27,
      "output_per_mtok": 1.1,
      "cache_read_per_mtok": 0.07,
      "cache_write_per_mtok": 0
    }
  },
  "deepseek-v4-pro": {
    "default": {
      "input_per_mtok": 0.66,
      "output_per_mtok": 1.98,
      "cache_read_per_mtok": 0.022,
      "cache_write_per_mtok": 0
    },
    "time_tiers": [
      {
        "id": "peak",
        "windows": [
          {
            "days": [
              1,
              2,
              3,
              4,
              5
            ],
            "start_utc": "01:00",
            "end_utc": "04:00"
          },
          {
            "days": [
              1,
              2,
              3,
              4,
              5
            ],
            "start_utc": "06:00",
            "end_utc": "10:00"
          }
        ],
        "excluded_dates": [
          "2026-01-01",
          "2026-01-02",
          "2026-01-03",
          "2026-02-15",
          "2026-02-16",
          "2026-02-17",
          "2026-02-18",
          "2026-02-19",
          "2026-02-20",
          "2026-02-21",
          "2026-02-22",
          "2026-02-23",
          "2026-04-04",
          "2026-04-05",
          "2026-04-06",
          "2026-05-01",
          "2026-05-02",
          "2026-05-03",
          "2026-05-04",
          "2026-05-05",
          "2026-06-19",
          "2026-06-20",
          "2026-06-21",
          "2026-09-25",
          "2026-09-26",
          "2026-09-27",
          "2026-10-01",
          "2026-10-02",
          "2026-10-03",
          "2026-10-04",
          "2026-10-05",
          "2026-10-06",
          "2026-10-07",
          "2027-01-01",
          "2027-01-02",
          "2027-01-03",
          "2027-02-05",
          "2027-02-06",
          "2027-02-07",
          "2027-02-08",
          "2027-02-09",
          "2027-02-10",
          "2027-02-11",
          "2027-02-12",
          "2027-02-13",
          "2027-04-03",
          "2027-04-04",
          "2027-04-05",
          "2027-05-01",
          "2027-05-02",
          "2027-05-03",
          "2027-05-04",
          "2027-05-05",
          "2027-06-09",
          "2027-09-15",
          "2027-10-01",
          "2027-10-02",
          "2027-10-03",
          "2027-10-04",
          "2027-10-05",
          "2027-10-06",
          "2027-10-07"
        ],
        "rates": {
          "input_per_mtok": 1.32,
          "output_per_mtok": 3.96,
          "cache_read_per_mtok": 0.044,
          "cache_write_per_mtok": 0
        }
      }
    ]
  },
  "gemini-2.0-flash": {
    "default": {
      "input_per_mtok": 0.1,
      "output_per_mtok": 0.4,
      "cache_read_per_mtok": 0.025,
      "cache_write_per_mtok": 0.1
    }
  },
  "gemini-2.5-flash": {
    "default": {
      "input_per_mtok": 0.3,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.075,
      "cache_write_per_mtok": 0.3
    }
  },
  "gemini-2.5-pro": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.3125,
      "cache_write_per_mtok": 1.25
    }
  },
  "gemini-4-carbon": {
    "default": {
      "input_per_mtok": 4,
      "output_per_mtok": 20,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 0
    }
  },
  "gemini-4-hydrogen": {
    "default": {
      "input_per_mtok": 1.5,
      "output_per_mtok": 7.5,
      "cache_read_per_mtok": 0.075,
      "cache_write_per_mtok": 0
    }
  },
  "gemini-4-neon": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.15,
      "cache_write_per_mtok": 0
    }
  },
  "gemini-helium": {
    "default": {
      "input_per_mtok": 1.5,
      "output_per_mtok": 7.5,
      "cache_read_per_mtok": 0.075,
      "cache_write_per_mtok": 0
    }
  },
  "glm-4.6": {
    "default": {
      "input_per_mtok": 0.6,
      "output_per_mtok": 2.2,
      "cache_read_per_mtok": 0.11,
      "cache_write_per_mtok": 0
    }
  },
  "glm-5.3-flash": {
    "default": {
      "input_per_mtok": 0.119424,
      "output_per_mtok": 0.417985,
      "cache_read_per_mtok": 0.034335,
      "cache_write_per_mtok": 0
    }
  },
  "glm-5.4": {
    "default": {
      "input_per_mtok": 1.194244,
      "output_per_mtok": 4.179853,
      "cache_read_per_mtok": 0.298561,
      "cache_write_per_mtok": 0
    }
  },
  "gpt-4.1": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 8,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 2
    }
  },
  "gpt-4.1-mini": {
    "default": {
      "input_per_mtok": 0.4,
      "output_per_mtok": 1.6,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 0.4
    }
  },
  "gpt-4.1-nano": {
    "default": {
      "input_per_mtok": 0.1,
      "output_per_mtok": 0.4,
      "cache_read_per_mtok": 0.025,
      "cache_write_per_mtok": 0.1
    }
  },
  "gpt-4o": {
    "default": {
      "input_per_mtok": 2.5,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 1.25,
      "cache_write_per_mtok": 2.5
    }
  },
  "gpt-4o-mini": {
    "default": {
      "input_per_mtok": 0.15,
      "output_per_mtok": 0.6,
      "cache_read_per_mtok": 0.075,
      "cache_write_per_mtok": 0.15
    }
  },
  "gpt-5": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.125,
      "cache_write_per_mtok": 1.25
    }
  },
  "gpt-5-codex": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.125,
      "cache_write_per_mtok": 1.25
    }
  },
  "gpt-5-mini": {
    "default": {
      "input_per_mtok": 0.25,
      "output_per_mtok": 2,
      "cache_read_per_mtok": 0.025,
      "cache_write_per_mtok": 0.25
    }
  },
  "gpt-5.2": {
    "default": {
      "input_per_mtok": 1.75,
      "output_per_mtok": 14,
      "cache_read_per_mtok": 0.175,
      "cache_write_per_mtok": 0
    }
  },
  "gpt-5.4": {
    "default": {
      "input_per_mtok": 2.5,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.25,
      "cache_write_per_mtok": 0
    }
  },
  "gpt-5.4-mini": {
    "default": {
      "input_per_mtok": 0.75,
      "output_per_mtok": 4.5,
      "cache_read_per_mtok": 0.075,
      "cache_write_per_mtok": 0
    }
  },
  "gpt-5.5": {
    "default": {
      "input_per_mtok": 5,
      "output_per_mtok": 30,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 0
    }
  },
  "gpt-5.6-cyber": {
    "default": {
      "input_per_mtok": 12.5,
      "output_per_mtok": 75,
      "cache_read_per_mtok": 1.25,
      "cache_write_per_mtok": 15.625
    }
  },
  "gpt-5.6-luna": {
    "default": {
      "input_per_mtok": 0.2,
      "output_per_mtok": 1.2,
      "cache_read_per_mtok": 0.02,
      "cache_write_per_mtok": 0.25
    }
  },
  "gpt-5.6-sol": {
    "default": {
      "input_per_mtok": 5,
      "output_per_mtok": 30,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 6.25
    }
  },
  "gpt-5.6-terra": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 12,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 2.5
    }
  },
  "gpt-6-astra": {
    "default": {
      "input_per_mtok": 10,
      "output_per_mtok": 50,
      "cache_read_per_mtok": 1,
      "cache_write_per_mtok": 12.5
    }
  },
  "gpt-6-cyber": {
    "default": {
      "input_per_mtok": 20,
      "output_per_mtok": 100,
      "cache_read_per_mtok": 2,
      "cache_write_per_mtok": 25
    }
  },
  "gpt-6-luna": {
    "default": {
      "input_per_mtok": 0.1,
      "output_per_mtok": 0.5,
      "cache_read_per_mtok": 0.01,
      "cache_write_per_mtok": 0.125
    }
  },
  "gpt-6-sol": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 2.5
    }
  },
  "gpt-6.1-sol": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 2.5
    }
  },
  "gpt-6.1-terra": {
    "default": {
      "input_per_mtok": 1,
      "output_per_mtok": 5,
      "cache_read_per_mtok": 0.05,
      "cache_write_per_mtok": 1.25
    }
  },
  "gpt-6.2-astra": {
    "default": {
      "input_per_mtok": 8,
      "output_per_mtok": 40,
      "cache_read_per_mtok": 0.4,
      "cache_write_per_mtok": 10
    }
  },
  "gpt-6.2-cyber": {
    "default": {
      "input_per_mtok": 40,
      "output_per_mtok": 200,
      "cache_read_per_mtok": 2,
      "cache_write_per_mtok": 50
    }
  },
  "gpt-6.2-sol": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 2.5
    }
  },
  "gpt-6.3-astra": {
    "default": {
      "input_per_mtok": 8,
      "output_per_mtok": 40,
      "cache_read_per_mtok": 0.4,
      "cache_write_per_mtok": 10
    }
  },
  "grok-4": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.75,
      "cache_write_per_mtok": 3
    }
  },
  "grok-4.20-0309-non-reasoning": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.20-0309-reasoning": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.20-multi-agent": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.3": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.5": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 6,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.6": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 6,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 0
    }
  },
  "grok-4.7": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 6,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 0
    }
  },
  "hy4": {
    "default": {
      "input_per_mtok": 0.895683,
      "output_per_mtok": 2.687048,
      "cache_read_per_mtok": 0.044784,
      "cache_write_per_mtok": 0
    }
  },
  "hy4-flash": {
    "default": {
      "input_per_mtok": 0.07464,
      "output_per_mtok": 0.298561,
      "cache_read_per_mtok": 0.002986,
      "cache_write_per_mtok": 0
    }
  },
  "kimi-k2.6": {
    "default": {
      "input_per_mtok": 0.95,
      "output_per_mtok": 4,
      "cache_read_per_mtok": 0.16,
      "cache_write_per_mtok": 0
    }
  },
  "kimi-k2.7-code": {
    "default": {
      "input_per_mtok": 0.95,
      "output_per_mtok": 4,
      "cache_read_per_mtok": 0.19,
      "cache_write_per_mtok": 0
    }
  },
  "kimi-k2.7-code-highspeed": {
    "default": {
      "input_per_mtok": 1.9,
      "output_per_mtok": 8,
      "cache_read_per_mtok": 0.38,
      "cache_write_per_mtok": 0
    }
  },
  "kimi-k3": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.3,
      "cache_write_per_mtok": 3
    }
  },
  "kimi-k3.1-pro": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 2
    }
  },
  "kimi-k3.1-pro-highspeed": {
    "default": {
      "input_per_mtok": 4,
      "output_per_mtok": 20,
      "cache_read_per_mtok": 0.2,
      "cache_write_per_mtok": 4
    }
  },
  "kimi-k3.2-flash": {
    "default": {
      "input_per_mtok": 0.3,
      "output_per_mtok": 1.2,
      "cache_read_per_mtok": 0.006,
      "cache_write_per_mtok": 0.3
    }
  },
  "minimax-m3.1-flash": {
    "default": {
      "input_per_mtok": 0.15,
      "output_per_mtok": 0.6,
      "cache_read_per_mtok": 0.015,
      "cache_write_per_mtok": 0
    }
  },
  "minimax-m4": {
    "default": {
      "input_per_mtok": 0.8,
      "output_per_mtok": 3.1,
      "cache_read_per_mtok": 0.05,
      "cache_write_per_mtok": 0
    }
  },
  "o3": {
    "default": {
      "input_per_mtok": 2,
      "output_per_mtok": 8,
      "cache_read_per_mtok": 0.5,
      "cache_write_per_mtok": 2
    }
  },
  "o4-mini": {
    "default": {
      "input_per_mtok": 1.1,
      "output_per_mtok": 4.4,
      "cache_read_per_mtok": 0.275,
      "cache_write_per_mtok": 1.1
    }
  },
  "qwen3.7-max": {
    "default": {
      "input_per_mtok": 1.791366,
      "output_per_mtok": 5.374097,
      "cache_read_per_mtok": 0.179137,
      "cache_write_per_mtok": 2.239207
    }
  },
  "qwen3.8-max": {
    "default": {
      "input_per_mtok": 1.791366,
      "output_per_mtok": 5.374097,
      "cache_read_per_mtok": 0.179137,
      "cache_write_per_mtok": 2.239207
    }
  },
  "qwen4-max": {
    "default": {
      "input_per_mtok": 1.492805,
      "output_per_mtok": 4.478414,
      "cache_read_per_mtok": 0.14928,
      "cache_write_per_mtok": 1.866006
    }
  }
};

/** Baseline catalog shipped with the shared package. */
export const DEFAULT_CATALOG: CatalogConfig = {
  version: 1,
  updated_at: DEFAULT_CATALOG_UPDATED_AT,
  normalization: DEFAULT_NORMALIZATION,
  pricing: DEFAULT_PRICING,
};

/** Convenience wrapper: normalize a raw model with the default catalog. */
export function normalizeModelWithDefault(rawModel: string): { canonical_model: string; model_family: string } {
  return normalizeModel(rawModel, DEFAULT_NORMALIZATION);
}

export interface CatalogValidationResult {
  ok: boolean;
  errors: string[];
}

function validateRates(value: unknown, label: string, errors: string[]): void {
  if (!value || typeof value !== 'object') {
    errors.push(`${label}: rates must be an object`);
    return;
  }
  const rates = value as Record<string, unknown>;
  for (const key of ['input_per_mtok', 'output_per_mtok', 'cache_read_per_mtok', 'cache_write_per_mtok']) {
    const rate = rates[key];
    if (typeof rate !== 'number' || !Number.isFinite(rate) || rate < 0 || rate > 1_000_000) {
      errors.push(`${label}.${key}: must be a finite number between 0 and 1000000`);
    }
  }
}

/**
 * Deep-validate a catalog: normalization rules compile, rule ids are unique, pricing rows are well-formed.
 * Used by the server before persisting PUT /api/v1/config/catalog and by the collector before using a cached catalog.
 */
export function validateCatalogConfig(catalog: CatalogConfig): CatalogValidationResult {
  const errors: string[] = [];
  if (!catalog || typeof catalog !== 'object') return { ok: false, errors: ['catalog must be an object'] };
  if (!Number.isInteger(catalog.version) || catalog.version < 1) errors.push('version must be a positive integer');
  if (typeof catalog.updated_at !== 'string' || Number.isNaN(Date.parse(catalog.updated_at))) {
    errors.push('updated_at must be an ISO-8601 timestamp');
  }
  try {
    compileNormalization(catalog.normalization);
  } catch (error) {
    errors.push(`normalization: ${(error as Error).message}`);
  }
  const pricing = catalog.pricing;
  if (!pricing || typeof pricing !== 'object' || Array.isArray(pricing)) {
    errors.push('pricing must be a record keyed by canonical model');
  } else {
    for (const [model, entry] of Object.entries(pricing)) {
      if (!/^[a-z0-9][a-z0-9._-]{0,79}$/i.test(model)) errors.push(`pricing: invalid canonical model key '${model}'`);
      if (!entry || typeof entry !== 'object') {
        errors.push(`pricing[${model}]: must be an object`);
        continue;
      }
      validateRates(entry.default, `pricing[${model}].default`, errors);
      if (entry.vendors !== undefined) {
        if (!entry.vendors || typeof entry.vendors !== 'object') {
          errors.push(`pricing[${model}].vendors: must be an object`);
        } else {
          for (const [vendor, vendorRates] of Object.entries(entry.vendors)) {
            validateRates(vendorRates, `pricing[${model}].vendors[${vendor}]`, errors);
          }
        }
      }
      if (entry.time_tiers !== undefined) {
        if (!Array.isArray(entry.time_tiers)) {
          errors.push(`pricing[${model}].time_tiers: must be an array`);
        } else if (entry.time_tiers.length > 8) {
          errors.push(`pricing[${model}].time_tiers: at most 8 time tiers are supported`);
        } else {
          const seenTiers = new Set<string>();
          entry.time_tiers.forEach((tier, tierIndex) => {
            const label = `pricing[${model}].time_tiers[${tierIndex}]`;
            if (!tier || typeof tier !== 'object') {
              errors.push(`${label}: must be an object`);
              return;
            }
            if (typeof tier.id !== 'string' || !/^[a-z0-9][a-z0-9_-]{0,31}$/.test(tier.id)) {
              errors.push(`${label}.id: must be lowercase letters, digits, "_" or "-" (max 32 chars)`);
            } else if (seenTiers.has(tier.id)) {
              errors.push(`${label}.id: duplicate time tier id '${tier.id}'`);
            } else {
              seenTiers.add(tier.id);
            }
            validateRates(tier.rates, `${label}.rates`, errors);
            if (!Array.isArray(tier.windows) || tier.windows.length === 0 || tier.windows.length > 16) {
              errors.push(`${label}.windows: must contain between 1 and 16 windows`);
            } else {
              tier.windows.forEach((window, windowIndex) => {
                const wLabel = `${label}.windows[${windowIndex}]`;
                if (!window || typeof window !== 'object') {
                  errors.push(`${wLabel}: must be an object`);
                  return;
                }
                if (
                  !Array.isArray(window.days) ||
                  window.days.length === 0 ||
                  window.days.length > 7 ||
                  !window.days.every((day) => Number.isInteger(day) && day >= 1 && day <= 7)
                ) {
                  errors.push(`${wLabel}.days: must be a non-empty array of ISO weekdays 1..7`);
                }
                const toMinutes = (value: unknown): number | null => {
                  if (typeof value !== 'string') return null;
                  const match = /^(\d{1,2}):(\d{2})$/.exec(value);
                  if (!match) return null;
                  const h = Number(match[1]);
                  const m = Number(match[2]);
                  if (h === 24 && m === 0) return 1440;
                  if (h < 0 || h > 23 || m < 0 || m > 59) return null;
                  return h * 60 + m;
                };
                const start = toMinutes(window.start_utc);
                const end = toMinutes(window.end_utc);
                if (start === null || start >= 1440) errors.push(`${wLabel}.start_utc: must be HH:MM in UTC`);
                if (end === null || end <= 0) errors.push(`${wLabel}.end_utc: must be HH:MM in UTC (24:00 allowed)`);
                if (start !== null && end !== null && end <= start) {
                  errors.push(`${wLabel}: end_utc must be later than start_utc`);
                }
              });
            }
            if (tier.excluded_dates !== undefined) {
              if (
                !Array.isArray(tier.excluded_dates) ||
                tier.excluded_dates.length > 200 ||
                !tier.excluded_dates.every((date) => typeof date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(date))
              ) {
                errors.push(`${label}.excluded_dates: must be an array of YYYY-MM-DD strings (max 200)`);
              }
            }
          });
        }
      }
    }
  }
  return { ok: errors.length === 0, errors };
}

/** Type-only re-export helper for consumers constructing rules programmatically. */
export type { NormalizationRule };
