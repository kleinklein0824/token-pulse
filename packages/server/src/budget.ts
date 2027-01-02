import { createHmac } from 'node:crypto';
import type Database from 'better-sqlite3';
import {
  BudgetConfigSchema,
  type BudgetAdminResponse,
  type BudgetAlertPayload,
  type BudgetAlertRecord,
  type BudgetConfig,
  type BudgetLevel,
  type BudgetPeriodStatus,
  type BudgetSpikeStatus,
  type BudgetStatusResponse,
  type BudgetTestResponse,
  type BudgetWebhookConfig,
  type BurnRateStatus,
  type LiveBudgetEvent,
} from '@token-pulse/shared';
import { aggregateForWhere, round6 } from './aggregates.js';
import { loadCatalog } from './catalog.js';
import type { ServerConfig } from './config.js';
import { ApiError } from './errors.js';
import type { SseHub } from './sse.js';
import { DAY_MS, formatDateUTC, localDateBoundsUtc } from './time.js';

const WINDOW_15M_MS = 15 * 60_000;
const WINDOW_60M_MS = 60 * 60_000;
const WEBHOOK_TIMEOUT_MS = 5_000;
const MAX_ALERT_HISTORY = 500;

export function defaultBudgetConfig(): BudgetConfig {
  return {
    daily_cost_limit_usd: null,
    monthly_cost_limit_usd: null,
    daily_token_limit: null,
    monthly_token_limit: null,
    warn_threshold_pct: 80,
    critical_threshold_pct: 100,
    spike_multiplier: null,
    webhooks: [],
  };
}

function round4(value: number): number {
  return Math.round((value + Number.EPSILON) * 10_000) / 10_000;
}

function formatPct(value: number): string {
  return `${value.toFixed(1)}%`;
}

function formatUsd(value: number): string {
  return `$${value.toFixed(4)}`;
}

export interface BudgetServiceDeps {
  sqlite: Database.Database;
  config: ServerConfig;
  hub: SseHub;
  now: () => Date;
  /** Injectable fetch for webhook delivery (tests). */
  fetchImpl?: typeof fetch;
}

interface StoredWebhookResult {
  ok: boolean;
  status_code: number | null;
  error: string | null;
  duration_ms: number;
}

interface AlertWindowBounds {
  today: string;
  dayBounds: { fromUtc: string; toUtcExclusive: string };
  monthBounds: { fromUtc: string; toUtcExclusive: string };
}

/**
 * Budget guard engine: persists the single budget config row, computes spend,
 * burn-rate and spike status, dispatches webhook alerts with per-channel
 * cooldowns and broadcasts sanitized budget status over SSE.
 */
export class BudgetService {
  private readonly sqlite: Database.Database;
  private readonly config: ServerConfig;
  private readonly hub: SseHub;
  private readonly now: () => Date;
  private readonly fetchImpl: typeof fetch;
  private readonly inflight = new Set<Promise<void>>();

  constructor(deps: BudgetServiceDeps) {
    this.sqlite = deps.sqlite;
    this.config = deps.config;
    this.hub = deps.hub;
    this.now = deps.now;
    this.fetchImpl = deps.fetchImpl ?? ((input, init) => fetch(input, init));
  }

  getConfig(): { config: BudgetConfig; updatedAt: string | null } {
    const row = this.sqlite
      .prepare('SELECT config_json, updated_at FROM budget_config WHERE id = 1')
      .get() as { config_json: string; updated_at: string } | undefined;
    if (!row) return { config: defaultBudgetConfig(), updatedAt: null };
    try {
      return { config: BudgetConfigSchema.parse(JSON.parse(row.config_json)) as BudgetConfig, updatedAt: row.updated_at };
    } catch {
      return { config: defaultBudgetConfig(), updatedAt: row.updated_at };
    }
  }

