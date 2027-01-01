import { gzipSync } from 'node:zlib';
import { afterEach, describe, expect, it } from 'vitest';
import type {
  Aggregates,
  DeviceHeartbeatRequest,
  DeviceHeartbeatResponse,
  HarnessOverviewResponse,
  IngestBatchResponse,
  ModelOverviewResponse,
  ModelVendorsResponse,
  SummaryResponse,
  TokenListResponse,
  UsageEvent,
  VendorOverviewResponse,
} from '@token-pulse/shared';
import { bearer, createHarness, ingestInit, makeEvent } from './helpers.js';
import { computeEventId } from '@token-pulse/shared';
import type { TestHarness } from './helpers.js';

const open: TestHarness[] = [];
function newHarness(options?: Parameters<typeof createHarness>[0]): TestHarness {
  const h = createHarness(options);
  open.push(h);
  return h;
}
afterEach(() => {
  while (open.length > 0) open.pop()?.close();
});

function approx(actual: number | null | undefined, expected: number, eps = 1e-6): void {
  expect(actual).not.toBeNull();
  expect(actual).not.toBeUndefined();
  expect(Math.abs((actual as number) - expected)).toBeLessThan(eps);
}

describe('health and authentication matrix', () => {
  it('exposes an unauthenticated health endpoint', async () => {
    const h = newHarness();
    const res = await h.json<{ ok: boolean; name: string; version: string; time: string }>('/health');
    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(res.body.name).toBe('token-pulse');
    expect(res.body.time).toBe('2026-06-15T10:00:00.000Z');
  });

  it('enforces token kinds across read, ingest and admin endpoints', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    const device = await h.createDeviceToken('Device A');
    const event = makeEvent({ deviceId: device.deviceId as string, deviceName: 'Device A', sourceKey: 'auth-1' });

    expect((await h.fetch('/api/v1/summary')).status).toBe(401);
    expect((await h.fetch('/api/v1/summary', { headers: bearer('tp_rd_bogus') })).status).toBe(401);
    expect((await h.fetch('/api/v1/summary', { headers: { 'X-Admin-Key': 'wrong-key' } })).status).toBe(401);
    expect((await h.fetch('/api/v1/summary', { headers: bearer(read.token) })).status).toBe(200);
    expect((await h.fetch('/api/v1/summary', { headers: bearer(device.token) })).status).toBe(403);
    expect((await h.fetch('/api/v1/summary', { headers: { 'X-Admin-Key': h.config.adminKey } })).status).toBe(200);

    expect((await h.fetch('/api/v1/ingest/batch', ingestInit([event], read.token))).status).toBe(403);
    expect((await h.fetch('/api/v1/ingest/batch', ingestInit([event], device.token))).status).toBe(200);
    const adminIngest = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, events: [makeEvent({ deviceId: 'd'.repeat(64), sourceKey: 'auth-2' })] }),
    });
    expect(adminIngest.status).toBe(200);
    expect(adminIngest.body.inserted).toBe(1);

    expect((await h.fetch('/api/v1/admin/tokens', { headers: bearer(read.token) })).status).toBe(401);
    expect((await h.fetch('/api/v1/admin/tokens', { headers: deviceTokenHeaders(device.token) })).status).toBe(401);
    const hb = await h.fetch('/api/v1/devices/heartbeat', {
      method: 'POST',
      headers: { ...bearer(read.token), 'Content-Type': 'application/json' },
      body: JSON.stringify({ harnesses: ['claude-code'] }),
    });
    expect([401, 403]).toContain(hb.status);
  });

  it('rotates tokens through the admin API and enforces revocation', async () => {
    const h = newHarness();
    const created = await h.createDeviceToken('Workstation-Win', 'laptop');
    expect(created.token.startsWith('tp_dev_')).toBe(true);
    // Issuing a token with device_name neither invents a device id nor binds the token.
    expect(created.deviceId).toBeNull();
    const read = await h.createReadToken('ios');
    expect(read.token.startsWith('tp_rd_')).toBe(true);
    const initialDevices = await h.json<{ devices: unknown[] }>('/api/v1/devices', { headers: bearer(read.token) });
    expect(initialDevices.status).toBe(200);
    expect(initialDevices.body.devices).toHaveLength(0);

    const list = await h.json<TokenListResponse>('/api/v1/admin/tokens', { headers: h.adminHeaders });
    expect(list.status).toBe(200);
    expect(list.body.tokens.map((t) => t.id)).toEqual(expect.arrayContaining([created.tokenId, read.tokenId]));
    const readInfo = list.body.tokens.find((t) => t.id === read.tokenId);
    expect(readInfo?.kind).toBe('read');
    expect(readInfo?.device_id).toBeNull();
    expect(readInfo?.revoked_at).toBeNull();

    const revoke = await h.json<{ revoked: boolean; id: string }>('/api/v1/admin/tokens/' + read.tokenId, {
      method: 'DELETE',
      headers: h.adminHeaders,
    });
    expect(revoke.status).toBe(200);
    expect(revoke.body).toEqual({ revoked: true, id: read.tokenId });
    expect((await h.fetch('/api/v1/summary', { headers: bearer(read.token) })).status).toBe(401);

    const again = await h.json<TokenListResponse>('/api/v1/admin/tokens', { headers: h.adminHeaders });
    const revoked = again.body.tokens.find((t) => t.id === read.tokenId);
    expect(revoked?.revoked_at).not.toBeNull();

    expect((await h.fetch('/api/v1/admin/tokens/does-not-exist', { method: 'DELETE', headers: h.adminHeaders })).status).toBe(404);
    const badKind = await h.json('/api/v1/admin/tokens', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ kind: 'admin' }),
    });
    expect(badKind.status).toBe(422);
    const extra = await h.json('/api/v1/admin/tokens', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ kind: 'read', label: 'ok', extra: true }),
    });
    expect(extra.status).toBe(422);
    const blankLabel = await h.json('/api/v1/admin/tokens', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ kind: 'read', label: '   ' }),
    });
    expect(blankLabel.status).toBe(422);
  });

  it('lets only the admin delete one device\'s stored events for re-ingestion', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    const device = await h.createDeviceToken();
    const deviceId = 'a'.repeat(64);
    const events = [
      makeEvent({ deviceId, deviceName: 'Workstation-Win', sourceKey: 'repair-1' }),
      makeEvent({ deviceId, deviceName: 'Workstation-Win', sourceKey: 'repair-2', timestamp: '2026-06-15T09:31:00.000Z' }),
      makeEvent({ deviceId: 'b'.repeat(64), deviceName: 'Other', sourceKey: 'repair-other' }),
    ];
    const twoEvents = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: { ...bearer(device.token), 'Content-Type': 'application/json' },
      body: JSON.stringify({ schema_version: 1, events: events.slice(0, 2) }),
    });
    expect(twoEvents.status).toBe(200);
    expect(twoEvents.body.inserted).toBe(2);
    const adminOther = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, events: [events[2]] }),
    });
    expect(adminOther.status).toBe(200);

    const path = '/api/v1/admin/devices/' + deviceId + '/events';
    expect((await h.fetch(path, { method: 'DELETE' })).status).toBe(401);
    expect((await h.fetch(path, { method: 'DELETE', headers: bearer(read.token) })).status).toBe(401);
    expect((await h.fetch(path, { method: 'DELETE', headers: bearer(device.token) })).status).toBe(401);
    const invalid = await h.fetch('/api/v1/admin/devices/not-a-device/events', { method: 'DELETE', headers: h.adminHeaders });
    expect(invalid.status).toBe(422);

    const removed = await h.json<{ ok: boolean; device_id: string; deleted_events: number }>(path, {
      method: 'DELETE',
      headers: h.adminHeaders,
    });
    expect(removed.status).toBe(200);
    expect(removed.body).toEqual({ ok: true, device_id: deviceId, deleted_events: 2 });
    const before = await h.json<SummaryResponse>('/api/v1/summary?range=today', { headers: bearer(read.token) });
    expect(before.body.totals.total_tokens).toBeGreaterThan(0);
    expect(before.body.totals.event_count).toBe(1);
    const again = await h.json<{ deleted_events: number }>(path, { method: 'DELETE', headers: h.adminHeaders });
    expect(again.body.deleted_events).toBe(0);

    // Clearing local collector state and rescanning re-inserts the same event ids.
    const reingest = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: { ...bearer(device.token), 'Content-Type': 'application/json' },
      body: JSON.stringify({ schema_version: 1, events: events.slice(0, 2) }),
    });
    expect(reingest.body.inserted).toBe(2);
  });
});

