import { afterEach, describe, expect, it } from 'vitest';
import type {
  CatalogConfig,
  DeviceHeartbeatResponse,
  DevicesResponse,
  IngestBatchResponse,
  HeatmapResponse,
  HeatmapYearsResponse,
  ModelVendorsResponse,
  ModelRates,
  ModelPricing,
  SummaryResponse,
  TokenListResponse,
} from '@token-pulse/shared';
import { bearer, createHarness, ingestInit, makeEvent } from './helpers.js';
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

const DEV1 = '1'.repeat(64);
const DEV2 = '2'.repeat(64);

async function ingestAdmin(h: TestHarness, events: unknown[]): Promise<void> {
  const res = await h.json<{ inserted: number; deduplicated: number; rejected: unknown[] }>('/api/v1/ingest/batch', {
    method: 'POST',
    headers: h.adminHeaders,
    body: JSON.stringify({ schema_version: 1, events }),
  });
  expect(res.status).toBe(200);
  expect(res.body.rejected).toEqual([]);
  expect(res.body.inserted).toBe(events.length);
}

function matrixEvents() {
  return [
    makeEvent({
      deviceId: DEV1,
      harnessId: 'claude-code',
      sourceKey: 'm-1',
      rawModel: 'anthropic/claude-sonnet-4',
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
      tokens: { input: 1000, output: 100, cacheRead: 400, cacheWrite: 100 },
    }),
    makeEvent({
      deviceId: DEV2,
      harnessId: 'codex',
      sourceKey: 'm-2',
      rawModel: 'claude-sonnet-4-20250514',
      vendor: { provider_vendor: 'anthropic', provider_type: 'official' },
      tokens: { input: 500, output: 50, cacheRead: 600, cacheWrite: 50 },
    }),
    makeEvent({
      deviceId: DEV1,
      harnessId: 'claude-code',
      sourceKey: 'm-3',
      rawModel: 'us.anthropic.claude-sonnet-4-v1:0',
      vendor: { provider_vendor: 'bedrock', provider_type: 'cloud_platform' },
      tokens: { input: 2000, output: 100, cacheRead: 100, cacheWrite: 100 },
    }),
    makeEvent({
      deviceId: DEV2,
      harnessId: 'codex',
      sourceKey: 'm-4',
      rawModel: 'openai/gpt-5',
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
      tokens: { input: 1000, output: 100 },
    }),
  ];
}

