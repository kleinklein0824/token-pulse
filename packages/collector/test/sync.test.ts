import { afterEach, describe, expect, it } from 'vitest';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { gunzipSync } from 'node:zlib';
import {
  DEFAULT_CATALOG,
  DeviceHeartbeatRequestSchema,
  parseCatalogConfig,
  parseIngestBatchRequest,
  UsageEventSchema,
} from '@token-pulse/shared';
import { cleanupTempDirs, makeTestContext, readOutbox, readQuarantine } from './helpers.js';
import { ingestHook } from '../src/hook.js';
import { loadCachedCatalog } from '../src/catalog.js';
import { VERSION } from '../src/version.js';

interface CapturedRequest {
  method: string;
  url: string;
  headers: Record<string, string | string[] | undefined>;
  body: Buffer;
}

type Handler = (req: CapturedRequest, res: import('node:http').ServerResponse, index: number) => void;

interface TestServer {
  url: string;
  requests: CapturedRequest[];
  setHandler: (h: Handler) => void;
  close: () => Promise<void>;
}

async function startServer(initial?: Handler): Promise<TestServer> {
  const requests: CapturedRequest[] = [];
  let handler: Handler = initial ?? ((_req, res) => {
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ inserted: 0, deduplicated: 0, rejected: [] }));
  });
  const server = createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on('data', (chunk: Buffer) => chunks.push(chunk));
    req.on('end', () => {
      const captured: CapturedRequest = {
        method: req.method ?? '',
        url: req.url ?? '',
        headers: req.headers,
        body: Buffer.concat(chunks),
      };
      requests.push(captured);
      handler(captured, res, requests.length);
    });
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const address = server.address() as AddressInfo;
  return {
    url: `http://127.0.0.1:${address.port}`,
    requests,
    setHandler: (h: Handler) => {
      handler = h;
    },
    close: () =>
      new Promise<void>((resolve) => {
        server.closeAllConnections();
        server.close(() => resolve());
      }),
  };
}

function hookPayload(requestId: string, input = 100, output = 20): Record<string, unknown> {
  return {
    model: 'claude-sonnet-4-5',
    timestamp_utc: '2026-01-15T10:00:00.000Z',
    request_id: requestId,
    usage: { input_tokens: input, output_tokens: output },
  };
}

function okHandler(): Handler {
  return (req, res) => {
    const json = JSON.parse(gunzipSync(req.body).toString('utf8')) as { events: unknown[] };
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ inserted: json.events.length, deduplicated: 0, rejected: [] }));
  };
}

const servers: TestServer[] = [];
async function serverWith(handler?: Handler): Promise<TestServer> {
  const s = await startServer(handler);
  servers.push(s);
  return s;
}

afterEach(async () => {
  while (servers.length > 0) await servers.pop()!.close();
  cleanupTempDirs();
});

