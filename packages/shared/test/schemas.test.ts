import { describe, expect, it } from 'vitest';
import {
  CatalogConfigSchema,
  CatalogUpdateRequestSchema,
  CreateTokenRequestSchema,
  DEFAULT_CATALOG,
  DeviceHeartbeatRequestSchema,
  IngestBatchRequestSchema,
  UsageEventSchema,
  VendorMapEntrySchema,
  parseCreateTokenRequest,
  parseDeviceHeartbeatRequest,
  parseUsageEvent,
  safeParseUsageEvent,
} from '../src/index';
import type { UsageEvent } from '../src/index';

function validEvent(): UsageEvent {
  return {
    event_id: 'a'.repeat(64),
    device_id: 'b'.repeat(64),
    device_name: 'Workstation-Win',
    timestamp_utc: '2026-12-31T08:00:00.000Z',
    local_date: '2026-12-31',
    harness_id: 'claude-code',
    harness_version: '2.1.358',
    session_hash: 'c'.repeat(64),
    project_hash: 'd'.repeat(64),
    raw_model: 'anthropic/claude-sonnet-4',
    canonical_model: 'claude-sonnet-4',
    model_family: 'claude-4',
    provider_vendor: 'openrouter',
    provider_type: 'aggregator',
    input_tokens: 12400,
    output_tokens: 1850,
    cache_read_tokens: 9600,
    cache_write_tokens: 1200,
    reasoning_tokens: 0,
    total_tokens: 25050,
    is_unclassified_breakdown: false,
    estimated_cost_usd: 0.0412,
    pricing_matched: true,
  };
}

describe('UsageEventSchema', () => {
  it('accepts the reference event and custom harness ids', () => {
    expect(UsageEventSchema.safeParse(validEvent()).success).toBe(true);
    expect(UsageEventSchema.safeParse({ ...validEvent(), source_key_hash: 'e'.repeat(64) }).success).toBe(true);
    expect(UsageEventSchema.safeParse({ ...validEvent(), source_key_hash: 'E'.repeat(64) }).success).toBe(false);
    const custom = { ...validEvent(), harness_id: 'my-company-agent' };
    expect(UsageEventSchema.safeParse(custom).success).toBe(true);
  });

  it('rejects total_tokens that does not equal the sum when classified', () => {
    const result = UsageEventSchema.safeParse({ ...validEvent(), total_tokens: 25051 });
    expect(result.success).toBe(false);
    if (!result.success) expect(result.error.issues[0]?.path).toEqual(['total_tokens']);
  });

  it('allows unclassified events with a grand total larger than known components', () => {
    expect(UsageEventSchema.safeParse({ ...validEvent(), is_unclassified_breakdown: true, total_tokens: 30000 }).success).toBe(true);
    const totalOnly = {
      ...validEvent(),
      input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0, reasoning_tokens: 0,
      total_tokens: 5000, is_unclassified_breakdown: true, pricing_matched: false,
    };
    expect(UsageEventSchema.safeParse(totalOnly).success).toBe(true);
  });

  it('rejects unclassified totals smaller than the component sum', () => {
    const result = UsageEventSchema.safeParse({ ...validEvent(), is_unclassified_breakdown: true, total_tokens: 25000 });
    expect(result.success).toBe(false);
  });

  it('rejects reasoning_tokens greater than output_tokens', () => {
    const event = validEvent();
    event.reasoning_tokens = 1900;
    event.output_tokens = 1850;
    event.total_tokens = 12400 + 1850 + 9600 + 1200;
    const result = UsageEventSchema.safeParse(event);
    expect(result.success).toBe(false);
    if (!result.success) expect(result.error.issues[0]?.path).toEqual(['reasoning_tokens']);
  });

  it('rejects unknown fields so prompts / secrets can never be smuggled in', () => {
    const result = UsageEventSchema.safeParse({ ...validEvent(), prompt: 'SECRET-PROMPT', api_key: 'sk-ant-xxx' });
    expect(result.success).toBe(false);
  });

  it('rejects malformed hash ids, timestamps, harness slugs and provider types', () => {
    const badCases: Array<Record<string, unknown>> = [
      { event_id: 'A'.repeat(64) },
      { event_id: 'abc' },
      { session_hash: 'not-hex' },
      { timestamp_utc: '2026-12-31 08:00:00' },
      { timestamp_utc: '2026-12-31T08:00:00+08:00' },
      { local_date: '2026/12/31' },
      { harness_id: 'Claude Code' },
      { harness_id: 'a' },
      { provider_type: 'aws' },
      { provider_vendor: 'bad vendor!' },
      { canonical_model: 'Bad Model' },
      { is_unclassified_breakdown: 'false' },
    ];
    for (const patch of badCases) {
      expect(UsageEventSchema.safeParse({ ...validEvent(), ...patch }).success, JSON.stringify(patch)).toBe(false);
    }
  });

  it('rejects negative, fractional and oversized token counters', () => {
    for (const patch of [
      { input_tokens: -1 },
      { output_tokens: 1.5 },
      { total_tokens: 1e13, input_tokens: 1e13 },
      // Unclassified events price total_tokens directly, so a fractional grand total must not slip past the component checks.
      { is_unclassified_breakdown: true, total_tokens: 25050.5 },
    ]) {
      expect(UsageEventSchema.safeParse({ ...validEvent(), ...patch }).success).toBe(false);
    }
  });

  it('parseUsageEvent and safeParseUsageEvent behave as expected', () => {
    expect(parseUsageEvent(validEvent()).event_id).toBe('a'.repeat(64));
    expect(safeParseUsageEvent({ ...validEvent(), total_tokens: 1 }).success).toBe(false);
  });
});

