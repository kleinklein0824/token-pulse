import { z } from 'zod';
import {
  MAX_INGEST_BATCH_EVENTS,
  MAX_TOKEN_COUNT,
  PROVIDER_TYPES,
  TIME_RANGES,
  TOKEN_KINDS,
} from './constants.js';
import type {
  CatalogConfig,
  CatalogUpdateRequest,
  IngestBatchRequest,
  IngestBatchResponse,
  ModelRates,
  UsageEvent,
  VendorMapEntry,
} from './types.js';
import type { CreateTokenRequest, DeviceHeartbeatRequest } from './api.js';

export const HEX64_RE = /^[a-f0-9]{64}$/;
export const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
export const ISO_UTC_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?Z$/;

export const ProviderTypeSchema = z.enum(PROVIDER_TYPES);
export const TimeRangeSchema = z.enum(TIME_RANGES);
export const TokenKindSchema = z.enum(TOKEN_KINDS);

/** Open-ended harness id slug (built-in catalog or user-registered custom harness). */
export const HarnessIdSchema = z.string().regex(/^[a-z0-9][a-z0-9-]{1,63}$/, 'must be a lowercase slug (2-64 chars)');
export const CanonicalModelSchema = z
  .string()
  .min(1)
  .max(80)
  .regex(/^[a-z0-9][a-z0-9._-]{0,79}$/, 'invalid canonical model identifier');
export const ModelFamilySchema = z
  .string()
  .min(1)
  .max(80)
  .regex(/^[a-z0-9][a-z0-9._-]{0,79}$/, 'invalid model family identifier');
export const VendorNameSchema = z
  .string()
  .trim()
  .min(1)
  .max(80)
  // Friendly vendor labels may contain spaces, CJK punctuation and parentheses, for example
  // "阿里云百炼（Token Plan）" or "OpenDesign Go"; control characters and markup stay rejected.
  .regex(/^[\p{L}\p{N}][\p{L}\p{N}\p{M} ._()（）\[\]【】·/&+\-]{0,79}$/u, 'invalid vendor name');

const tokenInt = z.number().int().min(0).max(MAX_TOKEN_COUNT);

const UsageEventObjectSchema = z
  .object({
    event_id: z.string().regex(HEX64_RE, 'event_id must be lowercase sha256 hex'),
    source_key_hash: z.string().regex(HEX64_RE, 'source_key_hash must be lowercase sha256 hex').optional(),
    device_id: z.string().regex(HEX64_RE, 'device_id must be lowercase sha256 hex'),
    device_name: z.string().trim().min(1).max(128),
    timestamp_utc: z
      .string()
      .regex(ISO_UTC_RE, 'timestamp_utc must be ISO-8601 UTC ending in Z')
      .refine((value) => !Number.isNaN(Date.parse(value)), 'timestamp_utc must be a real instant'),
    local_date: z.string().regex(DATE_RE, 'local_date must be YYYY-MM-DD'),
    harness_id: HarnessIdSchema,
    harness_version: z.string().min(1).max(64),
    session_hash: z.string().regex(HEX64_RE, 'session_hash must be lowercase sha256 hex'),
    project_hash: z.string().regex(HEX64_RE, 'project_hash must be lowercase sha256 hex'),
    raw_model: z.string().trim().min(1).max(200),
    canonical_model: CanonicalModelSchema,
    model_family: ModelFamilySchema,
    provider_vendor: VendorNameSchema,
    provider_type: ProviderTypeSchema,
    input_tokens: tokenInt,
    output_tokens: tokenInt,
    cache_read_tokens: tokenInt,
    cache_write_tokens: tokenInt,
    reasoning_tokens: tokenInt,
    total_tokens: tokenInt,
    is_unclassified_breakdown: z.boolean(),
    estimated_cost_usd: z.number().min(0).max(1_000_000_000),
    pricing_matched: z.boolean(),
  })
  .strict();

/**
 * Canonical UsageEvent schema with cross-field invariants:
 * - classified events: total_tokens === input + output + cache_read + cache_write;
 * - unclassified events: total_tokens >= sum of known components;
 * - reasoning_tokens <= output_tokens (reasoning is an informational subset of output);
 * - unknown properties are rejected (no accidental leakage of prompts / paths / keys).
 */
