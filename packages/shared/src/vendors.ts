import { PROVIDER_TYPES } from './constants.js';
import type { ProviderType } from './constants.js';
import type { VendorMapEntry } from './types.js';

/** A built-in vendor recognition definition. Hostnames are public official API endpoints. */
export interface VendorDefinition {
  vendor: string;
  provider_type: ProviderType;
  /** Provider hints / routing prefixes / friendly aliases that identify this vendor. */
  aliases: string[];
  hosts?: string[];
  host_suffixes?: string[];
  host_regexes?: string[];
}

/**
 * Built-in vendor registry. Order matters only for display; matching uses exact host, suffix or regex.
 * `local-ollama` / `local-lmstudio` / `local-proxy` / `relay-custom` / `unknown` are handled by
 * `inferVendorContext` after hint / endpoint / loopback analysis.
 */
export const BUILTIN_VENDORS: VendorDefinition[] = [
  {
    vendor: 'anthropic',
    provider_type: 'official',
    aliases: ['anthropic', 'anthropic-official', 'claude'],
    hosts: ['api.anthropic.com'],
  },
  {
    vendor: 'openai',
    provider_type: 'official',
    aliases: ['openai'],
    hosts: ['api.openai.com'],
  },
  {
    vendor: 'google',
    provider_type: 'official',
    aliases: ['google', 'google-ai', 'googleai', 'gemini', 'google-ai-studio', 'ai-studio'],
    hosts: ['generativelanguage.googleapis.com'],
  },
  {
    vendor: 'vertex',
    provider_type: 'cloud_platform',
    aliases: ['vertex', 'vertex-ai', 'vertexai', 'google-vertex'],
    hosts: ['aiplatform.googleapis.com'],
    host_regexes: ['^[a-z0-9-]+-aiplatform\\.googleapis\\.com$'],
  },
  {
    vendor: 'azure',
    provider_type: 'cloud_platform',
    aliases: ['azure', 'azure-openai', 'azureai', 'azure-ai'],
    hosts: ['models.inference.ai.azure.com'],
    host_suffixes: ['.openai.azure.com', '.cognitiveservices.azure.com', '.services.ai.azure.com'],
  },
  {
    vendor: 'bedrock',
    provider_type: 'cloud_platform',
    aliases: ['bedrock', 'aws-bedrock', 'aws'],
    host_regexes: ['^bedrock(?:-runtime)?\\.[a-z0-9-]+\\.amazonaws\\.com(?:\\.cn)?$', '^bedrock\\.amazonaws\\.com(?:\\.cn)?$'],
  },
  {
    vendor: 'openrouter',
    provider_type: 'aggregator',
    aliases: ['openrouter', 'openrouter-ai', 'op'],
    hosts: ['openrouter.ai'],
  },
  {
    vendor: 'together',
    provider_type: 'aggregator',
    aliases: ['together', 'together-ai', 'togetherai'],
    hosts: ['api.together.xyz', 'api.together.ai'],
  },
  {
    vendor: 'fireworks',
    provider_type: 'aggregator',
    aliases: ['fireworks', 'fireworks-ai', 'fireworksai'],
    hosts: ['api.fireworks.ai'],
  },
  {
    vendor: 'groq',
    provider_type: 'cloud_platform',
    aliases: ['groq'],
    hosts: ['api.groq.com'],
  },
  {
    vendor: 'deepseek',
    provider_type: 'official',
    aliases: ['deepseek', 'deepseek-official', 'deepseek-account', 'deepseek-platform'],
    hosts: ['api.deepseek.com'],
  },
  {
    vendor: 'moonshot',
    provider_type: 'official',
    aliases: ['moonshot', 'moonshot-ai', 'kimi'],
    hosts: ['api.moonshot.cn', 'api.moonshot.ai'],
  },
  {
    vendor: 'minimax',
    provider_type: 'official',
    aliases: ['minimax', 'minimaxi', 'minimax-ai'],
    hosts: ['api.minimax.chat', 'api.minimaxi.com', 'api.minimax.io'],
  },
  {
    vendor: 'xai',
    provider_type: 'official',
    aliases: ['xai', 'x-ai', 'xai-grok', 'grok'],
    hosts: ['api.x.ai'],
  },
  {
    vendor: 'zhipu',
    provider_type: 'official',
    aliases: ['zhipu', 'zhipu-ai', 'bigmodel', 'z-ai', 'zai', 'glm'],
    hosts: ['open.bigmodel.cn', 'api.z.ai'],
  },
  {
    vendor: 'alibaba',
    provider_type: 'cloud_platform',
    aliases: ['alibaba', 'alibaba-cloud', 'aliyun', 'dashscope', 'qwen', 'bailian', 'bailian-token-plan', 'aliyun-bailian'],
    hosts: ['dashscope.aliyuncs.com', 'dashscope-intl.aliyuncs.com'],
  },
  {
    // Aliyun Bailian Token Plan is a separate subscription product (Credits, no public per-token price).
    // It is registered as its own vendor so usage is not mixed with regular DashScope API billing.
    vendor: 'bailian-token-plan',
    provider_type: 'cloud_platform',
    aliases: ['bailian-token-plan', 'bailian-token'],
    hosts: [],
  },
  {
    // Third-party New API relay at d1api.xin; resells models with its own multipliers. Never an official model API.
    vendor: 'd1',
    provider_type: 'relay',
    aliases: ['d1', 'd1-gpt', 'd1-api'],
    hosts: ['d1api.xin'],
  },
  {
    // OpenDesign Router (go.opendesign.cn): coding-plan quota plus public CNY per-token pricing.
    vendor: 'opendesign-go',
    provider_type: 'aggregator',
    aliases: ['opendesign-go', 'opendesign', 'opendesign-router'],
    hosts: ['go.opendesign.cn', 'router.open-design.ai', 'api.opendesign.cn'],
  },
  {
    // Tencent WorkBuddy: first-party AI agent subscription billed in Credits (no public per-token price).
    vendor: 'workbuddy',
    provider_type: 'cloud_platform',
    aliases: ['workbuddy', 'workbuddy-ai', 'workbuddy-cn', 'tencent-workbuddy'],
    hosts: [],
  },
  {
    // Magpie is a local routing gateway (MIT, 127.0.0.1:3425). It is only reported when the upstream
    // route cannot be resolved to a known provider through the model routing prefix.
    vendor: 'magpie',
    provider_type: 'local',
    aliases: ['magpie', 'local-magpie'],
    hosts: [],
  },
  {
    vendor: 'local-llamacpp',
    provider_type: 'local',
    aliases: ['llamacpp', 'llama-cpp', 'local-llamacpp'],
    hosts: [],
  },
  {
    vendor: 'mistral',
    provider_type: 'official',
    aliases: ['mistral', 'mistralai', 'mistral-ai'],
    hosts: ['api.mistral.ai'],
  },
  {
    vendor: 'local-ollama',
    provider_type: 'local',
    aliases: ['ollama', 'local-ollama'],
  },
  {
    vendor: 'local-lmstudio',
    provider_type: 'local',
    aliases: ['lmstudio', 'lm-studio', 'local-lmstudio'],
  },
  {
    vendor: 'local-proxy',
    provider_type: 'relay',
    aliases: ['local-proxy'],
  },
  {
    vendor: 'relay-custom',
    provider_type: 'relay',
    aliases: ['relay-custom', 'relay'],
  },
  {
    vendor: 'unknown',
    provider_type: 'unknown',
    aliases: [],
  },
];

