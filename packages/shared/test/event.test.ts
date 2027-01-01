import { describe, expect, it } from 'vitest';
import {
  DEFAULT_CATALOG,
  UsageEventSchema,
  buildUsageEvent,
  computeEventId,
  computeSourceKeyHash,
} from '../src/index';
import type { BuildUsageEventInput, VendorMapEntry } from '../src/index';

const HASH_A = 'a'.repeat(64);
const HASH_B = 'b'.repeat(64);
const HASH_C = 'c'.repeat(64);

function baseInput(overrides: Partial<BuildUsageEventInput> = {}): BuildUsageEventInput {
  return {
    deviceId: HASH_A,
    deviceName: 'Workstation-Win',
    harnessId: 'claude-code',
    harnessVersion: '2.1.358',
    timestamp: '2026-12-31T08:00:00Z',
    localDate: '2026-12-31',
    sessionHash: HASH_B,
    projectHash: HASH_C,
    rawModel: 'us.anthropic.claude-sonnet-4-20250514-v1:0',
    sourceKey: 'msg_01ABC',
    tokens: { input: 12400, output: 1850, cacheRead: 9600, cacheWrite: 1200, reasoning: 0 },
    endpointUrl: 'https://api.anthropic.com/v1/messages',
    ...overrides,
  };
}

