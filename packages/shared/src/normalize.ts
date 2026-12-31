import type { NormalizationAlias, NormalizationConfig, NormalizationRule } from './types.js';

/** Maximum cleaned-name length fed to regex rules (defensive bound). */
const MAX_MODEL_NAME_LENGTH = 200;
const MAX_RULES = 500;
const MAX_PATTERN_LENGTH = 300;

/** Dotted leading segments that come from cloud regions / vendor namespaces, stripped during cleaning. */
const DOTTED_PREFIXES = new Set([
  'us', 'eu', 'ap', 'apac', 'global', 'ca', 'jp', 'uk', 'au',
  'anthropic', 'openai', 'google', 'deepseek', 'moonshot', 'minimax', 'qwen',
  'meta', 'llama', 'mistralai', 'mistral', 'xai', 'x-ai', 'z-ai', 'zhipu',
  'cohere', 'amazon', 'bedrock', 'azure', 'vertex', 'vertex-ai', 'alibaba', 'dashscope',
  'baidu', 'bytedance',
]);

/**
 * Clean a raw model identifier before alias/rule matching:
 * - lowercase, trim, drop bracketed context tags ([1m], [200k]);
 * - drop query/fragment, treat `~` as a path separator, drop `custom_provider:` prefix;
 * - keep only the last `/` segment (strips registry / vendor / publisher prefixes);
 * - drop trailing variant markers (:free, :beta, :thinking, ...);
 * - strip leading dotted region/vendor prefixes (us.anthropic., anthropic., ...);
 * - strip trailing `-vN[:M]`, snapshot dates (`-YYYY-MM-DD`, `-YYYYMMDD`, `-NNNN`) and `-latest`.
 * The raw model string itself is preserved separately in `UsageEvent.raw_model`.
 */
export function cleanModelName(raw: string | null | undefined): string {
  if (typeof raw !== 'string') return '';
  let s = raw.trim().toLowerCase();
  if (!s) return '';
  s = s.replace(/\[[a-z0-9._-]+\]/g, '');
  s = (s.split('?')[0] ?? '').split('#')[0] ?? '';
  s = s.replace(/~/g, '/');
  s = s.replace(/^custom_provider:/, '');
  const segments = s.split('/').filter((segment) => segment.length > 0);
  s = segments.length > 0 ? (segments[segments.length - 1] ?? '') : '';
  s = s.replace(/^@+/, '');
  s = s.replace(/:(free|beta|extended|thinking|online|nitro|floor)$/, '');
  while (true) {
    const dot = s.indexOf('.');
    if (dot <= 0) break;
    const head = s.slice(0, dot);
    if (!DOTTED_PREFIXES.has(head)) break;
    const rest = s.slice(dot + 1);
    if (!rest) break;
    s = rest;
  }
  s = s.replace(/-v\d+:\d+$/, '');
  s = s.replace(/(?<=\d)-v\d+$/, '');
  s = s.replace(/-\d{4}-\d{2}-\d{2}$/, '');
  s = s.replace(/-\d{8}$/, '');
  s = s.replace(/-\d{4}$/, '');
  s = s.replace(/-latest$/, '');
  // Reasoning-effort suffixes describe how a model was invoked, not a distinct billable model.
  s = s.replace(/-(?:tiered-(?:minimal|low|medium|high|xhigh)|minimal|low|medium|high|xhigh)$/, '');
  s = s.replace(/-+$/, '');
  if (s.length > MAX_MODEL_NAME_LENGTH) s = s.slice(0, MAX_MODEL_NAME_LENGTH);
  return s;
}

function sanitizeModelId(value: string): string {
  const cleaned = value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9._-]+/g, '-')
    .replace(/^[-._]+/, '')
    .replace(/[-._]+$/, '')
    .slice(0, 80);
  return cleaned || 'unknown';
}

/**
 * Heuristic family derivation used for unknown models (and documented family conventions):
 * e.g. claude-sonnet-4.5→claude-4, gpt-4o→gpt-4o, gpt-4.1-mini→gpt-4.1, o3→o-series,
 * gemini-2.5-pro→gemini-2.5, deepseek-v4.1-flash→deepseek-v4, kimi-k2-thinking→kimi-k2.
 */