describe('summary ranges, trends, filters and timezone handling', () => {
  it('returns daily and hourly trends with zero-filled buckets', async () => {
    const h = newHarness();
    await ingestAdmin(h, matrixEvents());

    const today = await h.json<SummaryResponse>('/api/v1/summary?range=today&tz_offset_minutes=0', { headers: h.adminHeaders });
    expect(today.status).toBe(200);
    expect(today.body.range).toEqual({ preset: 'today', from_date: '2026-06-15', to_date: '2026-06-15', tz_offset_minutes: 0 });
    expect(today.body.totals.total_tokens).toBe(6200);
    expect(today.body.totals.event_count).toBe(4);
    expect(today.body.generated_at).toBe('2026-06-15T10:00:00.000Z');
    expect(today.body.trend.daily).toHaveLength(1);
    expect(today.body.trend.daily[0]?.key).toBe('2026-06-15');
    expect(today.body.trend.daily[0]?.total_tokens).toBe(6200);
    expect(today.body.trend.hourly).toHaveLength(24);
    expect(today.body.trend.hourly[0]?.key).toBe('2026-06-15T00');
    expect(today.body.trend.hourly[23]?.key).toBe('2026-06-15T23');
    const nine = today.body.trend.hourly.find((p) => p.key === '2026-06-15T09');
    expect(nine?.total_tokens).toBe(6200);
    expect(nine?.event_count).toBe(4);
    expect(nine?.cache_read_tokens).toBe(1100);
    expect(today.body.trend.hourly.filter((p) => p.key !== '2026-06-15T09').every((p) => p.total_tokens === 0)).toBe(true);

    const week = await h.json<SummaryResponse>('/api/v1/summary?range=7d', { headers: h.adminHeaders });
    expect(week.body.range.from_date).toBe('2026-06-09');
    expect(week.body.range.to_date).toBe('2026-06-15');
    expect(week.body.trend.daily).toHaveLength(7);
    expect(week.body.trend.daily[0]?.key).toBe('2026-06-09');
    expect(week.body.trend.daily[0]?.total_tokens).toBe(0);
    expect(week.body.trend.daily[6]?.key).toBe('2026-06-15');
    expect(week.body.trend.daily[6]?.total_tokens).toBe(6200);
    expect(week.body.trend.hourly).toEqual([]);

    const month = await h.json<SummaryResponse>('/api/v1/summary?range=30d', { headers: h.adminHeaders });
    expect(month.body.range.from_date).toBe('2026-05-17');
    expect(month.body.trend.daily).toHaveLength(30);
    expect(month.body.trend.hourly).toEqual([]);
  });

  it('applies harness, model, vendor and device filters individually and together', async () => {
    const h = newHarness();
    await ingestAdmin(h, matrixEvents());
    const base = '/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15';
    const get = (qs: string) => h.json<SummaryResponse>(base + qs, { headers: h.adminHeaders });
    expect((await get('&harness=codex')).body.totals.total_tokens).toBe(2300);
    expect((await get('&harness=codex,opencode')).body.totals.total_tokens).toBe(2300);
    expect((await get('&model=gpt-5')).body.totals.total_tokens).toBe(1100);
    expect((await get('&vendor=anthropic')).body.totals.total_tokens).toBe(1200);
    expect((await get('&device=' + DEV1)).body.totals.total_tokens).toBe(3900);
    expect((await get('&harness=codex&model=gpt-5')).body.totals.total_tokens).toBe(1100);
    expect((await get('&vendor=anthropic&model=gpt-5')).body.totals.total_tokens).toBe(0);

    const filteredTrend = (await get('&harness=codex&model=gpt-5')).body.trend.daily;
    expect(filteredTrend[0]?.total_tokens).toBe(1100);
  });

  it('rejects invalid range and timezone parameters with 422', async () => {
    const h = newHarness();
    const bad = [
      '?range=bogus',
      '?range=custom',
      '?range=custom&from=2026-06-15',
      '?range=custom&from=2026-06-16&to=2026-06-15',
      '?range=custom&from=2025-01-01&to=2026-01-02',
      '?range=custom&from=2026-02-30&to=2026-03-01',
      '?range=today&tz_offset_minutes=999',
      '?range=today&tz_offset_minutes=abc',
    ];
    for (const qs of bad) {
      const res = await h.json<{ error: { code: string } }>('/api/v1/summary' + qs, { headers: h.adminHeaders });
      expect(res.status, qs).toBe(422);
      expect(res.body.error.code).toBe('validation_error');
    }
  });

  it('shifts today and hourly buckets by tz_offset_minutes', async () => {
    const h = newHarness({ now: new Date('2026-06-15T20:00:00.000Z') });
    await ingestAdmin(h, [
      makeEvent({
        sourceKey: 'tz-1',
        timestamp: '2026-06-15T17:30:00.000Z',
        localDate: '2026-06-16',
        tokens: { input: 1000, output: 200, cacheRead: 300, cacheWrite: 100 },
      }),
    ]);
    const plus8 = await h.json<SummaryResponse>('/api/v1/summary?range=today&tz_offset_minutes=480', { headers: h.adminHeaders });
    expect(plus8.body.range.from_date).toBe('2026-06-16');
    expect(plus8.body.range.to_date).toBe('2026-06-16');
    expect(plus8.body.totals.total_tokens).toBe(1600);
    expect(plus8.body.trend.hourly).toHaveLength(24);
    expect(plus8.body.trend.hourly[1]?.key).toBe('2026-06-16T01');
    expect(plus8.body.trend.hourly[1]?.total_tokens).toBe(1600);

    const utc = await h.json<SummaryResponse>('/api/v1/summary?range=today&tz_offset_minutes=0', { headers: h.adminHeaders });
    expect(utc.body.range.from_date).toBe('2026-06-15');
    // The event happened at 17:30 UTC on the 15th, so a UTC viewer's "today"
    // includes it even though the collector wrote local_date=2026-06-16 (+08).
    expect(utc.body.totals.total_tokens).toBe(1600);
    expect(utc.body.trend.hourly.find((p) => p.key === '2026-06-15T17')?.total_tokens).toBe(1600);

    const week = await h.json<SummaryResponse>('/api/v1/summary?range=7d&tz_offset_minutes=480', { headers: h.adminHeaders });
    expect(week.body.range.from_date).toBe('2026-06-10');
    expect(week.body.trend.daily).toHaveLength(7);
    expect(week.body.trend.daily[6]?.key).toBe('2026-06-16');
    expect(week.body.trend.daily[6]?.total_tokens).toBe(1600);
  });

  it('ignores collector local_date and buckets every endpoint by absolute timestamp in the viewer timezone', async () => {
    const h = newHarness({ now: new Date('2026-06-16T00:00:00.000Z') });
    await ingestAdmin(h, [
      makeEvent({
        sourceKey: 'cross-tz-1',
        harnessId: 'deepseek-harness',
        rawModel: 'deepseek-chat',
        vendor: { provider_vendor: 'deepseek', provider_type: 'official' },
        timestamp: '2026-06-15T23:30:00.000Z',
        // Deliberately wrong/stale collector date: only timestamp_utc matters.
        localDate: '2020-01-01',
        tokens: { input: 1000, output: 200, cacheRead: 300, cacheWrite: 100 },
      }),
    ]);
    const base = '/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15&tz_offset_minutes=0';
    const utc = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    expect(utc.body.totals.total_tokens).toBe(1600);
    expect(utc.body.trend.daily[0]).toMatchObject({ key: '2026-06-15', total_tokens: 1600 });
    expect(utc.body.trend.hourly.find((p) => p.key === '2026-06-15T23')?.total_tokens).toBe(1600);
    const plus8 = await h.json<SummaryResponse>(
      '/api/v1/summary?range=custom&from=2026-06-16&to=2026-06-16&tz_offset_minutes=480',
      { headers: h.adminHeaders },
    );
    expect(plus8.body.totals.total_tokens).toBe(1600);
    expect(plus8.body.trend.daily[0]).toMatchObject({ key: '2026-06-16', total_tokens: 1600 });
    expect(plus8.body.trend.hourly.find((p) => p.key === '2026-06-16T07')?.total_tokens).toBe(1600);

    // Matrix endpoints use the same UTC window as summary.
    const hv = await h.json<HeatmapResponse>('/api/v1/heatmap?year=2026&tz_offset_minutes=0', { headers: h.adminHeaders });
    expect(hv.body.days.find((d) => d.date === '2026-06-15')?.total_tokens).toBe(1600);
    expect(hv.body.days.find((d) => d.date === '2026-06-16')?.total_tokens).toBe(0);
    const hv8 = await h.json<HeatmapResponse>('/api/v1/heatmap?year=2026&tz_offset_minutes=480', { headers: h.adminHeaders });
    expect(hv8.body.days.find((d) => d.date === '2026-06-16')?.total_tokens).toBe(1600);
    const badHz = await h.json('/api/v1/heatmap?year=2026&tz_offset_minutes=999', { headers: h.adminHeaders });
    expect(badHz.status).toBe(422);

    const endpoints = [
      '/api/v1/matrix/model-vendors?canonical_model=deepseek-chat',
      '/api/v1/matrix/harness-overview',
      '/api/v1/matrix/model-overview',
      '/api/v1/matrix/vendor-overview',
    ];
    for (const ep of endpoints) {
      const sep = ep.includes('?') ? '&' : '?';
      const utcDay = await h.json<{ overall: { total_tokens: number } }>(
        ep + sep + 'range=custom&from=2026-06-15&to=2026-06-15&tz_offset_minutes=0',
        { headers: h.adminHeaders },
      );
      expect(utcDay.status, ep).toBe(200);
      expect(utcDay.body.overall.total_tokens, ep).toBe(1600);
      const plusDay = await h.json<{ overall: { total_tokens: number } }>(
        ep + sep + 'range=custom&from=2026-06-16&to=2026-06-16&tz_offset_minutes=480',
        { headers: h.adminHeaders },
      );
      expect(plusDay.body.overall.total_tokens, ep).toBe(1600);
    }
  });
});