  saveConfig(input: BudgetConfig): BudgetAdminResponse {
    const normalized: BudgetConfig = {
      ...input,
      webhooks: input.webhooks.map((webhook) => ({
        ...webhook,
        chat_id: webhook.chat_id !== null && webhook.chat_id.length > 0 ? webhook.chat_id : null,
        secret: webhook.secret !== null && webhook.secret.length > 0 ? webhook.secret : null,
      })),
    };
    const nowIso = this.now().toISOString();
    this.sqlite
      .prepare(
        'INSERT INTO budget_config (id, config_json, updated_at) VALUES (1, ?, ?) ON CONFLICT(id) DO UPDATE SET config_json = excluded.config_json, updated_at = excluded.updated_at',
      )
      .run(JSON.stringify(normalized), nowIso);
    return { config: normalized, updated_at: nowIso, alerts: this.listAlerts() };
  }

  listAlerts(limit = 50): BudgetAlertRecord[] {
    const rows = this.sqlite
      .prepare('SELECT id, webhook_id, alert_key, level, sent_at, ok, detail FROM budget_alert_log ORDER BY id DESC LIMIT ?')
      .all(limit) as Array<{
      id: number;
      webhook_id: string;
      alert_key: string;
      level: string;
      sent_at: string;
      ok: number;
      detail: string | null;
    }>;
    return rows.map((row) => ({
      id: row.id,
      webhook_id: row.webhook_id,
      alert_key: row.alert_key,
      level: row.level,
      sent_at: row.sent_at,
      ok: row.ok === 1,
      detail: row.detail,
    }));
  }

  getAdminResponse(): BudgetAdminResponse {
    const { config, updatedAt } = this.getConfig();
    return { config, updated_at: updatedAt, alerts: this.listAlerts() };
  }

  private localPeriods(now: Date, tzOffsetMinutes: number): AlertWindowBounds {
    const shifted = new Date(now.getTime() + tzOffsetMinutes * 60_000);
    const today = formatDateUTC(shifted);
    const year = shifted.getUTCFullYear();
    const month = shifted.getUTCMonth();
    const monthStart = `${String(year).padStart(4, '0')}-${String(month + 1).padStart(2, '0')}-01`;
    const monthEnd = formatDateUTC(new Date(Date.UTC(year, month + 1, 1) - DAY_MS));
    return {
      today,
      dayBounds: localDateBoundsUtc(today, today, tzOffsetMinutes),
      monthBounds: localDateBoundsUtc(monthStart, monthEnd, tzOffsetMinutes),
    };
  }

  private windowAggregate(catalog: ReturnType<typeof loadCatalog>, fromIso: string, toIso: string, halfOpen: boolean) {
    return aggregateForWhere(
      this.sqlite,
      catalog,
      halfOpen ? 'timestamp_utc >= ? AND timestamp_utc < ?' : 'timestamp_utc >= ? AND timestamp_utc <= ?',
      [fromIso, toIso],
    );
  }