function deviceTokenHeaders(token: string): Record<string, string> {
  return { Authorization: 'Bearer ' + token };
}

describe('ingest idempotency and validation', () => {
  it('deduplicates repeated event_ids across retries and batches', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const event = makeEvent({ deviceId: device.deviceId as string, deviceName: 'Device A', sourceKey: 'req-1' });

    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([event], device.token));
    expect(first.status).toBe(200);
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });

    const retry = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([event], device.token));
    expect(retry.body).toEqual({ inserted: 0, deduplicated: 1, rejected: [] });

    const dupInBatch = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, batch_id: 'b-dup', events: [makeEvent({ sourceKey: 'dup' }), makeEvent({ sourceKey: 'dup' })] }),
    });
    expect(dupInBatch.body).toEqual({ inserted: 1, deduplicated: 1, rejected: [] });

    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(summary.status).toBe(200);
    expect(summary.body.totals.event_count).toBe(2);
    expect(summary.body.totals.total_tokens).toBe(3200);
    approx(summary.body.totals.estimated_cost_usd, 0.01293, 1e-9);

    const dbCount = h.ctx.deps.sqlite.prepare('SELECT COUNT(*) AS c FROM usage_events').get() as { c: number };
    expect(dbCount.c).toBe(2);
    const logs = h.ctx.deps.sqlite.prepare('SELECT inserted_count, deduplicated_count FROM ingest_log ORDER BY id').all() as Array<{
      inserted_count: number;
      deduplicated_count: number;
    }>;
    expect(logs).toEqual([
      { inserted_count: 1, deduplicated_count: 0 },
      { inserted_count: 0, deduplicated_count: 1 },
      { inserted_count: 1, deduplicated_count: 1 },
    ]);
  });

  it('upgrades an existing event when a larger usage snapshot arrives for the same event_id', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const deviceId = device.deviceId as string;
    const partial = makeEvent({
      deviceId,
      deviceName: 'Device A',
      sourceKey: 'msg_split',
      timestamp: '2026-06-15T02:00:00.000Z',
      tokens: { input: 20, output: 0, cacheRead: 100, cacheWrite: 4 },
    });
    const full = makeEvent({
      deviceId,
      deviceName: 'Device A',
      sourceKey: 'msg_split',
      timestamp: '2026-06-15T02:00:05.000Z',
      tokens: { input: 20, output: 120, cacheRead: 100, cacheWrite: 4 },
    });
    expect(full.event_id).toBe(partial.event_id);

    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([partial], device.token));
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });
    const upgrade = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([full], device.token));
    expect(upgrade.body).toEqual({ inserted: 0, deduplicated: 1, corrected: 1, rejected: [] });

    const row = h.ctx.deps.sqlite
      .prepare('SELECT input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, total_tokens, estimated_cost_usd, timestamp_utc, local_date FROM usage_events WHERE event_id = ?')
      .get(full.event_id) as Record<string, unknown>;
    expect(row.input_tokens).toBe(20);
    expect(row.output_tokens).toBe(120);
    expect(row.cache_read_tokens).toBe(100);
    expect(row.cache_write_tokens).toBe(4);
    expect(row.total_tokens).toBe(244);
    // Request start (first content block) is preserved for time-of-day pricing and local date.
    expect(row.timestamp_utc).toBe('2026-06-15T02:00:00.000Z');
    expect(row.local_date).toBe('2026-06-15');
    approx(row.estimated_cost_usd as number, 0.001905, 1e-9);

    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(summary.body.totals.event_count).toBe(1);
    expect(summary.body.totals.total_tokens).toBe(244);
    approx(summary.body.totals.estimated_cost_usd, 0.001905, 1e-9);

    // A stale retry with the smaller snapshot never downgrades the stored row.
    const stale = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([partial], device.token));
    expect(stale.body).toEqual({ inserted: 0, deduplicated: 1, rejected: [] });
    const summaryAgain = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(summaryAgain.body.totals.total_tokens).toBe(244);
  });

  it('clears the local_cloud_sync marker when a larger snapshot corrects an already-synced event', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const deviceId = device.deviceId as string;
    h.ctx.deps.sqlite.exec('CREATE TABLE local_cloud_sync (event_id TEXT PRIMARY KEY, status TEXT, synced_at TEXT, error TEXT)');
    const partial = makeEvent({
      deviceId,
      deviceName: 'Device A',
      sourceKey: 'msg_hybrid',
      timestamp: '2026-06-15T02:00:00.000Z',
      tokens: { input: 20, output: 0, cacheRead: 100, cacheWrite: 4 },
    });
    const full = makeEvent({
      deviceId,
      deviceName: 'Device A',
      sourceKey: 'msg_hybrid',
      timestamp: '2026-06-15T02:00:05.000Z',
      tokens: { input: 20, output: 120, cacheRead: 100, cacheWrite: 4 },
    });
    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([partial], device.token));
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });
    h.ctx.deps.sqlite.prepare('INSERT INTO local_cloud_sync (event_id, status, synced_at, error) VALUES (?, ?, ?, ?)').run(
      full.event_id,
      'synced',
      '2026-06-15T02:00:01.000Z',
      null,
    );
    const upgrade = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([full], device.token));
    expect(upgrade.body).toEqual({ inserted: 0, deduplicated: 1, corrected: 1, rejected: [] });
    const marker = h.ctx.deps.sqlite.prepare('SELECT COUNT(*) AS c FROM local_cloud_sync WHERE event_id = ?').get(full.event_id) as { c: number };
    expect(marker.c).toBe(0);
    const row = h.ctx.deps.sqlite.prepare('SELECT total_tokens FROM usage_events WHERE event_id = ?').get(full.event_id) as { total_tokens: number };
    expect(row.total_tokens).toBe(244);
    // A stale retry is still a duplicate and does not resurrect the marker.
    const stale = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([partial], device.token));
    expect(stale.body).toEqual({ inserted: 0, deduplicated: 1, rejected: [] });
    const markerAgain = h.ctx.deps.sqlite.prepare('SELECT COUNT(*) AS c FROM local_cloud_sync WHERE event_id = ?').get(full.event_id) as { c: number };
    expect(markerAgain.c).toBe(0);
  });

  it('deduplicates the same logical source_key_hash when another uploader derived a different event_id', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const cloudDeviceId = 'e'.repeat(64);
    const localDeviceId = 'c'.repeat(64);
    const sourceKey = 'req-hybrid-1';
    const localDerived = makeEvent({
      deviceId: localDeviceId,
      deviceName: 'Device A',
      sourceKey,
      timestamp: '2026-06-15T02:00:00.000Z',
      tokens: { input: 20, output: 0, cacheRead: 100, cacheWrite: 4 },
    });
    const canonical = makeEvent({
      deviceId: cloudDeviceId,
      deviceName: 'Device A',
      sourceKey,
      timestamp: '2026-06-15T02:00:00.000Z',
      tokens: { input: 20, output: 0, cacheRead: 100, cacheWrite: 4 },
    });
    const mirror = { ...localDerived, device_id: cloudDeviceId, device_name: 'Device A' };
    expect(mirror.event_id).toBe(computeEventId(localDeviceId, 'claude-code', sourceKey));
    expect(mirror.event_id).not.toBe(canonical.event_id);
    expect(mirror.source_key_hash).toBe(canonical.source_key_hash);

    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([canonical], device.token));
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });
    const second = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([mirror], device.token));
    expect(second.body).toEqual({ inserted: 0, deduplicated: 1, rejected: [] });

    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(summary.body.totals.event_count).toBe(1);
    expect(summary.body.totals.total_tokens).toBe(124);
    expect(summary.res.headers.get('cache-control')).toBe('no-store');
    const rows = h.ctx.deps.sqlite.prepare('SELECT event_id, source_key_hash FROM usage_events').all() as Array<{
      event_id: string;
      source_key_hash: string | null;
    }>;
    expect(rows).toEqual([{ event_id: canonical.event_id, source_key_hash: canonical.source_key_hash as string }]);
  });

  it('upgrades a larger snapshot through the logical source_key_hash match', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const cloudDeviceId = 'f'.repeat(64);
    const partialUploaderId = 'd'.repeat(64);
    const fullUploaderId = '1'.repeat(64);
    const sourceKey = 'req-hybrid-upgrade';
    const partial = makeEvent({
      deviceId: partialUploaderId,
      deviceName: 'Device A',
      sourceKey,
      timestamp: '2026-06-15T02:00:00.000Z',
      tokens: { input: 20, output: 0, cacheRead: 100, cacheWrite: 4 },
    });
    const full = makeEvent({
      deviceId: fullUploaderId,
      deviceName: 'Device A',
      sourceKey,
      timestamp: '2026-06-15T02:00:05.000Z',
      tokens: { input: 20, output: 120, cacheRead: 100, cacheWrite: 4 },
    });
    const partialMirror = { ...partial, device_id: cloudDeviceId, device_name: 'Device A' };
    const fullMirror = { ...full, device_id: cloudDeviceId, device_name: 'Device A' };
    expect(partialMirror.event_id).not.toBe(fullMirror.event_id);

    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([partialMirror], device.token));
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });
    const upgrade = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([fullMirror], device.token));
    expect(upgrade.body).toEqual({ inserted: 0, deduplicated: 1, corrected: 1, rejected: [] });

    const rows = h.ctx.deps.sqlite.prepare('SELECT event_id, total_tokens, output_tokens, timestamp_utc FROM usage_events').all() as Array<{
      event_id: string;
      total_tokens: number;
      output_tokens: number;
      timestamp_utc: string;
    }>;
    expect(rows).toEqual([
      { event_id: partialMirror.event_id, total_tokens: 244, output_tokens: 120, timestamp_utc: '2026-06-15T02:00:00.000Z' },
    ]);
    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(summary.body.totals.event_count).toBe(1);
    expect(summary.body.totals.total_tokens).toBe(244);
  });

  it('backfills source_key_hash on a legacy row matched by event_id', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const deviceId = device.deviceId as string;
    const event = makeEvent({ deviceId, deviceName: 'Device A', sourceKey: 'req-legacy' });
    const legacy = { ...event } as Partial<UsageEvent>;
    delete legacy.source_key_hash;
    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([legacy], device.token));
    expect(first.body).toEqual({ inserted: 1, deduplicated: 0, rejected: [] });
    const backfill = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([event], device.token));
    expect(backfill.body).toEqual({ inserted: 0, deduplicated: 1, rejected: [] });
    const row = h.ctx.deps.sqlite.prepare('SELECT source_key_hash FROM usage_events WHERE event_id = ?').get(event.event_id) as {
      source_key_hash: string | null;
    };
    expect(row.source_key_hash).toBe(event.source_key_hash as string);
  });

  it('rejects invalid events individually while accepting valid ones', async () => {
    const h = newHarness();
    const valid = makeEvent({ sourceKey: 'valid-1' });
    const extraField = { ...makeEvent({ sourceKey: 'bad-1' }), prompt: 'do not store me', api_key: 'sk-ant-leak' };
    const badTotal = { ...makeEvent({ sourceKey: 'bad-2' }), total_tokens: 999999 };
    const badUnclassified = {
      ...makeEvent({ sourceKey: 'bad-3', tokens: { input: 1000, unclassified: true, reportedTotal: 5000 } }),
      total_tokens: 10,
    };
    const events: unknown[] = [valid, extraField, badTotal, badUnclassified];
    const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, events }),
    });
    expect(res.status).toBe(200);
    expect(res.body.inserted).toBe(1);
    expect(res.body.deduplicated).toBe(0);
    expect(res.body.rejected.map((r) => r.index)).toEqual([1, 2, 3]);
    expect(res.body.rejected[0]?.code).toBe('validation_error');
    expect(res.body.rejected[1]?.code).toBe('invariant_violation');
    expect(res.body.rejected[2]?.code).toBe('invariant_violation');

    const raw = JSON.stringify(res.body);
    expect(raw).not.toContain('sk-ant-leak');
    expect(raw).not.toContain('do not store me');
    const stored = h.ctx.deps.sqlite.prepare('SELECT COUNT(*) AS c FROM usage_events').get() as { c: number };
    expect(stored.c).toBe(1);
  });

  it('rejects malformed envelopes and oversized batches', async () => {
    const h = newHarness();
    const post = (body: string, headers: Record<string, string> = {}) =>
      h.fetch('/api/v1/ingest/batch', {
        method: 'POST',
        headers: { ...h.adminHeaders, ...headers },
        body,
      });
    const event = makeEvent({ sourceKey: 'env' });

    expect((await post(JSON.stringify({ events: [] }))).status).toBe(422);
    expect((await post(JSON.stringify({ schema_version: 2, events: [event] }))).status).toBe(422);
    expect((await post(JSON.stringify([event]))).status).toBe(422);
    expect((await post('{not json}')).status).toBe(422);
    expect((await post(JSON.stringify({ events: [event] }), { 'Content-Encoding': 'br' })).status).toBe(422);
    expect((await post('not-gzip', { 'Content-Encoding': 'gzip' })).status).toBe(422);

    const tooMany = await h.json<{ error: { code: string; details: Array<{ code: string; max: number }> } }>(
      '/api/v1/ingest/batch',
      {
        method: 'POST',
        headers: h.adminHeaders,
        body: JSON.stringify({ events: new Array(1001).fill(event) }),
      },
    );
    expect(tooMany.status).toBe(422);
    expect(tooMany.body.error.code).toBe('validation_error');
    expect(tooMany.body.error.details[0]?.code).toBe('max_batch_size');
    expect(tooMany.body.error.details[0]?.max).toBe(1000);
  });

  it('accepts gzip-compressed batches and enforces decompression limits', async () => {
    const h = newHarness();
    const event = makeEvent({ sourceKey: 'gz-1' });
    const payload = gzipSync(Buffer.from(JSON.stringify({ schema_version: 1, events: [event] }), 'utf8'));
    const ok = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer x',
        'X-Admin-Key': h.config.adminKey,
        'Content-Type': 'application/json',
        'Content-Encoding': 'gzip',
      },
      body: payload as unknown as BodyInit,
    });
    expect(ok.status).toBe(200);
    expect(ok.body.inserted).toBe(1);

    const bomb = gzipSync(Buffer.alloc(9 * 1024 * 1024));
    const tooLarge = await h.json<{ error: { code: string } }>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: { 'X-Admin-Key': h.config.adminKey, 'Content-Type': 'application/json', 'Content-Encoding': 'gzip' },
      body: bomb as unknown as BodyInit,
    });
    expect(tooLarge.status).toBe(413);
    expect(tooLarge.body.error.code).toBe('payload_too_large');
  });

  it('binds unbound device tokens and rejects mismatched devices', async () => {
    const h = newHarness();
    const unbound = await h.createDeviceToken(undefined, 'unbound');
    const evX = makeEvent({ deviceId: 'c'.repeat(64), deviceName: 'Device X', sourceKey: 'bind-1' });
    const evY = makeEvent({ deviceId: 'e'.repeat(64), deviceName: 'Device Y', sourceKey: 'bind-2' });
    const first = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([evX, evY], unbound.token));
    expect(first.status).toBe(200);
    expect(first.body.inserted).toBe(1);
    expect(first.body.rejected).toHaveLength(1);
    expect(first.body.rejected[0]).toMatchObject({ index: 1, code: 'device_mismatch' });

    const tokens = await h.json<TokenListResponse>('/api/v1/admin/tokens', { headers: h.adminHeaders });
    expect(tokens.body.tokens.find((t) => t.id === unbound.tokenId)?.device_id).toBe('c'.repeat(64));

    const wrongHeader = await h.fetch('/api/v1/ingest/batch', ingestInit([evX], unbound.token, { 'X-Device-Id': 'f'.repeat(64) }));
    expect(wrongHeader.status).toBe(403);

    const bound = await h.createDeviceToken('Device A');
    expect(bound.deviceId).toBeNull();
    const boundId = 'b'.repeat(64);
    const bindHb = await h.json<DeviceHeartbeatResponse>('/api/v1/devices/heartbeat', {
      method: 'POST',
      headers: { ...bearer(bound.token), 'Content-Type': 'application/json', 'X-Device-Id': boundId },
      body: JSON.stringify({ harnesses: ['claude-code'] }),
    });
    expect(bindHb.status).toBe(200);
    expect(bindHb.body.device_id).toBe(boundId);
    const boundTokens = await h.json<TokenListResponse>('/api/v1/admin/tokens', { headers: h.adminHeaders });
    expect(boundTokens.body.tokens.find((t) => t.id === bound.tokenId)?.device_id).toBe(boundId);
    const other = makeEvent({ deviceId: 'f'.repeat(64), sourceKey: 'bind-3' });
    const mismatch = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([other], bound.token));
    expect(mismatch.status).toBe(200);
    expect(mismatch.body.inserted).toBe(0);
    expect(mismatch.body.rejected[0]).toMatchObject({ index: 0, code: 'device_mismatch' });

    const okEvent = makeEvent({ deviceId: boundId, deviceName: 'Device A', sourceKey: 'bind-4' });
    const ok = await h.json<IngestBatchResponse>(
      '/api/v1/ingest/batch',
      ingestInit([okEvent], bound.token, { 'X-Device-Id': boundId }),
    );
    expect(ok.body.inserted).toBe(1);
  });

  it('aggregates unclassified breakdowns separately with approximate pricing', async () => {
    const h = newHarness();
    const classified = makeEvent({
      sourceKey: 'unc-1',
      rawModel: 'openai/gpt-4o',
      vendor: { provider_vendor: 'openai', provider_type: 'official' },
      tokens: { input: 1000, output: 500, cacheRead: 2000 },
    });
    const unclassified = makeEvent({
      sourceKey: 'unc-2',
      rawModel: 'openai/gpt-4o',
      vendor: { provider_vendor: 'openai', provider_type: 'official' },
      tokens: { unclassified: true, reportedTotal: 4000 },
    });
    const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ events: [classified, unclassified] }),
    });
    expect(res.body.inserted).toBe(2);

    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    const totals: Aggregates = summary.body.totals;
    expect(totals.total_tokens).toBe(7500);
    expect(totals.input_tokens).toBe(1000);
    expect(totals.output_tokens).toBe(500);
    expect(totals.cache_read_tokens).toBe(2000);
    expect(totals.cache_write_tokens).toBe(0);
    expect(totals.unclassified_tokens).toBe(4000);
    expect(totals.event_count).toBe(2);
    expect(totals.priced_event_count).toBe(2);
    approx(totals.estimated_cost_usd, 0.02, 1e-9);
    approx(totals.cache_hit_rate, 2000 / 3000);
    approx(totals.input_output_ratio, 2);

    const row = h.ctx.deps.sqlite
      .prepare('SELECT canonical_model, estimated_cost_usd, pricing_matched FROM usage_events WHERE total_tokens = 4000')
      .get() as { canonical_model: string; estimated_cost_usd: number; pricing_matched: number };
    expect(row.canonical_model).toBe('gpt-4o');
    approx(row.estimated_cost_usd, 0.01, 1e-9);
    expect(row.pricing_matched).toBe(1);
  });
});