describe('heatmap', () => {
  it('zero-fills a full year and reports the max day', async () => {
    const h = newHarness();
    await ingestAdmin(h, matrixEvents());
    const res = await h.json<HeatmapResponse>('/api/v1/heatmap?year=2026', { headers: h.adminHeaders });
    expect(res.status).toBe(200);
    expect(res.body.year).toBe(2026);
    expect(res.body.days).toHaveLength(365);
    expect(res.body.days[0]?.date).toBe('2026-01-01');
    expect(res.body.days[364]?.date).toBe('2026-12-31');
    expect(res.body.max_tokens).toBe(6200);
    const day = res.body.days.find((d) => d.date === '2026-06-15');
    expect(day?.total_tokens).toBe(6200);
    expect(day?.event_count).toBe(4);
    expect(day?.estimated_cost_usd).toBeGreaterThan(0);
    expect(res.body.days.filter((d) => d.total_tokens > 0)).toHaveLength(1);

    const filtered = await h.json<HeatmapResponse>('/api/v1/heatmap?year=2026&harness=codex', { headers: h.adminHeaders });
    expect(filtered.body.max_tokens).toBe(2300);
    expect(filtered.body.days.find((d) => d.date === '2026-06-15')?.total_tokens).toBe(2300);

    const leap = await h.json<HeatmapResponse>('/api/v1/heatmap?year=2024', { headers: h.adminHeaders });
    expect(leap.body.days).toHaveLength(366);
    expect(leap.body.max_tokens).toBe(0);

    for (const year of ['', '?year=abcd', '?year=26', '?year=0000']) {
      const bad = await h.json('/api/v1/heatmap' + year, { headers: h.adminHeaders });
      expect(bad.status, year).toBe(422);
    }
  });
});