  computeStatus(now: Date, tzOffsetMinutes: number, configOverride?: BudgetConfig): BudgetStatusResponse {
    const config = configOverride ?? this.getConfig().config;
    const catalog = loadCatalog(this.sqlite);
    const nowMs = now.getTime();
    const nowIso = now.toISOString();
    const local = this.localPeriods(now, tzOffsetMinutes);
    const agg15 = this.windowAggregate(catalog, new Date(nowMs - WINDOW_15M_MS).toISOString(), nowIso, false);
    const agg60 = this.windowAggregate(catalog, new Date(nowMs - WINDOW_60M_MS).toISOString(), nowIso, false);
    const tokensPerMinRaw = agg15.total_tokens / 15;
    const usdPerHourRaw = agg15.estimated_cost_usd * 4;
    const burnRate: BurnRateStatus = {
      window_15m_tokens: agg15.total_tokens,
      window_15m_usd: round6(agg15.estimated_cost_usd),
      window_15m_tokens_per_min: round6(tokensPerMinRaw),
      window_15m_usd_per_hour: round6(usdPerHourRaw),
      window_60m_tokens: agg60.total_tokens,
      window_60m_usd: round6(agg60.estimated_cost_usd),
      window_60m_tokens_per_min: round6(agg60.total_tokens / 60),
      window_60m_usd_per_hour: round6(agg60.estimated_cost_usd),
    };
    const dayAgg = this.windowAggregate(catalog, local.dayBounds.fromUtc, local.dayBounds.toUtcExclusive, true);
    const monthAgg = this.windowAggregate(catalog, local.monthBounds.fromUtc, local.monthBounds.toUtcExclusive, true);
    const dayRemainingMinutes = Math.max(0, (Date.parse(local.dayBounds.toUtcExclusive) - nowMs) / 60_000);
    const monthRemainingMinutes = Math.max(0, (Date.parse(local.monthBounds.toUtcExclusive) - nowMs) / 60_000);
    const day = this.periodStatus(
      'day',
      dayAgg,
      config.daily_token_limit,
      config.daily_cost_limit_usd,
      config,
      dayRemainingMinutes,
      tokensPerMinRaw,
      usdPerHourRaw,
    );
    const month = this.periodStatus(
      'month',
      monthAgg,
      config.monthly_token_limit,
      config.monthly_cost_limit_usd,
      config,
      monthRemainingMinutes,
      tokensPerMinRaw,
      usdPerHourRaw,
    );
    const hasLimits =
      config.daily_cost_limit_usd !== null ||
      config.monthly_cost_limit_usd !== null ||
      config.daily_token_limit !== null ||
      config.monthly_token_limit !== null;
    const configured = hasLimits || config.spike_multiplier !== null || config.webhooks.length > 0;
    let spike: BudgetSpikeStatus;
    if (config.spike_multiplier === null) {
      spike = {
        enabled: false,
        multiplier: null,
        active: false,
        current_tokens_per_min: round6(tokensPerMinRaw),
        baseline_tokens_per_min: null,
        ratio: null,
      };
    } else {
      let baselineTokens = 0;
      for (let daysAgo = 1; daysAgo <= 7; daysAgo += 1) {
        const end = nowMs - daysAgo * DAY_MS;
        const agg = this.windowAggregate(
          catalog,
          new Date(end - WINDOW_15M_MS).toISOString(),
          new Date(end).toISOString(),
          false,
        );
        baselineTokens += agg.total_tokens;
      }
      const baselineRaw = baselineTokens / (7 * 15);
      const ratioRaw = baselineRaw > 0 ? tokensPerMinRaw / baselineRaw : null;
      const active = baselineRaw > 0 && tokensPerMinRaw > baselineRaw * config.spike_multiplier;
      spike = {
        enabled: true,
        multiplier: config.spike_multiplier,
        active,
        current_tokens_per_min: round6(tokensPerMinRaw),
        baseline_tokens_per_min: round6(baselineRaw),
        ratio: ratioRaw !== null ? round4(ratioRaw) : null,
      };
    }
    return {
      configured,
      has_limits: hasLimits,
      generated_at: nowIso,
      tz_offset_minutes: tzOffsetMinutes,
      day,
      month,
      burn_rate: burnRate,
      spike,
    };
  }