describe('outbox sync', () => {
  it('posts gzip-compressed IngestBatchRequest batches with auth headers and marks events sent', async () => {
    const server = await serverWith(okHandler());
    const ctx = makeTestContext({ config: { server_url: server.url, batch_size: 2 } });
    const engine = ctx.engine();
    for (const id of ['req_sync_1', 'req_sync_2', 'req_sync_3']) {
      const res = await ingestHook(engine, hookPayload(id), { env: {} });
      expect(res.queued).toBe(true);
    }
    const sync = await engine.syncOutbox();
    expect(sync.attempted).toBe(3);
    expect(sync.inserted).toBe(3);
    expect(sync.deduplicated).toBe(0);
    expect(sync.quarantined).toBe(0);
    expect(sync.retried).toBe(0);
    expect(sync.batches).toBe(2);
    expect(sync.error).toBeUndefined();
    expect(server.requests).toHaveLength(2);
    const seen: string[] = [];
    for (const req of server.requests) {
      expect(req.method).toBe('POST');
      expect(req.url).toBe('/api/v1/ingest/batch');
      expect(req.headers['content-encoding']).toBe('gzip');
      expect(req.headers['content-type']).toBe('application/json');
      expect(req.headers.authorization).toBe(`Bearer ${ctx.config.device_token}`);
      expect(req.headers['x-device-id']).toBe(ctx.config.device_id);
      expect(req.headers['x-client-version']).toBe(VERSION);
      expect(req.body[0]).toBe(0x1f);
      expect(req.body[1]).toBe(0x8b);
      const json = JSON.parse(gunzipSync(req.body).toString('utf8')) as unknown;
      const batch = parseIngestBatchRequest(json);
      expect(batch.schema_version).toBe(1);
      expect(typeof batch.batch_id).toBe('string');
      expect(batch.events.length).toBeLessThanOrEqual(2);
      for (const event of batch.events) {
        const parsed = UsageEventSchema.parse(event);
        expect(Object.keys(parsed)).toHaveLength(24);
        expect(parsed.device_id).toBe(ctx.config.device_id);
        expect(parsed.device_name).toBe(ctx.config.device_name);
        seen.push(parsed.event_id);
      }
    }
    expect(seen).toHaveLength(3);
    const rows = readOutbox(ctx.paths.statePath);
    expect(rows.every((r) => r.sent_at !== null)).toBe(true);
    expect(engine.state.getKv('last_sync_at')).toBe(new Date(ctx.clock.now).toISOString());
    expect(engine.state.getKv('last_sync_error')).toBeNull();
    const again = await engine.syncOutbox();
    expect(again.skipped).toBe('nothing_pending');
    expect(server.requests).toHaveLength(2);
    engine.close();
  });

  it('retries the ingest POST once when a stale keep-alive socket resets', async () => {
    const server = await serverWith(okHandler());
    const ctx = makeTestContext({ config: { server_url: server.url } });
    let postAttempts = 0;
    const flakyFetch: typeof fetch = async (input, init) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
      if (url.includes('/api/v1/ingest/batch')) {
        postAttempts += 1;
        if (postAttempts === 1) {
          const cause = Object.assign(new Error('read ECONNRESET'), { code: 'ECONNRESET' });
          throw Object.assign(new Error('socket hang up'), { cause });
        }
      }
      return fetch(input, init);
    };
    const engine = ctx.engine({ fetchImpl: flakyFetch });
    await ingestHook(engine, hookPayload('req_reset_1'), { env: {} });
    const sync = await engine.syncOutbox();
    expect(postAttempts).toBe(2);
    expect(sync.inserted).toBe(1);
    expect(sync.retried).toBe(0);
    expect(sync.error).toBeUndefined();
    expect(server.requests).toHaveLength(1);
    const rows = readOutbox(ctx.paths.statePath);
    expect(rows[0]!.sent_at).not.toBeNull();
    expect(rows[0]!.attempts).toBe(0);
    engine.close();
  });

  it('keeps events on 429/5xx, backs off exponentially and succeeds after the window', async () => {
    const server = await serverWith((_req, res) => {
      res.writeHead(429, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: 'rate_limited' }));
    });
    const ctx = makeTestContext({ config: { server_url: server.url } });
    const engine = ctx.engine();
    await ingestHook(engine, hookPayload('req_retry_1'), { env: {} });
    ctx.clock.now = 1_800_000_000_000;
    const first = await engine.syncOutbox();
    expect(first.attempted).toBe(1);
    expect(first.retried).toBe(1);
    expect(first.inserted).toBe(0);
    expect(first.error).toBe('http_429');
    let rows = readOutbox(ctx.paths.statePath);
    expect(rows).toHaveLength(1);
    expect(rows[0]!.sent_at).toBeNull();
    expect(rows[0]!.attempts).toBe(1);
    expect(rows[0]!.last_error).toBe('http_429');
    const retry1 = Date.parse(rows[0]!.next_retry_at!);
    expect(retry1 - ctx.clock.now).toBeGreaterThanOrEqual(9_000);
    expect(retry1 - ctx.clock.now).toBeLessThanOrEqual(12_000);
    expect(engine.state.getKv('last_sync_error')).toBe('http_429');
    // Still inside the backoff window → nothing is attempted.
    const early = await engine.syncOutbox();
    expect(early.skipped).toBe('nothing_pending');
    expect(server.requests).toHaveLength(1);
    // After the window, a 500 keeps the event and grows the delay.
    server.setHandler((_req, res) => {
      res.writeHead(500, { 'content-type': 'application/json' });
      res.end('{}');
    });
    ctx.clock.now = retry1 + 50;
    const second = await engine.syncOutbox();
    expect(second.retried).toBe(1);
    expect(second.error).toBe('http_500');
    rows = readOutbox(ctx.paths.statePath);
    expect(rows[0]!.attempts).toBe(2);
    const retry2 = Date.parse(rows[0]!.next_retry_at!);
    expect(retry2 - ctx.clock.now).toBeGreaterThanOrEqual(19_000);
    expect(retry2 - ctx.clock.now).toBeLessThanOrEqual(22_000);
    expect(retry2 - ctx.clock.now).toBeGreaterThan(retry1 - 1_800_000_000_000);
    server.setHandler(okHandler());
    ctx.clock.now = retry2 + 50;
    const third = await engine.syncOutbox();
    expect(third.inserted).toBe(1);
    expect(third.retried).toBe(0);
    rows = readOutbox(ctx.paths.statePath);
    expect(rows[0]!.sent_at).not.toBeNull();
    expect(engine.state.getKv('last_sync_error')).toBeNull();
    expect(engine.state.getKv('last_sync_at')).toBe(new Date(ctx.clock.now).toISOString());
    engine.close();
  });

  it('quarantines batches on 400/413/422 validation failures and never loops', async () => {
    for (const status of [400, 413, 422]) {
      const server = await serverWith((_req, res) => {
        res.writeHead(status, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ error: 'invalid' }));
      });
      const ctx = makeTestContext({ config: { server_url: server.url } });
      const engine = ctx.engine();
      await ingestHook(engine, hookPayload(`req_bad_1_${status}`), { env: {} });
      await ingestHook(engine, hookPayload(`req_bad_2_${status}`), { env: {} });
      const sync = await engine.syncOutbox();
      expect(sync.attempted).toBe(2);
      expect(sync.quarantined).toBe(2);
      expect(sync.retried).toBe(0);
      expect(sync.error).toBe(`http_${status}`);
      expect(readOutbox(ctx.paths.statePath)).toHaveLength(0);
      const quarantined = readQuarantine(ctx.paths.statePath);
      expect(quarantined).toHaveLength(2);
      expect(quarantined.every((q) => q.reason === `http_${status}`)).toBe(true);
      expect(engine.state.outboxCounts()).toEqual({ pending: 0, sent: 0, quarantined: 2 });
      const again = await engine.syncOutbox();
      expect(again.skipped).toBe('nothing_pending');
      expect(server.requests).toHaveLength(1);
      engine.close();
    }
  });

  it('marks accepted events sent and quarantines only rejected indices', async () => {
    const server = await serverWith((_req, res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ inserted: 2, deduplicated: 0, rejected: [{ index: 1, code: 'device_mismatch', message: 'device mismatch' }] }));
    });
    const ctx = makeTestContext({ config: { server_url: server.url } });
    const engine = ctx.engine();
    const ids: string[] = [];
    for (const id of ['req_partial_0', 'req_partial_1', 'req_partial_2']) {
      const res = await ingestHook(engine, hookPayload(id), { env: {} });
      ids.push(res.event_id);
    }
    const sync = await engine.syncOutbox();
    expect(sync.attempted).toBe(3);
    expect(sync.inserted).toBe(2);
    expect(sync.quarantined).toBe(1);
    expect(sync.retried).toBe(0);
    const rows = readOutbox(ctx.paths.statePath);
    expect(rows.filter((r) => r.sent_at !== null)).toHaveLength(2);
    expect(rows.filter((r) => r.sent_at === null)).toHaveLength(0);
    const quarantined = readQuarantine(ctx.paths.statePath);
    expect(quarantined).toHaveLength(1);
    expect(quarantined[0]!.reason).toBe('rejected:device_mismatch');
    const rejectedEventId = quarantined[0]!.event_id;
    expect(ids).toContain(rejectedEventId);
    // Order preserved: the rejected index (1) corresponds to the second event.
    expect(rejectedEventId).toBe(ids[1]);
    engine.close();
  });

  it('retries on malformed server responses and on network errors', async () => {
    const server = await serverWith((_req, res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end('not-json');
    });
    const ctx = makeTestContext({ config: { server_url: server.url } });
    const engine = ctx.engine();
    await ingestHook(engine, hookPayload('req_invalid_resp'), { env: {} });
    ctx.clock.now = 1_800_000_000_000;
    const bad = await engine.syncOutbox();
    expect(bad.retried).toBe(1);
    expect(bad.error).toBe('invalid_response');
    expect(readOutbox(ctx.paths.statePath)[0]!.attempts).toBe(1);
    engine.close();

    // Network error: server is closed before syncing.
    const dead = await startServer();
    const deadUrl = dead.url;
    await dead.close();
    const ctx2 = makeTestContext({ config: { server_url: deadUrl } });
    const engine2 = ctx2.engine();
    await ingestHook(engine2, hookPayload('req_net_err'), { env: {} });
    ctx2.clock.now = 1_800_000_000_000;
    const net = await engine2.syncOutbox();
    expect(net.attempted).toBe(1);
    expect(net.retried).toBe(1);
    expect(net.inserted).toBe(0);
    expect(net.error).toBeTruthy();
    const rows = readOutbox(ctx2.paths.statePath);
    expect(rows[0]!.sent_at).toBeNull();
    expect(rows[0]!.attempts).toBe(1);
    engine2.close();
  });

  it('skips sync when the server url or device token is missing', async () => {
    const ctx = makeTestContext({ config: { server_url: '', device_token: '' } });
    const engine = ctx.engine();
    const res = await engine.syncOutbox();
    expect(res.skipped).toBe('no_server_url');
    engine.close();
    const ctx2 = makeTestContext({ config: { device_token: '' } });
    const engine2 = ctx2.engine();
    const res2 = await engine2.syncOutbox();
    expect(res2.skipped).toBe('no_device_token');
    engine2.close();
  });
});

