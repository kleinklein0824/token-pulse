import { z } from 'zod';

/** Supported webhook delivery formats. */
export const BUDGET_WEBHOOK_KINDS = ['generic', 'feishu', 'dingtalk', 'telegram', 'bark'] as const;
export type BudgetWebhookKind = (typeof BUDGET_WEBHOOK_KINDS)[number];

export const BUDGET_LEVELS = ['ok', 'warning', 'exceeded'] as const;
export type BudgetLevel = (typeof BUDGET_LEVELS)[number];

export const BUDGET_ALERT_TYPES = ['budget', 'spike'] as const;
export type BudgetAlertType = (typeof BUDGET_ALERT_TYPES)[number];

export const BUDGET_ALERT_LEVELS = ['warning', 'exceeded', 'critical'] as const;
export type BudgetAlertLevel = (typeof BUDGET_ALERT_LEVELS)[number];

/** One configured notification channel. Secrets/URLs are admin-only and never returned by the read status API. */
export interface BudgetWebhookConfig {
  id: string;
  name: string;
  kind: BudgetWebhookKind;
  /** HTTP(S) endpoint: generic POST target, Feishu/DingTalk bot webhook, Telegram sendMessage URL, or Bark endpoint. */
  url: string;
  enabled: boolean;
  /** Per-webhook dedupe window; an identical alert is not re-sent within this many minutes. */
  cooldown_minutes: number;
  /** Telegram chat id (required for kind=telegram). */
  chat_id: string | null;
  /** Optional signing secret for DingTalk/Feishu custom bots. */
  secret: string | null;
}

export interface BudgetConfig {
  daily_cost_limit_usd: number | null;
  monthly_cost_limit_usd: number | null;
  daily_token_limit: number | null;
  monthly_token_limit: number | null;
  /** Percentage of a limit at which a warning alert is raised (default 80). */
  warn_threshold_pct: number;
  /** Percentage of a limit at which the budget counts as exceeded (default 100). */
  critical_threshold_pct: number;
  /** Trigger a spike alert when the last-15-minute rate exceeds this multiple of the previous-7-day same-window average. Null disables spike detection. */
  spike_multiplier: number | null;
  webhooks: BudgetWebhookConfig[];
}

export interface BudgetPeriodStatus {
  period: 'day' | 'month';
  spent_tokens: number;
  spent_usd: number;
  token_limit: number | null;
  cost_limit_usd: number | null;
  /** Raw percentage (may exceed 100); null when no limit of that kind is configured. */
  token_used_pct: number | null;
  cost_used_pct: number | null;
  /** Highest configured percentage across token/cost limits; null when the period has no limits. */
  used_pct: number | null;
  level: BudgetLevel;
  /** Spent + current 15-minute burn rate extrapolated to the end of the local period. */
  projected_tokens: number;
  projected_usd: number;
}

export interface BurnRateStatus {
  window_15m_tokens: number;
  window_15m_usd: number;
  window_15m_tokens_per_min: number;
  window_15m_usd_per_hour: number;
  window_60m_tokens: number;
  window_60m_usd: number;
  window_60m_tokens_per_min: number;
  window_60m_usd_per_hour: number;
}

export interface BudgetSpikeStatus {
  enabled: boolean;
  multiplier: number | null;
  active: boolean;
  current_tokens_per_min: number;
  /** Mean tokens-per-minute of the same local 15-minute window over the previous 7 days; null when disabled or no history. */
  baseline_tokens_per_min: number | null;
  ratio: number | null;
}

/** Read-only budget status (GET /api/v1/budget/status). Never contains webhook URLs or secrets. */
export interface BudgetStatusResponse {
  /** True when any limit, spike detector or webhook is configured. */
  configured: boolean;
  /** True when at least one of the four daily/monthly limits is set. */
  has_limits: boolean;
  generated_at: string;
  tz_offset_minutes: number;
  day: BudgetPeriodStatus;
  month: BudgetPeriodStatus;
  burn_rate: BurnRateStatus;
  spike: BudgetSpikeStatus;
}

/** Sanitized alert delivery history row (no URLs, tokens or secrets). */
export interface BudgetAlertRecord {
  id: number;
  webhook_id: string;
  alert_key: string;
  level: string;
  sent_at: string;
  ok: boolean;
  detail: string | null;
}