export function deriveModelFamily(canonicalModel: string): string {
  const s = canonicalModel.trim().toLowerCase();
  if (!s || s === 'unknown') return 'unknown';
  if (/^claude-(?:sonnet|opus|haiku|fable)-5/.test(s) || /^claude-5/.test(s)) return 'claude-5';
  if (/^claude-(?:sonnet|opus|haiku)-4/.test(s) || /^claude-4/.test(s)) return 'claude-4';
  if (/^claude-3[.-]5/.test(s)) return 'claude-3.5';
  if (/^claude-3[.-]7/.test(s)) return 'claude-3.7';
  if (/^claude-3/.test(s)) return 'claude-3';
  if (/^claude-2/.test(s)) return 'claude-2';
  if (/^claude/.test(s)) return 'claude';
  if (/^gpt-5/.test(s)) return 'gpt-5';
  if (/^gpt-4\.1/.test(s)) return 'gpt-4.1';
  if (/^gpt-4o/.test(s)) return 'gpt-4o';
  if (/^gpt-4/.test(s)) return 'gpt-4';
  const gpt = /^gpt-(\d+(?:\.\d+)?)/.exec(s);
  if (gpt) return `gpt-${gpt[1]}`;
  if (/^o\d(?:-|$)/.test(s)) return 'o-series';
  const gemini = /^gemini-(\d+\.\d+)/.exec(s) ?? /^gemini-(\d+)/.exec(s);
  if (gemini) return `gemini-${gemini[1]}`;
  if (/^gemini/.test(s)) return 'gemini';
  const deepseekV = /^deepseek-v(\d+)/.exec(s);
  if (deepseekV) return `deepseek-v${deepseekV[1]}`;
  if (/^deepseek-(?:flash|pro)/.test(s)) return 'deepseek-v4';
  if (/^deepseek-(?:reasoner|r1)/.test(s)) return 'deepseek-r1';
  if (/^deepseek/.test(s)) return 'deepseek';
  const kimiK = /^kimi-k(\d+)/.exec(s);
  if (kimiK) return `kimi-k${kimiK[1]}`;
  if (/^kimi/.test(s)) return 'kimi';
  const qwen = /^qwen[-_]?(\d+)/.exec(s);
  if (qwen) return `qwen${qwen[1]}`;
  if (/^qwen/.test(s)) return 'qwen';
  const glm = /^glm-(\d+)/.exec(s);
  if (glm) return `glm-${glm[1]}`;
  const minimax = /^minimax-m(\d+)/.exec(s);
  if (minimax) return `minimax-m${minimax[1]}`;
  const grok = /^grok-(\d+)/.exec(s);
  if (grok) return `grok-${grok[1]}`;
  const mimo = /^mimo-v(\d+(?:\.\d+)?)/.exec(s);
  if (mimo) return `mimo-v${mimo[1]}`;
  const head = s.split(/[-.]/)[0] ?? '';
  return sanitizeModelId(head);
}

/** How a model name was resolved. */
export interface ModelResolution {
  canonical_model: string;
  model_family: string;
  matched: 'exact' | 'rule' | 'fallback';
  rule_id?: string;
}

/** A compiled normalization configuration (regex objects built once, rules sorted by priority). */
export interface CompiledNormalization {
  config: NormalizationConfig;
  exact: Map<string, NormalizationAlias>;
  rules: Array<{ rule: NormalizationRule; regex: RegExp }>;
}

const compileCache = new WeakMap<NormalizationConfig, CompiledNormalization>();