const BUILTIN_BY_VENDOR = new Map(BUILTIN_VENDORS.map((definition) => [definition.vendor, definition]));
const BUILTIN_ALIAS_INDEX = new Map<string, VendorDefinition>();
for (const definition of BUILTIN_VENDORS) {
  for (const alias of definition.aliases) BUILTIN_ALIAS_INDEX.set(alias, definition);
}

const LOOPBACK_HOSTS = new Set(['localhost', '::1', '0.0.0.0']);
const OLLAMA_PORTS = new Set([11434]);
const LMSTUDIO_PORTS = new Set([1234]);

/** Normalized endpoint hint: only hostname + port + loopback flag. Path, query and credentials are discarded. */
export interface EndpointHint {
  host: string;
  port: number | null;
  is_loopback: boolean;
}

export function isLoopbackHost(host: string): boolean {
  const normalized = host.toLowerCase();
  return LOOPBACK_HOSTS.has(normalized) || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(normalized);
}

/**
 * Extract only the hostname from a provider endpoint or base URL. Never returns path, query, fragment or userinfo.
 * Accepts `https://host[:port]/...`, `host[:port]/...` or a bare hostname. Returns null when unparseable.
 */
export function parseEndpointHint(endpoint: string | null | undefined): EndpointHint | null {
  if (typeof endpoint !== 'string') return null;
  let raw = endpoint.trim();
  if (!raw) return null;
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(raw)) raw = `http://${raw}`;
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    return null;
  }
  if (!['http:', 'https:', 'grpc:', 'grpcs:'].includes(url.protocol)) return null;
  let host = url.hostname.toLowerCase();
  if (host.startsWith('[') && host.endsWith(']')) host = host.slice(1, -1);
  host = host.replace(/\.$/, '');
  if (!host) return null;
  const portNumber = url.port ? Number.parseInt(url.port, 10) : Number.NaN;
  const port = Number.isFinite(portNumber) && portNumber > 0 ? portNumber : null;
  return { host, port, is_loopback: isLoopbackHost(host) };
}

