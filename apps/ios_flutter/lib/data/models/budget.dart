import 'json_utils.dart';

/// Supported webhook delivery formats (mirrors `BUDGET_WEBHOOK_KINDS`).
const List<String> budgetWebhookKinds = <String>['generic', 'feishu', 'dingtalk', 'telegram', 'bark'];

/// Alerting threshold level of a budget period.
enum BudgetLevel { ok, warning, exceeded }

BudgetLevel parseBudgetLevel(Object? value) {
  switch (value) {
    case 'warning':
      return BudgetLevel.warning;
    case 'exceeded':
      return BudgetLevel.exceeded;
    default:
      return BudgetLevel.ok;
  }
}

/// One configured notification channel. URLs/secrets are admin-only and never
/// come back from the read-only status API.
class BudgetWebhookConfig {
  const BudgetWebhookConfig({
    required this.id,
    required this.name,
    required this.kind,
    required this.url,
    this.enabled = true,
    this.cooldownMinutes = 60,
    this.chatId,
    this.secret,
  });

  final String id;
  final String name;
  final String kind;
  final String url;
  final bool enabled;
  final int cooldownMinutes;
  final String? chatId;
  final String? secret;

  factory BudgetWebhookConfig.fromJson(Map<String, dynamic> json) => BudgetWebhookConfig(
        id: asString(json['id']),
        name: asString(json['name']),
        kind: asString(json['kind'], 'generic'),
        url: asString(json['url']),
        enabled: asBool(json['enabled'], true),
        cooldownMinutes: asInt(json['cooldown_minutes'], 60),
        chatId: asStringOrNull(json['chat_id']),
        secret: asStringOrNull(json['secret']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'kind': kind,
        'url': url,
        'enabled': enabled,
        'cooldown_minutes': cooldownMinutes,
        'chat_id': chatId,
        'secret': secret,
      };

  BudgetWebhookConfig copyWith({
    String? id,
    String? name,
    String? kind,
    String? url,
    bool? enabled,
    int? cooldownMinutes,
    String? chatId,
    bool clearChatId = false,
    String? secret,
    bool clearSecret = false,
  }) =>
      BudgetWebhookConfig(
        id: id ?? this.id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        url: url ?? this.url,
        enabled: enabled ?? this.enabled,
        cooldownMinutes: cooldownMinutes ?? this.cooldownMinutes,
        chatId: clearChatId ? null : (chatId ?? this.chatId),
        secret: clearSecret ? null : (secret ?? this.secret),
      );
}

/// Budget thresholds and notification channels (`GET/PUT /admin/budget`).
class BudgetConfig {
  const BudgetConfig({
    this.dailyCostLimitUsd,
    this.monthlyCostLimitUsd,
    this.dailyTokenLimit,
    this.monthlyTokenLimit,
    this.warnThresholdPct = 80,
    this.criticalThresholdPct = 100,
    this.spikeMultiplier,
    this.webhooks = const <BudgetWebhookConfig>[],
  });

  final double? dailyCostLimitUsd;
  final double? monthlyCostLimitUsd;
  final int? dailyTokenLimit;
  final int? monthlyTokenLimit;
  final int warnThresholdPct;
  final int criticalThresholdPct;
  final double? spikeMultiplier;
  final List<BudgetWebhookConfig> webhooks;

  bool get hasLimits =>
      dailyCostLimitUsd != null || monthlyCostLimitUsd != null || dailyTokenLimit != null || monthlyTokenLimit != null;

  bool get hasAnyConfig => hasLimits || spikeMultiplier != null || webhooks.isNotEmpty;