/** Validate a single normalization rule's shape and compile its regex. Throws descriptive errors. */
export function compileRule(rule: NormalizationRule): { rule: NormalizationRule; regex: RegExp } {
  if (!rule || typeof rule !== 'object') throw new Error('normalization rule must be an object');
  if (typeof rule.id !== 'string' || !rule.id.trim()) throw new Error('normalization rule is missing id');
  if (typeof rule.pattern !== 'string' || rule.pattern.length === 0) {
    throw new Error(`normalization rule ${rule.id}: pattern is required`);
  }
  if (rule.pattern.length > MAX_PATTERN_LENGTH) {
    throw new Error(`normalization rule ${rule.id}: pattern exceeds ${MAX_PATTERN_LENGTH} characters`);
  }
  const flags = rule.flags ?? '';
  if (!/^[ims]*$/.test(flags)) throw new Error(`normalization rule ${rule.id}: unsupported regex flags '${flags}'`);
  if (typeof rule.canonical_model !== 'string' || !rule.canonical_model.trim()) {
    throw new Error(`normalization rule ${rule.id}: canonical_model is required`);
  }
  if (typeof rule.model_family !== 'string' || !rule.model_family.trim()) {
    throw new Error(`normalization rule ${rule.id}: model_family is required`);
  }
  let regex: RegExp;
  try {
    regex = new RegExp(rule.pattern, flags);
  } catch (error) {
    throw new Error(`normalization rule ${rule.id}: invalid regex (${(error as Error).message})`);
  }
  return { rule, regex };
}

/**
 * Compile (and cache per config object) the normalization configuration.
 * Rules are evaluated in ascending `priority`; disabled rules are skipped; rule ids must be unique.
 */
export function compileNormalization(config: NormalizationConfig): CompiledNormalization {
  const cached = compileCache.get(config);
  if (cached) return cached;
  if (!config || typeof config !== 'object') throw new Error('normalization config must be an object');
  const exact = new Map<string, NormalizationAlias>();
  for (const [key, value] of Object.entries(config.exact ?? {})) {
    const cleanedKey = cleanModelName(key) || key.trim().toLowerCase();
    if (!cleanedKey) continue;
    if (!value || typeof value.canonical_model !== 'string' || !value.canonical_model.trim()) continue;
    exact.set(cleanedKey, value);
  }
  const sourceRules = Array.isArray(config.rules) ? config.rules : [];
  if (sourceRules.length > MAX_RULES) throw new Error(`too many normalization rules (max ${MAX_RULES})`);
  const seenIds = new Set<string>();
  const enabled = sourceRules
    .filter((rule) => rule && rule.enabled !== false)
    .slice()
    .sort((a, b) => (a.priority ?? 0) - (b.priority ?? 0));
  const rules = enabled.map((rule) => {
    if (seenIds.has(rule.id)) throw new Error(`duplicate normalization rule id: ${rule.id}`);
    seenIds.add(rule.id);
    return compileRule(rule);
  });
  const compiled: CompiledNormalization = { config, exact, rules };
  compileCache.set(config, compiled);
  return compiled;
}

/** Resolve a raw model name to canonical model / family with match provenance. */
export function resolveModel(rawModel: string, config: NormalizationConfig): ModelResolution {
  const cleaned = cleanModelName(rawModel);
  if (!cleaned) return { canonical_model: 'unknown', model_family: 'unknown', matched: 'fallback' };
  const compiled = compileNormalization(config);
  const exact = compiled.exact.get(cleaned);
  if (exact) {
    return {
      canonical_model: sanitizeModelId(exact.canonical_model),
      model_family: sanitizeModelId(exact.model_family),
      matched: 'exact',
    };
  }
  for (const { rule, regex } of compiled.rules) {
    regex.lastIndex = 0;
    if (regex.test(cleaned)) {
      return {
        canonical_model: sanitizeModelId(rule.canonical_model),
        model_family: sanitizeModelId(rule.model_family),
        matched: 'rule',
        rule_id: rule.id,
      };
    }
  }
  const canonical = sanitizeModelId(cleaned);
  return { canonical_model: canonical, model_family: deriveModelFamily(canonical), matched: 'fallback' };
}

/** Resolve a raw model name to `{ canonical_model, model_family }`. */
export function normalizeModel(rawModel: string, config: NormalizationConfig): { canonical_model: string; model_family: string } {
  const resolved = resolveModel(rawModel, config);
  return { canonical_model: resolved.canonical_model, model_family: resolved.model_family };
}
