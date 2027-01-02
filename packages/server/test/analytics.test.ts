import { afterEach, describe, expect, it } from 'vitest';
import type {
  HarnessOverviewResponse,
  IngestBatchResponse,
  ModelOverviewResponse,
  ModelVendorsResponse,
  ProjectOverviewResponse,
  SummaryResponse,
  VendorOverviewResponse,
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

const HASH_A = 'a3f9c1' + '0'.repeat(58);
const HASH_B = 'b7d2e4' + '0'.repeat(58);
const HASH_C = 'c9e0f1' + '0'.repeat(58);
const SESSION_1 = '1'.repeat(64);
const SESSION_2 = '2'.repeat(64);
const SESSION_3 = '3'.repeat(64);
const SESSION_4 = '4'.repeat(64);

function analyticsEvents() {
  return [
    // Project A, event 1: Claude Sonnet 4 via OpenRouter at default rates.
    makeEvent({
      projectHash: HASH_A,
      sessionHash: SESSION_1,
      harnessId: 'claude-code',
      rawModel: 'anthropic/claude-sonnet-4',
      timestamp: '2026-06-15T09:00:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-a-1',
      tokens: { input: 1000, output: 200, cacheRead: 300, cacheWrite: 100 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    }),
    // Project A, event 2: DeepSeek V4 Pro at its Monday 09:10 UTC peak tier.
    makeEvent({
      projectHash: HASH_A,
      sessionHash: SESSION_2,
      harnessId: 'codex',
      rawModel: 'deepseek-v4-pro',
      timestamp: '2026-06-15T09:10:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-a-2',
      tokens: { input: 500, output: 100, cacheRead: 400, cacheWrite: 0 },
      vendor: { provider_vendor: 'deepseek', provider_type: 'official' },
    }),
    // Project B: three small cursor calls in one session, no cache reads.
    makeEvent({
      projectHash: HASH_B,
      sessionHash: SESSION_3,
      harnessId: 'cursor',
      rawModel: 'anthropic/claude-sonnet-4',
      timestamp: '2026-06-15T09:20:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-b-1',
      tokens: { input: 100, output: 10, cacheRead: 0, cacheWrite: 0 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    }),
    makeEvent({
      projectHash: HASH_B,
      sessionHash: SESSION_3,
      harnessId: 'cursor',
      rawModel: 'anthropic/claude-sonnet-4',
      timestamp: '2026-06-15T09:21:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-b-2',
      tokens: { input: 100, output: 10, cacheRead: 0, cacheWrite: 0 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    }),
    makeEvent({
      projectHash: HASH_B,
      sessionHash: SESSION_3,
      harnessId: 'cursor',
      rawModel: 'anthropic/claude-sonnet-4',
      timestamp: '2026-06-15T09:22:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-b-3',
      tokens: { input: 100, output: 10, cacheRead: 0, cacheWrite: 0 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    }),
    // Project C: unpriced model, so cache savings and cost must stay 0.
    makeEvent({
      projectHash: HASH_C,
      sessionHash: SESSION_4,
      harnessId: 'claude-code',
      rawModel: 'totally-unpriced-model-xyz',
      timestamp: '2026-06-15T09:30:00.000Z',
      localDate: '2026-06-15',
      sourceKey: 'analytics-c-1',
      tokens: { input: 1000, output: 0, cacheRead: 0, cacheWrite: 0 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    }),
  ];
}

async function seed(h: TestHarness): Promise<void> {
  const device = await h.createDeviceToken('Device A');
  const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit(analyticsEvents(), device.token));
  expect(res.status).toBe(200);
  expect(res.body.inserted).toBe(6);
  expect(res.body.rejected).toEqual([]);
}

describe('cache savings audit in aggregate responses', () => {
  it('reports cache_savings_usd on summary, model, vendor and harness endpoints', async () => {
    const h = newHarness();
    await seed(h);
    const read = await h.createReadToken('ios');
    const headers = bearer(read.token);

    const summary = await h.json<SummaryResponse>('/api/v1/summary?tz_offset_minutes=0', { headers });
    expect(summary.status).toBe(200);
    // 300 * (3 - 0.3) / 1e6 + 400 * (1.32 - 0.044) / 1e6 = 0.00081 + 0.0005104
    approx(summary.body.totals.cache_savings_usd, 0.0013204);
    approx(summary.body.totals.estimated_cost_usd, 0.0075386 + 0.00135);
    // Existing aggregate fields remain intact for older clients.
    expect(summary.body.totals.cache_hit_rate).toBeCloseTo(700 / 3600, 5);
    expect(summary.body.totals.event_count).toBe(6);
    expect(summary.body.trend.daily[0]?.total_tokens).toBe(3930);

    const models = await h.json<ModelOverviewResponse>('/api/v1/matrix/model-overview?tz_offset_minutes=0', { headers });
    expect(models.status).toBe(200);
    approx(models.body.overall.cache_savings_usd, 0.0013204);
    const sonnet = models.body.models.find((m) => m.canonical_model === 'claude-sonnet-4');
    expect(sonnet).toBeDefined();
    approx(sonnet?.cache_savings_usd, 0.00081);
    approx(sonnet?.vendors.find((v) => v.provider_vendor === 'openrouter')?.cache_savings_usd, 0.00081);
    const deepseek = models.body.models.find((m) => m.canonical_model === 'deepseek-v4-pro');
    expect(deepseek).toBeDefined();
    approx(deepseek?.cache_savings_usd, 0.0005104);
    const unpriced = models.body.models.find((m) => m.canonical_model === 'totally-unpriced-model-xyz');
    expect(unpriced?.cache_savings_usd).toBe(0);
    expect(unpriced?.estimated_cost_usd).toBe(0);

    const harnesses = await h.json<HarnessOverviewResponse>('/api/v1/matrix/harness-overview?tz_offset_minutes=0', { headers });
    expect(harnesses.status).toBe(200);
    approx(harnesses.body.overall.cache_savings_usd, 0.0013204);
    const claudeCode = harnesses.body.harnesses.find((x) => x.harness_id === 'claude-code');
    approx(claudeCode?.cache_savings_usd, 0.00081);
    const codex = harnesses.body.harnesses.find((x) => x.harness_id === 'codex');
    approx(codex?.cache_savings_usd, 0.0005104);

    const vendors = await h.json<VendorOverviewResponse>('/api/v1/matrix/vendor-overview?tz_offset_minutes=0', { headers });
    expect(vendors.status).toBe(200);
    approx(vendors.body.overall.cache_savings_usd, 0.0013204);
    approx(vendors.body.vendors.find((v) => v.provider_vendor === 'openrouter')?.cache_savings_usd, 0.00081);
    approx(vendors.body.vendors.find((v) => v.provider_vendor === 'deepseek')?.cache_savings_usd, 0.0005104);

    const matrix = await h.json<ModelVendorsResponse>('/api/v1/matrix/model-vendors?canonical_model=deepseek-v4-pro', { headers });
    expect(matrix.status).toBe(200);
    approx(matrix.body.overall.cache_savings_usd, 0.0005104);
    approx(matrix.body.vendors[0]?.cache_savings_usd, 0.0005104);
  });

  it('returns zero cache savings for an empty range and excludes unclassified events', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const event = makeEvent({
      rawModel: 'anthropic/claude-sonnet-4',
      sourceKey: 'analytics-unclassified',
      tokens: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, unclassified: true, reportedTotal: 900 },
      vendor: { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    });
    const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit([event], device.token));
    expect(res.status).toBe(200);
    const read = await h.createReadToken('ios');
    const summary = await h.json<SummaryResponse>('/api/v1/summary', { headers: bearer(read.token) });
    expect(summary.status).toBe(200);
    expect(summary.body.totals.cache_savings_usd).toBe(0);
    expect(summary.body.totals.unclassified_tokens).toBe(900);
  });
});

describe('GET /api/v1/matrix/projects', () => {
  it('requires a read token and registers GET for method checks', async () => {
    const h = newHarness();
    const device = await h.createDeviceToken('Device A');
    const read = await h.createReadToken('ios');
    expect((await h.fetch('/api/v1/matrix/projects')).status).toBe(401);
    expect((await h.fetch('/api/v1/matrix/projects', { headers: bearer(device.token) })).status).toBe(403);
    expect((await h.fetch('/api/v1/matrix/projects', { headers: bearer(read.token) })).status).toBe(200);
    const post = await h.fetch('/api/v1/matrix/projects', { method: 'POST', headers: bearer(read.token) });
    expect(post.status).toBe(405);
    expect(post.headers.get('allow')).toBe('GET');
  });

  it('ranks anonymized projects with efficiency metrics and dominant harness/model', async () => {
    const h = newHarness();
    await seed(h);
    const read = await h.createReadToken('ios');
    const headers = bearer(read.token);
    const res = await h.json<ProjectOverviewResponse>('/api/v1/matrix/projects?tz_offset_minutes=0', { headers });
    expect(res.status).toBe(200);
    expect(res.body.total_projects).toBe(3);
    expect(res.body.projects.map((p) => p.project_hash)).toEqual([HASH_A, HASH_C, HASH_B]);
    approx(res.body.overall.cache_savings_usd, 0.0013204);
    expect(res.body.overall.total_tokens).toBe(3930);

    const a = res.body.projects[0]!;
    expect(a.short_label).toBe('PRJ · a3f9c1');
    expect(a.total_tokens).toBe(2600);
    expect(a.event_count).toBe(2);
    expect(a.input_tokens).toBe(1500);
    expect(a.output_tokens).toBe(300);
    expect(a.cache_read_tokens).toBe(700);
    expect(a.cache_write_tokens).toBe(100);
    expect(a.session_count).toBe(2);
    expect(a.avg_tokens_per_call).toBe(1300);
    expect(a.avg_tokens_per_session).toBe(1300);
    expect(a.cache_hit_rate).toBeCloseTo(0.304348, 6);
    approx(a.cache_savings_usd, 0.0013204);
    approx(a.estimated_cost_usd, 0.0075386);
    expect(a.priced_event_count).toBe(2);
    expect(a.primary_harness).toBe('claude-code');
    expect(a.primary_model).toBe('claude-sonnet-4');
    expect(a.primary_vendor).toBe('openrouter');
    expect(a.token_share).toBeCloseTo(2600 / 3930, 5);

    const c = res.body.projects[1]!;
    expect(c.short_label).toBe('PRJ · c9e0f1');
    expect(c.total_tokens).toBe(1000);
    expect(c.event_count).toBe(1);
    expect(c.priced_event_count).toBe(0);
    expect(c.estimated_cost_usd).toBe(0);
    expect(c.cache_savings_usd).toBe(0);
    expect(c.cache_hit_rate).toBe(0);
    expect(c.session_count).toBe(1);
    expect(c.avg_tokens_per_call).toBe(1000);

    const b = res.body.projects[2]!;
    expect(b.short_label).toBe('PRJ · b7d2e4');
    expect(b.total_tokens).toBe(330);
    expect(b.event_count).toBe(3);
    expect(b.session_count).toBe(1);
    expect(b.avg_tokens_per_call).toBe(110);
    expect(b.avg_tokens_per_session).toBe(330);
    expect(b.cache_savings_usd).toBe(0);
    expect(b.cache_hit_rate).toBe(0);
    expect(b.primary_harness).toBe('cursor-cli');
  });

  it('never exposes session hashes, device names or raw model strings', async () => {
    const h = newHarness();
    await seed(h);
    const read = await h.createReadToken('ios');
    const res = await h.fetch('/api/v1/matrix/projects?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(res.status).toBe(200);
    const text = await res.text();
    for (const secret of [SESSION_1, SESSION_2, SESSION_3, SESSION_4, 'Device A', 'anthropic/claude-sonnet-4', 'deepseek/deepseek-v4-pro']) {
      expect(text).not.toContain(secret);
    }
    const body = JSON.parse(text) as ProjectOverviewResponse;
    for (const project of body.projects) {
      const keys = Object.keys(project);
      expect(keys).not.toContain('session_hash');
      expect(keys).not.toContain('device_name');
      expect(keys).not.toContain('device_id');
      expect(keys).not.toContain('raw_model');
      expect(keys).not.toContain('session_hashes');
      expect(project.short_label).toMatch(/^PRJ · [0-9a-f]{6}$/);
      expect(project.project_hash).toHaveLength(64);
    }
  });

  it('supports limit, harness filtering and rejects invalid limits', async () => {
    const h = newHarness();
    await seed(h);
    const read = await h.createReadToken('ios');
    const headers = bearer(read.token);

    const top1 = await h.json<ProjectOverviewResponse>('/api/v1/matrix/projects?tz_offset_minutes=0&limit=1', { headers });
    expect(top1.status).toBe(200);
    expect(top1.body.total_projects).toBe(3);
    expect(top1.body.projects).toHaveLength(1);
    expect(top1.body.projects[0]?.project_hash).toBe(HASH_A);

    const top2 = await h.json<ProjectOverviewResponse>('/api/v1/matrix/projects?tz_offset_minutes=0&limit=2', { headers });
    expect(top2.body.projects.map((p) => p.project_hash)).toEqual([HASH_A, HASH_C]);
    expect(top2.body.total_projects).toBe(3);

    const filtered = await h.json<ProjectOverviewResponse>('/api/v1/matrix/projects?tz_offset_minutes=0&harness=cursor-cli', { headers });
    expect(filtered.status).toBe(200);
    expect(filtered.body.total_projects).toBe(1);
    expect(filtered.body.projects[0]?.project_hash).toBe(HASH_B);
    expect(filtered.body.overall.total_tokens).toBe(330);

    for (const bad of ['0', '101', 'abc', '-1', '1.5']) {
      const res = await h.json('/api/v1/matrix/projects?limit=' + encodeURIComponent(bad), { headers });
      expect(res.status).toBe(422);
    }
    const empty = await h.json<ProjectOverviewResponse>('/api/v1/matrix/projects?range=custom&from=2026-01-01&to=2026-01-02', { headers });
    expect(empty.status).toBe(200);
    expect(empty.body.projects).toEqual([]);
    expect(empty.body.total_projects).toBe(0);
    expect(empty.body.overall.cache_savings_usd).toBe(0);
  });
});