  factory BudgetConfig.fromJson(Map<String, dynamic> json) => BudgetConfig(
        dailyCostLimitUsd: asDoubleOrNull(json['daily_cost_limit_usd']),
        monthlyCostLimitUsd: asDoubleOrNull(json['monthly_cost_limit_usd']),
        dailyTokenLimit: asIntOrNull(json['daily_token_limit']),
        monthlyTokenLimit: asIntOrNull(json['monthly_token_limit']),
        warnThresholdPct: asInt(json['warn_threshold_pct'], 80),
        criticalThresholdPct: asInt(json['critical_threshold_pct'], 100),
        spikeMultiplier: asDoubleOrNull(json['spike_multiplier']),
        webhooks: asList<BudgetWebhookConfig>(json['webhooks'], BudgetWebhookConfig.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'daily_cost_limit_usd': dailyCostLimitUsd,
        'monthly_cost_limit_usd': monthlyCostLimitUsd,
        'daily_token_limit': dailyTokenLimit,
        'monthly_token_limit': monthlyTokenLimit,
        'warn_threshold_pct': warnThresholdPct,
        'critical_threshold_pct': criticalThresholdPct,
        'spike_multiplier': spikeMultiplier,
        'webhooks': webhooks.map((webhook) => webhook.toJson()).toList(growable: false),
      };

  BudgetConfig copyWith({
    double? dailyCostLimitUsd,
    bool clearDailyCostLimit = false,
    double? monthlyCostLimitUsd,
    bool clearMonthlyCostLimit = false,
    int? dailyTokenLimit,
    bool clearDailyTokenLimit = false,
    int? monthlyTokenLimit,
    bool clearMonthlyTokenLimit = false,
    int? warnThresholdPct,
    int? criticalThresholdPct,
    double? spikeMultiplier,
    bool clearSpikeMultiplier = false,
    List<BudgetWebhookConfig>? webhooks,
  }) =>
      BudgetConfig(
        dailyCostLimitUsd: clearDailyCostLimit ? null : (dailyCostLimitUsd ?? this.dailyCostLimitUsd),
        monthlyCostLimitUsd: clearMonthlyCostLimit ? null : (monthlyCostLimitUsd ?? this.monthlyCostLimitUsd),
        dailyTokenLimit: clearDailyTokenLimit ? null : (dailyTokenLimit ?? this.dailyTokenLimit),
        monthlyTokenLimit: clearMonthlyTokenLimit ? null : (monthlyTokenLimit ?? this.monthlyTokenLimit),
        warnThresholdPct: warnThresholdPct ?? this.warnThresholdPct,
        criticalThresholdPct: criticalThresholdPct ?? this.criticalThresholdPct,
        spikeMultiplier: clearSpikeMultiplier ? null : (spikeMultiplier ?? this.spikeMultiplier),
        webhooks: webhooks ?? this.webhooks,
      );
}

/// Spend progress of the current local day or month.
class BudgetPeriodStatus {
  const BudgetPeriodStatus({
    this.period = 'day',
    this.spentTokens = 0,
    this.spentUsd = 0,
    this.tokenLimit,
    this.costLimitUsd,
    this.tokenUsedPct,
    this.costUsedPct,
    this.usedPct,
    this.level = BudgetLevel.ok,
    this.projectedTokens = 0,
    this.projectedUsd = 0,
  });

  final String period;
  final int spentTokens;
  final double spentUsd;
  final int? tokenLimit;
  final double? costLimitUsd;
  final double? tokenUsedPct;
  final double? costUsedPct;

  /// Highest configured percentage across token/cost limits; null without limits.
  final double? usedPct;
  final BudgetLevel level;
  final int projectedTokens;
  final double projectedUsd;

  bool get hasLimits => tokenLimit != null || costLimitUsd != null;

  factory BudgetPeriodStatus.fromJson(Map<String, dynamic> json) => BudgetPeriodStatus(
        period: asString(json['period'], 'day'),
        spentTokens: asInt(json['spent_tokens']),
        spentUsd: asDouble(json['spent_usd']),
        tokenLimit: asIntOrNull(json['token_limit']),
        costLimitUsd: asDoubleOrNull(json['cost_limit_usd']),
        tokenUsedPct: asDoubleOrNull(json['token_used_pct']),
        costUsedPct: asDoubleOrNull(json['cost_used_pct']),
        usedPct: asDoubleOrNull(json['used_pct']),
        level: parseBudgetLevel(json['level']),
        projectedTokens: asInt(json['projected_tokens']),
        projectedUsd: asDouble(json['projected_usd']),
      );
}

/// Token and USD burn rate over the last 15 minutes and last hour.
class BurnRateStatus {
  const BurnRateStatus({
    this.window15mTokens = 0,
    this.window15mUsd = 0,
    this.window15mTokensPerMin = 0,
    this.window15mUsdPerHour = 0,
    this.window60mTokens = 0,
    this.window60mUsd = 0,
    this.window60mTokensPerMin = 0,
    this.window60mUsdPerHour = 0,
  });

  final int window15mTokens;
  final double window15mUsd;
  final double window15mTokensPerMin;
  final double window15mUsdPerHour;
  final int window60mTokens;
  final double window60mUsd;
  final double window60mTokensPerMin;
  final double window60mUsdPerHour;

  factory BurnRateStatus.fromJson(Map<String, dynamic> json) => BurnRateStatus(
        window15mTokens: asInt(json['window_15m_tokens']),
        window15mUsd: asDouble(json['window_15m_usd']),
        window15mTokensPerMin: asDouble(json['window_15m_tokens_per_min']),
        window15mUsdPerHour: asDouble(json['window_15m_usd_per_hour']),
        window60mTokens: asInt(json['window_60m_tokens']),
        window60mUsd: asDouble(json['window_60m_usd']),
        window60mTokensPerMin: asDouble(json['window_60m_tokens_per_min']),
        window60mUsdPerHour: asDouble(json['window_60m_usd_per_hour']),
      );
}

/// Spike detector state: last 15 minutes compared with the 7-day same-window mean.
class BudgetSpikeStatus {
  const BudgetSpikeStatus({
    this.enabled = false,
    this.multiplier,
    this.active = false,
    this.currentTokensPerMin = 0,
    this.baselineTokensPerMin,
    this.ratio,
  });

