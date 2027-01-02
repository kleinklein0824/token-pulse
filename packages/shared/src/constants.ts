/** Shared constants and primitive union types for TokenPulse. */

export const SCHEMA_VERSION = 1 as const;

/**
 * Built-in harness catalog: global + China popular AI coding harnesses.
 * `harness_id` is an open-ended lowercase slug so users can register *custom harnesses*
 * manually (`token-pulse harness add <id> --adapter <builtin-adapter|generic-hook> --path <glob>`).
 * `adapter: 'builtin'` = first-party log adapter; `'planned'` = recognized + accepted by schema/API,
 * collectable today via generic-hook or a manual custom path binding; `'generic'` = the hook adapter.
 */
export const HARNESS_CATALOG = [
  // ——— Global ———
  { id: 'claude-code', display_name: 'Claude Code', vendor: 'Anthropic', origin: 'global', kind: 'cli', adapter: 'builtin' },
  { id: 'codex', display_name: 'Codex CLI', vendor: 'OpenAI', origin: 'global', kind: 'cli', adapter: 'builtin' },
  { id: 'gemini-cli', display_name: 'Gemini CLI', vendor: 'Google', origin: 'global', kind: 'cli', adapter: 'builtin' },
  { id: 'grok-cli', display_name: 'Grok CLI', vendor: 'xAI', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'copilot-cli', display_name: 'GitHub Copilot CLI', vendor: 'GitHub', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'cursor-cli', display_name: 'Cursor Agent CLI', vendor: 'Anysphere', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'antigravity', display_name: 'Antigravity', vendor: 'Google', origin: 'global', kind: 'ide', adapter: 'builtin' },
  { id: 'windsurf', display_name: 'Windsurf', vendor: 'Cognition', origin: 'global', kind: 'ide', adapter: 'planned' },
  { id: 'zed', display_name: 'Zed Agent', vendor: 'Zed Industries', origin: 'global', kind: 'ide', adapter: 'planned' },
  { id: 'kiro', display_name: 'Kiro', vendor: 'AWS', origin: 'global', kind: 'ide', adapter: 'planned' },
  { id: 'opencode', display_name: 'OpenCode', vendor: 'SST', origin: 'global', kind: 'cli', adapter: 'builtin' },
  { id: 'cline', display_name: 'Cline', vendor: 'Cline', origin: 'global', kind: 'extension', adapter: 'builtin' },
  { id: 'roo-code', display_name: 'Roo Code', vendor: 'Roo Code', origin: 'global', kind: 'extension', adapter: 'builtin' },
  { id: 'kilo-code', display_name: 'Kilo Code', vendor: 'Kilo Code', origin: 'global', kind: 'extension', adapter: 'planned' },
  { id: 'aider', display_name: 'Aider', vendor: 'Open Source', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'goose', display_name: 'Goose', vendor: 'Block', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'amp', display_name: 'Amp', vendor: 'Sourcegraph', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'crush', display_name: 'Crush', vendor: 'Charm', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'openhands', display_name: 'OpenHands', vendor: 'All Hands AI', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'continue', display_name: 'Continue', vendor: 'Continue', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'factory-droid', display_name: 'Factory Droid', vendor: 'Factory AI', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'augment', display_name: 'Augment Code', vendor: 'Augment Code', origin: 'global', kind: 'cli', adapter: 'planned' },
  { id: 'command-code', display_name: 'Command Code', vendor: 'Command Code', origin: 'global', kind: 'cli', adapter: 'planned' },
  // ——— China ———
  { id: 'deepseek-harness', display_name: 'DeepSeek Harness (dsh)', vendor: 'DeepSeek', origin: 'china', kind: 'cli', adapter: 'builtin' },
  { id: 'kimi-code', display_name: 'Kimi Code', vendor: 'Moonshot AI', origin: 'china', kind: 'cli', adapter: 'builtin' },
  { id: 'minimax', display_name: 'MiniMax Agent CLI', vendor: 'MiniMax', origin: 'china', kind: 'cli', adapter: 'builtin' },
  { id: 'qwen-code', display_name: 'Qwen Code', vendor: 'Alibaba Qwen', origin: 'china', kind: 'cli', adapter: 'builtin' },
  { id: 'iflow-cli', display_name: 'iFlow CLI', vendor: 'Alibaba iFlow', origin: 'china', kind: 'cli', adapter: 'planned' },
  { id: 'qoder-cli', display_name: 'Qoder CLI', vendor: 'Alibaba Qoder', origin: 'china', kind: 'cli', adapter: 'planned' },
  { id: 'trae-cli', display_name: 'TRAE CLI', vendor: 'ByteDance TRAE', origin: 'china', kind: 'cli', adapter: 'planned' },
  { id: 'codebuddy', display_name: 'CodeBuddy', vendor: 'Tencent CodeBuddy', origin: 'china', kind: 'cli', adapter: 'planned' },
  { id: 'workbuddy', display_name: 'WorkBuddy', vendor: 'WorkBuddy', origin: 'china', kind: 'desktop', adapter: 'planned' },
  { id: 'lingma', display_name: '通义灵码 Lingma', vendor: 'Alibaba', origin: 'china', kind: 'extension', adapter: 'planned' },
  { id: 'codegeex', display_name: 'CodeGeeX', vendor: 'Zhipu AI', origin: 'china', kind: 'extension', adapter: 'planned' },
  { id: 'comate', display_name: '文心快码 Comate', vendor: 'Baidu', origin: 'china', kind: 'extension', adapter: 'planned' },
  // ——— Generic / custom ———
  { id: 'generic-hook', display_name: 'Generic Hook', vendor: 'Custom', origin: 'generic', kind: 'hook', adapter: 'generic' },
] as const;

