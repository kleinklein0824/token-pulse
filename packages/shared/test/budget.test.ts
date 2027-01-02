import { describe, expect, it } from 'vitest';
import {
  BudgetConfigSchema,
  BudgetStatusResponseSchema,
  BudgetTestRequestSchema,
  BudgetWebhookConfigSchema,
  parseBudgetConfig,
  parseBudgetStatusResponse,
} from '../src/index.js';

const validWebhook = {
  id: 'hook-1',
  name: 'Ops Feishu',
  kind: 'feishu',
  url: 'https://open.feishu.cn/open-apis/bot/v2/hook/abc',
  enabled: true,
  cooldown_minutes: 60,
  chat_id: null,
  secret: null,
};

describe('budget config schema', () => {
  it('fills defaults and normalizes omitted optional limits', () => {
    const parsed = parseBudgetConfig({});
    expect(parsed).toEqual({
      daily_cost_limit_usd: null,
      monthly_cost_limit_usd: null,
      daily_token_limit: null,
      monthly_token_limit: null,
      warn_threshold_pct: 80,
      critical_threshold_pct: 100,
      spike_multiplier: null,
      webhooks: [],
    });
  });

  it('accepts a full config with all webhook kinds and trims text fields', () => {
    const parsed = parseBudgetConfig({
      daily_cost_limit_usd: 5,
      monthly_cost_limit_usd: 80,
      daily_token_limit: 2_000_000,
      monthly_token_limit: 50_000_000,
      warn_threshold_pct: 70,
      critical_threshold_pct: 95,
      spike_multiplier: 2.5,
      webhooks: [
        { ...validWebhook, name: '  Ops  ' },
        { ...validWebhook, id: 'hook-2', kind: 'dingtalk', url: 'https://oapi.dingtalk.com/robot/send?access_token=x' },
        { ...validWebhook, id: 'hook-3', kind: 'telegram', url: 'https://api.telegram.org/bot123/sendMessage', chat_id: '42' },
        { ...validWebhook, id: 'hook-4', kind: 'bark', url: 'https://api.day.app/key' },
        { ...validWebhook, id: 'hook-5', kind: 'generic', url: 'http://127.0.0.1:9000/hook' },
      ],
    });
    expect(parsed.webhooks).toHaveLength(5);
    expect(parsed.webhooks[0].name).toBe('Ops');
    expect(parsed.webhooks[2].chat_id).toBe('42');
    expect(parsed.spike_multiplier).toBe(2.5);
  });

  it('rejects unknown keys and invalid thresholds', () => {
    expect(BudgetConfigSchema.safeParse({ daily_cost_limit_usd: 5, extra: true }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ warn_threshold_pct: 90, critical_threshold_pct: 80 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ daily_cost_limit_usd: 0 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ daily_cost_limit_usd: -1 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ daily_token_limit: 1.5 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ monthly_cost_limit_usd: 1e12 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ spike_multiplier: 0.5 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ warn_threshold_pct: 0 }).success).toBe(false);
    expect(BudgetConfigSchema.safeParse({ critical_threshold_pct: 101 }).success).toBe(false);
  });

  it('rejects duplicate webhook ids, bad urls and incomplete telegram config', () => {
    expect(BudgetConfigSchema.safeParse({ webhooks: [validWebhook, validWebhook] }).success).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, url: 'ftp://example.com/x' }).success).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, url: 'not a url' }).success).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, id: 'bad id!' }).success).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, cooldown_minutes: 0 }).success).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, cooldown_minutes: 1441 }).success).toBe(false);
    expect(
      BudgetWebhookConfigSchema.safeParse({ ...validWebhook, kind: 'telegram', chat_id: null }).success,
    ).toBe(false);
    expect(BudgetWebhookConfigSchema.safeParse({ ...validWebhook, kind: 'telegram', chat_id: '42' }).success).toBe(true);
  });

  it('defaults webhook flags when omitted', () => {
    const parsed = BudgetWebhookConfigSchema.parse({ id: 'h', name: 'n', kind: 'generic', url: 'https://example.com/hook' });
    expect(parsed).toEqual({
      id: 'h',
      name: 'n',
      kind: 'generic',
      url: 'https://example.com/hook',
      enabled: true,
      cooldown_minutes: 60,
      chat_id: null,
      secret: null,
    });
  });
});

describe('budget status and test request schemas', () => {
  const period = {
    period: 'day' as const,
    spent_tokens: 100,
    spent_usd: 0.5,
    token_limit: 1000,
    cost_limit_usd: 10,
    token_used_pct: 10,
    cost_used_pct: 5,
    used_pct: 10,
    level: 'ok' as const,
    projected_tokens: 200,
    projected_usd: 1,
  };
  const status = {
    configured: true,
    has_limits: true,
    generated_at: '2026-06-15T10:00:00.000Z',
    tz_offset_minutes: 0,
    day: period,
    month: { ...period, period: 'month' as const },
    burn_rate: {
      window_15m_tokens: 100,
      window_15m_usd: 0.1,
      window_15m_tokens_per_min: 6.67,
      window_15m_usd_per_hour: 0.4,
      window_60m_tokens: 400,
      window_60m_usd: 0.4,
      window_60m_tokens_per_min: 6.67,
      window_60m_usd_per_hour: 0.4,
    },
    spike: {
      enabled: false,
      multiplier: null,
      active: false,
      current_tokens_per_min: 6.67,
      baseline_tokens_per_min: null,
      ratio: null,
    },
  };

  it('parses a strict status response and rejects extra fields', () => {
    const parsed = parseBudgetStatusResponse(status);
    expect(parsed.day.level).toBe('ok');
    expect(parsed.burn_rate.window_15m_usd_per_hour).toBe(0.4);
    expect(BudgetStatusResponseSchema.safeParse({ ...status, webhooks: [] }).success).toBe(false);
    expect(BudgetStatusResponseSchema.safeParse({ ...status, day: { ...period, level: 'danger' } }).success).toBe(false);
    expect(BudgetStatusResponseSchema.safeParse({ ...status, tz_offset_minutes: 900 }).success).toBe(false);
  });

  it('requires exactly one of webhook_id or webhook in a test request', () => {
    expect(BudgetTestRequestSchema.safeParse({ webhook_id: 'hook-1' }).success).toBe(true);
    expect(BudgetTestRequestSchema.safeParse({ webhook: validWebhook }).success).toBe(true);
    expect(BudgetTestRequestSchema.safeParse({}).success).toBe(false);
    expect(BudgetTestRequestSchema.safeParse({ webhook_id: 'hook-1', webhook: validWebhook }).success).toBe(false);
    expect(BudgetTestRequestSchema.safeParse({ webhook_id: 'hook-1', extra: 1 }).success).toBe(false);
  });
});