export const UsageEventSchema = UsageEventObjectSchema.superRefine((event, ctx) => {
  const componentsSum = event.input_tokens + event.output_tokens + event.cache_read_tokens + event.cache_write_tokens;
  if (!event.is_unclassified_breakdown) {
    if (event.total_tokens !== componentsSum) {
      ctx.addIssue({
        code: 'custom',
        path: ['total_tokens'],
        message: `total_tokens (${event.total_tokens}) must equal input+output+cache_read+cache_write (${componentsSum}) when is_unclassified_breakdown is false`,
      });
    }
  } else if (event.total_tokens < componentsSum) {
    ctx.addIssue({
      code: 'custom',
      path: ['total_tokens'],
      message: `total_tokens (${event.total_tokens}) must be >= the sum of component tokens (${componentsSum})`,
    });
  }
  if (event.reasoning_tokens > event.output_tokens) {
    ctx.addIssue({
      code: 'custom',
      path: ['reasoning_tokens'],
      message: 'reasoning_tokens must be less than or equal to output_tokens (reasoning is a subset of output)',
    });
  }
});

export const ModelRatesSchema = z
  .object({
    input_per_mtok: z.number().min(0).max(1_000_000),
    output_per_mtok: z.number().min(0).max(1_000_000),
    cache_read_per_mtok: z.number().min(0).max(1_000_000),
    cache_write_per_mtok: z.number().min(0).max(1_000_000),
  })
  .strict();

const UTC_CLOCK_START_RE = /^([01]\d|2[0-3]):[0-5]\d$/;
const UTC_CLOCK_END_RE = /^(([01]\d|2[0-3]):[0-5]\d|24:00)$/;

export const PricingTimeWindowSchema = z
  .object({
    days: z.array(z.number().int().min(1).max(7)).min(1).max(7),
    start_utc: z.string().regex(UTC_CLOCK_START_RE, 'start_utc must be HH:MM in UTC'),
    end_utc: z.string().regex(UTC_CLOCK_END_RE, 'end_utc must be HH:MM in UTC (24:00 allowed)'),
  })
  .strict()
  .refine(
    (window) => {
      const toMinutes = (value: string): number => {
        const [h, m] = value.split(':').map(Number) as [number, number];
        return h * 60 + m;
      };
      return toMinutes(window.end_utc) > toMinutes(window.start_utc);
    },
    { message: 'end_utc must be later than start_utc', path: ['end_utc'] },
  );

export const PricingTimeTierSchema = z
  .object({
    id: z.string().min(1).max(32).regex(/^[a-z0-9][a-z0-9_-]*$/, 'tier id must be lowercase letters, digits, "_" or "-"'),
    windows: z.array(PricingTimeWindowSchema).min(1).max(16),
    excluded_dates: z
      .array(z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'excluded date must be YYYY-MM-DD'))
      .max(200)
      .optional(),
    rates: ModelRatesSchema,
  })
  .strict();

export const ModelPricingSchema = z
  .object({
    default: ModelRatesSchema,
    vendors: z.record(z.string().min(1).max(80), ModelRatesSchema).optional(),
    time_tiers: z.array(PricingTimeTierSchema).max(8).optional(),
  })
  .strict()
  .superRefine((value, ctx) => {
    const seen = new Set<string>();
    value.time_tiers?.forEach((tier, index) => {
      if (seen.has(tier.id)) {
        ctx.addIssue({ code: 'custom', path: ['time_tiers', index, 'id'], message: `duplicate time tier id '${tier.id}'` });
      }
      seen.add(tier.id);
    });
  });

export const NormalizationRuleSchema = z
  .object({
    id: z.string().min(1).max(80),
    pattern: z.string().min(1).max(300),
    flags: z.string().max(8).regex(/^[ims]*$/, 'only i / m / s flags are allowed').optional(),
    canonical_model: CanonicalModelSchema,
    model_family: ModelFamilySchema,
    priority: z.number(),
    enabled: z.boolean().optional(),
    notes: z.string().max(300).optional(),
  })
  .strict();

export const NormalizationAliasSchema = z
  .object({
    canonical_model: CanonicalModelSchema,
    model_family: ModelFamilySchema,
  })
  .strict();

export const NormalizationConfigSchema = z
  .object({
    exact: z.record(z.string().min(1).max(200), NormalizationAliasSchema),
    rules: z.array(NormalizationRuleSchema).max(500),
  })
  .strict();