describe('heatmap years', () => {
  it('lists stored event years plus the current year, bucketed in the requested timezone', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    // Empty instance: still offers the current year (default offset 0 = UTC).
    expect((await h.fetch('/api/v1/heatmap/years')).status).toBe(401);
    const emptyAuthed = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years', { headers: bearer(read.token) });
    expect(emptyAuthed.status).toBe(200);
    expect(emptyAuthed.body).toEqual({ years: [2026] });
    await ingestAdmin(h, [
      makeEvent({ sourceKey: 'y-1', timestamp: '2024-12-31T23:30:00.000Z', localDate: '2024-12-31' }),
      makeEvent({ sourceKey: 'y-2', timestamp: '2025-06-01T08:00:00.000Z', localDate: '2025-06-01' }),
      makeEvent({ sourceKey: 'y-3', timestamp: '2026-01-01T00:30:00.000Z', localDate: '2026-01-01' }),
    ]);
    // Year bucketing follows the viewer offset, not the collector local_date; filters/unknown params are ignored.
    const utc = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?harness=codex&unknown=1', { headers: h.adminHeaders });
    expect(utc.status).toBe(200);
    expect(utc.body).toEqual({ years: [2024, 2025, 2026] });
    // +60: 2024-12-31T23:30Z crosses into 2025; 2026-01-01T00:30Z stays in 2026.
    const plus = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=60', { headers: h.adminHeaders });
    expect(plus.body).toEqual({ years: [2025, 2026] });
    // -60: 2026-01-01T00:30Z falls back into 2025.
    const minus = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=-60', { headers: h.adminHeaders });
    expect(minus.body).toEqual({ years: [2024, 2025, 2026] });
    // -120: 2026-01-01T00:30Z is 2025-12-31T22:30 local, so 2026 only survives as the current year.
    const minus2 = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=-120', { headers: h.adminHeaders });
    expect(minus2.body).toEqual({ years: [2024, 2025, 2026] });

    // An omitted/empty offset defaults to UTC, matching the other endpoints; non-integers and out-of-range fail closed.
    const blank = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=', { headers: h.adminHeaders });
    expect(blank.status).toBe(200);
    expect(blank.body).toEqual({ years: [2024, 2025, 2026] });
    for (const bad of ['abc', '900', '-900', '1.5']) {
      const res = await h.json<{ error: { code: string } }>('/api/v1/heatmap/years?tz_offset_minutes=' + bad, { headers: h.adminHeaders });
      expect(res.status, bad).toBe(422);
      expect(res.body.error.code).toBe('validation_error');
    }
    const post = await h.json<{ error: { code: string } }>('/api/v1/heatmap/years', { method: 'POST', headers: h.adminHeaders, body: '{}' });
    expect(post.status).toBe(405);
    expect(post.body.error.code).toBe('method_not_allowed');
    expect(post.res.headers.get('allow')).toBe('GET');
  });

  it('adds the current year across the new-year boundary using the viewer offset', async () => {
    const h = newHarness({ now: new Date('2025-12-31T23:30:00.000Z') });
    const utc = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years', { headers: h.adminHeaders });
    expect(utc.body).toEqual({ years: [2025] });
    const plus = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=60', { headers: h.adminHeaders });
    expect(plus.body).toEqual({ years: [2026] });
    const minus = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years?tz_offset_minutes=-60', { headers: h.adminHeaders });
    expect(minus.body).toEqual({ years: [2025] });
    // A future event year is returned alongside the (earlier) current year, ascending.
    await ingestAdmin(h, [makeEvent({ sourceKey: 'future-1', timestamp: '2026-01-01T00:30:00.000Z', localDate: '2026-01-01' })]);
    const withFuture = await h.json<HeatmapYearsResponse>('/api/v1/heatmap/years', { headers: h.adminHeaders });
    expect(withFuture.body).toEqual({ years: [2025, 2026] });
  });
});

