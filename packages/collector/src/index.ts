/** @token-pulse/collector — public API for the local usage collector. */
export { VERSION } from './version.js';
export { runCli } from './cli-main.js';
export type { CliIO } from './cli-main.js';
export {
  CollectorState,
  computeRetryDelayMs,
} from './state.js';
export type { OutboxRow, QuarantineRow, OutboxCounts, CursorSummaryRow } from './state.js';
export {
  DEFAULT_INTERVAL_SECONDS,
  DEFAULT_BATCH_SIZE,
  DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
  DEFAULT_LOOKBACK_DAYS,
  HARNESS_ID_RE,
  ConfigError,
  resolvePaths,
  loadConfig,
  saveConfig,
  normalizeConfig,
  normalizeServerUrl,
  applyEnvOverrides,
  maskToken,
} from './config.js';
export type { CollectorConfig, ResolvedPaths, CustomHarnessConfig } from './config.js';
export {
  USAGE_EVENT_KEYS,
  hashIdentity,
  normalizePathForHash,
  resolveVendorForRaw,
  buildEventFromRaw,
  serializeUsageEvent,
  digestEvent,
} from './pipeline.js';
export type { BuildEventOptions, EventDigest } from './pipeline.js';
export { Engine, EngineError, HOT_FILE_WINDOW_MS } from './engine.js';
export type {
  EngineOptions,
  ScanReport,
  SyncResult,
  HeartbeatResult,
  RoundResult,
  StatusReport,
  DoctorReport,
} from './engine.js';
export { HookInputSchema, HookValidationError, ingestHook } from './hook.js';
export type { HookInput, IngestHookResult } from './hook.js';
export { loadCachedCatalog, saveCachedCatalog, refreshCatalog } from './catalog.js';
export {
  daemonStatus,
  readPidFile,
  isProcessAlive,
  startDaemon,
  stopDaemon,
  runDaemonLoop,
} from './daemon.js';
export {
  listHarnessBindings,
  buildEnabledAdapters,
  buildAllAdapters,
  enabledHarnessIds,
  createAdapter,
} from './adapters/registry.js';
export type { HarnessBinding } from './adapters/registry.js';
export { BUILTIN_ADAPTERS, isBuiltinAdapterName } from './adapters/types.js';
export type { HarnessCollector, RawUsageRecord, DetectResult, ScanResult } from './adapters/types.js';