describe('device heartbeat', () => {
  it('posts harnesses/version/platform at most once per interval and backs off after failures', async () => {
    let fail = false;
    const server = await serverWith((_req, res) => {
      if (fail) {
        res.writeHead(503, { 'content-type': 'application/json' });
        res.end('{}');
        return;
      }
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ ok: true }));
    });
    const ctx = makeTestContext({ platform: 'linux', config: { server_url: server.url, heartbeat_interval_seconds: 60 } });
    ctx.clock.now = 1_800_000_000_000;
    const engine = ctx.engine();
    const first = await engine.heartbeat();
    expect(first.sent).toBe(true);
    expect(server.requests).toHaveLength(1);
    const req = server.requests[0]!;
    expect(req.method).toBe('POST');
    expect(req.url).toBe('/api/v1/devices/heartbeat');
    expect(req.headers.authorization).toBe(`Bearer ${ctx.config.device_token}`);
    expect(req.headers['x-device-id']).toBe(ctx.config.device_id);
    expect(req.headers['x-client-version']).toBe(VERSION);
    const body = DeviceHeartbeatRequestSchema.parse(JSON.parse(req.body.toString('utf8')));
    expect(body.harnesses).toContain('claude-code');
    expect(body.harnesses).toContain('generic-hook');
    expect(body.harnesses).toContain('gemini-cli');
    expect(body.harnesses).toContain('cline');
    expect(body.harnesses).toContain('roo-code');
    expect(body.harnesses).toContain('qwen-code');
    expect(body.harnesses).toHaveLength(12);
    expect(body.collector_version).toBe(VERSION);
    expect(body.platform).toBe(`linux-${process.arch}`);
    expect(body.device_name).toBe(ctx.config.device_name);
    const notDue = await engine.heartbeat();
    expect(notDue.sent).toBe(false);
    expect(notDue.skipped).toBe('not_due');
    expect(server.requests).toHaveLength(1);
    ctx.clock.now += 61_000;
    fail = true;
    const failed = await engine.heartbeat();
    expect(failed.sent).toBe(false);
    expect(failed.error).toBe('http_503');
    expect(engine.state.getKv('last_heartbeat_error')).toBe('http_503');
    const backoff = await engine.heartbeat();
    expect(backoff.skipped).toBe('backoff');
    expect(server.requests).toHaveLength(2);
    fail = false;
    ctx.clock.now += 120_000;
    const recovered = await engine.heartbeat();
    expect(recovered.sent).toBe(true);
    expect(engine.state.getKv('last_heartbeat_error')).toBeNull();
    expect(engine.state.getKv('last_heartbeat_at')).toBe(new Date(ctx.clock.now).toISOString());
    engine.close();
  });
});