  private periodStatus(
    period: 'day' | 'month',
    agg: ReturnType<typeof aggregateForWhere>,
    tokenLimit: number | null,
    costLimit: number | null,
    config: BudgetConfig,
    remainingMinutes: number,
    tokensPerMinRaw: number,
    usdPerHourRaw: number,
  ): BudgetPeriodStatus {
    const spentTokens = agg.total_tokens;
    const spentUsdRaw = agg.estimated_cost_usd;
    const tokenPctRaw = tokenLimit !== null && tokenLimit > 0 ? (spentTokens / tokenLimit) * 100 : null;
    const costPctRaw = costLimit !== null && costLimit > 0 ? (spentUsdRaw / costLimit) * 100 : null;
    const candidates = [tokenPctRaw, costPctRaw].filter((value): value is number => value !== null);
    const maxRaw = candidates.length > 0 ? Math.max(...candidates) : null;
    let level: BudgetLevel = 'ok';
    if (maxRaw !== null) {
      if (maxRaw >= config.critical_threshold_pct) level = 'exceeded';
      else if (maxRaw >= config.warn_threshold_pct) level = 'warning';
    }
    return {
      period,
      spent_tokens: spentTokens,
      spent_usd: round6(spentUsdRaw),
      token_limit: tokenLimit,
      cost_limit_usd: costLimit,
      token_used_pct: tokenPctRaw !== null ? round4(tokenPctRaw) : null,
      cost_used_pct: costPctRaw !== null ? round4(costPctRaw) : null,
      used_pct: maxRaw !== null ? round4(maxRaw) : null,
      level,
      projected_tokens: Math.round(spentTokens + remainingMinutes * tokensPerMinRaw),
      projected_usd: round6(spentUsdRaw + (remainingMinutes / 60) * usdPerHourRaw),
    };
  }

  /** Broadcast the sanitized status to every SSE subscriber, respecting their timezone offset. */
  broadcastStatus(now: Date): void {
    this.hub.broadcastWith<LiveBudgetEvent>('budget', (conn) => ({
      type: 'budget',
      at: now.toISOString(),
      status: this.computeStatus(now, conn.tzOffsetMinutes),
    }));
  }

  /** Evaluate budgets/spikes after an ingest that changed rows, dispatch due alerts and broadcast status. */
  evaluateAfterIngest(now: Date): void {
    const { config } = this.getConfig();
    const tz = -now.getTimezoneOffset();
    const status = this.computeStatus(now, tz, config);
    const enabled = config.webhooks.filter((webhook) => webhook.enabled);
    if (enabled.length > 0) {
      const alerts = this.buildAlerts(now, tz, config, status);
      for (const alert of alerts) {
        this.dispatchAlert(now, alert, enabled);
      }
    }
    this.broadcastStatus(now);
  }

  private topBreakdown(fromIso: string, toIso: string, halfOpen: boolean) {
    const clause = halfOpen ? 'timestamp_utc >= ? AND timestamp_utc < ?' : 'timestamp_utc >= ? AND timestamp_utc <= ?';
    const harnesses = this.sqlite
      .prepare(
        `SELECT harness_id AS name, SUM(total_tokens) AS tokens, SUM(estimated_cost_usd) AS usd FROM usage_events WHERE ${clause} GROUP BY harness_id ORDER BY tokens DESC, name ASC LIMIT 5`,
      )
      .all(fromIso, toIso) as Array<{ name: string; tokens: number; usd: number }>;
    const models = this.sqlite
      .prepare(
        `SELECT canonical_model AS name, SUM(total_tokens) AS tokens, SUM(estimated_cost_usd) AS usd FROM usage_events WHERE ${clause} GROUP BY canonical_model ORDER BY tokens DESC, name ASC LIMIT 5`,
      )
      .all(fromIso, toIso) as Array<{ name: string; tokens: number; usd: number }>;
    return {
      harnesses: harnesses.map((row) => ({
        harness_id: row.name,
        tokens: Number(row.tokens),
        estimated_cost_usd: round6(Number(row.usd)),
      })),
      models: models.map((row) => ({
        canonical_model: row.name,
        tokens: Number(row.tokens),
        estimated_cost_usd: round6(Number(row.usd)),
      })),
    };
  }

