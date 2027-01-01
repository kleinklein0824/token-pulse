import { createHash } from 'node:crypto';
import { z } from 'zod';
import {
  DEFAULT_CATALOG,
  HarnessIdSchema,
  ProviderTypeSchema,
  VendorNameSchema,
  computeEventId,
  inferVendorContext,
  resolveHarnessId,
} from '@token-pulse/shared';
import type { CatalogConfig, ProviderType, VendorMapEntry } from '@token-pulse/shared';
import { loadCachedCatalog } from './catalog.js';
import type { Engine, SyncResult } from './engine.js';
import { buildEventFromRaw, offsetMinutesAt, rawSnapshotTotal, serializeUsageEvent } from './pipeline.js';
import type { RawUsageRecord } from './adapters/types.js';

const MAX_TOKEN_COUNT = 1_000_000_000_000;
const tokenCounter = z.number().int().min(0).max(MAX_TOKEN_COUNT);
const VENDOR_SLUG_RE = /^[a-z0-9][a-z0-9._-]{0,79}$/;

/**
 * Generic hook input schema. Zod objects strip unknown keys, so prompt / messages / code /
 * response / api_key and every other extra field are dropped before anything touches the state DB.
 */
export const HookInputSchema = z.object({
  harness_id: z.string().max(64).optional(),
  harness_version: z.string().max(64).optional(),
  request_id: z.string().max(200).optional(),
  timestamp_utc: z.union([z.string().max(64), z.number().finite()]).optional(),
  session_id: z.string().max(512).optional(),
  project_path: z.string().max(4096).optional(),
  model: z.string().min(1).max(200),
  provider: z
    .object({
      vendor: z.string().max(80).optional(),
      type: ProviderTypeSchema.optional(),
      base_url: z.string().max(2048).optional(),
    })
    .optional(),
  usage: z.object({
    input_tokens: tokenCounter.optional(),
    output_tokens: tokenCounter.optional(),
    cache_read_tokens: tokenCounter.optional(),
    cache_write_tokens: tokenCounter.optional(),
    reasoning_tokens: tokenCounter.optional(),
    total_tokens: tokenCounter.optional(),
    is_unclassified_breakdown: z.boolean().optional(),
  }),
});

export type HookInput = z.infer<typeof HookInputSchema>;

export class HookValidationError extends Error {
  readonly code = 'validation_error';
  constructor(message: string) {
    super(message);
    this.name = 'HookValidationError';
  }
}

export interface IngestHookResult {
  ok: true;
  event_id: string;
  queued: boolean;
  sync?: Pick<SyncResult, 'attempted' | 'inserted' | 'deduplicated' | 'quarantined' | 'retried' | 'error' | 'skipped'>;
}

function stableStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map((item) => stableStringify(item)).join(',')}]`;
  const obj = value as Record<string, unknown>;
  const keys = Object.keys(obj).sort();
  return `{${keys.map((key) => `${JSON.stringify(key)}:${stableStringify(obj[key])}`).join(',')}}`;
}

function envBaseUrl(harnessId: string, env: NodeJS.ProcessEnv): string | undefined {
  const upper = harnessId.toUpperCase().replace(/[^A-Z0-9]/g, '_');
  const candidates = [`${upper}_BASE_URL`, 'ANTHROPIC_BASE_URL', 'OPENAI_BASE_URL', 'TOKEN_PULSE_BASE_URL'];
  for (const key of candidates) {
    const value = env[key];
    if (typeof value === 'string' && value.trim()) return value.trim();
  }
  return undefined;
}

function normalizeTimestamp(value: string | number | undefined, nowMs: number): string {
  if (value === undefined) return new Date(nowMs).toISOString();
  let ms: number;
  if (typeof value === 'number') {
    // Epoch seconds are common in hook payloads; values below 1e11 cannot be
    // modern millisecond timestamps (that would be 1973), so scale them.
    ms = value < 1e11 ? value * 1000 : value;
  } else {
    const trimmed = value.trim();
    if (/^\d+$/.test(trimmed)) {
      const numeric = Number(trimmed);
      ms = numeric < 1e11 ? numeric * 1000 : numeric;
    } else {
      ms = Date.parse(trimmed);
    }
  }
  if (!Number.isFinite(ms) || Number.isNaN(new Date(ms).getTime())) {
    throw new HookValidationError('timestamp_utc: invalid_timestamp');
  }
  return new Date(ms).toISOString();
}

function safeIssueMessage(error: z.ZodError): string {
  return error.issues
    .slice(0, 6)
    .map((issue) => `${issue.path.join('.') || '(root)'}: ${issue.code}`)
    .join('; ');
}

export interface IngestHookOptions {
  /** CLI --harness value (takes precedence over payload.harness_id). */
  harnessId?: string;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  nowMs?: number;
  /** Attempt an immediate outbox sync after enqueue. */
  sync?: boolean;
}

/**
 * Validate one generic-hook JSON payload, build the strict 23-field UsageEvent, enqueue it in the
 * outbox (idempotent by event_id) and optionally sync immediately.
 */
export async function ingestHook(engine: Engine, input: unknown, opts: IngestHookOptions = {}): Promise<IngestHookResult> {
  if (typeof input !== 'object' || input === null || Array.isArray(input)) {
    throw new HookValidationError('payload must be a JSON object');
  }
  const parsed = HookInputSchema.safeParse(input);
  if (!parsed.success) throw new HookValidationError(safeIssueMessage(parsed.error));
  const data = parsed.data;
  const env = opts.env ?? process.env;
  const platform = opts.platform ?? process.platform;
  const nowMs = opts.nowMs ?? engine.nowForHook();
  const nowIso = new Date(nowMs).toISOString();

  // Harness id: CLI --harness > payload.harness_id > generic-hook.
  let harnessId: string;
  try {
    harnessId = resolveHarnessId((opts.harnessId ?? data.harness_id ?? 'generic-hook').trim().toLowerCase());
  } catch {
    throw new HookValidationError('harness_id: invalid_slug');
  }
  const harnessCheck = HarnessIdSchema.safeParse(harnessId);
  if (!harnessCheck.success) throw new HookValidationError('harness_id: invalid_slug');

  const usage = data.usage;
  const inputTokens = usage.input_tokens ?? 0;
  const outputTokens = usage.output_tokens ?? 0;
  const cacheRead = usage.cache_read_tokens ?? 0;
  const cacheWrite = usage.cache_write_tokens ?? 0;
  const reasoning = usage.reasoning_tokens ?? 0;
  const unclassified = usage.is_unclassified_breakdown ?? false;
  const componentsSum = inputTokens + outputTokens + cacheRead + cacheWrite;
  let totalTokens = usage.total_tokens;
  if (totalTokens !== undefined && !unclassified && totalTokens !== componentsSum) {
    throw new HookValidationError('usage.total_tokens: does not match the sum of component tokens');
  }
  if (unclassified) {
    if (totalTokens === undefined) totalTokens = componentsSum;
    if (totalTokens < componentsSum) {
      throw new HookValidationError('usage.total_tokens: must be >= the sum of component tokens when is_unclassified_breakdown is true');
    }
  }
  if (componentsSum <= 0) throw new HookValidationError('usage: at least one token count must be positive');

  const timestamp = normalizeTimestamp(data.timestamp_utc, nowMs);
  const model = data.model.trim();
  if (!model) throw new HookValidationError('model: required');
  const harnessVersion = (data.harness_version ?? '').trim() || 'unknown';
  if (harnessVersion.length > 64) throw new HookValidationError('harness_version: too_long');

  // Provider attribution: explicit vendor wins; otherwise infer from base_url / env host only.
  const providerInput = data.provider ?? {};
  const vendorMap: VendorMapEntry[] = engine.config.vendor_map ?? [];
  let providerVendor: string;
  let providerType: ProviderType;
  let multiplier: number | undefined;
  if (providerInput.vendor !== undefined && providerInput.vendor !== '') {
    const vendor = providerInput.vendor.trim().toLowerCase();
    if (!VENDOR_SLUG_RE.test(vendor)) throw new HookValidationError('provider.vendor: invalid_slug');
    const vendorCheck = VendorNameSchema.safeParse(vendor);
    if (!vendorCheck.success) throw new HookValidationError('provider.vendor: invalid_slug');
    providerVendor = vendor;
    providerType = providerInput.type ?? 'relay';
    const mapped = vendorMap.find((entry) => entry.alias === vendor || entry.host === vendor);
    if (mapped?.multiplier !== undefined) multiplier = mapped.multiplier;
  } else {
    const endpointUrl = providerInput.base_url ?? envBaseUrl(harnessId, env);
    const inferred = inferVendorContext({
      endpointUrl: endpointUrl ?? null,
      providerHint: null,
      modelPrefix: null,
      vendorMap,
    });
    providerVendor = inferred.provider_vendor;
    providerType = providerInput.type ?? (inferred.provider_type === 'unknown' ? 'relay' : inferred.provider_type);
    multiplier = inferred.multiplier;
  }

  const usageForHash = {
    input_tokens: inputTokens,
    output_tokens: outputTokens,
    cache_read_tokens: cacheRead,
    cache_write_tokens: cacheWrite,
    reasoning_tokens: reasoning,
    ...(totalTokens !== undefined ? { total_tokens: totalTokens } : {}),
    is_unclassified_breakdown: unclassified,
  };
  const requestId = (data.request_id ?? '').trim();
  const sourceKey =
    requestId ||
    createHash('sha256')
      .update(`${timestamp}:${model}:${stableStringify(usageForHash)}`)
      .digest('hex');

  const raw: RawUsageRecord = {
    source_key: sourceKey,
    timestamp_utc: timestamp,
    model_raw: model,
    harness_version: harnessVersion,
    input_tokens: inputTokens,
    output_tokens: outputTokens,
    cache_read_tokens: cacheRead,
    cache_write_tokens: cacheWrite,
    reasoning_tokens: reasoning,
    is_unclassified_breakdown: unclassified,
  };
  if (totalTokens !== undefined) raw.total_tokens = totalTokens;
  if (data.session_id) raw.session_raw = data.session_id;
  if (data.project_path) raw.project_raw = data.project_path;

  const catalog: CatalogConfig = loadCachedCatalog(engine.paths).catalog ?? DEFAULT_CATALOG;
  let event;
  try {
    event = buildEventFromRaw(raw, {
      salt: engine.config.salt,
      deviceId: engine.config.device_id,
      deviceName: engine.config.device_name,
      harnessId,
      catalog,
      vendor: { provider_vendor: providerVendor, provider_type: providerType, ...(multiplier !== undefined ? { multiplier } : {}) },
      localOffsetMinutes: offsetMinutesAt(raw.timestamp_utc, 0),
      platform,
    });
  } catch (error) {
    if (error instanceof z.ZodError) {
      throw new HookValidationError(`event: ${safeIssueMessage(error)}`);
    }
    throw new HookValidationError('event: build_failed');
  }
  // Sanity: event_id must match computeEventId(device, harness, source_key).
  const expectedId = computeEventId(engine.config.device_id, harnessId, sourceKey);
  if (event.event_id !== expectedId) throw new HookValidationError('event: id_mismatch');
  const payloadJson = serializeUsageEvent(event);
  const snapshotTotal = rawSnapshotTotal(raw);
  const queued = engine.state.transaction(() => {
    const action = engine.state.upsertEventSnapshot(event.event_id, payloadJson, nowIso);
    engine.state.markSeenSource(harnessId, sourceKey, nowIso, snapshotTotal);
    return action !== 'duplicate';
  });
  const result: IngestHookResult = { ok: true, event_id: event.event_id, queued };
  if (opts.sync) {
    const sync = await engine.syncOutbox();
    result.sync = {
      attempted: sync.attempted,
      inserted: sync.inserted,
      deduplicated: sync.deduplicated,
      quarantined: sync.quarantined,
      retried: sync.retried,
      ...(sync.error ? { error: sync.error } : {}),
      ...(sync.skipped ? { skipped: sync.skipped } : {}),
    };
  }
  return result;
}
