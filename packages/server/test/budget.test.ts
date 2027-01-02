import { createHmac } from 'node:crypto';
import type { AddressInfo } from 'node:net';
import { serve } from '@hono/node-server';
import { afterEach, describe, expect, it } from 'vitest';
import type {
  BudgetAdminResponse,
  BudgetAlertPayload,
  BudgetConfig,
  BudgetStatusResponse,
  BudgetTestResponse,
  BudgetWebhookConfig,
  IngestBatchResponse,
  LiveBudgetEvent,
} from '@token-pulse/shared';
import { createHarness, ingestInit, makeEvent, bearer } from './helpers.js';
import type { TestHarness } from './helpers.js';

interface RecordedCall {
  url: string;
  body: Record<string, unknown>;
  headers: Record<string, string>;
}

function recordingFetch(responder?: (url: string, body: Record<string, unknown>) => Response | Promise<Response>) {
  const calls: RecordedCall[] = [];
  const fn: typeof fetch = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
    const body = typeof init?.body === 'string' ? (JSON.parse(init.body) as Record<string, unknown>) : {};
    calls.push({ url, body, headers: { ...((init?.headers as Record<string, string> | undefined) ?? {}) } });
    if (responder) return responder(url, body);
    return new Response(JSON.stringify({ ok: true }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  };
  return { fn, calls };
}

const open: { harnesses: TestHarness[]; servers: Array<() => Promise<void>> } = { harnesses: [], servers: [] };

afterEach(async () => {
  while (open.servers.length > 0) await open.servers.pop()?.();
  while (open.harnesses.length > 0) open.harnesses.pop()?.close();
});

function create(options: Parameters<typeof createHarness>[0] = {}): TestHarness {
  const h = createHarness(options);
  open.harnesses.push(h);
  return h;
}

async function listen(h: TestHarness): Promise<string> {
  const server = serve({ fetch: h.ctx.app.fetch, port: 0, hostname: '127.0.0.1' });
  await new Promise<void>((resolve, reject) => {
    server.once('listening', () => resolve());
    server.once('error', reject);
  });
  const addr = server.address() as AddressInfo;
  open.servers.push(() => new Promise<void>((resolve) => server.close(() => resolve())));
  return `http://127.0.0.1:${addr.port}`;
}

async function ingestEvents(h: TestHarness, token: string, events: unknown[]): Promise<IngestBatchResponse> {
  const res = await h.json<IngestBatchResponse>('/api/v1/ingest/batch', ingestInit(events, token));
  expect(res.status).toBe(200);
  return res.body;
}

function webhook(partial: Partial<BudgetWebhookConfig> & Pick<BudgetWebhookConfig, 'id' | 'kind' | 'url'>): BudgetWebhookConfig {
  return {
    name: partial.name ?? partial.id,
    enabled: partial.enabled ?? true,
    cooldown_minutes: partial.cooldown_minutes ?? 60,
    chat_id: partial.chat_id ?? null,
    secret: partial.secret ?? null,
    ...partial,
  };
}

describe('budget status and admin config', () => {
  it('requires a read token for status and returns an unconfigured baseline', async () => {
    const h = create();
    const read = await h.createReadToken('reader');
    const unauthorized = await h.json('/api/v1/budget/status');
    expect(unauthorized.status).toBe(401);
    const res = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(res.status).toBe(200);
    expect(res.body.configured).toBe(false);
    expect(res.body.has_limits).toBe(false);
    expect(res.body.day.level).toBe('ok');
    expect(res.body.day.used_pct).toBeNull();
    expect(res.body.day.spent_tokens).toBe(0);
    expect(res.body.month.used_pct).toBeNull();
    expect(res.body.burn_rate.window_15m_tokens).toBe(0);
    expect(res.body.burn_rate.window_15m_usd_per_hour).toBe(0);
    expect(res.body.spike).toEqual({
      enabled: false,
      multiplier: null,
      active: false,
      current_tokens_per_min: 0,
      baseline_tokens_per_min: null,
      ratio: null,
    });
  });

  it('lets an admin save config, validates input and never leaks webhook URLs in status', async () => {
    const h = create();
    const read = await h.createReadToken('reader');
    const device = await h.createDeviceToken('Klein');
    const payload: BudgetConfig = {
      daily_token_limit: 10000,
      monthly_token_limit: 100000,
      daily_cost_limit_usd: 5,
      monthly_cost_limit_usd: 50,
      warn_threshold_pct: 40,
      critical_threshold_pct: 60,
      spike_multiplier: null,
      webhooks: [
        webhook({
          id: 'ops',
          kind: 'generic',
          url: 'https://hooks.example.test/secret-path?token=abc',
          secret: 's3cr3t-value',
          enabled: false,
        }),
      ],
    };
    const denied = await h.json('/api/v1/admin/budget', { headers: bearer(read.token) });
    expect(denied.status).toBe(401);
    const put = await h.json<BudgetAdminResponse>('/api/v1/admin/budget', {
      method: 'PUT',
      headers: h.adminHeaders,
      body: JSON.stringify(payload),
    });
    expect(put.status).toBe(200);
    expect(put.body.config).toEqual(payload);
    expect(put.body.updated_at).toBe(h.currentNow().toISOString());
    expect(put.body.alerts).toEqual([]);

    const invalid = await h.json('/api/v1/admin/budget', {
      method: 'PUT',
      headers: h.adminHeaders,
      body: JSON.stringify({ warn_threshold_pct: 90, critical_threshold_pct: 80 }),
    });
    expect(invalid.status).toBe(422);
    const badUrl = await h.json('/api/v1/admin/budget', {
      method: 'PUT',
      headers: h.adminHeaders,
      body: JSON.stringify({ webhooks: [{ id: 'x', name: 'X', kind: 'generic', url: 'ftp://nope.example' }] }),
    });
    expect(badUrl.status).toBe(422);

    const adminGet = await h.json<BudgetAdminResponse>('/api/v1/admin/budget', { headers: h.adminHeaders });
    expect(adminGet.status).toBe(200);
    expect(adminGet.body.config.webhooks[0]?.url).toContain('hooks.example.test');

    // 2 events x 1600 tokens = 3200 -> 32% (ok); +1600 -> 48% (warning); +1600 -> 64% (exceeded)
    const now = h.currentNow();
    const ts = new Date(now.getTime() - 5 * 60_000).toISOString();
    await ingestEvents(h, device.token, [
      makeEvent({ timestamp: ts, localDate: '2026-06-15', sourceKey: 's1' }),
      makeEvent({ timestamp: ts, localDate: '2026-06-15', sourceKey: 's2' }),
    ]);
    const first = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(first.status).toBe(200);
    const firstText = JSON.stringify(first.body);
    for (const secret of ['hooks.example.test', 'secret-path', 'token=abc', 's3cr3t-value']) {
      expect(firstText).not.toContain(secret);
    }
    expect(first.body.configured).toBe(true);
    expect(first.body.has_limits).toBe(true);
    expect(first.body.day.spent_tokens).toBe(3200);
    expect(first.body.day.token_limit).toBe(10000);
    expect(first.body.day.token_used_pct).toBe(32);
    expect(first.body.day.level).toBe('ok');
    expect(first.body.month.spent_tokens).toBe(3200);
    expect(first.body.month.token_used_pct).toBeCloseTo(3.2, 4);
    expect(first.body.burn_rate.window_15m_tokens).toBe(3200);
    expect(first.body.burn_rate.window_15m_tokens_per_min).toBeCloseTo(3200 / 15, 4);
    expect(first.body.burn_rate.window_15m_usd_per_hour).toBeCloseTo(first.body.burn_rate.window_15m_usd * 4, 4);
    expect(first.body.burn_rate.window_60m_tokens).toBe(3200);
    expect(first.body.day.projected_tokens).toBeGreaterThanOrEqual(3200);

    await ingestEvents(h, device.token, [makeEvent({ timestamp: ts, localDate: '2026-06-15', sourceKey: 's3' })]);
    const second = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(second.body.day.spent_tokens).toBe(4800);
    expect(second.body.day.level).toBe('warning');
    expect(second.body.day.used_pct).toBe(48);

    await ingestEvents(h, device.token, [makeEvent({ timestamp: ts, localDate: '2026-06-15', sourceKey: 's4' })]);
    const third = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(third.body.day.spent_tokens).toBe(6400);
    expect(third.body.day.level).toBe('exceeded');
    expect(third.body.day.used_pct).toBe(64);
  });
});
describe('budget webhook alerts', () => {
  it('dispatches sanitized alerts to enabled channels and enforces per-webhook cooldown', async () => {
    const recorder = recordingFetch();
    const h = create({ webhookFetch: recorder.fn });
    const device = await h.createDeviceToken('Klein');
    const read = await h.createReadToken('reader');
    const config: BudgetConfig = {
      daily_token_limit: 1000,
      monthly_token_limit: null,
      daily_cost_limit_usd: null,
      monthly_cost_limit_usd: null,
      warn_threshold_pct: 50,
      critical_threshold_pct: 80,
      spike_multiplier: null,
      webhooks: [
        webhook({ id: 'ops', kind: 'generic', url: 'https://hooks.example.test/ops', cooldown_minutes: 30 }),
        webhook({
          id: 'feishu',
          kind: 'feishu',
          url: 'https://open.feishu.example/hook/abc',
          secret: 'feishu-secret',
          cooldown_minutes: 60,
        }),
        webhook({ id: 'off', kind: 'generic', url: 'https://hooks.example.test/off', enabled: false }),
      ],
    };
    const put = await h.json('/api/v1/admin/budget', { method: 'PUT', headers: h.adminHeaders, body: JSON.stringify(config) });
    expect(put.status).toBe(200);

    const now = h.currentNow();
    const ts = new Date(now.getTime() - 5 * 60_000).toISOString();
    const projectHash = 'b'.repeat(64);
    const sessionHash = 'c'.repeat(64);
    await ingestEvents(h, device.token, [
      makeEvent({ timestamp: ts, localDate: '2026-06-15', deviceName: 'Klein-Secret-Device', projectHash, sessionHash, harnessId: 'claude-code', sourceKey: 'req-1' }),
    ]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(2);
    const generic = recorder.calls.find((c) => c.url === 'https://hooks.example.test/ops');
    const feishu = recorder.calls.find((c) => c.url.startsWith('https://open.feishu.example/'));
    expect(generic).toBeDefined();
    expect(feishu).toBeDefined();
    const payload = generic!.body as unknown as BudgetAlertPayload;
    expect(Object.keys(payload).sort()).toEqual([
      'alert',
      'at',
      'burn_rate',
      'level',
      'message',
      'source',
      'threshold',
      'title',
      'top_harnesses',
      'top_models',
      'type',
      'usage',
      'window',
    ]);
    expect(payload.source).toBe('token-pulse');
    expect(payload.type).toBe('budget_alert');
    expect(payload.alert).toBe('budget');
    expect(payload.level).toBe('exceeded');
    expect(payload.window.period).toBe('day');
    expect(payload.usage.tokens).toBe(1600);
    expect(payload.usage.event_count).toBe(1);
    expect(payload.threshold.used_pct).toBe(160);
    expect(payload.threshold.limit_tokens).toBe(1000);
    expect(payload.threshold.spike_multiplier).toBeNull();
    expect(Object.keys(payload.usage).sort()).toEqual(['estimated_cost_usd', 'event_count', 'tokens']);
    expect(payload.top_harnesses[0]).toEqual({ harness_id: 'claude-code', tokens: 1600, estimated_cost_usd: expect.any(Number) });
    expect(Object.keys(payload.top_harnesses[0]!).sort()).toEqual(['estimated_cost_usd', 'harness_id', 'tokens']);
    expect(payload.top_models.length).toBeGreaterThan(0);
    expect(Object.keys(payload.top_models[0]!).sort()).toEqual(['canonical_model', 'estimated_cost_usd', 'tokens']);
    expect(payload.title).toContain('预算超支');
    expect(payload.message).toContain('claude-code');
    const serialized = JSON.stringify(payload);
    for (const leak of ['Klein-Secret-Device', projectHash, sessionHash, 'hooks.example.test', 'feishu-secret', '127.0.0.1']) {
      expect(serialized).not.toContain(leak);
    }
    expect(generic!.headers['User-Agent']).toBe('TokenPulse-Budget/1.0');

    // Feishu channel receives a formatted text card with HMAC signature.
    const feishuBody = feishu!.body as { msg_type: string; content: { text: string }; timestamp: string; sign: string };
    expect(feishuBody.msg_type).toBe('text');
    expect(feishuBody.content.text).toContain('TokenPulse 预算超支');
    expect(feishuBody.content.text).toContain('claude-code');
    expect(feishuBody.timestamp).toBe(String(Math.floor(now.getTime() / 1000)));
    const expectedSign = createHmac('sha256', `${feishuBody.timestamp}\nfeishu-secret`).update('').digest('base64');
    expect(feishuBody.sign).toBe(expectedSign);
    expect(JSON.stringify(feishuBody)).not.toContain('Klein-Secret-Device');

    // Second ingest inside both cooldowns -> no additional deliveries.
    h.advanceMs(5 * 60_000);
    const ts2 = new Date(h.currentNow().getTime() - 60_000).toISOString();
    await ingestEvents(h, device.token, [makeEvent({ timestamp: ts2, localDate: '2026-06-15', sourceKey: 'req-2' })]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(2);

    // After 36 minutes the 30-minute generic channel fires again, the 60-minute Feishu channel does not.
    h.advanceMs(31 * 60_000);
    const ts3 = new Date(h.currentNow().getTime() - 60_000).toISOString();
    await ingestEvents(h, device.token, [makeEvent({ timestamp: ts3, localDate: '2026-06-15', sourceKey: 'req-3' })]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(3);
    expect(recorder.calls.filter((c) => c.url === 'https://hooks.example.test/ops')).toHaveLength(2);
    expect(recorder.calls.filter((c) => c.url.startsWith('https://open.feishu.example/'))).toHaveLength(1);

    const admin = await h.json<BudgetAdminResponse>('/api/v1/admin/budget', { headers: h.adminHeaders });
    expect(admin.status).toBe(200);
    expect(admin.body.alerts).toHaveLength(3);
    expect(admin.body.alerts.every((a) => a.ok && a.detail === null)).toBe(true);
    expect(admin.body.alerts.map((a) => a.alert_key)).toEqual(['budget:day:exceeded', 'budget:day:exceeded', 'budget:day:exceeded']);
    expect(new Set(admin.body.alerts.map((a) => a.webhook_id))).toEqual(new Set(['ops', 'feishu']));

    // Status remains sanitized after alerts were sent.
    const status = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: bearer(read.token) });
    expect(JSON.stringify(status.body)).not.toContain('hooks.example.test');
    expect(JSON.stringify(status.body)).not.toContain('feishu-secret');
  });

  it('formats test notifications per channel and records delivery failures', async () => {
    const recorder = recordingFetch((url) => {
      if (url.includes('fail')) return new Response('boom', { status: 500 });
      if (url.includes('reject')) {
        return new Response(JSON.stringify({ errcode: 310000, errmsg: 'sign not match' }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      }
      return new Response(JSON.stringify({ ok: true }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    });
    const h = create({ webhookFetch: recorder.fn });
    const now = h.currentNow();
    const postTest = async (body: unknown) =>
      h.json<BudgetTestResponse>('/api/v1/admin/budget/test', { method: 'POST', headers: h.adminHeaders, body: JSON.stringify(body) });

    const feishu = await postTest({
      webhook: webhook({ id: 'fs', kind: 'feishu', url: 'https://feishu.example/hook', secret: 'top-secret' }),
    });
    expect(feishu.status).toBe(200);
    expect(feishu.body).toMatchObject({ ok: true, kind: 'feishu', status_code: 200, error: null });
    expect(feishu.body.duration_ms).toBeGreaterThanOrEqual(0);
    const fsBody = recorder.calls.at(-1)!.body as { msg_type: string; content: { text: string }; timestamp: string; sign: string };
    expect(fsBody.msg_type).toBe('text');
    expect(fsBody.content.text).toContain('TokenPulse 测试通知');
    expect(fsBody.sign).toBe(createHmac('sha256', `${fsBody.timestamp}\ntop-secret`).update('').digest('base64'));

    const ding = await postTest({
      webhook: webhook({ id: 'dt', kind: 'dingtalk', url: 'https://oapi.dingtalk.example/robot/send?access_token=abc', secret: 'ding-secret' }),
    });
    expect(ding.body).toMatchObject({ ok: true, kind: 'dingtalk', status_code: 200 });
    const dingUrl = new URL(recorder.calls.at(-1)!.url);
    expect(dingUrl.searchParams.get('access_token')).toBe('abc');
    expect(dingUrl.searchParams.get('timestamp')).toBe(String(now.getTime()));
    expect(dingUrl.searchParams.get('sign')).toBe(
      createHmac('sha256', 'ding-secret').update(`${now.getTime()}\nding-secret`).digest('base64'),
    );
    const dingBody = recorder.calls.at(-1)!.body as { msgtype: string; text: { content: string } };
    expect(dingBody.msgtype).toBe('text');
    expect(dingBody.text.content).toContain('TokenPulse 测试通知');

    const tg = await postTest({ webhook: webhook({ id: 'tg', kind: 'telegram', url: 'https://api.telegram.example/botTOKEN/sendMessage', chat_id: '12345' }) });
    expect(tg.body).toMatchObject({ ok: true, kind: 'telegram', status_code: 200 });
    expect(recorder.calls.at(-1)!.body).toEqual({
      chat_id: '12345',
      text: expect.stringContaining('TokenPulse 测试通知'),
      disable_web_page_preview: true,
    });

    const bark = await postTest({ webhook: webhook({ id: 'bark', kind: 'bark', url: 'https://api.day.app/push' }) });
    expect(bark.body).toMatchObject({ ok: true, kind: 'bark', status_code: 200 });
    expect(recorder.calls.at(-1)!.body).toEqual({
      title: 'TokenPulse 测试通知',
      body: '这是一条来自 TokenPulse 的测试通知，用于验证 Webhook 配置可用。',
      group: 'TokenPulse',
    });

    // Telegram requires chat_id at validation time.
    const missingChat = await postTest({ webhook: webhook({ id: 'tg2', kind: 'telegram', url: 'https://api.telegram.example/botTOKEN/sendMessage' }) });
    expect(missingChat.status).toBe(422);

    // HTTP failure and provider-level error bodies both report ok=false.
    const failed = await postTest({ webhook: webhook({ id: 'bad', kind: 'generic', url: 'https://fail.example/hook' }) });
    expect(failed.status).toBe(200);
    expect(failed.body).toMatchObject({ ok: false, kind: 'generic', status_code: 500 });
    expect(failed.body.error).toContain('HTTP 500');
    const rejected = await postTest({ webhook: webhook({ id: 'rej', kind: 'feishu', url: 'https://reject.example/hook' }) });
    expect(rejected.body).toMatchObject({ ok: false, status_code: 200 });
    expect(rejected.body.error).toContain('provider error 310000');

    // Saved webhooks can be tested by id; unknown ids return webhook_not_found.
    const saved = await h.json('/api/v1/admin/budget', {
      method: 'PUT',
      headers: h.adminHeaders,
      body: JSON.stringify({ webhooks: [webhook({ id: 'saved', kind: 'generic', url: 'https://hooks.example.test/saved' })] }),
    });
    expect(saved.status).toBe(200);
    const byId = await postTest({ webhook_id: 'saved' });
    expect(byId.status).toBe(200);
    expect(byId.body).toMatchObject({ ok: true, kind: 'generic' });
    const unknown = await postTest({ webhook_id: 'missing' });
    expect(unknown.status).toBe(404);
    expect((unknown.body as unknown as { error: { code: string } }).error.code).toBe('webhook_not_found');

    // Ingest with a failing saved webhook records the failed attempt in alert history.
    const device = await h.createDeviceToken('Klein');
    await h.json('/api/v1/admin/budget', {
      method: 'PUT',
      headers: h.adminHeaders,
      body: JSON.stringify({
        daily_token_limit: 100,
        webhooks: [webhook({ id: 'fail-hook', kind: 'generic', url: 'https://fail.example/alert' })],
      }),
    });
    await ingestEvents(h, device.token, [makeEvent({ timestamp: new Date(now.getTime() - 60_000).toISOString(), localDate: '2026-06-15' })]);
    await h.waitForBudgetIdle();
    const admin = await h.json<BudgetAdminResponse>('/api/v1/admin/budget', { headers: h.adminHeaders });
    expect(admin.body.alerts).toHaveLength(1);
    expect(admin.body.alerts[0]).toMatchObject({ webhook_id: 'fail-hook', alert_key: 'budget:day:exceeded', ok: false });
    expect(admin.body.alerts[0]!.detail).toContain('HTTP 500');
  });

  it('flags usage spikes against the prior 7-day baseline and alerts once per cooldown', async () => {
    const recorder = recordingFetch();
    const h = create({ webhookFetch: recorder.fn });
    const device = await h.createDeviceToken('Klein');
    const config: BudgetConfig = {
      daily_token_limit: null,
      monthly_token_limit: null,
      daily_cost_limit_usd: null,
      monthly_cost_limit_usd: null,
      warn_threshold_pct: 80,
      critical_threshold_pct: 100,
      spike_multiplier: 3,
      webhooks: [webhook({ id: 'ops', kind: 'generic', url: 'https://hooks.example.test/spike', cooldown_minutes: 30 })],
    };
    const put = await h.json('/api/v1/admin/budget', { method: 'PUT', headers: h.adminHeaders, body: JSON.stringify(config) });
    expect(put.status).toBe(200);

    // Seed the same 15-minute window on each of the previous 7 days with 15 tokens -> baseline 1 token/min.
    const now = h.currentNow();
    const seedEvents = [];
    for (let daysAgo = 1; daysAgo <= 7; daysAgo += 1) {
      const ts = new Date(now.getTime() - daysAgo * 24 * 60 * 60_000 - 10 * 60_000).toISOString();
      seedEvents.push(
        makeEvent({
          timestamp: ts,
          localDate: ts.slice(0, 10),
          sourceKey: `seed-${daysAgo}`,
          tokens: { input: 10, output: 5, cacheRead: 0, cacheWrite: 0 },
        }),
      );
    }
    await ingestEvents(h, device.token, seedEvents);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(0);

    const before = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: h.adminHeaders });
    // (admin key is also accepted as a read credential)
    expect(before.status).toBe(200);
    expect(before.body.spike.enabled).toBe(true);
    expect(before.body.spike.multiplier).toBe(3);
    expect(before.body.spike.active).toBe(false);
    expect(before.body.spike.baseline_tokens_per_min).toBe(1);
    expect(before.body.spike.current_tokens_per_min).toBe(0);
    expect(before.body.spike.ratio).toBe(0);

    // 600 tokens inside the last 15 minutes -> 40 tokens/min, 40x baseline.
    const burstTs = new Date(now.getTime() - 5 * 60_000).toISOString();
    await ingestEvents(h, device.token, [
      makeEvent({ timestamp: burstTs, localDate: '2026-06-15', sourceKey: 'burst-1', tokens: { input: 400, output: 200, cacheRead: 0, cacheWrite: 0 } }),
    ]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(1);
    const payload = recorder.calls[0]!.body as unknown as BudgetAlertPayload;
    expect(payload.alert).toBe('spike');
    expect(payload.level).toBe('critical');
    expect(payload.window.period).toBe('15m');
    expect(payload.usage.tokens).toBe(600);
    expect(payload.threshold.spike_multiplier).toBe(3);
    expect(payload.threshold.limit_tokens).toBeNull();
    expect(payload.title).toContain('用量突增');
    expect(payload.top_harnesses[0]?.harness_id).toBe('claude-code');

    const after = await h.json<BudgetStatusResponse>('/api/v1/budget/status?tz_offset_minutes=0', { headers: h.adminHeaders });
    expect(after.body.spike.active).toBe(true);
    expect(after.body.spike.current_tokens_per_min).toBe(40);
    expect(after.body.spike.baseline_tokens_per_min).toBe(1);
    expect(after.body.spike.ratio).toBe(40);

    // Same alert inside cooldown is suppressed, then fires again after the cooldown.
    await ingestEvents(h, device.token, [
      makeEvent({ timestamp: burstTs, localDate: '2026-06-15', sourceKey: 'burst-2', tokens: { input: 10, output: 5, cacheRead: 0, cacheWrite: 0 } }),
    ]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(1);
    // Seed the baseline for the later 15-minute window too (10:16..10:31 on prior days).
    const laterSeeds = [];
    for (let daysAgo = 1; daysAgo <= 7; daysAgo += 1) {
      const ts = new Date(now.getTime() - daysAgo * 24 * 60 * 60_000 + 20 * 60_000).toISOString();
      laterSeeds.push(
        makeEvent({
          timestamp: ts,
          localDate: ts.slice(0, 10),
          sourceKey: `later-${daysAgo}`,
          tokens: { input: 10, output: 5, cacheRead: 0, cacheWrite: 0 },
        }),
      );
    }
    await ingestEvents(h, device.token, laterSeeds);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(1);
    h.advanceMs(31 * 60_000);
    const laterTs = new Date(h.currentNow().getTime() - 60_000).toISOString();
    await ingestEvents(h, device.token, [
      makeEvent({ timestamp: laterTs, localDate: '2026-06-15', sourceKey: 'burst-3', tokens: { input: 400, output: 200, cacheRead: 0, cacheWrite: 0 } }),
    ]);
    await h.waitForBudgetIdle();
    expect(recorder.calls).toHaveLength(2);
  });
});
describe('local-mode budget administration and SSE', () => {
  it('allows loopback local pages to manage budget without an admin key but rejects other origins', async () => {
    const h = create({ config: { localMode: true } });
    const base = await listen(h);
    const get = await fetch(`${base}/api/v1/admin/budget`);
    expect(get.status).toBe(200);
    const admin = (await get.json()) as BudgetAdminResponse;
    expect(admin.config.daily_token_limit).toBeNull();

    const put = await fetch(`${base}/api/v1/admin/budget`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json', Origin: 'http://localhost:3000' },
      body: JSON.stringify({ daily_token_limit: 5000 }),
    });
    expect(put.status).toBe(200);
    expect(((await put.json()) as BudgetAdminResponse).config.daily_token_limit).toBe(5000);

    const evil = await fetch(`${base}/api/v1/admin/budget`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json', Origin: 'https://evil.example' },
      body: JSON.stringify({ daily_token_limit: 1 }),
    });
    expect(evil.status).toBe(403);
    const evilGet = await fetch(`${base}/api/v1/admin/budget`, { headers: { Origin: 'https://evil.example' } });
    expect(evilGet.status).toBe(403);
    const wrongKey = await fetch(`${base}/api/v1/admin/budget`, { headers: { 'X-Admin-Key': 'wrong-key' } });
    expect(wrongKey.status).toBe(401);
    const goodKey = await fetch(`${base}/api/v1/admin/budget`, { headers: { 'X-Admin-Key': h.config.adminKey } });
    expect(goodKey.status).toBe(200);

    // Without localMode the same request requires an admin key.
    const cloud = create();
    const cloudBase = await listen(cloud);
    const cloudRes = await fetch(`${cloudBase}/api/v1/admin/budget`);
    expect(cloudRes.status).toBe(401);
  });

  it('broadcasts sanitized budget status over SSE after ingest and config changes', async () => {
    const h = create();
    const read = await h.createReadToken('reader');
    const device = await h.createDeviceToken('Klein');
    const base = await listen(h);
    const controller = new AbortController();
    const sseRes = await fetch(`${base}/api/v1/stream/live?token=${read.token}&tz_offset_minutes=0`, {
      headers: { Accept: 'text/event-stream' },
      signal: controller.signal,
    });
    expect(sseRes.status).toBe(200);
    const reader = sseRes.body!.getReader();
    const decoder = new TextDecoder();
    const events: Array<{ event: string; data: unknown }> = [];
    let buffer = '';
    const pump = (async () => {
      try {
        for (;;) {
          const { value, done } = await reader.read();
          if (done) break;
          buffer += decoder.decode(value, { stream: true });
          const sep = '\n\n';
          let idx = buffer.indexOf(sep);
          while (idx >= 0) {
            const block = buffer.slice(0, idx);
            buffer = buffer.slice(idx + sep.length);
            let event = 'message';
            const dataLines: string[] = [];
            for (const line of block.split('\n')) {
              if (line.startsWith('event:')) event = line.slice(6).trim();
              else if (line.startsWith('data:')) dataLines.push(line.slice(5).trim());
            }
            if (dataLines.length > 0) {
              let data: unknown = dataLines.join('\n');
              try {
                data = JSON.parse(String(data));
              } catch {
                // keep raw text
              }
              events.push({ event, data });
            }
            idx = buffer.indexOf(sep);
          }
        }
      } catch {
        // aborted
      }
    })();
    const waitFor = async (predicate: (e: { event: string; data: unknown }) => boolean) => {
      const start = Date.now();
      for (;;) {
        const found = events.find(predicate);
        if (found) return found;
        if (Date.now() - start > 5000) throw new Error('Timed out waiting for SSE event: ' + JSON.stringify(events));
        await new Promise((resolve) => setTimeout(resolve, 20));
      }
    };
    try {
      await waitFor((e) => e.event === 'hello');
      const put = await h.json('/api/v1/admin/budget', {
        method: 'PUT',
        headers: h.adminHeaders,
        body: JSON.stringify({
          daily_token_limit: 1000,
          webhooks: [webhook({ id: 'ops', kind: 'generic', url: 'https://hooks.example.test/never' })],
        }),
      });
      expect(put.status).toBe(200);
      const configEvent = await waitFor((e) => e.event === 'budget');
      const configData = configEvent.data as LiveBudgetEvent;
      expect(configData.type).toBe('budget');
      expect(configData.status.configured).toBe(true);
      expect(configData.status.day.token_limit).toBe(1000);
      expect(JSON.stringify(configData)).not.toContain('hooks.example.test');

      const countBefore = events.filter((e) => e.event === 'budget').length;
      await ingestEvents(h, device.token, [
        makeEvent({ timestamp: new Date(h.currentNow().getTime() - 60_000).toISOString(), localDate: '2026-06-15' }),
      ]);
      const start = Date.now();
      let ingestEvent: { event: string; data: unknown } | undefined;
      for (;;) {
        const budgetEvents = events.filter((e) => e.event === 'budget');
        if (budgetEvents.length > countBefore) {
          ingestEvent = budgetEvents[budgetEvents.length - 1];
          break;
        }
        if (Date.now() - start > 5000) throw new Error('Timed out waiting for ingest budget event');
        await new Promise((resolve) => setTimeout(resolve, 20));
      }
      const ingestData = ingestEvent!.data as LiveBudgetEvent;
      expect(ingestData.status.day.spent_tokens).toBe(1600);
      expect(ingestData.status.day.level).toBe('exceeded');
      expect(JSON.stringify(ingestData)).not.toContain('hooks.example.test');
    } finally {
      controller.abort();
      await pump;
    }
  });
});
