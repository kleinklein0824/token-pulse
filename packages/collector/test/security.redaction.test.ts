import { existsSync, readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { gunzipSync } from 'node:zlib';
import { afterEach, describe, expect, it } from 'vitest';
import { DatabaseSync } from 'node:sqlite';
import {
  DEFAULT_CATALOG,
  DeviceHeartbeatRequestSchema,
  UsageEventSchema,
  deriveDeviceId,
  generateSalt,
  parseIngestBatchRequest,
  saltedSha256,
  sha256Hex,
} from '@token-pulse/shared';
import {
  CANARY,
  CANARY_STRINGS,
  cleanupTempDirs,
  makeTestContext,
  outboxPayloads,
  readOutbox,
  readStateText,
} from './helpers.js';
import { buildAllFixtures, buildClaudeFixture } from './fixtures.js';

/** Strict 23-field UsageEvent whitelist (DESIGN §12). */
const USAGE_EVENT_KEYS = [
  'event_id',
  'source_key_hash',
  'device_id',
  'device_name',
  'timestamp_utc',
  'local_date',
  'harness_id',
  'harness_version',
  'session_hash',
  'project_hash',
  'raw_model',
  'canonical_model',
  'model_family',
  'provider_vendor',
  'provider_type',
  'input_tokens',
  'output_tokens',
  'cache_read_tokens',
  'cache_write_tokens',
  'reasoning_tokens',
  'total_tokens',
  'is_unclassified_breakdown',
  'estimated_cost_usd',
  'pricing_matched',
] as const;

function assertNoCanary(text: string, label: string): void {
  for (const secret of CANARY_STRINGS) {
    if (text.includes(secret)) {
      throw new Error(`${label} leaked canary string: ${secret.slice(0, 24)}…`);
    }
  }
}

afterEach(() => {
  cleanupTempDirs();
});

describe('security: redaction of scan → outbox → state', () => {
  it('never leaks prompts, replies, keys, cookies, emails or paths from any built-in adapter', async () => {
    const ctx = makeTestContext({
      config: { server_url: 'https://collector.example.test:8443' },
      platform: 'win32',
      now: Date.now() + 10_000,
    });
    buildAllFixtures(ctx.home, Date.now());
    const engine = ctx.engine();
    const report = await engine.scanOnce();
    const cursors = engine.state.listCursors();
    engine.close();

    // Every built-in adapter produced events (claude 2, codex 2, dsh 3, opencode 1, minimax 3, kimi 2, antigravity 1).
    expect(report.totals.enqueued).toBe(14);
    const harnesses = new Set(report.harnesses.filter((h) => h.enqueued > 0).map((h) => h.harness_id));
    expect([...harnesses].sort()).toEqual(['antigravity', 'claude-code', 'codex', 'deepseek-harness', 'kimi-code', 'minimax', 'opencode']);
    const genericHook = report.harnesses.find((h) => h.harness_id === 'generic-hook');
    expect(genericHook?.enqueued ?? 0).toBe(0);

    const rows = readOutbox(ctx.paths.statePath);
    expect(rows).toHaveLength(14);
    const payloads = outboxPayloads(ctx.paths.statePath);
    for (const payload of payloads) {
      expect(Object.keys(payload).sort()).toEqual([...USAGE_EVENT_KEYS].sort());
      expect(Object.keys(payload)).toHaveLength(24);
      // Strict schema: unknown properties rejected, invariants checked.
      expect(() => UsageEventSchema.parse(payload)).not.toThrow();
      const serialized = JSON.stringify(payload);
      assertNoCanary(serialized, 'outbox payload');
      expect(serialized).not.toContain(ctx.home);
      expect(serialized.toLowerCase()).not.toMatch(/prompt|response|cookie|oauth|api[_-]?key|authorization|bearer/);
    }

    // State DB (main + WAL) stores only hashes, cursors and events — never prompt / path / key text.
    const stateText = readStateText(ctx.paths.statePath);
    assertNoCanary(stateText, 'state sqlite');
    expect(stateText).not.toContain(ctx.home);

    // Cursors key files by sha256(harness|path), never by the raw path.
    expect(cursors.length).toBeGreaterThanOrEqual(7);
    const db = new DatabaseSync(ctx.paths.statePath, { readOnly: true });
    try {
      const cursorRows = db.prepare('SELECT * FROM file_cursors').all() as unknown as Array<Record<string, unknown>>;
      expect(cursorRows.length).toBeGreaterThanOrEqual(7);
      for (const row of cursorRows) {
        expect(String(row.file_key)).toMatch(/^[a-f0-9]{64}$/);
        expect(String(row.harness_id)).not.toContain('canary');
        const rowText = JSON.stringify(row);
        assertNoCanary(rowText, 'file_cursor row');
        expect(rowText).not.toContain(ctx.home);
        expect(rowText).not.toContain('canary-user');
      }
      const outboxRows = db.prepare('SELECT event_id, payload_json, last_error FROM outbox').all() as unknown as Array<Record<string, unknown>>;
      for (const row of outboxRows) {
        assertNoCanary(JSON.stringify(row), 'outbox row');
      }
    } finally {
      db.close();
    }

    // No stray files with raw logs in the data directory.
    const files = readdirSync(ctx.dataDir);
    for (const file of files) {
      const full = path.join(ctx.dataDir, file);
      if (file === 'config.json') continue;
      if (!/^collector-state\.sqlite/.test(file)) continue;
      assertNoCanary(readFileSync(full).toString('utf8'), `state file ${file}`);
    }
  });

  it('stores salted session/project hashes that differ from the raw value, sha256(raw) and another device salt', async () => {
    const ctxA = makeTestContext({ platform: 'win32', now: Date.now() + 10_000 });
    buildClaudeFixture(ctxA.home);
    const engineA = ctxA.engine();
    await engineA.scanOnce({ harnessId: 'claude-code' });
    engineA.close();
    const eventsA = outboxPayloads(ctxA.paths.statePath);
    expect(eventsA).toHaveLength(2);
    const claudeA = eventsA.find((e) => e.raw_model === 'claude-sonnet-4-5-20250929');
    expect(claudeA).toBeDefined();
    const saltA = ctxA.config.salt;
    expect(claudeA!.session_hash).toBe(saltedSha256(saltA, `session:${CANARY.session}`));
    expect(claudeA!.project_hash).toBe(saltedSha256(saltA, 'project:c:/users/canary-user/secret-project'));
    expect(claudeA!.session_hash).not.toBe(CANARY.session);
    expect(claudeA!.project_hash).not.toBe(CANARY.winProject);
    expect(claudeA!.session_hash).not.toBe(sha256Hex(CANARY.session));
    expect(claudeA!.project_hash).not.toBe(sha256Hex(CANARY.winProject));
    expect(claudeA!.session_hash).not.toBe(sha256Hex(CANARY.winProject));
    expect(claudeA!.project_hash).not.toBe(saltedSha256(saltA, `session:${CANARY.session}`));
    // Salted hash is not the unsalted hash of the prefixed value either.
    expect(claudeA!.session_hash).not.toBe(sha256Hex(`session:${CANARY.session}`));

    const ctxB = makeTestContext({ platform: 'win32', now: Date.now() + 10_000 });
    expect(ctxB.config.salt).not.toBe(saltA);
    buildClaudeFixture(ctxB.home);
    const engineB = ctxB.engine();
    await engineB.scanOnce({ harnessId: 'claude-code' });
    engineB.close();
    const eventsB = outboxPayloads(ctxB.paths.statePath);
    const claudeB = eventsB.find((e) => e.raw_model === 'claude-sonnet-4-5-20250929');
    expect(claudeB).toBeDefined();
    expect(claudeB!.session_hash).not.toBe(claudeA!.session_hash);
    expect(claudeB!.project_hash).not.toBe(claudeA!.project_hash);
    expect(claudeB!.event_id).not.toBe(claudeA!.event_id);
    expect(claudeB!.device_id).not.toBe(claudeA!.device_id);

    // Same salt on a second device yields the same pseudonyms (linkable only with the same salt).
    const salt = generateSalt();
    const deviceId = deriveDeviceId(salt, 'canary-device-0001');
    expect(deviceId).toBe(deriveDeviceId(salt, 'canary-device-0001'));
    const ctxC = makeTestContext({ platform: 'win32', now: Date.now() + 10_000, config: { salt, device_id: deviceId } });
    const ctxD = makeTestContext({ platform: 'win32', now: Date.now() + 10_000, config: { salt, device_id: deviceId } });
    buildClaudeFixture(ctxC.home);
    buildClaudeFixture(ctxD.home);
    const eC = ctxC.engine();
    await eC.scanOnce({ harnessId: 'claude-code' });
    eC.close();
    const eD = ctxD.engine();
    await eD.scanOnce({ harnessId: 'claude-code' });
    eD.close();
    const c = outboxPayloads(ctxC.paths.statePath).find((e) => e.raw_model === 'claude-sonnet-4-5-20250929')!;
    const d = outboxPayloads(ctxD.paths.statePath).find((e) => e.raw_model === 'claude-sonnet-4-5-20250929')!;
    expect(c.session_hash).toBe(d.session_hash);
    expect(c.project_hash).toBe(d.project_hash);
    expect(c.device_id).toBe(d.device_id);
  });

  it('only talks to server_url and sends redacted, parseable gzip batches + heartbeat + catalog', async () => {
    const ctx = makeTestContext({
      config: { server_url: 'https://collector.example.test:8443' },
      platform: 'win32',
      now: Date.now() + 10_000,
    });
    buildAllFixtures(ctx.home, Date.now());

    interface Captured {
      url: string;
      method: string;
      headers: Record<string, string>;
      body: Buffer | null;
    }
    const calls: Captured[] = [];
    const mockFetch = (async (input: unknown, init: RequestInit = {}): Promise<Response> => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : (input as { url: string }).url;
      const headers: Record<string, string> = {};
      if (init.headers && !(init.headers instanceof Headers) && !Array.isArray(init.headers)) {
        for (const [k, v] of Object.entries(init.headers)) headers[k.toLowerCase()] = String(v);
      }
      let body: Buffer | null = null;
      if (init.body !== undefined && init.body !== null) {
        if (typeof init.body === 'string') body = Buffer.from(init.body, 'utf8');
        else if (init.body instanceof Uint8Array) body = Buffer.from(init.body);
        else if (init.body instanceof ArrayBuffer) body = Buffer.from(new Uint8Array(init.body));
        else body = Buffer.from(String(init.body), 'utf8');
      }
      calls.push({ url, method: (init.method ?? 'GET').toUpperCase(), headers, body });
      const json = (value: unknown, status = 200): Response =>
        new Response(JSON.stringify(value), { status, headers: { 'content-type': 'application/json' } });
      if (url === 'https://collector.example.test:8443/api/v1/config/catalog') return json(DEFAULT_CATALOG);
      if (url === 'https://collector.example.test:8443/api/v1/ingest/batch') {
        const raw = gunzipSync(body!).toString('utf8');
        const parsed = JSON.parse(raw) as { events: unknown[] };
        return json({ inserted: parsed.events.length, deduplicated: 0, rejected: [] });
      }
      if (url === 'https://collector.example.test:8443/api/v1/devices/heartbeat') return json({ ok: true });
      if (url === 'https://collector.example.test:8443/health') return json({ ok: true, name: 'token-pulse', version: '0.1.0' });
      return json({ error: 'unexpected_url' }, 404);
    }) as unknown as typeof fetch;

    const engine = ctx.engine({ fetchImpl: mockFetch });
    const round = await engine.runRound();
    const doctor = await engine.doctor();
    const status = engine.status();
    engine.close();

    expect(round.scan.totals.enqueued).toBe(14);
    expect(round.catalog?.updated).toBe(true);
    expect(round.sync?.inserted).toBe(14);
    expect(round.sync?.retried).toBe(0);
    expect(round.sync?.quarantined).toBe(0);
    expect(round.heartbeat?.sent).toBe(true);
    expect(readOutbox(ctx.paths.statePath).every((row) => row.sent_at !== null)).toBe(true);

    // Only the configured server was ever contacted.
    const ingest = calls.filter((c) => c.url.endsWith('/api/v1/ingest/batch'));
    const catalog = calls.filter((c) => c.url.endsWith('/api/v1/config/catalog'));
    const heartbeat = calls.filter((c) => c.url.endsWith('/api/v1/devices/heartbeat'));
    const health = calls.filter((c) => c.url.endsWith('/health'));
    expect(ingest).toHaveLength(1);
    expect(catalog).toHaveLength(1);
    expect(heartbeat).toHaveLength(1);
    expect(health).toHaveLength(1);
    expect(calls).toHaveLength(4);
    for (const call of calls) {
      const u = new URL(call.url);
      expect(u.protocol).toBe('https:');
      expect(u.host).toBe('collector.example.test:8443');
      for (const secret of CANARY_STRINGS) expect(call.url).not.toContain(secret);
      for (const [name, value] of Object.entries(call.headers)) {
        if (name === 'authorization') expect(value).toBe(`Bearer ${ctx.config.device_token}`);
        else assertNoCanary(value, `header ${name}`);
      }
    }

    const ingestCall = ingest[0]!;
    expect(ingestCall.method).toBe('POST');
    expect(ingestCall.headers['content-encoding']).toBe('gzip');
    expect(ingestCall.headers['content-type']).toBe('application/json');
    expect(ingestCall.headers['authorization']).toBe(`Bearer ${ctx.config.device_token}`);
    expect(ingestCall.headers['x-device-id']).toBe(ctx.config.device_id);
    expect(ingestCall.headers['x-client-version']).toBeTruthy();
    // Body is gzip (magic bytes 1f 8b), not plaintext JSON.
    expect(ingestCall.body!.subarray(0, 2).toString('hex')).toBe('1f8b');
    expect(() => JSON.parse(ingestCall.body!.toString('utf8'))).toThrow();
    const rawJson = gunzipSync(ingestCall.body!).toString('utf8');
    assertNoCanary(rawJson, 'ingest request body');
    const parsedBatch = parseIngestBatchRequest(JSON.parse(rawJson));
    expect(parsedBatch.schema_version).toBe(1);
    expect(parsedBatch.events).toHaveLength(14);
    for (const event of parsedBatch.events) {
      expect(Object.keys(event).sort()).toEqual([...USAGE_EVENT_KEYS].sort());
      expect(() => UsageEventSchema.parse(event)).not.toThrow();
      assertNoCanary(JSON.stringify(event), 'ingest event');
    }
    const rawBatchObj = JSON.parse(rawJson) as Record<string, unknown>;
    expect(Object.keys(rawBatchObj).sort()).toEqual(['batch_id', 'events', 'schema_version']);

    // Catalog GET is authenticated and conditional; heartbeat body is strict.
    const catalogCall = catalog[0]!;
    expect(catalogCall.method).toBe('GET');
    expect(catalogCall.headers['authorization']).toBe(`Bearer ${ctx.config.device_token}`);
    expect(catalogCall.headers['if-none-match']).toBeTruthy();
    const hbCall = heartbeat[0]!;
    expect(hbCall.method).toBe('POST');
    expect(hbCall.headers['authorization']).toBe(`Bearer ${ctx.config.device_token}`);
    expect(hbCall.headers['x-device-id']).toBe(ctx.config.device_id);
    const hbText = hbCall.body!.toString('utf8');
    assertNoCanary(hbText, 'heartbeat body');
    const hbParsed = DeviceHeartbeatRequestSchema.parse(JSON.parse(hbText));
    expect(hbParsed.harnesses).toEqual(expect.arrayContaining(['claude-code', 'codex', 'deepseek-harness', 'generic-hook']));
    expect((hbParsed.platform ?? '').startsWith('win32-')).toBe(true);

    // doctor / status reports never expose the token, salt or canary data.
    const doctorJson = JSON.stringify(doctor);
    const statusJson = JSON.stringify(status);
    // Local reports intentionally show local config/data paths for troubleshooting; they are never uploaded.
    for (const text of [doctorJson, statusJson]) {
      assertNoCanary(text, 'doctor/status report');
      expect(text).not.toContain(ctx.config.device_token);
      expect(text).not.toContain(ctx.config.salt);
    }
    expect(doctor.config.device_token).toMatch(/\*\*\*\*/);
    expect(status.config.device_token).toMatch(/\*\*\*\*/);
    expect(doctor.config.salt_present).toBe(true);
    expect(doctor.connectivity?.ok).toBe(true);
    expect(doctor.vendor_map).toEqual([]);
    expect(existsSync(ctx.paths.catalogPath)).toBe(true);
    expect(readFileSync(ctx.paths.catalogPath, 'utf8')).not.toContain(ctx.config.device_token);
  });
});