describe('IngestBatchRequestSchema', () => {
  it('accepts a batch object and rejects empty / oversized / wrong-version batches', () => {
    expect(IngestBatchRequestSchema.safeParse({ schema_version: 1, batch_id: 'b-1', events: [validEvent()] }).success).toBe(true);
    expect(IngestBatchRequestSchema.safeParse({ events: [validEvent()] }).success).toBe(true);
    expect(IngestBatchRequestSchema.safeParse({ events: [] }).success).toBe(false);
    expect(IngestBatchRequestSchema.safeParse({ schema_version: 2, events: [validEvent()] }).success).toBe(false);
    expect(IngestBatchRequestSchema.safeParse({ events: [validEvent()], extra: true }).success).toBe(false);
    const tooMany = Array.from({ length: 1001 }, () => validEvent());
    expect(IngestBatchRequestSchema.safeParse({ events: tooMany }).success).toBe(false);
  });
});

describe('catalog schemas', () => {
  it('DEFAULT_CATALOG passes CatalogConfigSchema', () => {
    expect(CatalogConfigSchema.safeParse(DEFAULT_CATALOG).success).toBe(true);
  });

  it('rejects invalid rule flags and extra fields in update requests', () => {
    const update = { normalization: structuredClone(DEFAULT_CATALOG.normalization), pricing: structuredClone(DEFAULT_CATALOG.pricing) };
    expect(CatalogUpdateRequestSchema.safeParse(update).success).toBe(true);
    expect(CatalogUpdateRequestSchema.safeParse({ ...update, version: 9 }).success).toBe(false);
    update.normalization.rules.push({ id: 'bad', pattern: '^a$', flags: 'g', canonical_model: 'a', model_family: 'a', priority: 1 });
    expect(CatalogUpdateRequestSchema.safeParse(update).success).toBe(false);
  });

  it('vendor map entries require host or alias and a positive multiplier', () => {
    expect(VendorMapEntrySchema.safeParse({ host: 'relay.example.com', vendor: 'relay-a', provider_type: 'relay', multiplier: 1.2 }).success).toBe(true);
    expect(VendorMapEntrySchema.safeParse({ alias: 'magpie', vendor: 'relay-a', provider_type: 'relay' }).success).toBe(true);
    expect(VendorMapEntrySchema.safeParse({ vendor: 'relay-a', provider_type: 'relay' }).success).toBe(false);
    expect(VendorMapEntrySchema.safeParse({ alias: 'x', vendor: 'relay-a', provider_type: 'relay', multiplier: 0 }).success).toBe(false);
  });
});

describe('request schemas for heartbeat and token management', () => {
  it('accepts a heartbeat and rejects bad harness ids or extra fields', () => {
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['claude-code', 'custom-harness-1'], collector_version: '0.1.0', platform: 'win32-x64' }).success).toBe(true);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['codex'], device_name: '  Workstation-Win  ' }).success).toBe(true);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['codex'], device_name: '   ' }).success).toBe(false);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['codex'], device_name: 'x'.repeat(129) }).success).toBe(false);
    expect(parseDeviceHeartbeatRequest({ harnesses: ['codex'], device_name: '  My Mac  ' }).device_name).toBe('My Mac');
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: [] }).success).toBe(true);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['Bad_ID'] }).success).toBe(false);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: ['claude-code'], device_id: 'x' }).success).toBe(false);
    expect(DeviceHeartbeatRequestSchema.safeParse({ harnesses: Array.from({ length: 65 }, () => 'claude-code') }).success).toBe(false);
    expect(parseDeviceHeartbeatRequest({ harnesses: ['codex'] }).harnesses).toEqual(['codex']);
  });

  it('accepts token creation requests and trims optional labels', () => {
    expect(CreateTokenRequestSchema.safeParse({ kind: 'device', device_name: 'Workstation-Win' }).success).toBe(true);
    expect(CreateTokenRequestSchema.safeParse({ kind: 'read' }).success).toBe(true);
    expect(CreateTokenRequestSchema.safeParse({ kind: 'admin' }).success).toBe(false);
    expect(CreateTokenRequestSchema.safeParse({ kind: 'device', label: '   ' }).success).toBe(false);
    expect(CreateTokenRequestSchema.safeParse({ kind: 'device', extra: 1 }).success).toBe(false);
    expect(parseCreateTokenRequest({ kind: 'read', label: '  iPhone  ' }).label).toBe('iPhone');
  });
});