describe('buildUsageEvent', () => {
  it('assembles a valid canonical event from adapter output', () => {
    const event = buildUsageEvent(baseInput());
    expect(event.event_id).toBe(computeEventId(HASH_A, 'claude-code', 'msg_01ABC'));
    expect(event.source_key_hash).toBe(computeSourceKeyHash('msg_01ABC'));
    expect(event.source_key_hash).toMatch(/^[a-f0-9]{64}$/);
    expect(event.timestamp_utc).toBe('2026-12-31T08:00:00.000Z');
    expect(event.canonical_model).toBe('claude-sonnet-4');
    expect(event.model_family).toBe('claude-4');
    expect(event.provider_vendor).toBe('anthropic');
    expect(event.provider_type).toBe('official');
    expect(event.total_tokens).toBe(25050);
    expect(event.estimated_cost_usd).toBe(0.07233);
    expect(event.pricing_matched).toBe(true);
    expect(UsageEventSchema.safeParse(event).success).toBe(true);
    // No prompt / endpoint / secret fields ever land on the event.
    const keys = Object.keys(event).sort();
    expect(keys).not.toContain('prompt');
    expect(keys).not.toContain('endpoint');
    expect(keys).not.toContain('api_key');
  });

  it('derives local_date from timestamp + utcOffsetMinutes when omitted', () => {
    const event = buildUsageEvent(baseInput({ localDate: undefined, timestamp: '2026-12-31T20:30:00Z', utcOffsetMinutes: 480 }));
    expect(event.local_date).toBe('2027-01-01');
    expect(event.timestamp_utc).toBe('2026-12-31T20:30:00.000Z');
    const utc = buildUsageEvent(baseInput({ localDate: undefined, timestamp: '2026-12-31T20:30:00Z' }));
    expect(utc.local_date).toBe('2026-12-31');
  });

  it('accepts epoch ms / Date timestamps', () => {
    const ms = Date.parse('2026-12-31T08:00:00Z');
    expect(buildUsageEvent(baseInput({ timestamp: ms })).timestamp_utc).toBe('2026-12-31T08:00:00.000Z');
    expect(buildUsageEvent(baseInput({ timestamp: new Date(ms) })).timestamp_utc).toBe('2026-12-31T08:00:00.000Z');
  });

  it('applies vendor-map attribution and multiplier from local collector config', () => {
    const vendorMap: VendorMapEntry[] = [
      { host: '127.0.0.1:3425', vendor: 'relay-a', provider_type: 'relay', multiplier: 1.2 },
    ];
    const event = buildUsageEvent(baseInput({
      harnessId: 'codex',
      rawModel: 'gpt-5',
      tokens: { input: 1_000_000, output: 0 },
      endpointUrl: 'http://127.0.0.1:3425/v1',
      providerHint: 'magpie',
      vendorMap,
    }));
    expect(event.provider_vendor).toBe('relay-a');
    expect(event.provider_type).toBe('relay');
    expect(event.canonical_model).toBe('gpt-5');
    expect(event.estimated_cost_usd).toBe(1.5); // 1.25 * 1.2
    expect(UsageEventSchema.safeParse(event).success).toBe(true);
  });

  it('keeps unclassified total-only records lossless and unpriced for unknown models', () => {
    const event = buildUsageEvent(baseInput({
      harnessId: 'generic-hook',
      rawModel: 'acme-internal-model',
      tokens: { unclassified: true, reportedTotal: 5000 },
      endpointUrl: null,
      providerHint: null,
    }));
    expect(event.total_tokens).toBe(5000);
    expect(event.input_tokens).toBe(0);
    expect(event.is_unclassified_breakdown).toBe(true);
    expect(event.pricing_matched).toBe(false);
    expect(event.estimated_cost_usd).toBe(0);
    expect(event.provider_vendor).toBe('unknown');
    expect(UsageEventSchema.safeParse(event).success).toBe(true);
  });

  it('normalizes Codex (input includes cached) and OpenCode (separate reasoning) faithfully', () => {
    const codex = buildUsageEvent(baseInput({
      harnessId: 'codex',
      rawModel: 'd1-gpt/gpt-6.3-astra',
      tokens: { input: 15057, output: 89, cacheRead: 14772, cacheWrite: 0, reasoning: 39, inputIncludesCached: true },
      endpointUrl: 'http://127.0.0.1:3425',
      providerHint: 'magpie',
    }));
    expect(codex.input_tokens).toBe(285);
    expect(codex.total_tokens).toBe(15146);
    expect(codex.pricing_matched).toBe(true);
    expect(codex.provider_vendor).toBe('d1');
    expect(codex.provider_type).toBe('relay');

    const oc = buildUsageEvent(baseInput({
      harnessId: 'opencode',
      rawModel: 'mimo-v2.5-free',
      tokens: { input: 8075, output: 11, reasoning: 15, cacheRead: 1024, cacheWrite: 0, reasoningIncludedInOutput: false },
      endpointUrl: null,
      providerHint: 'opencode',
    }));
    expect(oc.output_tokens).toBe(26);
    expect(oc.reasoning_tokens).toBe(15);
    expect(oc.total_tokens).toBe(9125);
  });

  it('folds out-of-range reasoning into output to preserve reasoning <= output', () => {
    const event = buildUsageEvent(baseInput({ tokens: { input: 100, output: 10, reasoning: 20 } }));
    expect(event.output_tokens).toBe(20);
    expect(event.reasoning_tokens).toBe(20);
    expect(event.total_tokens).toBe(100 + 20);
    expect(UsageEventSchema.safeParse(event).success).toBe(true);
  });

  it('throws on invalid timestamp, missing sourceKey or malformed local date', () => {
    expect(() => buildUsageEvent(baseInput({ timestamp: 'not-a-date' }))).toThrow(/Invalid timestamp/);
    expect(() => buildUsageEvent(baseInput({ sourceKey: '' }))).toThrow(/sourceKey/);
    expect(() => buildUsageEvent(baseInput({ localDate: '31/12/2026' }))).toThrow(/Invalid localDate/);
  });

  it('uses a custom catalog override for normalization and pricing', () => {
    const custom = structuredClone(DEFAULT_CATALOG);
    custom.pricing['claude-sonnet-4']!.default = { input_per_mtok: 6, output_per_mtok: 30, cache_read_per_mtok: 0.6, cache_write_per_mtok: 7.5 };
    const event = buildUsageEvent(baseInput({ catalog: custom }));
    expect(event.estimated_cost_usd).toBe(0.14466);
  });
});