  final bool enabled;
  final double? multiplier;
  final bool active;
  final double currentTokensPerMin;
  final double? baselineTokensPerMin;
  final double? ratio;

  factory BudgetSpikeStatus.fromJson(Map<String, dynamic> json) => BudgetSpikeStatus(
        enabled: asBool(json['enabled']),
        multiplier: asDoubleOrNull(json['multiplier']),
        active: asBool(json['active']),
        currentTokensPerMin: asDouble(json['current_tokens_per_min']),
        baselineTokensPerMin: asDoubleOrNull(json['baseline_tokens_per_min']),
        ratio: asDoubleOrNull(json['ratio']),
      );
}

/// Read-only budget status (`GET /budget/status`). Never contains webhook URLs or secrets.
class BudgetStatusResponse {
  const BudgetStatusResponse({
    this.configured = false,
    this.hasLimits = false,
    this.generatedAt,
    this.tzOffsetMinutes = 0,
    this.day = const BudgetPeriodStatus(period: 'day'),
    this.month = const BudgetPeriodStatus(period: 'month'),
    this.burnRate = const BurnRateStatus(),
    this.spike = const BudgetSpikeStatus(),
  });

  /// True when any limit, spike detector or webhook is configured.
  final bool configured;

  /// True when at least one daily/monthly token or cost limit is set.
  final bool hasLimits;
  final DateTime? generatedAt;
  final int tzOffsetMinutes;
  final BudgetPeriodStatus day;
  final BudgetPeriodStatus month;
  final BurnRateStatus burnRate;
  final BudgetSpikeStatus spike;

  /// True only when there is a real limit to draw progress for.
  bool get showProgress => configured && hasLimits;

  factory BudgetStatusResponse.fromJson(Map<String, dynamic> json) => BudgetStatusResponse(
        configured: asBool(json['configured']),
        hasLimits: asBool(json['has_limits']),
        generatedAt: asDateTime(json['generated_at']),
        tzOffsetMinutes: asInt(json['tz_offset_minutes']),
        day: BudgetPeriodStatus.fromJson(asJsonMap(json['day'])),
        month: BudgetPeriodStatus.fromJson(asJsonMap(json['month'])),
        burnRate: BurnRateStatus.fromJson(asJsonMap(json['burn_rate'])),
        spike: BudgetSpikeStatus.fromJson(asJsonMap(json['spike'])),
      );
}

/// Sanitized alert delivery history row.
class BudgetAlertRecord {
  const BudgetAlertRecord({
    this.id = 0,
    this.webhookId = '',
    this.alertKey = '',
    this.level = '',
    this.sentAt,
    this.ok = true,
    this.detail,
  });

  final int id;
  final String webhookId;
  final String alertKey;
  final String level;
  final DateTime? sentAt;
  final bool ok;
  final String? detail;

  factory BudgetAlertRecord.fromJson(Map<String, dynamic> json) => BudgetAlertRecord(
        id: asInt(json['id']),
        webhookId: asString(json['webhook_id']),
        alertKey: asString(json['alert_key']),
        level: asString(json['level']),
        sentAt: asDateTime(json['sent_at']),
        ok: asBool(json['ok'], true),
        detail: asStringOrNull(json['detail']),
      );
}

/// Admin budget view (`GET/PUT /admin/budget`), including configured URLs/secrets.
class BudgetAdminResponse {
  const BudgetAdminResponse({
    this.config = const BudgetConfig(),
    this.updatedAt,
    this.alerts = const <BudgetAlertRecord>[],
  });

  final BudgetConfig config;
  final DateTime? updatedAt;
  final List<BudgetAlertRecord> alerts;

  factory BudgetAdminResponse.fromJson(Map<String, dynamic> json) => BudgetAdminResponse(
        config: BudgetConfig.fromJson(asJsonMap(json['config'])),
        updatedAt: asDateTime(json['updated_at']),
        alerts: asList<BudgetAlertRecord>(json['alerts'], BudgetAlertRecord.fromJson),
      );
}

/// Result of `POST /admin/budget/test`.
class BudgetTestResponse {
  const BudgetTestResponse({
    this.ok = false,
    this.kind = 'generic',
    this.statusCode,
    this.durationMs = 0,
    this.error,
  });

  final bool ok;
  final String kind;
  final int? statusCode;
  final double durationMs;
  final String? error;

  factory BudgetTestResponse.fromJson(Map<String, dynamic> json) => BudgetTestResponse(
        ok: asBool(json['ok']),
        kind: asString(json['kind'], 'generic'),
        statusCode: asIntOrNull(json['status_code']),
        durationMs: asDouble(json['duration_ms']),
        error: asStringOrNull(json['error']),
      );
}