export type HarnessIdKnown = (typeof HARNESS_CATALOG)[number]['id'];
export type HarnessOrigin = (typeof HARNESS_CATALOG)[number]['origin'];
export type HarnessKind = (typeof HARNESS_CATALOG)[number]['kind'];
export type HarnessAdapterStatus = (typeof HARNESS_CATALOG)[number]['adapter'];

/** All built-in known harness ids (order = catalog order). */
export const HARNESS_IDS: readonly HarnessIdKnown[] = HARNESS_CATALOG.map((h) => h.id);

/** Harness ids are open-ended slugs so new or custom adapters do not need a schema release. */
export type HarnessId = HarnessIdKnown | (string & {});

export const HARNESS_DISPLAY_NAMES: Record<HarnessIdKnown, string> = Object.fromEntries(
  HARNESS_CATALOG.map((h) => [h.id, h.display_name]),
) as Record<HarnessIdKnown, string>;

/** Common aliases accepted by CLI flags / custom harness registration and normalized to canonical ids. */
export const HARNESS_ALIASES: Record<string, HarnessIdKnown> = {
  claude: 'claude-code',
  claudecode: 'claude-code',
  'claude-code': 'claude-code',
  codex: 'codex',
  codexcli: 'codex',
  gemini: 'gemini-cli',
  geminicli: 'gemini-cli',
  grok: 'grok-cli',
  grokcli: 'grok-cli',
  copilot: 'copilot-cli',
  'copilot-cli': 'copilot-cli',
  cursor: 'cursor-cli',
  'cursor-agent': 'cursor-cli',
  agy: 'antigravity',
  'antigravity-ide': 'antigravity',
  dsh: 'deepseek-harness',
  deepseek: 'deepseek-harness',
  'deepseek-harness': 'deepseek-harness',
  kimi: 'kimi-code',
  kimicli: 'kimi-code',
  'kimi-code': 'kimi-code',
  mmx: 'minimax',
  minimax: 'minimax',
  qwen: 'qwen-code',
  qwencode: 'qwen-code',
  'qwen-code': 'qwen-code',
  iflow: 'iflow-cli',
  'iflow-cli': 'iflow-cli',
  qoder: 'qoder-cli',
  qodercli: 'qoder-cli',
  trae: 'trae-cli',
  traecli: 'trae-cli',
  codebuddy: 'codebuddy',
  workbuddy: 'workbuddy',
  lingma: 'lingma',
  tongyi: 'lingma',
  codegeex: 'codegeex',
  comate: 'comate',
  opencode: 'opencode',
  cline: 'cline',
  roo: 'roo-code',
  roocode: 'roo-code',
  kilo: 'kilo-code',
  aider: 'aider',
  goose: 'goose',
  amp: 'amp',
  crush: 'crush',
  openhands: 'openhands',
  continue: 'continue',
  droid: 'factory-droid',
  'factory-droid': 'factory-droid',
  augment: 'augment',
  commandcode: 'command-code',
  'command-code': 'command-code',
  hook: 'generic-hook',
  'generic-hook': 'generic-hook',
};

/** Normalize a user-supplied harness alias to a canonical id; unknown ids pass through as-is (custom harnesses). */
export function resolveHarnessId(input: string): string {
  const slug = String(input ?? '').trim().toLowerCase().replace(/[\s_]+/g, '-');
  return HARNESS_ALIASES[slug] ?? slug;
}

/** Where the inference token was actually routed / billed. */
export const PROVIDER_TYPES = ['official', 'cloud_platform', 'aggregator', 'relay', 'local', 'unknown'] as const;
export type ProviderType = (typeof PROVIDER_TYPES)[number];

/** Token kinds accepted by the ingest and query APIs. */
export const USAGE_TOKEN_FIELDS = [
  'input_tokens',
  'output_tokens',
  'cache_read_tokens',
  'cache_write_tokens',
  'reasoning_tokens',
  'total_tokens',
] as const;
export type UsageTokenField = (typeof USAGE_TOKEN_FIELDS)[number];

/** Query range presets accepted by the read APIs. */
export const TIME_RANGES = ['today', '7d', '30d', 'custom'] as const;
export type TimeRange = (typeof TIME_RANGES)[number];

export const TOKEN_KINDS = ['device', 'read'] as const;
export type TokenKind = (typeof TOKEN_KINDS)[number];

/** Upper bound for a single token counter (guards against corrupt log integers). */
export const MAX_TOKEN_COUNT = 1_000_000_000_000;

/** Default window used to decide whether a collector device is online. */
export const DEVICE_ONLINE_WINDOW_SECONDS = 120;

/** Default batch size accepted by POST /api/v1/ingest/batch. */
export const MAX_INGEST_BATCH_EVENTS = 1000;