describe('catalog endpoints and pricing re-evaluation', () => {
  it('serves ETag / 304 and enforces auth on GET', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    expect((await h.fetch('/api/v1/config/catalog')).status).toBe(401);
    expect((await h.fetch('/api/v1/config/catalog', { headers: bearer(read.token) })).status).toBe(200);
    // Device tokens can read the catalog (collector cache) but cannot update it.
    const device = await h.createDeviceToken('Catalog Reader', 'collector');
    expect((await h.fetch('/api/v1/config/catalog', { headers: bearer(device.token) })).status).toBe(200);
    const devicePutAttempt = await h.fetch('/api/v1/config/catalog', {
      method: 'PUT',
      headers: bearer(device.token),
      body: JSON.stringify({ normalization: { exact: {}, rules: [] }, pricing: {} }),
    });
    expect(devicePutAttempt.status).toBe(403);
    const first = await h.json<CatalogConfig>('/api/v1/config/catalog', { headers: bearer(read.token) });
    expect(first.body.version).toBe(1);
    expect(first.res.headers.get('etag')).toBe('"1"');
    expect(first.body.pricing['claude-sonnet-4']?.default.input_per_mtok).toBe(3);
    expect(first.body.normalization.rules.length).toBeGreaterThan(30);

    const notModified = await h.fetch('/api/v1/config/catalog', {
      headers: { ...bearer(read.token), 'If-None-Match': '"1"' },
    });
    expect(notModified.status).toBe(304);
    expect(await notModified.text()).toBe('');
    const weak = await h.fetch('/api/v1/config/catalog', {
      headers: { ...bearer(read.token), 'If-None-Match': 'W/"1"' },
    });
    expect(weak.status).toBe(304);
    const changed = await h.fetch('/api/v1/config/catalog', {
      headers: { ...bearer(read.token), 'If-None-Match': '"0"' },
    });
    expect(changed.status).toBe(200);
  });

  it('applies updates with optimistic locking and re-prices historical events', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    await ingestAdmin(h, matrixEvents());
    const base = '/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15&model=claude-sonnet-4';
    const before = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    approx(before.body.totals.estimated_cost_usd, 0.0155175, 2e-6);

    const c1 = (await h.json<CatalogConfig>('/api/v1/config/catalog', { headers: h.adminHeaders })).body;
    const put = (body: unknown, headers: Record<string, string> = {}) =>
      h.json<CatalogConfig>('/api/v1/config/catalog', {
        method: 'PUT',
        headers: { ...bearer(read.token), 'Content-Type': 'application/json', ...headers },
        body: JSON.stringify(body),
      });

    const pricing1: Record<string, ModelPricing> = JSON.parse(JSON.stringify(c1.pricing));
    const entry1 = pricing1['claude-sonnet-4'] as ModelPricing;
    entry1.default.input_per_mtok = 6;

    expect((await put({ normalization: c1.normalization, pricing: pricing1 }, { 'If-Match': '"0"' })).status).toBe(409);
    expect((await put({ normalization: c1.normalization, pricing: pricing1, version: 9 })).status).toBe(422);

    const updated = await put({ normalization: c1.normalization, pricing: pricing1 }, { 'If-Match': '"1"' });
    expect(updated.status).toBe(200);
    expect(updated.body.version).toBe(2);
    expect(updated.body.updated_at).toBe('2026-06-15T10:00:00.000Z');
    expect(updated.res.headers.get('etag')).toBe('"2"');
    const after = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    approx(after.body.totals.estimated_cost_usd, 0.0260175, 2e-6);

    const pricing2: Record<string, ModelPricing> = JSON.parse(JSON.stringify(pricing1));
    const override: ModelRates = { input_per_mtok: 10, output_per_mtok: 0, cache_read_per_mtok: 0, cache_write_per_mtok: 0 };
    (pricing2['claude-sonnet-4'] as ModelPricing).vendors = { openrouter: override };
    const updated2 = await put({ normalization: c1.normalization, pricing: pricing2 }, { 'If-Match': '"2"' });
    expect(updated2.status).toBe(200);
    expect(updated2.body.version).toBe(3);
    const matrix = await h.json<ModelVendorsResponse>(
      '/api/v1/matrix/model-vendors?canonical_model=claude-sonnet-4&range=custom&from=2026-06-15&to=2026-06-15',
      { headers: h.adminHeaders },
    );
    const openrouter = matrix.body.vendors.find((v) => v.provider_vendor === 'openrouter');
    const anthropic = matrix.body.vendors.find((v) => v.provider_vendor === 'anthropic');
    approx(openrouter?.estimated_cost_usd, 0.01, 1e-9);
    approx(openrouter?.effective_cost_per_mtok, 6.25, 1e-9);
    approx(anthropic?.estimated_cost_usd, 0.0041175, 2e-6);
    approx(matrix.body.overall.estimated_cost_usd, 0.0280225, 2e-6);

    const stale = await put({ normalization: c1.normalization, pricing: pricing2 }, { 'If-Match': '"1"' });
    expect(stale.status).toBe(409);
    expect(stale.body).toMatchObject({ error: { code: 'conflict' } });

    const unconditional = await put({ normalization: c1.normalization, pricing: pricing2 });
    expect(unconditional.status).toBe(200);
    expect(unconditional.body.version).toBe(4);

    const badRule = {
      normalization: {
        exact: c1.normalization.exact,
        rules: [...c1.normalization.rules, { id: 'broken-rule', pattern: '(', canonical_model: 'x-model', model_family: 'x', priority: 1, enabled: true }],
      },
      pricing: pricing2,
    };
    const invalid = await put(badRule, { 'If-Match': '"4"' });
    expect(invalid.status).toBe(422);
    expect(invalid.body).toMatchObject({ error: { code: 'validation_error' } });
    const still = await h.json<CatalogConfig>('/api/v1/config/catalog', { headers: h.adminHeaders });
    expect(still.body.version).toBe(4);
    expect(still.res.headers.get('etag')).toBe('"4"');
  });

  it('persists time-tier pricing and re-prices historical events including tier removal', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    const event = (sourceKey: string, timestamp: string, input: number) =>
      makeEvent({ sourceKey, timestamp, localDate: timestamp.slice(0, 10), rawModel: 'deepseek-flash', tokens: { input, output: 0, cacheRead: 0, cacheWrite: 0 } });
    await ingestAdmin(h, [
      event('tier-offpeak', '2026-06-15T04:30:00.000Z', 1_000_000), // gap between peak windows -> default
      event('tier-peak', '2026-06-15T07:30:00.000Z', 1_000_000), // Monday 06:00-10:00 UTC -> peak
      event('tier-holiday', '2026-10-01T07:30:00.000Z', 2_000_000), // excluded date -> default
    ]);
    const rows = () =>
      h.ctx.deps.sqlite.prepare('SELECT pricing_tier AS tier, estimated_cost_usd AS cost, pricing_matched AS matched FROM usage_events ORDER BY timestamp_utc').all() as Array<{ tier: string; cost: number; matched: number }>;
    const base = '/api/v1/summary?range=custom&from=2026-06-15&to=2026-10-01&model=deepseek-flash';
    const before = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    // 1M * 0.15 + 1M * 0.30 (peak) + 2M * 0.15 = 0.75
    approx(before.body.totals.estimated_cost_usd, 0.75, 1e-9);
    expect(rows()).toEqual([
      { tier: 'default', cost: 0.15, matched: 1 },
      { tier: 'peak', cost: 0.3, matched: 1 },
      { tier: 'default', cost: 0.3, matched: 1 },
    ]);

    const c1 = (await h.json<CatalogConfig>('/api/v1/config/catalog', { headers: h.adminHeaders })).body;
    const put = (pricing: Record<string, ModelPricing>, ifMatch: string) =>
      h.json<CatalogConfig>('/api/v1/config/catalog', {
        method: 'PUT',
        headers: { ...bearer(read.token), 'Content-Type': 'application/json', 'If-Match': ifMatch },
        body: JSON.stringify({ normalization: c1.normalization, pricing }),
      });

    // Raise both the default input rate (0.15 -> 1) and the peak input rate (0.30 -> 2).
    const pricing1: Record<string, ModelPricing> = JSON.parse(JSON.stringify(c1.pricing));
    const flash1 = pricing1['deepseek-flash'] as ModelPricing;
    flash1.default.input_per_mtok = 1;
    (flash1.time_tiers?.[0] as { rates: ModelRates }).rates.input_per_mtok = 2;
    const updated = await put(pricing1, '"1"');
    expect(updated.status).toBe(200);
    expect(updated.body.version).toBe(2);
    const afterRaise = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    // 1M * 1 + 1M * 2 (still peak) + 2M * 1 = 5
    approx(afterRaise.body.totals.estimated_cost_usd, 5, 1e-9);
    expect(rows()).toEqual([
      { tier: 'default', cost: 1, matched: 1 },
      { tier: 'peak', cost: 2, matched: 1 },
      { tier: 'default', cost: 2, matched: 1 },
    ]);

    // Removing the time tier must also rewrite the stored pricing_tier of previously peak-priced events.
    const pricing2: Record<string, ModelPricing> = JSON.parse(JSON.stringify(pricing1));
    delete (pricing2['deepseek-flash'] as ModelPricing).time_tiers;
    const removed = await put(pricing2, '"2"');
    expect(removed.status).toBe(200);
    expect(removed.body.version).toBe(3);
    const afterRemove = await h.json<SummaryResponse>(base, { headers: h.adminHeaders });
    // All three events now price at the default input rate: 4M * 1 = 4
    approx(afterRemove.body.totals.estimated_cost_usd, 4, 1e-9);
    expect(rows()).toEqual([
      { tier: 'default', cost: 1, matched: 1 },
      { tier: 'default', cost: 1, matched: 1 },
      { tier: 'default', cost: 2, matched: 1 },
    ]);
  });
});

