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
    aliases: ['openrouter', 'openrouter-ai'],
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
    aliases: ['deepseek'],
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
    aliases: ['alibaba', 'alibaba-cloud', 'aliyun', 'dashscope', 'qwen'],
    hosts: ['dashscope.aliyuncs.com', 'dashscope-intl.aliyuncs.com'],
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
  const first = value.split(/[/~]/)[0] ?? '';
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

function resolveVendorMapEntry(entry: VendorMapEntry, endpoint: EndpointHint | null, hint: string, prefix: string): ResolvedVendorContext | null {
  if (!entry || typeof entry !== 'object') return null;
  if (typeof entry.vendor !== 'string' || !entry.vendor.trim()) return null;
  if (!isProviderType(entry.provider_type)) return null;
  let matched = false;
  if (entry.host && endpoint) {
    const entryEndpoint = parseEndpointHint(entry.host);
    if (entryEndpoint && entryEndpoint.host === endpoint.host) {
      if (entryEndpoint.port === null || entryEndpoint.port === endpoint.port) matched = true;
    }
  }
  if (!matched && entry.alias) {
    const alias = normalizeHint(entry.alias);
    if (alias && (alias === hint || alias === prefix)) matched = true;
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
 *   1. user vendor-map (host[:port] or alias) → friendly vendor;
 *   2. built-in provider hint aliases (e.g. `openrouter`, `bedrock`, `vertex`);
 *   3. built-in public endpoint hosts;
 *   4. loopback endpoints → known local inference ports/aliases (ollama / lmstudio) else relay;
 *   5. built-in routing prefix of the model name (only when no hint/endpoint exists);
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

  // 1. User-defined vendor map wins (explicit local configuration).
  for (const entry of input.vendorMap ?? []) {
    const resolved = resolveVendorMapEntry(entry, endpoint, hint, prefix);
    if (resolved) return resolved;
  }

  // 2. Built-in provider hint alias.
  if (hint) {
    const definition = BUILTIN_ALIAS_INDEX.get(hint);
    if (definition) return contextFromDefinition(definition, 'provider_hint');
  }

  // 3. Built-in public endpoint host.
  if (endpoint && !endpoint.is_loopback) {
    const definition = matchBuiltinVendorByHost(endpoint.host);
    if (definition) return contextFromDefinition(definition, 'endpoint_host');
  }

  // 4. Loopback: known local inference servers, otherwise relay (an unknown hint still means a relay).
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

  // 5. Routing prefix of the model name, only when no provider hint / endpoint exists.
  if (!hint && !endpoint && prefix) {
    const definition = BUILTIN_ALIAS_INDEX.get(prefix);
    if (definition) return contextFromDefinition(definition, 'model_prefix');
  }

  // 6. Something exists but nothing matched → generic custom relay.
  if (hint || endpoint || prefix) {
    return { provider_vendor: 'relay-custom', provider_type: 'relay', matched_by: 'fallback' };
  }

  // 7. Nothing known.
  return { provider_vendor: 'unknown', provider_type: 'unknown', matched_by: 'fallback' };
}