export const CatalogConfigSchema = z
  .object({
    version: z.number().int().min(1),
    updated_at: z.string().min(1).max(64),
    normalization: NormalizationConfigSchema,
    pricing: z.record(CanonicalModelSchema, ModelPricingSchema),
  })
  .strict();

export const CatalogUpdateRequestSchema = z
  .object({
    normalization: NormalizationConfigSchema,
    pricing: z.record(CanonicalModelSchema, ModelPricingSchema),
  })
  .strict();

export const VendorMapEntrySchema = z
  .object({
    host: z.string().min(1).max(255).optional(),
    alias: z.string().min(1).max(80).optional(),
    vendor: VendorNameSchema,
    provider_type: ProviderTypeSchema,
    multiplier: z.number().positive().max(1000).optional(),
  })
  .strict()
  .refine((entry) => Boolean(entry.host || entry.alias), 'vendor-map entry requires host or alias');

export const IngestBatchRequestSchema = z
  .object({
    schema_version: z.literal(1).optional(),
    batch_id: z.string().min(1).max(128).optional(),
    events: z.array(UsageEventSchema).min(1).max(MAX_INGEST_BATCH_EVENTS),
  })
  .strict();

export const IngestRejectedEventSchema = z
  .object({
    index: z.number().int().min(0),
    code: z.string().min(1).max(64),
    message: z.string().min(1).max(400),
  })
  .strict();

export const IngestBatchResponseSchema = z
  .object({
    inserted: z.number().int().min(0),
    deduplicated: z.number().int().min(0),
    rejected: z.array(IngestRejectedEventSchema),
    corrected: z.number().int().min(0).optional(),
  })
  .strict();

/** Body of POST /api/v1/devices/heartbeat (device_id comes from the token or X-Device-Id, never from the body). */
export const DeviceHeartbeatRequestSchema = z
  .object({
    harnesses: z.array(HarnessIdSchema).max(64),
    device_name: z.string().trim().min(1).max(128).optional(),
    collector_version: z.string().min(1).max(64).optional(),
    platform: z.string().min(1).max(64).optional(),
  })
  .strict();

/** Body of POST /api/v1/admin/tokens. `label` and `device_name` are trimmed and bounded. */
export const CreateTokenRequestSchema = z
  .object({
    kind: TokenKindSchema,
    label: z.string().trim().min(1).max(80).optional(),
    device_name: z.string().trim().min(1).max(128).optional(),
  })
  .strict();

/** Parse + validate an untrusted value as a canonical UsageEvent (throws ZodError on failure). */
export function parseUsageEvent(input: unknown): UsageEvent {
  return UsageEventSchema.parse(input) as UsageEvent;
}

/** Safe parse helper returning typed success/failure. */
export function safeParseUsageEvent(input: unknown): { success: true; data: UsageEvent } | { success: false; error: z.ZodError } {
  const result = UsageEventSchema.safeParse(input);
  if (result.success) return { success: true, data: result.data as UsageEvent };
  return { success: false, error: result.error };
}

export function parseCatalogConfig(input: unknown): CatalogConfig {
  return CatalogConfigSchema.parse(input) as CatalogConfig;
}

export function parseCatalogUpdateRequest(input: unknown): CatalogUpdateRequest {
  return CatalogUpdateRequestSchema.parse(input) as CatalogUpdateRequest;
}

export function parseIngestBatchRequest(input: unknown): IngestBatchRequest {
  return IngestBatchRequestSchema.parse(input) as IngestBatchRequest;
}

export function parseIngestBatchResponse(input: unknown): IngestBatchResponse {
  return IngestBatchResponseSchema.parse(input) as IngestBatchResponse;
}

export function parseVendorMapEntry(input: unknown): VendorMapEntry {
  return VendorMapEntrySchema.parse(input) as VendorMapEntry;
}

export function parseModelRates(input: unknown): ModelRates {
  return ModelRatesSchema.parse(input) as ModelRates;
}

export function parseDeviceHeartbeatRequest(input: unknown): DeviceHeartbeatRequest {
  return DeviceHeartbeatRequestSchema.parse(input) as DeviceHeartbeatRequest;
}

export function parseCreateTokenRequest(input: unknown): CreateTokenRequest {
  return CreateTokenRequestSchema.parse(input) as CreateTokenRequest;
}