  private buildAlerts(now: Date, tz: number, config: BudgetConfig, status: BudgetStatusResponse): BudgetAlertPayload[] {
    const alerts: BudgetAlertPayload[] = [];
    const catalog = loadCatalog(this.sqlite);
    const local = this.localPeriods(now, tz);
    const nowIso = now.toISOString();
    const periods: Array<{ period: 'day' | 'month'; label: string; bounds: { fromUtc: string; toUtcExclusive: string } }> = [
      { period: 'day', label: '今日', bounds: local.dayBounds },
      { period: 'month', label: '本月', bounds: local.monthBounds },
    ];
    for (const item of periods) {
      const ps = status[item.period];
      if (ps.level === 'ok' || ps.used_pct === null) continue;
      const agg = this.windowAggregate(catalog, item.bounds.fromUtc, item.bounds.toUtcExclusive, true);
      const top = this.topBreakdown(item.bounds.fromUtc, item.bounds.toUtcExclusive, true);
      const pctText = formatPct(ps.used_pct);
      const exceeded = ps.level === 'exceeded';
      const title = exceeded
        ? `TokenPulse 预算超支：${item.label}已用 ${pctText}`
        : `TokenPulse 预算预警：${item.label}已用 ${pctText}`;
      const limitParts: string[] = [];
      if (ps.cost_limit_usd !== null) limitParts.push(`限额 ${formatUsd(ps.cost_limit_usd)}`);
      if (ps.token_limit !== null) limitParts.push(`限额 ${ps.token_limit} tokens`);
      const harnessText = top.harnesses.map((h) => `${h.harness_id} (${h.tokens})`).join('、') || '—';
      const modelText = top.models.map((m) => `${m.canonical_model} (${m.tokens})`).join('、') || '—';
      const message = [
        title,
        `${item.label}已用 ${ps.spent_tokens} tokens · 估算花费 ${formatUsd(ps.spent_usd)}${limitParts.length > 0 ? ' / ' + limitParts.join(' · ') : ''}（${pctText}）`,
        `当前速率：${status.burn_rate.window_15m_tokens_per_min} tokens/min · ${formatUsd(status.burn_rate.window_15m_usd_per_hour)}/h`,
        `Top Harness：${harnessText}`,
        `Top Model：${modelText}`,
      ].join('\n');
      alerts.push({
        source: 'token-pulse',
        type: 'budget_alert',
        alert: 'budget',
        level: ps.level,
        title,
        message,
        at: nowIso,
        window: { period: item.period, from: item.bounds.fromUtc, to: item.bounds.toUtcExclusive },
        usage: { tokens: ps.spent_tokens, estimated_cost_usd: ps.spent_usd, event_count: agg.event_count },
        threshold: {
          warn_pct: config.warn_threshold_pct,
          critical_pct: config.critical_threshold_pct,
          used_pct: ps.used_pct,
          limit_tokens: ps.token_limit,
          limit_cost_usd: ps.cost_limit_usd,
          spike_multiplier: null,
        },
        burn_rate: {
          tokens_per_min: status.burn_rate.window_15m_tokens_per_min,
          usd_per_hour: status.burn_rate.window_15m_usd_per_hour,
        },
        top_harnesses: top.harnesses,
        top_models: top.models,
      });
    }
    if (status.spike.enabled && status.spike.active && config.spike_multiplier !== null) {
      const fromIso = new Date(now.getTime() - WINDOW_15M_MS).toISOString();
      const agg = this.windowAggregate(catalog, fromIso, nowIso, false);
      const top = this.topBreakdown(fromIso, nowIso, false);
      const ratioText = status.spike.ratio !== null ? `${status.spike.ratio}x` : '—';
      const title = `TokenPulse 用量突增预警：近 15 分钟速率达基线 ${ratioText}`;
      const harnessText = top.harnesses.map((h) => `${h.harness_id} (${h.tokens})`).join('、') || '—';
      const modelText = top.models.map((m) => `${m.canonical_model} (${m.tokens})`).join('、') || '—';
      const message = [
        title,
        `近 15 分钟已用 ${agg.total_tokens} tokens · 估算花费 ${formatUsd(round6(agg.estimated_cost_usd))}`,
        `当前速率 ${status.spike.current_tokens_per_min} tokens/min，基线 ${status.spike.baseline_tokens_per_min ?? 0} tokens/min（阈值 ${config.spike_multiplier}x）`,
        `Top Harness：${harnessText}`,
        `Top Model：${modelText}`,
      ].join('\n');
      alerts.push({
        source: 'token-pulse',
        type: 'budget_alert',
        alert: 'spike',
        level: 'critical',
        title,
        message,
        at: nowIso,
        window: { period: '15m', from: fromIso, to: nowIso },
        usage: { tokens: agg.total_tokens, estimated_cost_usd: round6(agg.estimated_cost_usd), event_count: agg.event_count },
        threshold: {
          warn_pct: config.warn_threshold_pct,
          critical_pct: config.critical_threshold_pct,
          used_pct: null,
          limit_tokens: null,
          limit_cost_usd: null,
          spike_multiplier: config.spike_multiplier,
        },
        burn_rate: {
          tokens_per_min: status.burn_rate.window_15m_tokens_per_min,
          usd_per_hour: status.burn_rate.window_15m_usd_per_hour,
        },
        top_harnesses: top.harnesses,
        top_models: top.models,
      });
    }
    return alerts;
  }

