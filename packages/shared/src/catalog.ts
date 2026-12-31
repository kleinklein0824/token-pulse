import type { CatalogConfig, ModelPricing, NormalizationConfig, NormalizationRule } from './types.js';
import { compileNormalization, normalizeModel } from './normalize.js';

/** Baseline catalog release timestamp (server replaces this on PUT /api/v1/config/catalog). */
export const DEFAULT_CATALOG_UPDATED_AT = '2026-01-01T00:00:00.000Z';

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
      "id": "claude-opus-4.5",
      "priority": 10,
      "pattern": "^claude-opus-4[.-]5$",
      "canonical_model": "claude-opus-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "claude-opus-4.1",
      "priority": 11,
      "pattern": "^claude-opus-4[.-]1$",
      "canonical_model": "claude-opus-4.1",
      "model_family": "claude-4"
    },
    {
      "id": "claude-opus-4",
      "priority": 12,
      "pattern": "^claude-opus-4$",
      "canonical_model": "claude-opus-4",
      "model_family": "claude-4"
    },
    {
      "id": "claude-sonnet-4.5",
      "priority": 13,
      "pattern": "^claude-sonnet-4[.-]5$",
      "canonical_model": "claude-sonnet-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "claude-sonnet-4",
      "priority": 14,
      "pattern": "^claude-sonnet-4$",
      "canonical_model": "claude-sonnet-4",
      "model_family": "claude-4"
    },
    {
      "id": "claude-haiku-4.5",
      "priority": 15,
      "pattern": "^claude-haiku-4[.-]5$",
      "canonical_model": "claude-haiku-4.5",
      "model_family": "claude-4"
    },
    {
      "id": "claude-3.5-sonnet",
      "priority": 16,
      "pattern": "^claude-3[.-]5-sonnet$",
      "canonical_model": "claude-3.5-sonnet",
      "model_family": "claude-3.5"
    },
    {
      "id": "claude-3.7-sonnet",
      "priority": 17,
      "pattern": "^claude-3[.-]7-sonnet$",
      "canonical_model": "claude-3.7-sonnet",
      "model_family": "claude-3.7"
    },
    {
      "id": "claude-3-opus",
      "priority": 18,
      "pattern": "^claude-3-opus$",
      "canonical_model": "claude-3-opus",
      "model_family": "claude-3"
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
      "id": "deepseek-v4.1-flash",
      "priority": 40,
      "pattern": "^deepseek-v4\\.1-flash$",
      "canonical_model": "deepseek-v4.1-flash",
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
      "id": "kimi-k3.2-flash",
      "priority": 50,
      "pattern": "^kimi-k3\\.2-flash$",
      "canonical_model": "kimi-k3.2-flash",
      "model_family": "kimi-k3"
    },
    {
      "id": "kimi-k2-thinking",
      "priority": 51,
      "pattern": "^kimi-k2(?:-\\d{4})?-thinking$",
      "canonical_model": "kimi-k2-thinking",
      "model_family": "kimi-k2"
    },
    {
      "id": "kimi-k2",
      "priority": 52,
      "pattern": "^kimi-k2(?:-\\d{4})?(?:-preview)?$",
      "canonical_model": "kimi-k2",
      "model_family": "kimi-k2"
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
      "id": "glm-4.6",
      "priority": 70,
      "pattern": "^glm-4\\.6$",
      "canonical_model": "glm-4.6",
      "model_family": "glm-4"
    },
    {
      "id": "glm-4.5",
      "priority": 71,
      "pattern": "^glm-4\\.5$",
      "canonical_model": "glm-4.5",
      "model_family": "glm-4"
    },
    {
      "id": "minimax-m2",
      "priority": 80,
      "pattern": "^minimax-m2$",
      "canonical_model": "minimax-m2",
      "model_family": "minimax-m2"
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

/** Default USD rate card per canonical model (per 1M tokens). No vendor-specific overrides by default. */
export const DEFAULT_PRICING: Record<string, ModelPricing> = {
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
  "claude-haiku-4.5": {
    "default": {
      "input_per_mtok": 1,
      "output_per_mtok": 5,
      "cache_read_per_mtok": 0.1,
      "cache_write_per_mtok": 1.25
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
  "claude-3-opus": {
    "default": {
      "input_per_mtok": 15,
      "output_per_mtok": 75,
      "cache_read_per_mtok": 1.5,
      "cache_write_per_mtok": 18.75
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
  "gpt-5": {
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
  "gpt-5-codex": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.125,
      "cache_write_per_mtok": 1.25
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
  "gemini-2.5-pro": {
    "default": {
      "input_per_mtok": 1.25,
      "output_per_mtok": 10,
      "cache_read_per_mtok": 0.3125,
      "cache_write_per_mtok": 1.25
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
  "gemini-2.0-flash": {
    "default": {
      "input_per_mtok": 0.1,
      "output_per_mtok": 0.4,
      "cache_read_per_mtok": 0.025,
      "cache_write_per_mtok": 0.1
    }
  },
  "deepseek-v4.1-flash": {
    "default": {
      "input_per_mtok": 0.27,
      "output_per_mtok": 1.1,
      "cache_read_per_mtok": 0.07,
      "cache_write_per_mtok": 0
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
  "kimi-k2": {
    "default": {
      "input_per_mtok": 0.6,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.15,
      "cache_write_per_mtok": 0.6
    }
  },
  "kimi-k2-thinking": {
    "default": {
      "input_per_mtok": 0.6,
      "output_per_mtok": 2.5,
      "cache_read_per_mtok": 0.15,
      "cache_write_per_mtok": 0.6
    }
  },
  "qwen3-coder": {
    "default": {
      "input_per_mtok": 0.3,
      "output_per_mtok": 1.2,
      "cache_read_per_mtok": 0.03,
      "cache_write_per_mtok": 0.3
    }
  },
  "qwen3-max": {
    "default": {
      "input_per_mtok": 1.2,
      "output_per_mtok": 6,
      "cache_read_per_mtok": 0.24,
      "cache_write_per_mtok": 1.2
    }
  },
  "glm-4.6": {
    "default": {
      "input_per_mtok": 0.6,
      "output_per_mtok": 2.2,
      "cache_read_per_mtok": 0.11,
      "cache_write_per_mtok": 0.6
    }
  },
  "minimax-m2": {
    "default": {
      "input_per_mtok": 0.3,
      "output_per_mtok": 1.2,
      "cache_read_per_mtok": 0.03,
      "cache_write_per_mtok": 0.3
    }
  },
  "grok-4": {
    "default": {
      "input_per_mtok": 3,
      "output_per_mtok": 15,
      "cache_read_per_mtok": 0.75,
      "cache_write_per_mtok": 3
    }
  }
};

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
    }
  }
  return { ok: errors.length === 0, errors };
}

/** Type-only re-export helper for consumers constructing rules programmatically. */
export type { NormalizationRule };