/** Hostname-only view of an endpoint (safe to compare against the built-in host lists). */
export function canonicalizeHost(endpoint: string | null | undefined): string | null {
  const hint = parseEndpointHint(endpoint);
  return hint ? hint.host : null;
}

/** Resolve a provider hint or routing prefix to a built-in vendor definition. */
export function matchBuiltinVendorByAlias(alias: string): VendorDefinition | undefined {
  const key = normalizeHint(alias);
  if (!key) return undefined;
  return BUILTIN_ALIAS_INDEX.get(key);
}

/** Resolve an endpoint hostname to a built-in vendor definition (public hosts only). */
export function matchBuiltinVendorByHost(host: string): VendorDefinition | undefined {
  const normalized = host.toLowerCase();
  if (!normalized || isLoopbackHost(normalized)) return undefined;
  for (const definition of BUILTIN_VENDORS) {
    if (definition.hosts?.includes(normalized)) return definition;
    if (definition.host_suffixes?.some((suffix) => normalized.endsWith(suffix))) return definition;
    if (definition.host_regexes?.some((pattern) => new RegExp(pattern).test(normalized))) return definition;
  }
  return undefined;
}

export function getBuiltinVendor(vendor: string): VendorDefinition | undefined {
  return BUILTIN_BY_VENDOR.get(vendor);
}

export function isProviderType(value: unknown): value is ProviderType {
  return typeof value === 'string' && (PROVIDER_TYPES as readonly string[]).includes(value);
}