describe('catalog refresh and runRound', () => {
  it('fetches the server catalog with If-None-Match, caches it, handles 304 and falls back on failure', async () => {
    const serverCatalog = parseCatalogConfig({ ...DEFAULT_CATALOG, version: 2, updated_at: '2026-01-15T00:00:00.000Z' });
    let mode: 'ok' | 'not_modified' | 'error' = 'ok';
    const server = await serverWith((req, res) => {
      if (req.url === '/api/v1/config/catalog') {
        if (mode === 'ok' && req.headers['if-none-match'] !== '"2"') {
          res.writeHead(200, { 'content-type': 'application/json', etag: '"2"' });
          res.end(JSON.stringify(serverCatalog));
          return;
        }
        if (mode === 'ok' || mode === 'not_modified') {
          res.writeHead(304);
          res.end();
          return;
        }
        res.writeHead(500, { 'content-type': 'application/json' });
        res.end('{}');
        return;
      }
      if (req.url === '/api/v1/devices/heartbeat') {
        res.writeHead(200, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ ok: true }));
        return;
      }
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ inserted: 0, deduplicated: 0, rejected: [] }));
    });
    const ctx = makeTestContext({ config: { server_url: server.url } });
    ctx.clock.now = 1_800_000_000_000;
    const engine = ctx.engine();
    const round1 = await engine.runRound({ harnessId: 'claude-code' });
    expect(round1.catalog).toEqual({ updated: true, version: 2 });
    expect(round1.sync?.skipped).toBe('nothing_pending');
    expect(round1.heartbeat?.sent).toBe(true);
    const catalogReq = server.requests[0]!;
    expect(catalogReq.method).toBe('GET');
    expect(catalogReq.url).toBe('/api/v1/config/catalog');
    expect(catalogReq.headers.authorization).toBe(`Bearer ${ctx.config.device_token}`);
    expect(catalogReq.headers['if-none-match']).toBe(`"${DEFAULT_CATALOG.version}"`);
    const cached = loadCachedCatalog(ctx.paths);
    expect(cached.info.source).toBe('cache');
    expect(cached.catalog.version).toBe(2);
    expect(engine.config.catalog?.version).toBe(2);
    // Second round sends If-None-Match "2" and receives 304; heartbeat is not due yet.
    ctx.clock.now += 5_000;
    const round2 = await engine.runRound({ harnessId: 'claude-code' });
    expect(round2.catalog).toEqual({ updated: false, version: 2 });
    expect(round2.heartbeat?.skipped).toBe('not_due');
    const catalogReqs = server.requests.filter((r) => r.url === '/api/v1/config/catalog');
    expect(catalogReqs).toHaveLength(2);
    expect(catalogReqs[1]!.headers['if-none-match']).toBe('"2"');
    // Server error keeps the cached catalog and never throws.
    mode = 'error';
    const round3 = await engine.runRound({ harnessId: 'claude-code' });
    expect(round3.catalog).toEqual({ updated: false, version: 2, error: 'http_500' });
    expect(loadCachedCatalog(ctx.paths).catalog.version).toBe(2);
    engine.close();
  });
});