  private dispatchAlert(now: Date, alert: BudgetAlertPayload, webhooks: BudgetWebhookConfig[]): void {
    const alertKey = `${alert.alert}:${alert.window.period}:${alert.level}`;
    const lastStmt = this.sqlite.prepare(
      'SELECT sent_at FROM budget_alert_log WHERE webhook_id = ? AND alert_key = ? ORDER BY id DESC LIMIT 1',
    );
    const insertStmt = this.sqlite.prepare(
      'INSERT INTO budget_alert_log (webhook_id, alert_key, level, sent_at, ok, detail) VALUES (?, ?, ?, ?, 0, NULL)',
    );
    const updateStmt = this.sqlite.prepare('UPDATE budget_alert_log SET ok = ?, detail = ? WHERE id = ?');
    const nowMs = now.getTime();
    for (const webhook of webhooks) {
      const last = lastStmt.get(webhook.id, alertKey) as { sent_at: string } | undefined;
      if (last) {
        const lastMs = Date.parse(last.sent_at);
        if (!Number.isFinite(lastMs) || nowMs - lastMs < webhook.cooldown_minutes * 60_000) continue;
      }
      const inserted = insertStmt.run(webhook.id, alertKey, alert.level, now.toISOString());
      const rowId = Number(inserted.lastInsertRowid);
      const run = this.send(webhook, alert.title, alert.message, alert, alert.at)
        .then((result) => {
          const detail = result.error ?? (result.ok ? null : result.status_code !== null ? `HTTP ${result.status_code}` : null);
          try {
            updateStmt.run(result.ok ? 1 : 0, detail, rowId);
            this.pruneAlertHistory();
          } catch {
            // database may be closed during shutdown
          }
        })
        .catch(() => {
          // send() already captures failures; never leak an unhandled rejection
        });
      this.track(run);
    }
  }

  private pruneAlertHistory(): void {
    this.sqlite
      .prepare('DELETE FROM budget_alert_log WHERE id NOT IN (SELECT id FROM budget_alert_log ORDER BY id DESC LIMIT ?)')
      .run(MAX_ALERT_HISTORY);
  }

  private track(promise: Promise<void>): void {
    this.inflight.add(promise);
    void promise.then(
      () => {
        this.inflight.delete(promise);
      },
      () => {
        this.inflight.delete(promise);
      },
    );
  }

  /** Resolves once every in-flight webhook delivery has settled (used by tests and graceful shutdown). */
  async waitForIdle(): Promise<void> {
    while (this.inflight.size > 0) {
      await Promise.allSettled(Array.from(this.inflight));
    }
  }

  async testWebhook(webhook: BudgetWebhookConfig): Promise<BudgetTestResponse> {
    const at = this.now().toISOString();
    const title = 'TokenPulse 测试通知';
    const message = '这是一条来自 TokenPulse 的测试通知，用于验证 Webhook 配置可用。';
    const payload = { source: 'token-pulse', type: 'test', title, message, at };
    const result = await this.send(webhook, title, message, payload, at);
    return {
      ok: result.ok,
      kind: webhook.kind,
      status_code: result.status_code,
      duration_ms: result.duration_ms,
      error: result.error,
    };
  }