describe('devices and heartbeat', () => {
  it('tracks device presence, heartbeat metadata and 30-day activity', async () => {
    const h = newHarness();
    const read = await h.createReadToken('ios');
    const dt = await h.createDeviceToken('Workstation-Win', 'laptop');
    expect(dt.deviceId).toBeNull();
    const deviceId = 'a'.repeat(64);
    const hb = (body: unknown, token = dt.token, headers: Record<string, string> = {}) =>
      h.json<DeviceHeartbeatResponse>('/api/v1/devices/heartbeat', {
        method: 'POST',
        headers: { ...bearer(token), 'Content-Type': 'application/json', ...headers },
        body: JSON.stringify(body),
      });
    expect((await h.fetch('/api/v1/devices', { headers: bearer(read.token) })).status).toBe(200);
    expect((await h.fetch('/api/v1/devices')).status).toBe(401);
    expect((await h.fetch('/api/v1/devices', { headers: bearer(dt.token) })).status).toBe(403);

    const first = await hb({ harnesses: ['claude-code', 'codex'], collector_version: '0.1.0', platform: 'win32' }, dt.token, { 'X-Device-Id': deviceId });
    expect(first.status).toBe(200);
    expect(first.body).toEqual({ ok: true, device_id: deviceId, server_time: '2026-06-15T10:00:00.000Z' });
    const list1 = await h.json<DevicesResponse>('/api/v1/devices', { headers: bearer(read.token) });
    expect(list1.body.online_window_seconds).toBe(120);
    expect(list1.body.generated_at).toBe('2026-06-15T10:00:00.000Z');
    const d1 = list1.body.devices.find((d) => d.device_id === deviceId);
    expect(d1).toBeDefined();
    expect(d1?.online).toBe(true);
    expect(d1?.device_name).toBe('Workstation-Win');
    expect(d1?.platform).toBe('win32');
    expect(d1?.collector_version).toBe('0.1.0');
    expect(d1?.enabled_harnesses).toEqual(['claude-code', 'codex']);
    expect(d1?.harnesses).toEqual([]);
    expect(d1?.event_count_30d).toBe(0);
    expect(d1?.last_heartbeat_at).toBe('2026-06-15T10:00:00.000Z');
    expect(d1?.last_sync_at).toBeNull();

    h.advanceMs(121_000);
    const list2 = await h.json<DevicesResponse>('/api/v1/devices', { headers: bearer(read.token) });
    expect(list2.body.devices.find((d) => d.device_id === deviceId)?.online).toBe(false);

    const second = await hb({ harnesses: ['codex'] });
    expect(second.status).toBe(200);
    const list3 = await h.json<DevicesResponse>('/api/v1/devices', { headers: bearer(read.token) });
    const d3 = list3.body.devices.find((d) => d.device_id === deviceId);
    expect(d3?.online).toBe(true);
    expect(d3?.enabled_harnesses).toEqual(['codex']);
    expect(d3?.platform).toBe('win32');
    expect(d3?.collector_version).toBe('0.1.0');
    expect(d3?.last_heartbeat_at).toBe('2026-06-15T10:02:01.000Z');

    const ev = makeEvent({ deviceId, deviceName: 'Workstation-Win', sourceKey: 'dev-hb-1' });
    const ing = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([ev], dt.token));
    expect(ing.status).toBe(200);
    expect(ing.body.inserted).toBe(1);
    const list4 = await h.json<DevicesResponse>('/api/v1/devices', { headers: bearer(read.token) });
    const d4 = list4.body.devices.find((d) => d.device_id === deviceId);
    expect(d4?.harnesses).toEqual(['claude-code']);
    expect(d4?.event_count_30d).toBe(1);
    expect(d4?.last_sync_at).toBe('2026-06-15T10:02:01.000Z');
    expect(d4?.device_name).toBe('Workstation-Win');
  });

  it('validates heartbeat bodies and header binding rules', async () => {
    const h = newHarness();
    const dt = await h.createDeviceToken('Device H');
    expect(dt.deviceId).toBeNull();
    const deviceId = 'd'.repeat(64);
    const post = (body: string, headers: Record<string, string>) =>
      h.fetch('/api/v1/devices/heartbeat', { method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body });
    const authH = { ...bearer(dt.token), 'X-Device-Id': deviceId };
    const invalidBodies = [
      '{bad',
      JSON.stringify({}),
      JSON.stringify({ harnesses: ['bad harness!'] }),
      JSON.stringify({ harnesses: ['codex'], extra: 1 }),
      JSON.stringify({ harnesses: new Array(65).fill('codex') }),
    ];
    for (const body of invalidBodies) {
      const res = await post(body, authH);
      expect(res.status, body.slice(0, 40)).toBe(400);
      const j = (await res.json()) as { error: { code: string } };
      expect(j.error.code).toBe('invalid_request');
    }
    // A valid first heartbeat with X-Device-Id binds the token to that collector-derived device id.
    expect((await post(JSON.stringify({ harnesses: ['codex'] }), authH)).status).toBe(200);
    expect((await post(JSON.stringify({ harnesses: ['codex'] }), { ...bearer(dt.token), 'X-Device-Id': 'f'.repeat(64) })).status).toBe(403);
    expect((await post(JSON.stringify({ harnesses: ['codex'], device_name: 'Renamed' }), bearer(dt.token))).status).toBe(200);

    const unbound = await h.createDeviceToken(undefined, 'unbound');
    const uAuth = bearer(unbound.token);
    expect((await post(JSON.stringify({ harnesses: ['codex'] }), uAuth)).status).toBe(422);
    const hbId = '9'.repeat(64);
    expect((await post(JSON.stringify({ harnesses: ['codex'] }), { ...uAuth, 'X-Device-Id': hbId })).status).toBe(200);
    const tokens = await h.json<TokenListResponse>('/api/v1/admin/tokens', { headers: h.adminHeaders });
    expect(tokens.body.tokens.find((t) => t.id === unbound.tokenId)?.device_id).toBe(hbId);

    expect((await post(JSON.stringify({ harnesses: ['codex'] }), { 'X-Admin-Key': h.config.adminKey })).status).toBe(422);
    const adminId = '8'.repeat(64);
    expect((await post(JSON.stringify({ harnesses: ['codex'] }), { 'X-Admin-Key': h.config.adminKey, 'X-Device-Id': adminId })).status).toBe(200);
    const read = await h.createReadToken('ios');
    const devices = await h.json<DevicesResponse>('/api/v1/devices', { headers: bearer(read.token) });
    const renamed = devices.body.devices.find((d) => d.device_id === deviceId);
    expect(renamed?.device_name).toBe('Renamed');
    expect(renamed?.enabled_harnesses).toEqual(['codex']);
    const rr = await post(JSON.stringify({ harnesses: ['codex'] }), bearer(read.token));
    expect([401, 403]).toContain(rr.status);
  });
});