/** GET/PUT /api/v1/admin/budget response. */
export interface BudgetAdminResponse {
  config: BudgetConfig;
  updated_at: string | null;
  alerts: BudgetAlertRecord[];
}

export interface BudgetTestRequest {
  /** Test a saved webhook by id, or an unsaved draft by value. Exactly one must be provided. */
  webhook_id?: string;
  webhook?: BudgetWebhookConfig;
}

export interface BudgetTestResponse {
  ok: boolean;
  kind: BudgetWebhookKind;
  status_code: number | null;
  duration_ms: number;
  error: string | null;
}

/** Aggregated alert payload delivered to generic webhooks; other channels receive a formatted summary message. */
export interface BudgetAlertPayload {
  source: 'token-pulse';
  type: 'budget_alert';
  alert: BudgetAlertType;
  level: BudgetAlertLevel;
  title: string;
  message: string;
  at: string;
  window: {
    period: 'day' | 'month' | '15m';
    from: string;
    to: string;
  };
  usage: {
    tokens: number;
    estimated_cost_usd: number;
    event_count: number;
  };
  threshold: {
    warn_pct: number;
    critical_pct: number;
    used_pct: number | null;
    limit_tokens: number | null;
    limit_cost_usd: number | null;
    spike_multiplier: number | null;
  };
  burn_rate: {
    tokens_per_min: number;
    usd_per_hour: number;
  };
  top_harnesses: Array<{ harness_id: string; tokens: number; estimated_cost_usd: number }>;
  top_models: Array<{ canonical_model: string; tokens: number; estimated_cost_usd: number }>;
}

const WEBHOOK_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;

export function isHttpUrl(value: string): boolean {
  try {
    const parsed = new URL(value);
    return (parsed.protocol === 'http:' || parsed.protocol === 'https:') && parsed.hostname.length > 0;
  } catch {
    return false;
  }
}

export const BudgetWebhookConfigSchema = z
  .object({
    id: z.string().regex(WEBHOOK_ID_RE, 'must be 1-64 chars of [A-Za-z0-9_-]'),
    name: z.string().trim().min(1).max(80),
    kind: z.enum(BUDGET_WEBHOOK_KINDS),
    url: z
      .string()
      .trim()
      .min(1)
      .max(2048)
      .refine(isHttpUrl, 'must be an http(s) URL'),
    enabled: z.boolean().default(true),
    cooldown_minutes: z.number().int().min(1).max(1440).default(60),
    chat_id: z.string().trim().max(64).nullable().default(null),
    secret: z.string().max(256).nullable().default(null),
  })
  .strict()
  .superRefine((value, ctx) => {
    if (value.kind === 'telegram' && (value.chat_id === null || value.chat_id.length === 0)) {
      ctx.addIssue({
        code: 'custom',
        path: ['chat_id'],
        message: 'chat_id is required for telegram webhooks',
      });
    }
  });

export const BudgetConfigSchema = z
  .object({
    daily_cost_limit_usd: z.number().finite().positive().max(1e9).nullable().default(null),
    monthly_cost_limit_usd: z.number().finite().positive().max(1e9).nullable().default(null),
    daily_token_limit: z.number().int().positive().max(1e15).nullable().default(null),
    monthly_token_limit: z.number().int().positive().max(1e15).nullable().default(null),
    warn_threshold_pct: z.number().finite().min(1).max(100).default(80),
    critical_threshold_pct: z.number().finite().min(1).max(100).default(100),
    spike_multiplier: z.number().finite().min(1).max(1000).nullable().default(null),
    webhooks: z.array(BudgetWebhookConfigSchema).max(20).default([]),
  })
  .strict()
  .superRefine((value, ctx) => {
    if (value.critical_threshold_pct < value.warn_threshold_pct) {
      ctx.addIssue({
        code: 'custom',
        path: ['critical_threshold_pct'],
        message: 'critical_threshold_pct must be greater than or equal to warn_threshold_pct',
      });
    }
    const seen = new Set<string>();
    value.webhooks.forEach((webhook, index) => {
      if (seen.has(webhook.id)) {
        ctx.addIssue({
          code: 'custom',
          path: ['webhooks', index, 'id'],
          message: 'duplicate webhook id',
        });
      }
      seen.add(webhook.id);
    });
  });

export const BudgetLevelSchema = z.enum(BUDGET_LEVELS);

