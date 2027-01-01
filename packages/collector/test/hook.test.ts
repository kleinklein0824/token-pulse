import { afterEach, describe, expect, it } from 'vitest';
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { gunzipSync } from 'node:zlib';
import { computeEventId, saltedSha256 } from '@token-pulse/shared';
import { cleanupTempDirs, makeTestContext, outboxPayloads, readOutbox, readStateText, CANARY, CANARY_STRINGS } from './helpers.js';
import { HookValidationError, ingestHook } from '../src/hook.js';
import { normalizePathForHash, USAGE_EVENT_KEYS } from '../src/pipeline.js';

afterEach(() => cleanupTempDirs());

function stable(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  const obj = value as Record<string, unknown>;
  return `{${Object.keys(obj).sort().map((k) => `${JSON.stringify(k)}:${stable(obj[k])}`).join(',')}}`;
}

function basePayload(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    model: 'claude-sonnet-4-5',
    timestamp_utc: '2026-01-15T10:00:00.000Z',
    request_id: 'req_hook_1',
    usage: { input_tokens: 100, output_tokens: 50, cache_read_tokens: 10, cache_write_tokens: 5, reasoning_tokens: 10 },
    ...overrides,
  };
}

describe('generic hook ingestion', () => {
  it('builds a strict 23-field UsageEvent, hashes identities and queues it once', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    const payload = basePayload({
      harness_id: 'claude-code',
      harness_version: '2.1.0',
      session_id: CANARY.session,
      project_path: '/home/canary-user/secret-project/src',
      provider: { vendor: 'Anthropic', type: 'official' },
    });
    const res = await ingestHook(engine, payload, { env: {}, platform: 'linux' });
    expect(res).toEqual({ ok: true, event_id: computeEventId(ctx.config.device_id, 'claude-code', 'req_hook_1'), queued: true });
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const event = events[0]!;
    expect(Object.keys(event).sort()).toEqual([...USAGE_EVENT_KEYS].sort());
    expect(Object.keys(event)).toHaveLength(24);
    expect(event.event_id).toBe(res.event_id);
    expect(event.harness_id).toBe('claude-code');
    expect(event.harness_version).toBe('2.1.0');
    expect(event.raw_model).toBe('claude-sonnet-4-5');
    expect(event.canonical_model).toBe('claude-sonnet-4.5');
    expect(event.model_family).toBe('claude-4');
    expect(event.provider_vendor).toBe('anthropic');
    expect(event.provider_type).toBe('official');
    expect(event.input_tokens).toBe(100);
    expect(event.output_tokens).toBe(50);
    expect(event.cache_read_tokens).toBe(10);
    expect(event.cache_write_tokens).toBe(5);
    expect(event.reasoning_tokens).toBe(10);
    expect(event.total_tokens).toBe(165);
    expect(event.is_unclassified_breakdown).toBe(false);
    expect(event.timestamp_utc).toBe('2026-01-15T10:00:00.000Z');
    expect(typeof event.estimated_cost_usd).toBe('number');
    expect(event.estimated_cost_usd).toBeGreaterThan(0);
    expect(event.pricing_matched).toBe(true);
    // Identity hashes are salted, not raw values or unsalted sha256.
    expect(event.session_hash).toBe(saltedSha256(ctx.config.salt, `session:${CANARY.session}`));
    expect(event.session_hash).not.toBe(CANARY.session);
    expect(event.session_hash).not.toBe(createHash('sha256').update(CANARY.session).digest('hex'));
    expect(event.project_hash).toBe(saltedSha256(ctx.config.salt, `project:${normalizePathForHash('/home/canary-user/secret-project/src', 'linux')}`));
    expect(event.project_hash).not.toContain('canary-user');
    // Same request_id again is idempotent (queued:false, single outbox row).
    const again = await ingestHook(engine, payload, { env: {}, platform: 'linux' });
    expect(again.queued).toBe(false);
    expect(again.event_id).toBe(res.event_id);
    expect(readOutbox(ctx.paths.statePath)).toHaveLength(1);
    engine.close();
  });

  it('drops every extra sensitive field before it can reach the outbox or state DB', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    const payload = basePayload({
      prompt: `${CANARY.prompt} ${CANARY.apiKey}`, 
      messages: [{ role: 'system', content: CANARY.prompt }, { role: 'user', content: CANARY.response }],
      code: `const p = "${CANARY.winPath}";`, 
      response: CANARY.response,
      api_key: CANARY.apiKey,
      authorization: CANARY.bearer,
      cookie: CANARY.cookie,
      oauth: CANARY.oauth,
      email: CANARY.email,
      nested: { secret: CANARY.apiKey, prompt: CANARY.prompt },
      usage: { input_tokens: 100, output_tokens: 50, prompt: CANARY.prompt, raw: CANARY.response },
    });
    const res = await ingestHook(engine, payload, { env: {}, platform: 'linux' });
    expect(res.queued).toBe(true);
    const raw = JSON.stringify(outboxPayloads(ctx.paths.statePath));
    const stateText = readStateText(ctx.paths.statePath);
    for (const canary of CANARY_STRINGS) {
      expect(raw).not.toContain(canary);
      expect(stateText).not.toContain(canary);
    }
    expect(Object.keys(outboxPayloads(ctx.paths.statePath)[0]!)).toHaveLength(24);
    engine.close();
  });

  it('validates total_tokens and unclassified breakdown rules', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    // Matching total is accepted.
    const ok = await ingestHook(
      engine,
      basePayload({ request_id: 'req_total_ok', usage: { input_tokens: 100, output_tokens: 50, total_tokens: 150 } }),
      { env: {} },
    );
    expect(ok.ok).toBe(true);
    // Mismatching total without unclassified flag is rejected.
    await expect(
      ingestHook(engine, basePayload({ request_id: 'req_total_bad', usage: { input_tokens: 100, output_tokens: 50, total_tokens: 999 } }), { env: {} }),
    ).rejects.toMatchObject({ code: 'validation_error' });
    // Unclassified: reported total wins and must be >= sum.
    const unc = await ingestHook(
      engine,
      basePayload({ request_id: 'req_unc', usage: { input_tokens: 100, output_tokens: 50, total_tokens: 200, is_unclassified_breakdown: true } }),
      { env: {} },
    );
    const uncEvent = outboxPayloads(ctx.paths.statePath).find((e) => e.event_id === unc.event_id)!;
    expect(uncEvent.is_unclassified_breakdown).toBe(true);
    expect(uncEvent.total_tokens).toBe(200);
    await expect(
      ingestHook(engine, basePayload({ request_id: 'req_unc_bad', usage: { input_tokens: 100, output_tokens: 50, total_tokens: 120, is_unclassified_breakdown: true } }), { env: {} }),
    ).rejects.toBeInstanceOf(HookValidationError);
    // All-zero usage and non-object payloads are rejected.
    await expect(ingestHook(engine, basePayload({ request_id: 'req_zero', usage: { input_tokens: 0, output_tokens: 0 } }), { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    await expect(ingestHook(engine, 'nope', { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    await expect(ingestHook(engine, { usage: { input_tokens: 1 } }, { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    await expect(ingestHook(engine, basePayload({ timestamp_utc: 'not-a-date' }), { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    await expect(ingestHook(engine, basePayload({ usage: { input_tokens: -1 } }), { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(2);
    engine.close();
  });

  it('accepts epoch seconds and milliseconds and derives local_date with the event-time offset', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    const seconds = 1751355000; // 2025-07-01T07:30:00.000Z
    const secRes = await ingestHook(engine, basePayload({ request_id: 'req_hook_sec', timestamp_utc: seconds }), { env: {} });
    const msRes = await ingestHook(engine, basePayload({ request_id: 'req_hook_ms', timestamp_utc: seconds * 1000 }), { env: {} });
    engine.close();
    expect(secRes.ok).toBe(true);
    expect(msRes.ok).toBe(true);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const expectedDate = new Date(seconds * 1000 - new Date(seconds * 1000).getTimezoneOffset() * 60_000).toISOString().slice(0, 10);
    for (const event of events) {
      expect(event.timestamp_utc).toBe('2025-07-01T07:30:00.000Z');
      expect(event.local_date).toBe(expectedDate);
    }
  });

  it('resolves harness id precedence (--harness > payload > generic-hook) and aliases', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    const a = await ingestHook(engine, basePayload({ request_id: 'req_harness_a', harness_id: 'codex' }), { env: {}, harnessId: 'claude' });
    expect(a.event_id).toBe(computeEventId(ctx.config.device_id, 'claude-code', 'req_harness_a'));
    const b = await ingestHook(engine, basePayload({ request_id: 'req_harness_b', harness_id: 'dsh' }), { env: {} });
    expect(b.event_id).toBe(computeEventId(ctx.config.device_id, 'deepseek-harness', 'req_harness_b'));
    const c = await ingestHook(engine, basePayload({ request_id: 'req_harness_c' }), { env: {} });
    expect(c.event_id).toBe(computeEventId(ctx.config.device_id, 'generic-hook', 'req_harness_c'));
    await expect(ingestHook(engine, basePayload({ request_id: 'req_harness_bad', harness_id: '!!' }), { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events.map((e) => e.harness_id).sort()).toEqual(['claude-code', 'deepseek-harness', 'generic-hook']);
    engine.close();
  });

  it('derives a deterministic hashed source_key when request_id is absent', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const engine = ctx.engine();
    const payload = {
      model: 'gpt-5-codex',
      timestamp_utc: '2026-01-15T10:00:00.000Z',
      usage: { input_tokens: 10, output_tokens: 5 },
    };
    const res = await ingestHook(engine, payload, { env: {}, harnessId: 'codex' });
    const usageJson = stable({
      input_tokens: 10,
      output_tokens: 5,
      cache_read_tokens: 0,
      cache_write_tokens: 0,
      reasoning_tokens: 0,
      is_unclassified_breakdown: false,
    });
    const sourceKey = createHash('sha256').update(`2026-01-15T10:00:00.000Z:gpt-5-codex:${usageJson}`).digest('hex');
    expect(res.event_id).toBe(computeEventId(ctx.config.device_id, 'codex', sourceKey));
    const again = await ingestHook(engine, payload, { env: {}, harnessId: 'codex' });
    expect(again.queued).toBe(false);
    expect(again.event_id).toBe(res.event_id);
    engine.close();
  });

  it('infers vendor attribution from provider.base_url, env base urls and vendor-map without leaking secrets', async () => {
    const ctx = makeTestContext({
      platform: 'linux',
      config: { vendor_map: [{ host: 'relay.example.test', alias: 'myrelay', vendor: 'MyRelay', provider_type: 'relay', multiplier: 1.5 }] },
    });
    const engine = ctx.engine();
    // provider.base_url host matched by vendor-map.
    const mapped = await ingestHook(
      engine,
      basePayload({ request_id: 'req_vendor_map', provider: { base_url: 'https://relay.example.test/v1/chat?key=SECRET' } }),
      { env: {}, harnessId: 'generic-hook' },
    );
    // env base url (ANTHROPIC_BASE_URL) matched by vendor-map.
    const envMapped = await ingestHook(
      engine,
      basePayload({ request_id: 'req_vendor_env' }),
      { env: { ANTHROPIC_BASE_URL: 'https://relay.example.test/anthropic' }, harnessId: 'claude-code' },
    );
    // Explicit vendor wins over everything; multiplier from vendor_map alias.
    const explicit = await ingestHook(
      engine,
      basePayload({ request_id: 'req_vendor_explicit', provider: { vendor: 'MyRelay', type: 'relay' } }),
      { env: { ANTHROPIC_BASE_URL: 'https://relay.example.test' }, harnessId: 'claude-code' },
    );
    const events = outboxPayloads(ctx.paths.statePath);
    const byId = (id: string) => events.find((e) => e.event_id === id)!;
    for (const id of [mapped.event_id, envMapped.event_id]) {
      const event = byId(id);
      expect(event.provider_type).toBe('relay');
      expect(String(event.provider_vendor).toLowerCase()).toBe('myrelay');
    }
    // Explicit vendor: type relay, vendor lowercased slug, 1.5x cost multiplier vs the unmapped base.
    const exp = byId(explicit.event_id);
    expect(exp.provider_vendor).toBe('myrelay');
    expect(exp.provider_type).toBe('relay');
    const baseCtx = makeTestContext({ platform: 'linux' });
    const baseEngine = baseCtx.engine();
    const baseRes = await ingestHook(baseEngine, basePayload({ request_id: 'req_vendor_base' }), { env: {}, harnessId: 'claude-code' });
    const baseEvent = outboxPayloads(baseCtx.paths.statePath).find((e) => e.event_id === baseRes.event_id)!;
    expect(baseEvent.provider_vendor).toBe('unknown');
    expect(Number(exp.estimated_cost_usd)).toBeCloseTo(Number(baseEvent.estimated_cost_usd) * 1.5, 10);
    // Requests/responses never store the base_url or any secret.
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain('relay.example.test');
    expect(stateText).not.toContain('SECRET');
    await expect(ingestHook(engine, basePayload({ request_id: 'req_vendor_bad', provider: { vendor: 'Not A Slug!' } }), { env: {} })).rejects.toMatchObject({ code: 'validation_error' });
    engine.close();
    baseEngine.close();
  });

  it('supports --sync to push the hook event immediately', async () => {
    const requests: Array<{ url: string; body: Buffer }> = [];
    const server = createServer((req, res) => {
      const chunks: Buffer[] = [];
      req.on('data', (c: Buffer) => chunks.push(c));
      req.on('end', () => {
        requests.push({ url: req.url ?? '', body: Buffer.concat(chunks) });
        res.writeHead(200, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ inserted: 1, deduplicated: 0, rejected: [] }));
      });
    });
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = (server.address() as AddressInfo).port;
    try {
      const ctx = makeTestContext({ platform: 'linux', config: { server_url: `http://127.0.0.1:${port}` } });
      const engine = ctx.engine();
      const res = await ingestHook(engine, basePayload({ request_id: 'req_hook_sync' }), { env: {}, sync: true });
      expect(res.ok).toBe(true);
      expect(res.sync).toMatchObject({ attempted: 1, inserted: 1, deduplicated: 0, quarantined: 0, retried: 0 });
      expect(requests).toHaveLength(1);
      expect(requests[0]!.url).toBe('/api/v1/ingest/batch');
      const body = JSON.parse(gunzipSync(requests[0]!.body).toString('utf8')) as { events: Array<{ event_id: string }> };
      expect(body.events.map((e) => e.event_id)).toEqual([res.event_id]);
      expect(readOutbox(ctx.paths.statePath)[0]!.sent_at).not.toBeNull();
      engine.close();
    } finally {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
  });
});