describe('ingest renormalization and authoritative pricing', () => {
  function tamperedEvent(key: string) {
    const ev = makeEvent({
      sourceKey: key,
      rawModel: 'openai/gpt-4o',
      vendor: { provider_vendor: 'openai', provider_type: 'official' },
      tokens: { input: 1000, output: 500, cacheRead: 2000 },
    });
    ev.canonical_model = 'not-a-model';
    ev.model_family = 'bogus';
    ev.estimated_cost_usd = 999;
    ev.pricing_matched = false;
    return ev;
  }
  const rowQuery = 'SELECT canonical_model, model_family, estimated_cost_usd, pricing_matched FROM usage_events';
  interface StoredRow { canonical_model: string; model_family: string; estimated_cost_usd: number; pricing_matched: number }

  it('recomputes canonical model, family and cost on the server by default', async () => {
    const h = newHarness();
    await ingestAdmin(h, [tamperedEvent('renorm-1')]);
    const row = h.ctx.deps.sqlite.prepare(rowQuery).get() as StoredRow;
    expect(row.canonical_model).toBe('gpt-4o');
    expect(row.model_family).toBe('gpt-4o');
    approx(row.estimated_cost_usd, 0.01, 1e-9);
    expect(row.pricing_matched).toBe(1);
    const summary = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15&model=gpt-4o', { headers: h.adminHeaders });
    expect(summary.body.totals.total_tokens).toBe(3500);
    approx(summary.body.totals.estimated_cost_usd, 0.01, 1e-9);
  });

  it('keeps client values when ingest renormalization is disabled', async () => {
    const h = newHarness({ config: { ingestRenormalize: false } });
    await ingestAdmin(h, [tamperedEvent('renorm-2')]);
    const row = h.ctx.deps.sqlite.prepare(rowQuery).get() as StoredRow;
    expect(row.canonical_model).toBe('not-a-model');
    expect(row.model_family).toBe('bogus');
    approx(row.estimated_cost_usd, 0, 1e-9);
    expect(row.pricing_matched).toBe(0);
    const stored = await h.json<SummaryResponse>('/api/v1/summary?range=custom&from=2026-06-15&to=2026-06-15&model=not-a-model', { headers: h.adminHeaders });
    expect(stored.body.totals.total_tokens).toBe(3500);
    expect(stored.body.totals.priced_event_count).toBe(0);
    expect(stored.body.totals.estimated_cost_usd).toBe(0);
  });
});

