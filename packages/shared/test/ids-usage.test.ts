import { describe, expect, it } from 'vitest';
import {
  computeEventId,
  deriveDeviceId,
  generateSalt,
  normalizeTokenCounts,
  saltedSha256,
  sha256Hex,
} from '../src/index';

describe('ids', () => {
  it('computes standard sha256 hex', () => {
    expect(sha256Hex('abc')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });

  it('salted sha256 is deterministic per salt and differs across salts', () => {
    const a = saltedSha256('salt-a', 'session-1');
    const b = saltedSha256('salt-a', 'session-1');
    const c = saltedSha256('salt-b', 'session-1');
    expect(a).toMatch(/^[a-f0-9]{64}$/);
    expect(a).toBe(b);
    expect(a).not.toBe(c);
    expect(a).not.toBe(sha256Hex('session-1'));
  });

  it('derives a stable hashed device id per salt', () => {
    const salt = generateSalt();
    expect(salt).toMatch(/^[a-f0-9]{64}$/);
    const id1 = deriveDeviceId(salt, '11111111-2222-3333-4444-555555555555');
    const id2 = deriveDeviceId(salt, '11111111-2222-3333-4444-555555555555');
    const id3 = deriveDeviceId(generateSalt(), '11111111-2222-3333-4444-555555555555');
    expect(id1).toMatch(/^[a-f0-9]{64}$/);
    expect(id1).toBe(id2);
    expect(id1).not.toBe(id3);
  });

  it('event id is sha256(device:harness:source) and changes with each input', () => {
    const base = computeEventId('device-a', 'claude-code', 'msg_1');
    expect(base).toMatch(/^[a-f0-9]{64}$/);
    expect(base).toBe(sha256Hex('device-a:claude-code:msg_1'));
    expect(base).not.toBe(computeEventId('device-b', 'claude-code', 'msg_1'));
    expect(base).not.toBe(computeEventId('device-a', 'codex', 'msg_1'));
    expect(base).not.toBe(computeEventId('device-a', 'claude-code', 'msg_2'));
  });
});

describe('normalizeTokenCounts (harness field semantics)', () => {
  it('Claude Code: input excludes cache; thinking is a subset of output', () => {
    const t = normalizeTokenCounts({ input: 31727, output: 697, cacheRead: 0, cacheWrite: 0, reasoning: 272 });
    expect(t).toEqual({
      input_tokens: 31727,
      output_tokens: 697,
      cache_read_tokens: 0,
      cache_write_tokens: 0,
      reasoning_tokens: 272,
      total_tokens: 32424,
      is_unclassified_breakdown: false,
    });
  });

  it('Codex: input INCLUDES cached and cache-write; reasoning subset of output', () => {
    const t = normalizeTokenCounts({
      input: 15057,
      output: 89,
      cacheRead: 14772,
      cacheWrite: 0,
      reasoning: 39,
      inputIncludesCached: true,
    });
    expect(t.input_tokens).toBe(285);
    expect(t.cache_read_tokens).toBe(14772);
    expect(t.output_tokens).toBe(89);
    expect(t.reasoning_tokens).toBe(39);
    expect(t.total_tokens).toBe(15146);
    expect(t.total_tokens).toBe(t.input_tokens + t.output_tokens + t.cache_read_tokens + t.cache_write_tokens);
  });

  it('Codex: cache write is split out of input too', () => {
    const t = normalizeTokenCounts({ input: 1000, output: 50, cacheRead: 400, cacheWrite: 100, inputIncludesCached: true });
    expect(t.input_tokens).toBe(500);
    expect(t.total_tokens).toBe(1050);
  });

  it('OpenCode: reasoning is reported separately and folded into output', () => {
    const t = normalizeTokenCounts({
      input: 8075,
      output: 11,
      reasoning: 15,
      cacheRead: 1024,
      cacheWrite: 0,
      reasoningIncludedInOutput: false,
    });
    expect(t.output_tokens).toBe(26);
    expect(t.reasoning_tokens).toBe(15);
    expect(t.total_tokens).toBe(9125);
  });

  it('dsh: input excludes cacheRead and total = input + output + cacheRead', () => {
    const t = normalizeTokenCounts({ input: 4651, output: 4010, cacheRead: 63488, cacheWrite: 0 });
    expect(t.total_tokens).toBe(72149);
  });

  it('Kimi: inputOther + output + cache read/write', () => {
    const t = normalizeTokenCounts({ input: 20151, output: 83259, cacheRead: 1792, cacheWrite: 0 });
    expect(t.total_tokens).toBe(105202);
  });

  it('unclassified total-only record preserves grand total', () => {
    const t = normalizeTokenCounts({ unclassified: true, reportedTotal: 5000 });
    expect(t.input_tokens).toBe(0);
    expect(t.output_tokens).toBe(0);
    expect(t.total_tokens).toBe(5000);
    expect(t.is_unclassified_breakdown).toBe(true);
  });

  it('unclassified with partial breakdown keeps the larger total', () => {
    expect(normalizeTokenCounts({ input: 100, output: 50, unclassified: true, reportedTotal: 500 }).total_tokens).toBe(500);
    expect(normalizeTokenCounts({ input: 100, output: 50, unclassified: true, reportedTotal: 10 }).total_tokens).toBe(150);
  });

  it('clamps negative / NaN values and keeps reasoning <= output', () => {
    const t = normalizeTokenCounts({ input: -5, output: Number.NaN, cacheRead: 10, reasoning: 30 });
    expect(t.input_tokens).toBe(0);
    expect(t.output_tokens).toBe(30);
    expect(t.reasoning_tokens).toBe(30);
    expect(t.total_tokens).toBe(40);
  });
});