function normalizeHint(hint: string | null | undefined): string {
  if (typeof hint !== 'string') return '';
  return hint
    .trim()
    .toLowerCase()
    .replace(/^["']+|["']+$/g, '')
    .replace(/[\s_]+/g, '-')
    .replace(/\/+$/, '');
}

function looksLikeHost(value: string): boolean {
  return /^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?(?::\d+)?(?:\/.*)?$/i.test(value) && value.includes('.');
}

/** Extract the routing namespace of a raw model name, e.g. `custom_provider:magpie/workbuddy~minimax-m4` → `magpie`. */
export function extractModelPrefix(rawModel: string | null | undefined): string {
  if (typeof rawModel !== 'string') return '';
  let value = rawModel.trim();
  if (!value) return '';
  value = value.replace(/^custom_provider:/i, '');
  const parts = value.split(/[/~]/).map((part) => part.trim()).filter(Boolean);
  let first = parts[0] ?? '';
  // Magpie routes are often nested (`magpie/workbuddy/kimi-k3.2-flash`, `magpie/d1~model`): the
  // first segment names the local gateway, the next one is the upstream billing channel.
  if (/^(magpie|local-magpie)$/i.test(first) && parts.length > 1) first = parts[1] ?? first;
  return normalizeHint(first);
}

export type VendorMatchSource = 'vendor_map' | 'provider_hint' | 'endpoint_host' | 'model_prefix' | 'loopback' | 'fallback';

/** Input for vendor inference. Every field is optional; raw URLs are never echoed back. */
export interface InferVendorInput {
  /** Base URL from harness config / env / log metadata (only the hostname is inspected). */
  endpointUrl?: string | null;
  /** Provider / channel hint from harness metadata (e.g. Codex `model_provider`, dsh `source.provider`). */
  providerHint?: string | null;
  /** Routing alias prefix of the model name (e.g. Kimi `profile.bind.modelAlias` prefix, MiniMax `custom_provider:<alias>/`). */
  modelPrefix?: string | null;
  /** User-defined custom relay bindings (local config only; never uploaded). */
  vendorMap?: VendorMapEntry[] | null;
}

/** Resolved vendor attribution. Contains no endpoint, host, path or credential. */
export interface ResolvedVendorContext {
  provider_vendor: string;
  provider_type: ProviderType;
  matched_by: VendorMatchSource;
  /** Collector-side cost multiplier from vendor-map (not part of the UsageEvent). */
  multiplier?: number;
}

function contextFromDefinition(definition: VendorDefinition, matchedBy: VendorMatchSource): ResolvedVendorContext {
  return { provider_vendor: definition.vendor, provider_type: definition.provider_type, matched_by: matchedBy };
}

type VendorMapStage = 'host' | 'prefix' | 'hint';

function resolveVendorMapEntry(entry: VendorMapEntry, endpoint: EndpointHint | null, hint: string, prefix: string, stage: VendorMapStage): ResolvedVendorContext | null {
  if (!entry || typeof entry !== 'object') return null;
  if (typeof entry.vendor !== 'string' || !entry.vendor.trim()) return null;
  if (!isProviderType(entry.provider_type)) return null;
  let matched = false;
  if (stage === 'host' && entry.host && endpoint) {
    const entryEndpoint = parseEndpointHint(entry.host);
    if (entryEndpoint && entryEndpoint.host === endpoint.host) {
      if (entryEndpoint.port === null || entryEndpoint.port === endpoint.port) matched = true;
    }
  }
  if (stage === 'prefix' && entry.alias && prefix) {
    const alias = normalizeHint(entry.alias);
    if (alias && alias === prefix) matched = true;
  }
  if (stage === 'hint' && entry.alias && hint) {
    const alias = normalizeHint(entry.alias);
    if (alias && alias === hint) matched = true;
  }
  if (!matched) return null;
  const result: ResolvedVendorContext = {
    provider_vendor: entry.vendor.trim(),
    provider_type: entry.provider_type,
    matched_by: 'vendor_map',
  };
  if (typeof entry.multiplier === 'number' && Number.isFinite(entry.multiplier) && entry.multiplier > 0) {
    result.multiplier = entry.multiplier;
  }
  return result;
}

/**
 * Infer the provider vendor / provider type for a usage record from non-sensitive hints only:
 *   1. user vendor-map, in evidence order: endpoint host[:port] → model routing prefix → provider hint;
 *   2. built-in provider hint aliases (e.g. `openrouter`, `bedrock`, `vertex`);
 *   3. built-in public endpoint hosts;
 *   4. built-in routing prefix of the model name (e.g. a gateway route such as `bailian-token-plan/`);
 *   5. loopback endpoints → known local inference ports/aliases (ollama / lmstudio) else relay;
 *   6. unrecognized hint / endpoint / prefix → `relay-custom` (provider_type `relay`);
 *   7. nothing known → `unknown` / `unknown`.
 */
export function inferVendorContext(input: InferVendorInput = {}): ResolvedVendorContext {
  let endpoint = parseEndpointHint(input.endpointUrl);
  let rawHint = typeof input.providerHint === 'string' ? input.providerHint.trim() : '';
  if (!endpoint && rawHint) {
    const asEndpoint = parseEndpointHint(rawHint);
    if (asEndpoint && (/[:/]/.test(rawHint) || looksLikeHost(rawHint))) {
      endpoint = asEndpoint;
      rawHint = '';
    }
  }
  const hint = normalizeHint(rawHint);
  const prefix = extractModelPrefix(input.modelPrefix ?? '');

  // 1. User-defined vendor map wins (explicit local configuration). A concrete endpoint host is the
  // strongest evidence; then a routing prefix so gateways can route several channels under one
  // provider hint (for example DSH provider `magpie` with model `d1/...`); then the plain hint.
  for (const stage of ['host', 'prefix', 'hint'] as const) {
    for (const entry of input.vendorMap ?? []) {
      const resolved = resolveVendorMapEntry(entry, endpoint, hint, prefix, stage);
      if (resolved) return resolved;
    }
  }

  // 2. Built-in provider hint alias. `magpie` is a transparent local gateway: a model routing
  // prefix such as `bailian-token-plan/...`, `d1/...` or `workbuddy-ai/...` names the real
  // upstream channel and must be resolved before falling back to `magpie` itself.
  if (hint === 'magpie') {
    if (prefix) {
      const definition = BUILTIN_ALIAS_INDEX.get(prefix);
      if (definition && definition.vendor !== 'magpie') return contextFromDefinition(definition, 'model_prefix');
    }
    if (endpoint && !endpoint.is_loopback) {
      const hostDefinition = matchBuiltinVendorByHost(endpoint.host);
      if (hostDefinition) return contextFromDefinition(hostDefinition, 'endpoint_host');
    }
    return { provider_vendor: 'magpie', provider_type: 'local', matched_by: 'provider_hint' };
  }
  if (hint) {
    const definition = BUILTIN_ALIAS_INDEX.get(hint);
    if (definition) return contextFromDefinition(definition, 'provider_hint');
  }

  // 3. Built-in public endpoint host.
  if (endpoint && !endpoint.is_loopback) {
    const definition = matchBuiltinVendorByHost(endpoint.host);
    if (definition) return contextFromDefinition(definition, 'endpoint_host');
  }

  // 4. Routing prefix of the model name, even when a (gateway) hint is present. A loopback endpoint is
  // left to the local-inference rules below so a local proxy is never mistaken for a public vendor.
  if (prefix && !endpoint?.is_loopback) {
    const definition = BUILTIN_ALIAS_INDEX.get(prefix);
    if (definition) return contextFromDefinition(definition, 'model_prefix');
  }

  // 5. Loopback: known local inference servers, otherwise relay (an unknown hint still means a relay).
  if (endpoint?.is_loopback) {
    const combined = `${hint} ${prefix}`;
    if ((endpoint.port !== null && OLLAMA_PORTS.has(endpoint.port)) || /ollama/.test(combined)) {
      return { provider_vendor: 'local-ollama', provider_type: 'local', matched_by: 'loopback' };
    }
    if ((endpoint.port !== null && LMSTUDIO_PORTS.has(endpoint.port)) || /lm-?studio/.test(combined)) {
      return { provider_vendor: 'local-lmstudio', provider_type: 'local', matched_by: 'loopback' };
    }
    if (!hint && !prefix) {
      return { provider_vendor: 'local-proxy', provider_type: 'relay', matched_by: 'loopback' };
    }
    return { provider_vendor: 'relay-custom', provider_type: 'relay', matched_by: 'fallback' };
  }

  // 6. Something exists but nothing matched → generic custom relay.
  if (hint || endpoint || prefix) {
    return { provider_vendor: 'relay-custom', provider_type: 'relay', matched_by: 'fallback' };
  }

  // 7. Nothing known.
  return { provider_vendor: 'unknown', provider_type: 'unknown', matched_by: 'fallback' };
}