describe('CORS, method handling and body limits', () => {
  it('enables CORS only for configured origins', async () => {
    const h = newHarness({ config: { corsOrigin: 'http://allowed.example, http://second.example' } });
    const ok = await h.fetch('/health', { headers: { Origin: 'http://allowed.example' } });
    expect(ok.headers.get('access-control-allow-origin')).toBe('http://allowed.example');
    const no = await h.fetch('/health', { headers: { Origin: 'http://evil.example' } });
    expect(no.headers.get('access-control-allow-origin')).toBeNull();
    const pre = await h.fetch('/api/v1/summary', {
      method: 'OPTIONS',
      headers: {
        Origin: 'http://second.example',
        'Access-Control-Request-Method': 'GET',
        'Access-Control-Request-Headers': 'authorization,content-type',
      },
    });
    expect(pre.status).toBe(204);
    expect(pre.headers.get('access-control-allow-origin')).toBe('http://second.example');
    expect(pre.headers.get('access-control-allow-methods')).toContain('GET');
    expect((pre.headers.get('access-control-allow-headers') ?? '').toLowerCase()).toContain('authorization');
    const allowHeaders = (pre.headers.get('access-control-allow-headers') ?? '').toLowerCase();
    expect(allowHeaders).toContain('cache-control');
    expect(allowHeaders).toContain('pragma');
    const plain = newHarness();
    const h1 = await plain.fetch('/health', { headers: { Origin: 'http://allowed.example' } });
    expect(h1.headers.get('access-control-allow-origin')).toBeNull();
  });
  it('supports localhost any-port patterns and wildcard origins', async () => {
    const h = newHarness({ config: { corsOrigin: 'http://localhost:5273, http://localhost:*' } });
    const randomPort = await h.fetch('/health', { headers: { Origin: 'http://localhost:30845' } });
    expect(randomPort.headers.get('access-control-allow-origin')).toBe('http://localhost:30845');
    const fixed = await h.fetch('/health', { headers: { Origin: 'http://localhost:5273' } });
    expect(fixed.headers.get('access-control-allow-origin')).toBe('http://localhost:5273');
    const lookalike = await h.fetch('/health', { headers: { Origin: 'http://localhost.evil.example:30845' } });
    expect(lookalike.headers.get('access-control-allow-origin')).toBeNull();
    const nonNumeric = await h.fetch('/health', { headers: { Origin: 'http://localhost:abc' } });
    expect(nonNumeric.headers.get('access-control-allow-origin')).toBeNull();
    const portRange = await h.fetch('/health', { headers: { Origin: 'http://localhost:70000' } });
    expect(portRange.headers.get('access-control-allow-origin')).toBeNull();
    const sec = await h.fetch('/api/v1/summary', {
      method: 'OPTIONS',
      headers: {
        Origin: 'http://localhost:30845',
        'Access-Control-Request-Method': 'GET',
        'Access-Control-Request-Headers': 'authorization',
      },
    });
    expect(sec.status).toBe(204);
    expect(sec.headers.get('access-control-allow-origin')).toBe('http://localhost:30845');
    const any = newHarness({ config: { corsOrigin: '*' } });
    const star = await any.fetch('/health', { headers: { Origin: 'https://viewer.example' } });
    expect(star.headers.get('access-control-allow-origin')).toBe('*');
  });
  it('returns 405 with Allow for known paths and 404 otherwise', async () => {
    const h = newHarness();
    const post = await h.json<{ error: { code: string } }>('/api/v1/summary', { method: 'POST', headers: h.adminHeaders, body: '{}' });
    expect(post.status).toBe(405);
    expect(post.body.error.code).toBe('method_not_allowed');
    expect(post.res.headers.get('allow')).toBe('GET');
    const del = await h.fetch('/api/v1/config/catalog', { method: 'DELETE', headers: h.adminHeaders });
    expect(del.status).toBe(405);
    expect(del.headers.get('allow')).toBe('GET, PUT');
    const put = await h.fetch('/api/v1/devices', { method: 'PUT', headers: h.adminHeaders });
    expect(put.status).toBe(405);
    expect(put.headers.get('allow')).toBe('GET');
    const nf = await h.json<{ error: { code: string } }>('/api/v1/nope', { headers: h.adminHeaders });
    expect(nf.status).toBe(404);
    expect(nf.body.error.code).toBe('not_found');
    expect((await h.fetch('/health', { method: 'POST' })).status).toBe(405);
  });
  it('rejects oversized non-ingest bodies with 413', async () => {
    const h = newHarness();
    const big = JSON.stringify({ normalization: { exact: {}, rules: [] }, pricing: {}, pad: 'x'.repeat(1_100_000) });
    const res = await h.json<{ error: { code: string } }>('/api/v1/config/catalog', { method: 'PUT', headers: h.adminHeaders, body: big });
    expect(res.status).toBe(413);
    expect(res.body.error.code).toBe('payload_too_large');
    const bigToken = JSON.stringify({ kind: 'read', label: 'x'.repeat(1_200_000) });
    const res2 = await h.json<{ error: { code: string } }>('/api/v1/admin/tokens', { method: 'POST', headers: h.adminHeaders, body: bigToken });
    expect(res2.status).toBe(413);
  });
});
