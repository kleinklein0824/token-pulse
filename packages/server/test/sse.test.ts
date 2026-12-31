import type { AddressInfo } from 'node:net';
import { serve } from '@hono/node-server';
import { afterEach, describe, expect, it } from 'vitest';
import type { CatalogConfig, IngestBatchResponse, LiveHeartbeatEvent, LiveUsageEvent } from '@token-pulse/shared';
import { createHarness, makeEvent } from './helpers.js';
import type { TestHarness } from './helpers.js';

interface SseEvent {
  event: string;
  data: unknown;
}

class SseClient {
  status = 0;
  headers = new Headers();
  private buffer = '';
  private events: SseEvent[] = [];
  private controller = new AbortController();
  private reader: ReadableStreamDefaultReader<Uint8Array> | null = null;
  private url: string;
  private init: RequestInit;
  constructor(url: string, init: RequestInit = {}) {
    this.url = url;
    this.init = init;
  }
  async connect(): Promise<void> {
    const headers = { Accept: 'text/event-stream', ...((this.init.headers as Record<string, string> | undefined) ?? {}) };
    const res = await fetch(this.url, { ...this.init, headers, signal: this.controller.signal });
    this.status = res.status;
    this.headers = res.headers;
    if (!res.body) return;
    this.reader = res.body.getReader();
    void this.pump();
  }
  private async pump(): Promise<void> {
    const decoder = new TextDecoder();
    try {
      while (this.reader) {
        const { value, done } = await this.reader.read();
        if (done) break;
        this.buffer += decoder.decode(value, { stream: true });
        this.process();
      }
    } catch {
      // aborted
    }
  }
  private process(): void {
    const sep = '\n\n';
    let idx = this.buffer.indexOf(sep);
    while (idx >= 0) {
      const block = this.buffer.slice(0, idx);
      this.buffer = this.buffer.slice(idx + sep.length);
      let event = 'message';
      const dataLines: string[] = [];
      for (const line of block.split('\n')) {
        if (line.startsWith('event:')) event = line.slice(6).trim();
        else if (line.startsWith('data:')) dataLines.push(line.slice(5).trim());
      }
      if (dataLines.length > 0) {
        const text = dataLines.join('\n');
        let data: unknown = text;
        try {
          data = JSON.parse(text);
        } catch {
          // keep text
        }
        this.events.push({ event, data });
      }
      idx = this.buffer.indexOf(sep);
    }
  }
  async waitFor<T = unknown>(predicate: (e: SseEvent) => boolean, timeoutMs = 5000): Promise<{ event: string; data: T }> {
    const start = Date.now();
    for (;;) {
      const found = this.events.find(predicate);
      if (found) return found as { event: string; data: T };
      if (Date.now() - start > timeoutMs) {
        throw new Error('Timed out waiting for SSE event. Received: ' + JSON.stringify(this.events));
      }
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
  }
  received(): SseEvent[] {
    return this.events;
  }
  close(): void {
    this.controller.abort();
  }
}

const harnesses: TestHarness[] = [];
const clients: SseClient[] = [];
const servers: Array<() => Promise<void>> = [];
const open = { harnesses, clients, servers };

afterEach(async () => {
  while (open.clients.length > 0) open.clients.pop()?.close();
  while (open.servers.length > 0) await open.servers.pop()?.();
  while (open.harnesses.length > 0) open.harnesses.pop()?.close();
});

async function listen(h: TestHarness): Promise<string> {
  const server = serve({ fetch: h.ctx.app.fetch, port: 0, hostname: '127.0.0.1' });
  await new Promise<void>((resolve, reject) => {
    server.once('listening', () => resolve());
    server.once('error', reject);
  });
  const addr = server.address() as AddressInfo;
  open.servers.push(
    () =>
      new Promise<void>((resolve) => {
        server.close(() => resolve());
        server.closeAllConnections();
      }),
  );
  return 'http://127.0.0.1:' + String(addr.port);
}

async function waitUntil(check: () => boolean, timeoutMs = 4000, label = 'condition'): Promise<void> {
  const start = Date.now();
  while (!check()) {
    if (Date.now() - start > timeoutMs) throw new Error('Timed out waiting for ' + label);
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

function openSse(url: string, init: RequestInit = {}): SseClient {
  const client = new SseClient(url, init);
  open.clients.push(client);
  return client;
}

describe('SSE live stream', () => {
  it('rejects missing, invalid and non-read credentials', async () => {
    const h = createHarness();
    open.harnesses.push(h);
    const url = await listen(h);
    expect((await fetch(url + '/api/v1/stream/live')).status).toBe(401);
    expect((await fetch(url + '/api/v1/stream/live?token=tp_rd_bogus')).status).toBe(401);
    const device = await h.createDeviceToken('Device A');
    const res = await fetch(url + '/api/v1/stream/live', { headers: { Authorization: 'Bearer ' + device.token } });
    expect(res.status).toBe(403);
    expect(h.ctx.hub.size).toBe(0);
  });

  it('streams hello, heartbeat, usage and catalog events then cleans up on abort', async () => {
    const h = createHarness();
    open.harnesses.push(h);
    h.ctx.hub.startHeartbeat(80);
    const read = await h.createReadToken('ios');
    const url = await listen(h);
    const client = openSse(url + '/api/v1/stream/live?token=' + read.token + '&tz_offset_minutes=0');
    await client.connect();
    expect(client.status).toBe(200);
    expect(client.headers.get('content-type')).toBe('text/event-stream; charset=utf-8');
    expect(client.headers.get('cache-control')).toBe('no-cache, no-transform');
    expect(client.headers.get('x-accel-buffering')).toBe('no');

    const hello = await client.waitFor<{ type: string; at: string; catalog_version: number }>((e) => e.event === 'hello');
    expect(hello.data).toEqual({ type: 'hello', at: '2026-06-15T10:00:00.000Z', catalog_version: 1 });
    await waitUntil(() => h.ctx.hub.size === 1, 3000, 'hub connection');

    const hb = await client.waitFor<LiveHeartbeatEvent>((e) => e.event === 'heartbeat');
    expect(hb.data.type).toBe('heartbeat');
    expect(typeof hb.data.at).toBe('string');

    const event = makeEvent({ sourceKey: 'sse-1' });
    const ingRes = await fetch(url + '/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, events: [event] }),
    });
    expect(ingRes.status).toBe(200);
    const ing = (await ingRes.json()) as IngestBatchResponse;
    expect(ing.inserted).toBe(1);
    const usage = await client.waitFor<LiveUsageEvent>((e) => e.event === 'usage');
    expect(usage.data.type).toBe('usage');
    expect(usage.data.at).toBe('2026-06-15T10:00:00.000Z');
    expect(usage.data.date).toBe('2026-06-15');
    expect(usage.data.device_id).toBe('a'.repeat(64));
    expect(usage.data.device_name).toBe('Device A');
    expect(usage.data.inserted).toBe(1);
    expect(usage.data.deduplicated).toBe(0);
    expect(usage.data.harness_ids).toEqual(['claude-code']);
    expect(usage.data.summary.today_total_tokens).toBe(1600);
    expect(usage.data.summary.today_event_count).toBe(1);
    expect(usage.data.summary.today_estimated_cost_usd).toBeCloseTo(0.006465, 6);

    const catalog = (await (await fetch(url + '/api/v1/config/catalog', { headers: h.adminHeaders })).json()) as CatalogConfig;
    const putRes = await fetch(url + '/api/v1/config/catalog', {
      method: 'PUT',
      headers: { ...h.adminHeaders, 'If-Match': '"1"' },
      body: JSON.stringify({ normalization: catalog.normalization, pricing: catalog.pricing }),
    });
    expect(putRes.status).toBe(200);
    const updated = (await putRes.json()) as CatalogConfig;
    expect(updated.version).toBe(2);
    const catalogEvent = await client.waitFor<{ type: string; version: number }>((e) => e.event === 'catalog');
    expect(catalogEvent.data).toEqual({ type: 'catalog', version: 2 });

    client.close();
    await waitUntil(() => h.ctx.hub.size === 0, 4000, 'hub cleanup after abort');
  });

  it('authenticates with a bearer header and computes per-connection local dates', async () => {
    const h = createHarness({ now: new Date('2026-06-15T20:00:00.000Z') });
    open.harnesses.push(h);
    const read = await h.createReadToken('ios');
    const url = await listen(h);
    const utcClient = openSse(url + '/api/v1/stream/live', { headers: { Authorization: 'Bearer ' + read.token } });
    const plus8Client = openSse(url + '/api/v1/stream/live?token=' + read.token + '&tz_offset_minutes=480');
    await utcClient.connect();
    await plus8Client.connect();
    expect(utcClient.status).toBe(200);
    expect(plus8Client.status).toBe(200);
    await utcClient.waitFor((e) => e.event === 'hello');
    await plus8Client.waitFor((e) => e.event === 'hello');
    await waitUntil(() => h.ctx.hub.size === 2, 3000, 'two hub connections');

    const event = makeEvent({
      sourceKey: 'sse-tz-1',
      timestamp: '2026-06-15T17:30:00.000Z',
      localDate: '2026-06-16',
    });
    const res = await fetch(url + '/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ events: [event] }),
    });
    expect(res.status).toBe(200);

    const utcUsage = await utcClient.waitFor<LiveUsageEvent>((e) => e.event === 'usage');
    expect(utcUsage.data.date).toBe('2026-06-15');
    expect(utcUsage.data.summary.today_total_tokens).toBe(1600);
    expect(utcUsage.data.summary.today_event_count).toBe(1);

    const plus8Usage = await plus8Client.waitFor<LiveUsageEvent>((e) => e.event === 'usage');
    expect(plus8Usage.data.date).toBe('2026-06-16');
    expect(plus8Usage.data.summary.today_total_tokens).toBe(1600);
    expect(plus8Usage.data.summary.today_event_count).toBe(1);

    utcClient.close();
    plus8Client.close();
    await waitUntil(() => h.ctx.hub.size === 0, 4000, 'hub cleanup');
  });
});
