/// App-wide constants shared by the UI, networking and widget bridge layers.
class AppConstants {
  AppConstants._();

  static const String appName = 'TokenPulse';

  /// Product release version shown in Settings → About and compared against
  /// GitHub release tags. Keep in sync with the repository root package.json
  /// (`pnpm run test` includes a version consistency test).
  static const String appVersion = '0.4.0';

  /// Public GitHub repository used for the in-app release check (read-only,
  /// anonymous API; no tokens, prompts or local paths are ever sent).
  static const String githubRepository = 'kleinklein0824/token-pulse';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubRepository/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/$githubRepository/releases';
  static const String updateCheckTimeoutSeconds = '5';

  /// Placeholder App Group shared with the WidgetKit extension.
  /// Replace together with the bundle id and the entitlements files (see ios/WIDGET_SETUP.md).
  static const String appGroupId = 'group.com.example.tokenpulse';

  /// Must match the `kind` registered by the SwiftUI Widget in TokenPulseWidget.swift.
  static const String widgetKind = 'TokenPulseWidget';

  static const String apiPrefix = '/api/v1';
  static const Duration requestTimeout = Duration(seconds: 15);
  static const Duration sseDebounce = Duration(milliseconds: 700);
  static const Duration sseInitialBackoff = Duration(seconds: 1);
  static const Duration sseMaxBackoff = Duration(seconds: 30);

  /// Selectable dashboard ranges (the API also supports `custom`, not exposed in this UI).
  static const String defaultRange = 'today';
  static const List<String> selectableRanges = <String>['today', '7d', '30d'];

  // ---- Local cache / non-sensitive UI state keys (shared_preferences) ----
  static const String cacheKeyPrefix = 'tp_cache_v1_';
  static const String uiRangeKey = 'tp_ui_range';

  /// Persisted JSON of the selected theme preset and optional custom palette.
  static const String uiThemeKey = 'tp_ui_theme';

  /// Persisted glazed-light (琉璃光) effect style id for the usage island.
  static const String uiLiuliKey = 'tp_ui_liuli';

  /// Persisted sound / haptic switches and haptic strength for the island.
  static const String uiFeedbackSoundKey = 'tp_ui_sound';
  static const String uiFeedbackHapticKey = 'tp_ui_haptic';
  static const String uiFeedbackHapticStrengthKey = 'tp_ui_haptic_strength';

  /// Persisted local-only aliases for anonymous project hashes
  /// (`project_hash -> alias`). Never sent to any server.
  static const String uiProjectAliasesKey = 'tp_ui_project_aliases';

  // ---- Desktop (Windows) tray / auto-start / update check (non-sensitive) ----
  /// Whether closing the main window hides it to the system tray (default true).
  static const String uiMinimizeToTrayKey = 'tp_desktop_minimize_to_tray';

  /// Epoch milliseconds of the last update check (successful or not), used to
  /// throttle the automatic cold-start check to at most once per day.
  static const String updateLastCheckKey = 'tp_update_last_check_ms';

  /// Cached JSON of the last seen GitHub release (version, tag, url) so the
  /// update badge can render immediately before the next daily check.
  static const String updateLatestReleaseKey = 'tp_update_latest_release';

  // ---- Secure storage keys (Keychain via flutter_secure_storage) ----
  static const String serverUrlKey = 'server_url';
  static const String readTokenKey = 'read_token';

  /// Active backend mode: 'cloud' (default) or 'local'.
  static const String configModeKey = 'config_mode';
  // Saved cloud profile (kept while the local mode is active, and vice versa).
  static const String cloudServerUrlKey = 'cloud_server_url';
  static const String cloudReadTokenKey = 'cloud_read_token';
  // Saved local profile (auto-paired from the computer's token-pulse local).
  static const String localServerUrlKey = 'local_server_url';
  static const String localReadTokenKey = 'local_read_token';

  // ---- home_widget snapshot keys (all snake_case, shared with the Swift widget) ----
  static const String widgetTodayTokens = 'tp_today_tokens';
  static const String widgetTodayCostUsd = 'tp_today_cost_usd';
  static const String widgetTodayCacheHitRate = 'tp_today_cache_hit_rate';
  static const String widgetTopHarness = 'tp_top_harness';
  static const String widgetTopHarnessId = 'tp_top_harness_id';
  static const String widgetTopHarnessTokens = 'tp_top_harness_tokens';
  static const String widgetTopModel = 'tp_top_model';
  static const String widgetTopModelTokens = 'tp_top_model_tokens';
  static const String widgetUpdatedAt = 'tp_updated_at';

  /// All keys written to the App Group snapshot (useful for tests / docs).
  static const List<String> widgetKeys = <String>[
    widgetTodayTokens,
    widgetTodayCostUsd,
    widgetTodayCacheHitRate,
    widgetTopHarness,
    widgetTopHarnessId,
    widgetTopHarnessTokens,
    widgetTopModel,
    widgetTopModelTokens,
    widgetUpdatedAt,
  ];
}

/// Display names for the built-in harness catalog (mirrors packages/shared/src/constants.ts).
/// Unknown / custom harness ids fall back to a prettified slug.
const Map<String, String> kHarnessDisplayNames = <String, String>{
  'claude-code': 'Claude Code',
  'codex': 'Codex CLI',
  'gemini-cli': 'Gemini CLI',
  'grok-cli': 'Grok CLI',
  'copilot-cli': 'GitHub Copilot CLI',
  'cursor-cli': 'Cursor Agent CLI',
  'antigravity': 'Antigravity',
  'windsurf': 'Windsurf',
  'zed': 'Zed Agent',
  'kiro': 'Kiro',
  'opencode': 'OpenCode',
  'cline': 'Cline',
  'roo-code': 'Roo Code',
  'kilo-code': 'Kilo Code',
  'aider': 'Aider',
  'goose': 'Goose',
  'amp': 'Amp',
  'crush': 'Crush',
  'openhands': 'OpenHands',
  'continue': 'Continue',
  'factory-droid': 'Factory Droid',
  'augment': 'Augment Code',
  'command-code': 'Command Code',
  'deepseek-harness': 'DeepSeek Harness (dsh)',
  'kimi-code': 'Kimi Code',
  'minimax': 'MiniMax Agent CLI',
  'qwen-code': 'Qwen Code',
  'iflow-cli': 'iFlow CLI',
  'qoder-cli': 'Qoder CLI',
  'trae-cli': 'TRAE CLI',
  'codebuddy': 'CodeBuddy',
  'workbuddy': 'WorkBuddy',
  'lingma': '通义灵码 Lingma',
  'codegeex': 'CodeGeeX',
  'comate': '文心快码 Comate',
  'generic-hook': 'Generic Hook',
};

/// Human friendly name for a harness id. Unknown ids keep their raw value
/// (they are open-ended slugs) — only purely alphabetic slugs are title-cased.
String harnessDisplayName(String harnessId) {
  final known = kHarnessDisplayNames[harnessId];
  if (known != null) return known;
  final trimmed = harnessId.trim();
  if (trimmed.isEmpty) return harnessId;
  if (RegExp(r'^[a-z0-9-]+$').hasMatch(trimmed)) {
    return trimmed
        .split('-')
        .map(
          (part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .join(' ');
  }
  return trimmed;
}