describe('model x vendor and harness matrices', () => {
  async function seedMatrix(h: TestHarness): Promise<void> {
    const events: UsageEvent[] = [
      makeEvent({
        deviceId: '1'.repeat(64),
        harnessId: 'claude-code',
        sourceKey: 'm-1',
        rawModel: 'anthropic/claude-sonnet-4',
        vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
        tokens: { input: 1000, output: 100, cacheRead: 400, cacheWrite: 100 },
      }),
      makeEvent({
        deviceId: '2'.repeat(64),
        harnessId: 'codex',
        sourceKey: 'm-2',
        rawModel: 'claude-sonnet-4-20250514',
        vendor: { provider_vendor: 'anthropic', provider_type: 'official' },
        tokens: { input: 500, output: 50, cacheRead: 600, cacheWrite: 50 },
      }),
      makeEvent({
        deviceId: '1'.repeat(64),
        harnessId: 'claude-code',
        sourceKey: 'm-3',
        rawModel: 'us.anthropic.claude-sonnet-4-v1:0',
        vendor: { provider_vendor: 'bedrock', provider_type: 'cloud_platform' },
        tokens: { input: 2000, output: 100, cacheRead: 100, cacheWrite: 100 },
      }),
      makeEvent({
        deviceId: '2'.repeat(64),
        harnessId: 'codex',
        sourceKey: 'm-4',
        rawModel: 'openai/gpt-5',
        vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
        tokens: { input: 1000, output: 100 },
      }),
    ];
    const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ events }),
    });
    expect(res.status).toBe(200);
    expect(res.body.inserted).toBe(4);
  }

  it('compares one canonical model across vendors with shares, cache and effective cost', async () => {
    const h = newHarness();
    await seedMatrix(h);
    const res = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=claude-sonnet-4&range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(res.status).toBe(200);
    expect(res.body.canonical_model).toBe('claude-sonnet-4');
    expect(res.body.model_family).toBe('claude-4');
    expect(res.body.overall.total_tokens).toBe(5100);
    expect(res.body.vendors.map((v) => v.provider_vendor)).toEqual(['bedrock', 'openrouter', 'anthropic']);
    const bedrock = res.body.vendors[0];
    const openrouter = res.body.vendors[1];
    const anthropic = res.body.vendors[2];
    expect(bedrock?.provider_type).toBe('cloud_platform');
    expect(bedrock?.token_share).toBeCloseTo(2300 / 5100, 6);
    expect(bedrock?.harnesses).toEqual(['claude-code']);
    expect(anthropic?.harnesses).toEqual(['codex']);
    expect(openrouter?.provider_type).toBe('aggregator');
    approx(openrouter?.cache_hit_rate, 400 / 1500);
    approx(openrouter?.effective_cost_per_mtok, 3.121875);
    approx(openrouter?.estimated_cost_usd, 0.004995, 1e-9);
    expect(openrouter?.total_tokens).toBe(1600);
    const shareSum = res.body.vendors.reduce((acc, v) => acc + v.token_share, 0);
    expect(shareSum).toBeCloseTo(1, 5);

    const filtered = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=claude-sonnet-4&harness=codex&range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(filtered.body.overall.total_tokens).toBe(1200);
    expect(filtered.body.vendors.map((v) => v.provider_vendor)).toEqual(['anthropic']);

    const unknown = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=no-such-model&range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(unknown.status).toBe(200);
    expect(unknown.body.model_family).toBeNull();
    expect(unknown.body.vendors).toEqual([]);
    expect(unknown.body.overall.total_tokens).toBe(0);
    expect(unknown.body.overall.cache_hit_rate).toBeNull();
    expect(unknown.body.overall.input_output_ratio).toBeNull();

    const missing = await h.json('/api/v1/matrix/model-vendors?range=custom&from=2026-06-15&to=2026-06-15', {
      headers: h.adminHeaders,
    });
    expect(missing.status).toBe(422);
  });

  it('ranks harnesses with model and vendor routing breakdowns', async () => {
    const h = newHarness();
    await seedMatrix(h);
    const res = await h.json<HarnessOverviewResponse>(
      '/api/v1/matrix/harness-overview?range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(res.status).toBe(200);
    expect(res.body.overall.total_tokens).toBe(6200);
    expect(res.body.harnesses.map((x) => x.harness_id)).toEqual(['claude-code', 'codex']);
    const cc = res.body.harnesses[0];
    const cx = res.body.harnesses[1];
    expect(cc?.total_tokens).toBe(3900);
    expect(cx?.total_tokens).toBe(2300);
    approx(cc?.token_share, 3900 / 6200);
    expect(cc?.models).toHaveLength(1);
    expect(cc?.models[0]?.canonical_model).toBe('claude-sonnet-4');
    expect(cc?.models[0]?.token_share).toBeCloseTo(1, 6);
    expect(cc?.vendors.map((v) => v.provider_vendor)).toEqual(['bedrock', 'openrouter']);
    expect(cc?.vendors.map((v) => v.provider_type)).toEqual(['cloud_platform', 'aggregator']);
    expect(cx?.models.map((m) => m.canonical_model)).toEqual(['claude-sonnet-4', 'gpt-5']);
    expect(cx?.models[0]?.token_share).toBeCloseTo(1200 / 2300, 6);
    expect(cx?.models[1]?.token_share).toBeCloseTo(1100 / 2300, 6);
    approx(cx?.cache_hit_rate, 600 / 2150);
    expect(cx?.vendors.map((v) => v.provider_vendor)).toEqual(['anthropic', 'openrouter']);

    const filtered = await h.json<HarnessOverviewResponse>(
      '/api/v1/matrix/harness-overview?device=' + '1'.repeat(64) + '&range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(filtered.body.overall.total_tokens).toBe(3900);
    expect(filtered.body.harnesses.map((x) => x.harness_id)).toEqual(['claude-code']);
  });

  it('groups models with their exact vendor split and vendors with their exact model split', async () => {
    const h = newHarness();
    await seedMatrix(h);
    const modelRes = await h.json<ModelOverviewResponse>(
      '/api/v1/matrix/model-overview?range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(modelRes.status).toBe(200);
    expect(modelRes.body.overall.total_tokens).toBe(6200);
    expect(modelRes.body.models.map((m) => m.canonical_model)).toEqual(['claude-sonnet-4', 'gpt-5']);
    expect(modelRes.body.models.map((m) => m.total_tokens)).toEqual([5100, 1100]);
    const claude = modelRes.body.models[0];
    const gpt = modelRes.body.models[1];
    expect(claude?.model_family).toBe('claude-4');
    expect(claude?.vendor_count).toBe(3);
    expect(claude?.vendors.map((v) => v.provider_vendor)).toEqual(['bedrock', 'openrouter', 'anthropic']);
    expect(claude?.vendors.map((v) => v.provider_type)).toEqual(['cloud_platform', 'aggregator', 'official']);
    expect(claude?.vendors.map((v) => v.total_tokens)).toEqual([2300, 1600, 1200]);
    expect(claude?.vendors.map((v) => v.token_share)).toEqual([
      expect.closeTo(2300 / 5100, 6),
      expect.closeTo(1600 / 5100, 6),
      expect.closeTo(1200 / 5100, 6),
    ]);
    expect(claude?.vendors.map((v) => v.harnesses)).toEqual([['claude-code'], ['claude-code'], ['codex']]);
    expect(claude?.token_share).toBeCloseTo(5100 / 6200, 6);
    expect(claude?.vendors.reduce((sum, v) => sum + v.total_tokens, 0)).toBe(claude?.total_tokens);
    approx(claude?.vendors.reduce((sum, v) => sum + v.estimated_cost_usd, 0), claude?.estimated_cost_usd ?? NaN, 1e-9);
    expect(gpt?.model_family).toBe('gpt-5');
    expect(gpt?.vendor_count).toBe(1);
    expect(gpt?.token_share).toBeCloseTo(1100 / 6200, 6);
    expect(gpt?.vendors.map((v) => v.provider_vendor)).toEqual(['openrouter']);
    expect(gpt?.vendors[0]?.harnesses).toEqual(['codex']);
    expect(gpt?.vendors[0]?.token_share).toBeCloseTo(1, 6);
    expect(modelRes.body.models.reduce((sum, m) => sum + m.total_tokens, 0)).toBe(6200);
    approx(
      modelRes.body.models.reduce((sum, m) => sum + m.estimated_cost_usd, 0),
      modelRes.body.overall.estimated_cost_usd,
      1e-9,
    );

    const vendorRes = await h.json<VendorOverviewResponse>(
      '/api/v1/matrix/vendor-overview?range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    expect(vendorRes.status).toBe(200);
    expect(vendorRes.body.overall.total_tokens).toBe(6200);
    expect(vendorRes.body.vendors.map((v) => v.provider_vendor)).toEqual(['openrouter', 'bedrock', 'anthropic']);
    expect(vendorRes.body.vendors.map((v) => v.provider_type)).toEqual(['aggregator', 'cloud_platform', 'official']);
    expect(vendorRes.body.vendors.map((v) => v.total_tokens)).toEqual([2700, 2300, 1200]);
    expect(vendorRes.body.vendors.map((v) => v.token_share)).toEqual([
      expect.closeTo(2700 / 6200, 6),
      expect.closeTo(2300 / 6200, 6),
      expect.closeTo(1200 / 6200, 6),
    ]);
    const openrouter = vendorRes.body.vendors[0];
    const bedrock = vendorRes.body.vendors[1];
    const anthropic = vendorRes.body.vendors[2];
    expect(openrouter?.model_count).toBe(2);
    expect(openrouter?.models.map((m) => m.canonical_model)).toEqual(['claude-sonnet-4', 'gpt-5']);
    expect(openrouter?.models.map((m) => m.total_tokens)).toEqual([1600, 1100]);
    expect(openrouter?.models.map((m) => m.harnesses)).toEqual([['claude-code'], ['codex']]);
    expect(openrouter?.models[0]?.token_share).toBeCloseTo(1600 / 2700, 6);
    expect(openrouter?.models[1]?.token_share).toBeCloseTo(1100 / 2700, 6);
    expect(bedrock?.model_count).toBe(1);
    expect(bedrock?.models.map((m) => m.canonical_model)).toEqual(['claude-sonnet-4']);
    expect(anthropic?.model_count).toBe(1);
    expect(anthropic?.models.map((m) => m.canonical_model)).toEqual(['claude-sonnet-4']);
    expect(vendorRes.body.vendors.reduce((sum, v) => sum + v.total_tokens, 0)).toBe(6200);
    approx(
      vendorRes.body.vendors.reduce((sum, v) => sum + v.estimated_cost_usd, 0),
      vendorRes.body.overall.estimated_cost_usd,
      1e-9,
    );
    for (const vendor of vendorRes.body.vendors) {
      expect(vendor.models.reduce((sum, m) => sum + m.total_tokens, 0)).toBe(vendor.total_tokens);
      approx(vendor.models.reduce((sum, m) => sum + m.estimated_cost_usd, 0), vendor.estimated_cost_usd, 1e-9);
    }
  });

  it('applies harness, device, model and vendor filters consistently to the overview endpoints', async () => {
    const h = newHarness();
    await seedMatrix(h);
    const qs = 'range=custom&from=2026-06-15&to=2026-06-15';
    const byHarness = await h.json<ModelOverviewResponse>('/api/v1/matrix/model-overview?harness=claude-code&' + qs, {
      headers: h.adminHeaders,
    });
    expect(byHarness.status).toBe(200);
    expect(byHarness.body.overall.total_tokens).toBe(3900);
    expect(byHarness.body.models.map((m) => m.total_tokens)).toEqual([3900]);
    expect(byHarness.body.models[0]?.vendor_count).toBe(2);
    expect(byHarness.body.models[0]?.vendors.map((v) => v.provider_vendor)).toEqual(['bedrock', 'openrouter']);
    expect(byHarness.body.models[0]?.vendors.map((v) => v.harnesses)).toEqual([['claude-code'], ['claude-code']]);

    const byDevice = await h.json<VendorOverviewResponse>(
      '/api/v1/matrix/vendor-overview?device=' + '2'.repeat(64) + '&' + qs,
      { headers: h.adminHeaders },
    );
    expect(byDevice.status).toBe(200);
    expect(byDevice.body.overall.total_tokens).toBe(2300);
    expect(byDevice.body.vendors.map((v) => v.provider_vendor)).toEqual(['anthropic', 'openrouter']);
    expect(byDevice.body.vendors.map((v) => v.total_tokens)).toEqual([1200, 1100]);
    expect(byDevice.body.vendors[1]?.model_count).toBe(1);
    expect(byDevice.body.vendors[1]?.models.map((m) => m.canonical_model)).toEqual(['gpt-5']);

    const byModel = await h.json<ModelOverviewResponse>('/api/v1/matrix/model-overview?model=gpt-5&' + qs, {
      headers: h.adminHeaders,
    });
    expect(byModel.status).toBe(200);
    expect(byModel.body.overall.total_tokens).toBe(1100);
    expect(byModel.body.models.map((m) => m.canonical_model)).toEqual(['gpt-5']);

    const byVendor = await h.json<VendorOverviewResponse>('/api/v1/matrix/vendor-overview?vendor=bedrock&' + qs, {
      headers: h.adminHeaders,
    });
    expect(byVendor.status).toBe(200);
    expect(byVendor.body.overall.total_tokens).toBe(2300);
    expect(byVendor.body.vendors.map((v) => v.provider_vendor)).toEqual(['bedrock']);

    const modelMatrix = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=claude-sonnet-4&' + qs,
      { headers: h.adminHeaders },
    );
    const modelOverview = await h.json<ModelOverviewResponse>('/api/v1/matrix/model-overview?' + qs, {
      headers: h.adminHeaders,
    });
    expect(modelOverview.body.models[0]?.vendors.map((v) => [v.provider_vendor, v.total_tokens, v.estimated_cost_usd])).toEqual(
      modelMatrix.body.vendors.map((v) => [v.provider_vendor, v.total_tokens, v.estimated_cost_usd]),
    );
    expect(modelOverview.body.models[0]?.total_tokens).toBe(modelMatrix.body.overall.total_tokens);
  });
});

describe('time-of-day official pricing', () => {
  it('prices DeepSeek Flash at peak and off-peak rates by event timestamp and aggregates the mix', async () => {
    const h = newHarness();
    const deviceId = 'a'.repeat(64);
    const peak = makeEvent({
      deviceId,
      sourceKey: 'ds-peak',
      rawModel: 'deepseek/deepseek-flash',
      timestamp: '2026-12-31T02:00:00.000Z',
      localDate: '2026-12-31',
      vendor: { provider_vendor: 'deepseek', provider_type: 'official' },
      tokens: { input: 1_000_000, output: 0 },
    });
    const offPeak = makeEvent({
      deviceId,
      sourceKey: 'ds-offpeak',
      rawModel: 'deepseek/deepseek-flash',
      timestamp: '2026-12-31T15:00:00.000Z',
      localDate: '2026-12-31',
      vendor: { provider_vendor: 'deepseek', provider_type: 'official' },
      tokens: { input: 1_000_000, output: 0 },
    });
    expect(peak.canonical_model).toBe('deepseek-flash');
    expect(peak.estimated_cost_usd).toBe(0.3);
    const post = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', {
      method: 'POST',
      headers: h.adminHeaders,
      body: JSON.stringify({ schema_version: 1, events: [peak, offPeak] }),
    });
    expect(post.status).toBe(200);
    expect(post.body.inserted).toBe(2);

    const rows = h.ctx.deps.sqlite
      .prepare('SELECT pricing_tier, estimated_cost_usd FROM usage_events ORDER BY timestamp_utc')
      .all() as Array<{ pricing_tier: string; estimated_cost_usd: number }>;
    expect(rows).toEqual([
      { pricing_tier: 'peak', estimated_cost_usd: 0.3 },
      { pricing_tier: 'default', estimated_cost_usd: 0.15 },
    ]);

    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-12-31&to=2026-12-31', {
      headers: h.adminHeaders,
    });
    expect(summary.status).toBe(200);
    expect(summary.body.totals.total_tokens).toBe(2_000_000);
    approx(summary.body.totals.estimated_cost_usd, 0.45);
    approx(summary.body.trend.daily[0]?.estimated_cost_usd ?? 0, 0.45);

    const vendors = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=deepseek-flash&range=custom&from=2026-12-31&to=2026-12-31',
      { headers: h.adminHeaders },
    );
    expect(vendors.status).toBe(200);
    expect(vendors.body.vendors).toHaveLength(1);
    approx(vendors.body.vendors[0]?.estimated_cost_usd ?? 0, 0.45);
  });
});