  private async send(
    webhook: BudgetWebhookConfig,
    title: string,
    message: string,
    payload: unknown,
    at: string,
  ): Promise<StoredWebhookResult> {
    const started = Date.now();
    let statusCode: number | null = null;
    try {
      const request = buildWebhookRequest(webhook, title, message, payload, at);
      const res = await this.fetchImpl(request.url, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'TokenPulse-Budget/1.0',
        },
        body: JSON.stringify(request.body),
        signal: AbortSignal.timeout(WEBHOOK_TIMEOUT_MS),
      });
      statusCode = res.status;
      const text = await res.text().catch(() => '');
      let ok = res.ok;
      let error: string | null = null;
      if (!res.ok) {
        error = `HTTP ${res.status}${text ? ': ' + text.slice(0, 180) : ''}`;
      } else if (text) {
        try {
          const parsed = JSON.parse(text) as Record<string, unknown>;
          const errcode = parsed.errcode ?? parsed.code;
          if (typeof errcode === 'number' && errcode !== 0 && errcode !== 200) {
            ok = false;
            error = `provider error ${errcode}${typeof parsed.errmsg === 'string' ? ': ' + parsed.errmsg.slice(0, 120) : ''}`;
          } else if (parsed.ok === false) {
            ok = false;
            error = typeof parsed.description === 'string' ? parsed.description.slice(0, 180) : 'provider rejected message';
          }
        } catch {
          // non-JSON 2xx response counts as success
        }
      }
      return { ok, status_code: statusCode, error, duration_ms: Date.now() - started };
    } catch (error) {
      const messageText = error instanceof Error ? `${error.name}: ${error.message}` : String(error);
      return { ok: false, status_code: statusCode, error: messageText.slice(0, 240), duration_ms: Date.now() - started };
    }
  }
}

function buildWebhookRequest(
  webhook: BudgetWebhookConfig,
  title: string,
  message: string,
  payload: unknown,
  at: string,
): { url: string; body: unknown } {
  const text = `${title}\n${message}`;
  switch (webhook.kind) {
    case 'generic':
      return { url: webhook.url, body: payload };
    case 'feishu': {
      const body: Record<string, unknown> = { msg_type: 'text', content: { text } };
      if (webhook.secret) {
        const timestamp = String(Math.floor(Date.parse(at) / 1000));
        const sign = createHmac('sha256', `${timestamp}\n${webhook.secret}`).update('').digest('base64');
        body.timestamp = timestamp;
        body.sign = sign;
      }
      return { url: webhook.url, body };
    }
    case 'dingtalk': {
      let url = webhook.url;
      if (webhook.secret) {
        const timestamp = String(Date.parse(at));
        const sign = createHmac('sha256', webhook.secret).update(`${timestamp}\n${webhook.secret}`).digest('base64');
        const parsed = new URL(webhook.url);
        parsed.searchParams.set('timestamp', timestamp);
        parsed.searchParams.set('sign', sign);
        url = parsed.toString();
      }
      return { url, body: { msgtype: 'text', text: { content: text } } };
    }
    case 'telegram':
      return {
        url: webhook.url,
        body: { chat_id: webhook.chat_id, text, disable_web_page_preview: true },
      };
    case 'bark':
      return { url: webhook.url, body: { title, body: message, group: 'TokenPulse' } };
  }
}

export function findWebhookById(config: BudgetConfig, webhookId: string): BudgetWebhookConfig {
  const webhook = config.webhooks.find((item) => item.id === webhookId);
  if (!webhook) {
    throw new ApiError(404, 'webhook_not_found', `Webhook ${webhookId} is not configured`);
  }
  return webhook;
}