export const BudgetPeriodStatusSchema = z
  .object({
    period: z.enum(['day', 'month']),
    spent_tokens: z.number().min(0),
    spent_usd: z.number().min(0),
    token_limit: z.number().positive().nullable(),
    cost_limit_usd: z.number().positive().nullable(),
    token_used_pct: z.number().min(0).nullable(),
    cost_used_pct: z.number().min(0).nullable(),
    used_pct: z.number().min(0).nullable(),
    level: BudgetLevelSchema,
    projected_tokens: z.number().min(0),
    projected_usd: z.number().min(0),
  })
  .strict();

export const BurnRateStatusSchema = z
  .object({
    window_15m_tokens: z.number().min(0),
    window_15m_usd: z.number().min(0),
    window_15m_tokens_per_min: z.number().min(0),
    window_15m_usd_per_hour: z.number().min(0),
    window_60m_tokens: z.number().min(0),
    window_60m_usd: z.number().min(0),
    window_60m_tokens_per_min: z.number().min(0),
    window_60m_usd_per_hour: z.number().min(0),
  })
  .strict();

export const BudgetSpikeStatusSchema = z
  .object({
    enabled: z.boolean(),
    multiplier: z.number().min(1).nullable(),
    active: z.boolean(),
    current_tokens_per_min: z.number().min(0),
    baseline_tokens_per_min: z.number().min(0).nullable(),
    ratio: z.number().min(0).nullable(),
  })
  .strict();

export const BudgetStatusResponseSchema = z
  .object({
    configured: z.boolean(),
    has_limits: z.boolean(),
    generated_at: z.string().min(1),
    tz_offset_minutes: z.number().int().min(-720).max(840),
    day: BudgetPeriodStatusSchema,
    month: BudgetPeriodStatusSchema,
    burn_rate: BurnRateStatusSchema,
    spike: BudgetSpikeStatusSchema,
  })
  .strict();

export const BudgetAlertRecordSchema = z
  .object({
    id: z.number().int().min(0),
    webhook_id: z.string().min(1),
    alert_key: z.string().min(1),
    level: z.string().min(1),
    sent_at: z.string().min(1),
    ok: z.boolean(),
    detail: z.string().nullable(),
  })
  .strict();

export const BudgetAdminResponseSchema = z
  .object({
    config: BudgetConfigSchema,
    updated_at: z.string().nullable(),
    alerts: z.array(BudgetAlertRecordSchema),
  })
  .strict();

export const BudgetTestRequestSchema = z
  .object({
    webhook_id: z.string().regex(WEBHOOK_ID_RE).optional(),
    webhook: BudgetWebhookConfigSchema.optional(),
  })
  .strict()
  .superRefine((value, ctx) => {
    const provided = (value.webhook_id === undefined ? 0 : 1) + (value.webhook === undefined ? 0 : 1);
    if (provided !== 1) {
      ctx.addIssue({
        code: 'custom',
        path: ['webhook_id'],
        message: 'provide exactly one of webhook_id or webhook',
      });
    }
  });

export const BudgetTestResponseSchema = z
  .object({
    ok: z.boolean(),
    kind: z.enum(BUDGET_WEBHOOK_KINDS),
    status_code: z.number().int().nullable(),
    duration_ms: z.number().min(0),
    error: z.string().nullable(),
  })
  .strict();

export function parseBudgetConfig(input: unknown): BudgetConfig {
  return BudgetConfigSchema.parse(input) as BudgetConfig;
}

export function parseBudgetWebhookConfig(input: unknown): BudgetWebhookConfig {
  return BudgetWebhookConfigSchema.parse(input) as BudgetWebhookConfig;
}

export function parseBudgetStatusResponse(input: unknown): BudgetStatusResponse {
  return BudgetStatusResponseSchema.parse(input) as BudgetStatusResponse;
}

export function parseBudgetAdminResponse(input: unknown): BudgetAdminResponse {
  return BudgetAdminResponseSchema.parse(input) as BudgetAdminResponse;
}

export function parseBudgetTestRequest(input: unknown): BudgetTestRequest {
  return BudgetTestRequestSchema.parse(input) as BudgetTestRequest;
}

export function parseBudgetTestResponse(input: unknown): BudgetTestResponse {
  return BudgetTestResponseSchema.parse(input) as BudgetTestResponse;
}
