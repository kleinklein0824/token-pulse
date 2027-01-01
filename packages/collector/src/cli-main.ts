import { existsSync, readFileSync, unlinkSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import {
  PROVIDER_TYPES,
  HARNESS_CATALOG,
  HARNESS_IDS,
  VendorMapEntrySchema,
  deriveDeviceId,
  generateSalt,
  resolveHarnessId,
} from '@token-pulse/shared';
import type { VendorMapEntry } from '@token-pulse/shared';
import { isBuiltinAdapterName, BUILTIN_ADAPTERS } from './adapters/types.js';
import type { BuiltinAdapterName } from './adapters/types.js';
import { isSensitivePath } from './adapters/fsutil.js';
import { listHarnessBindings } from './adapters/registry.js';
import { refreshCatalog } from './catalog.js';
import {
  ConfigError,
  DEFAULT_BATCH_SIZE,
  DEFAULT_INTERVAL_SECONDS,
  configFileExists,
  isValidHarnessId,
  loadConfig,
  maskToken,
  normalizeConfig,
  normalizeServerUrl,
  readRawConfigObject,
  resolvePaths,
  saveConfig,
} from './config.js';
import type { CollectorConfig, ResolvedPaths } from './config.js';
import { daemonStatus, isProcessAlive, runDaemonLoop, startDaemon, stopDaemon, unlinkFileWithRetry } from './daemon.js';
import { Engine, EngineError } from './engine.js';
import type { DoctorReport, RoundResult, ScanReport, StatusReport } from './engine.js';
import { HookValidationError, ingestHook } from './hook.js';
import {
  LOCAL_DEFAULT_PORT,
  LocalModeError,
  openLocalDashboard,
  resolveLocalPaths,
  startLocalLoop,
  startLocalSession,
} from './local.js';
import type { LocalSession } from './local.js';
import type { CloudSyncConfig } from './local-sync.js';
import { VERSION } from './version.js';

// ——— IO / errors ———

export interface CliIO {
  stdout: (text: string) => void;
  stderr: (text: string) => void;
  readStdin?: () => Promise<string>;
  env?: NodeJS.ProcessEnv;
  cwd?: string;
  fetchImpl?: typeof fetch;
  now?: () => number;
  platform?: NodeJS.Platform;
  homeDir?: string;
  cliPath?: string;
}

export class CliUsageError extends Error {
  readonly code = 'usage_error';
  constructor(message: string) {
    super(message);
    this.name = 'CliUsageError';
  }
}

type FlagValue = string | boolean | string[];

interface ParsedArgs {
  positionals: string[];
  flags: Record<string, FlagValue>;
}

const BOOLEAN_FLAGS = new Set(['help', 'version', 'once', 'dry-run', 'no-sync', 'sync', 'foreground', 'no-open', 'no-web', 'no-cloud-sync', 'lan', 'no-lan']);

function parseArgs(argv: string[], jsonPayloadMode: boolean): ParsedArgs {
  const positionals: string[] = [];
  const flags: Record<string, FlagValue> = {};
  const setFlag = (name: string, value: string | boolean): void => {
    if (name === 'path') {
      const existing = flags.path;
      if (Array.isArray(existing)) existing.push(String(value));
      else flags.path = [String(value)];
      return;
    }
    flags[name] = value;
  };
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token === undefined) continue;
    if (token === '-h') {
      flags.help = true;
      continue;
    }
    if (token === '-v') {
      flags.version = true;
      continue;
    }
    if (token.startsWith('--') && token.length > 2) {
      const eq = token.indexOf('=');
      const name = eq >= 0 ? token.slice(2, eq) : token.slice(2);
      let value: string | boolean | undefined = eq >= 0 ? token.slice(eq + 1) : undefined;
      const isBoolean = BOOLEAN_FLAGS.has(name) || (name === 'json' && !jsonPayloadMode);
      if (isBoolean) {
        setFlag(name, value === undefined ? true : value);
        continue;
      }
      if (value === undefined) {
        const next = argv[i + 1];
        if (next !== undefined && !next.startsWith('--')) {
          value = next;
          i += 1;
        } else {
          value = true;
        }
      }
      setFlag(name, value);
      continue;
    }
    positionals.push(token);
  }
  return { positionals, flags };
}

function flagString(flags: Record<string, FlagValue>, name: string): string | undefined {
  const value = flags[name];
  return typeof value === 'string' ? value : undefined;
}

function flagBool(flags: Record<string, FlagValue>, name: string): boolean {
  const value = flags[name];
  return value === true || value === 'true';
}

function flagList(flags: Record<string, FlagValue>, name: string): string[] {
  const value = flags[name];
  if (Array.isArray(value)) return value;
  if (typeof value === 'string') return [value];
  return [];
}

// ——— Help ———

const ROOT_HELP = [
  `token-pulse ${VERSION} — TokenPulse local usage collector`,
  '',
  'Usage: token-pulse [--config <dir|config.json>] <command> [options]',
  '',
  'Commands:',
  '  init          Initialize config.json (server URL, device token, salt, device id)',
  '  local         Zero-deploy local mode: dashboard, collector and SQLite server in one process on 127.0.0.1',
  '  doctor        Diagnose config, harness paths, permissions and connectivity',
  '  status        Show collector, outbox and daemon status',
  '  scan          Scan harness logs once (--once)',
  '  rescan        Clear local scan/outbox state and rescan all logs from scratch',
  '  daemon        Background collector daemon (start | stop | status | run)',
  '  harness       Manage harness bindings (add | list | remove)',
  '  vendor-map    Manage the local vendor routing map (add | list | remove)',
  '  ingest-hook   Ingest one generic-hook JSON payload (stdin or --json)',
  '  version       Print version',
  '  help [cmd]    Show help for a command',
  '',
  'Global options:',
  '  --config <path>   Data directory or config.json (default ~/.token-pulse or $TOKEN_PULSE_HOME)',
  '  --json            Machine-readable output (where supported)',
  '  -h, --help        Show help',
  '  -v, --version     Show version',
  '',
  'Privacy: only salted hashes of session/project ids leave the device. Prompts, responses, code and absolute paths are never collected.',
  '',
  'Run token-pulse <command> --help for command details.',
].join('\n');

const COMMAND_HELP: Record<string, string> = {
  local: [
    'Usage: token-pulse local [options]',
    '       token-pulse local resync-cloud (--dry-run | --yes) [--rescan]',
    '',
    'Starts the local dashboard, collector and SQLite server in one process on 127.0.0.1.',
    'No cloud server, URL or token is needed: device and read tokens are created and kept automatically.',
    'Data lives in <data dir>/local/ (default ~/.token-pulse/local/), separate from cloud-mode files.',
    'With --lan (or the dashboard switch) the same port also listens on the LAN interface so the IPA',
    'phone app on the same Wi-Fi can connect using a LAN URL and the local Read Token.',
    'Purely local by default. If a cloud-mode config.json exists (or --cloud-url/--cloud-token or',
    'TOKEN_PULSE_CLOUD_SYNC_URL/TOKEN are set), events are also mirrored to that cloud server (hybrid mode);',
    'the local database stays primary and cloud failures never block the local dashboard.',
    '',
    'Options:',
    '  --port <n>          Listen port (default ' + LOCAL_DEFAULT_PORT + '; 0 picks a free port)',
    '  --lan               Also listen on the LAN interface (0.0.0.0) for the phone app; default is loopback only',
    '  --no-lan            Keep LAN access off even if it was enabled before (persisted in local.json)',
    '  --interval <sec>    Scan interval in seconds (default 30)',
    '  --web-dir <dir>     Serve a built dashboard from <dir> (default: auto-detect apps/ios_flutter/build/web)',
    '  --no-web            API only: do not serve the dashboard',
    '  --no-open           Do not open the dashboard in the default browser',
    '  --once              Run one scan/sync round, print the result and exit',
    '  --json              Machine-readable output (with --once)',
    '  --parent-pid <pid>  Exit automatically when the parent process (desktop shell) is gone',
    '  --cloud-url <url>   Mirror events and heartbeats to an existing TokenPulse cloud server (hybrid mode)',
    '  --cloud-token <tok> Cloud device token for --cloud-url (saved to local.json; never printed)',
    '  --no-cloud-sync     Stay purely local even if a cloud config or env target exists',
    '',
    'Environment: TOKEN_PULSE_HOME / --config isolate the base data directory; TOKEN_PULSE_WEB_DIR sets the web build directory;',
    'TOKEN_PULSE_CLOUD_SYNC_URL + TOKEN_PULSE_CLOUD_SYNC_TOKEN set a hybrid cloud target; TOKEN_PULSE_LAN=1|0 sets LAN access.',
    'The pairing endpoint /api/v1/local/pair and the LAN switch /api/v1/local/lan answer only loopback clients',
    'with a local Origin (or none); LAN clients can only use the read-token APIs, never pairing or admin.',
    '',
    'Subcommand resync-cloud:',
    '  Clears the local_cloud_sync markers so the running local backend re-uploads every event in',
    '  usage_events on its next hybrid-sync round. --yes first backs up server.sqlite with VACUUM INTO',
    '  to <data dir>/local/server.sqlite.bak-<timestamp>. It never deletes usage_events or harness logs.',
    '  Add --rescan (with the local backend stopped) to also clear the collector cursor state so the',
    '  next local backend start re-reads every harness log and backfills source_key_hash on existing',
    '  events. Without --rescan collector cursors are left untouched. --dry-run inspects counts only.',
  ].join('\n'),
  init: [
    'Usage: token-pulse init --server-url <url> --device-token <token> [options]',
    '',
    'Options:',
    '  --server-url <url>     TokenPulse server base URL (http/https only)',
    '  --device-token <token> Device token issued by the server (never printed)',
    '  --device-name <name>   Friendly device name (default: hostname)',
    '  --interval <seconds>   Daemon scan interval (default 30)',
    '  --json                 Machine-readable output',
    '',
    'Generates a per-device salt + device_id on first run and writes config.json with owner-only permissions.',
    'Environment overrides: TOKEN_PULSE_HOME, TOKEN_PULSE_SERVER_URL, TOKEN_PULSE_DEVICE_TOKEN, TOKEN_PULSE_DEVICE_NAME, TOKEN_PULSE_INTERVAL_SECONDS.',
  ].join('\n'),
  doctor: [
    'Usage: token-pulse doctor [--json]',
    '',
    'Checks config completeness, state directory permissions, each harness path, vendor-map preview and server /health.',
    'Never prints the salt or the device token.',
  ].join('\n'),
  status: [
    'Usage: token-pulse status [--json]',
    '',
    'Shows config summary (masked token), outbox counts, cursors, last sync/scan/heartbeat and daemon state.',
  ].join('\n'),
  scan: [
    'Usage: token-pulse scan --once [--harness <id>] [--dry-run] [--json] [--no-sync]',
    '',
    'Options:',
    '  --once             Required; scan once and exit',
    '  --harness <id>     Only scan one harness',
    '  --dry-run          Parse and build events without writing state or syncing',
    '  --no-sync          Do not sync the outbox or refresh catalog/heartbeat',
    '  --json             Machine-readable output',
  ].join('\n'),
  rescan: [
    'Usage: token-pulse rescan [--json]',
    '',
    'Stops the daemon if running, clears collector-state.sqlite (cursors + outbox), scans every harness',
    'from scratch, uploads the rebuilt events, then restarts the daemon if it was running before.',
    'Use this after a server-side history reset or after updating vendor attribution / pricing rules.',
  ].join('\n'),
  daemon: [
    'Usage: token-pulse daemon <start|stop|status|run> [options]',
    '',
    '  start [--foreground]  Start the background daemon (writes daemon.pid, logs to daemon.log)',
    '  stop                  Stop the daemon via pidfile',
    '  status [--json]       Show daemon pid/running state',
    '  run                   Internal foreground loop used by `daemon start`',
  ].join('\n'),
  harness: [
    'Usage: token-pulse harness <add|list|remove> ...',
    '',
    '  add <id> [--adapter <base_adapter>] [--path <glob>]... [--name <display>]',
    '      Register or override a harness binding. Adapter defaults to generic-hook.',
    '      Built-in adapters: ' + BUILTIN_ADAPTERS.join(', '),
    '      --path may be repeated and overrides the default scan paths.',
    '  list [--json]     List built-in + custom harnesses',
    '  remove <id>       Remove a custom harness binding (built-ins cannot be removed)',
  ].join('\n'),
  'vendor-map': [
    'Usage: token-pulse vendor-map <add|list|remove> ...',
    '',
    '  add (--host <host[:port]> | --alias <alias>) --vendor <name> --provider-type <type> [--multiplier <n>]',
    '      type: ' + PROVIDER_TYPES.join(' | '),
    '  list [--json]',
    '  remove (--host <host[:port]> | --alias <alias>)',
    '',
    'The vendor map is local-only and never uploaded. It only stores domain/alias/friendly vendor/type/multiplier.',
  ].join('\n'),
  'ingest-hook': [
    'Usage: token-pulse ingest-hook [--harness <id>] [--sync] [--json <payload>]',
    '',
    'Reads one JSON payload from stdin (or --json), validates a strict whitelist (unknown fields are dropped),',
    'builds a 23-field UsageEvent, stores it in the outbox and optionally syncs immediately (--sync).',
    'Prints {ok:true,event_id,queued:true} or {ok:false,error:{code,message}} with exit code 2 on validation errors.',
  ].join('\n'),
  version: 'Usage: token-pulse version [--json]',
};

// ——— Output helpers ———

function printLine(io: CliIO, text: string): void {
  io.stdout(text.endsWith('\n') ? text : `${text}\n`);
}

function printJson(io: CliIO, value: unknown): void {
  printLine(io, JSON.stringify(value, null, 2));
}

function formatScanHuman(io: CliIO, scan: ScanReport): void {
  printLine(io, `scan at ${scan.scanned_at} (dry_run=${scan.dry_run}) in ${scan.duration_ms}ms`);
  for (const h of scan.harnesses) {
    const parts = [
      `  ${h.harness_id} [${h.status}]`,
      `adapter=${h.base_adapter}`,
      `files_found=${h.files_found}`,
      `scanned=${h.files_scanned}`,
      `skipped=${h.files_skipped}`,
      `records=${h.records}`,
      `enqueued=${h.enqueued}`,
      `duplicates=${h.duplicates}`,
      `parse_errors=${h.parse_errors}`,
    ];
    if (h.error) parts.push(`error=${h.error}`);
    printLine(io, parts.join(' '));
    for (const warning of h.warnings) printLine(io, `      warning: ${warning}`);
    if (h.message) printLine(io, `      ${h.message}`);
  }
  const t = scan.totals;
  printLine(io, `totals: files_found=${t.files_found} scanned=${t.files_scanned} skipped=${t.files_skipped} records=${t.records} enqueued=${t.enqueued} duplicates=${t.duplicates} parse_errors=${t.parse_errors} skipped_lines=${t.skipped_lines}`);
  if (scan.events) {
    for (const e of scan.events.slice(0, 20)) {
      printLine(io, `  event ${e.harness_id} ${e.canonical_model} in=${e.input_tokens} out=${e.output_tokens} cache_r=${e.cache_read_tokens} cache_w=${e.cache_write_tokens} total=${e.total_tokens} vendor=${e.provider_vendor}/${e.provider_type} cost_usd=${e.estimated_cost_usd ?? 'null'}`);
    }
  }
}

function formatRoundHuman(io: CliIO, round: RoundResult): void {
  formatScanHuman(io, round.scan);
  if (round.sync) {
    const s = round.sync;
    printLine(io, `sync: attempted=${s.attempted} inserted=${s.inserted} deduplicated=${s.deduplicated} retried=${s.retried} quarantined=${s.quarantined} batches=${s.batches}${s.skipped ? ` skipped=${s.skipped}` : ''}${s.error ? ` error=${s.error}` : ''}`);
  }
  if (round.heartbeat) {
    const hb = round.heartbeat;
    printLine(io, `heartbeat: sent=${hb.sent}${hb.skipped ? ` skipped=${hb.skipped}` : ''}${hb.error ? ` error=${hb.error}` : ''}`);
  }
  if (round.catalog) printLine(io, `catalog: version=${round.catalog.version} updated=${round.catalog.updated}${round.catalog.error ? ` error=${round.catalog.error}` : ''}`);
  if (round.cloud_sync) {
    const c = round.cloud_sync;
    let line = `cloud sync: attempted=${c.attempted} inserted=${c.inserted} deduplicated=${c.deduplicated} rejected=${c.rejected} pending=${c.pending} batches=${c.batches}`;
    if (c.heartbeat !== undefined) line += ` heartbeat=${c.heartbeat}`;
    if (c.catalog) line += ` catalog_updated=${c.catalog.updated}`;
    if (c.error) line += ` error=${c.error}`;
    if (c.heartbeat_error) line += ` heartbeat_error=${c.heartbeat_error}`;
    if (c.catalog?.error) line += ` catalog_error=${c.catalog.error}`;
    printLine(io, line);
  }
}

function formatStatusHuman(io: CliIO, status: StatusReport & { daemon: ReturnType<typeof daemonStatus> }): void {
  printLine(io, `TokenPulse collector v${VERSION}`);
  printLine(io, `config: ${status.config.config_path}`);
  printLine(io, `server: ${status.config.server_url}`);
  printLine(io, `device: ${status.config.device_name} (${status.config.device_id})`);
  printLine(io, `token: ${status.config.device_token}`);
  printLine(io, `interval: ${status.config.interval_seconds}s batch_size=${status.config.batch_size} salt_present=${status.config.salt_present}`);
  printLine(io, `outbox: pending=${status.outbox.pending} sent=${status.outbox.sent} quarantined=${status.outbox.quarantined}`);
  printLine(io, `last_scan_at: ${status.last_scan_at ?? 'never'}`);
  printLine(io, `last_sync_at: ${status.last_sync_at ?? 'never'}`);
  printLine(io, `last_heartbeat_at: ${status.last_heartbeat_at ?? 'never'}${status.last_heartbeat_error ? ` (last error: ${status.last_heartbeat_error})` : ''}`);
  printLine(io, `last_error: ${status.last_error ?? 'none'}`);
  printLine(io, `catalog: source=${status.catalog.source} version=${status.catalog.version}`);
  printLine(io, `daemon: ${status.daemon.running ? `running pid=${status.daemon.pid}` : status.daemon.pid ? `not running (stale pid ${status.daemon.pid})` : 'not running'}`);
  if (status.cursors.length > 0) {
    printLine(io, 'cursors:');
    for (const c of status.cursors) printLine(io, `  ${c.harness_id} files=${c.files} last_scan_at=${c.last_scan_at ?? 'never'}`);
  }
  if (status.quarantine_recent.length > 0) {
    printLine(io, 'quarantine (recent):');
    for (const q of status.quarantine_recent.slice(0, 5)) printLine(io, `  ${q.event_id} reason=${q.reason} at=${q.quarantined_at}`);
  }
}

function formatDoctorHuman(io: CliIO, report: DoctorReport): void {
  printLine(io, `TokenPulse doctor v${report.version}`);
  printLine(io, `config: ${report.config.path} exists=${report.config.exists} valid=${report.config.valid}`);
  if (report.config.valid) {
    printLine(io, `server: ${report.config.server_url}`);
    printLine(io, `device: ${report.config.device_name} (${report.config.device_id}) token=${report.config.device_token} salt_present=${report.config.salt_present}`);
    printLine(io, `interval: ${report.config.interval_seconds}s batch_size=${report.config.batch_size}`);
  }
  printLine(io, `permissions: data_dir=${report.permissions.data_dir.exists ? (report.permissions.data_dir.owner_only ? 'owner-only' : 'too-open') : 'missing'} config_file=${report.permissions.config_file.exists ? (report.permissions.config_file.owner_only ? 'owner-only' : 'too-open') : 'missing'}`);
  printLine(io, 'harnesses:');
  for (const h of report.harnesses) {
    const parts = [
      `  [${h.id}] ${h.status}`,
      `adapter=${h.base_adapter}`,
      `enabled=${h.enabled}`,
      `files=${h.files_found}`,
      `readable=${h.readable}`,
    ];
    if (h.latest_mtime) parts.push(`latest=${h.latest_mtime}`);
    printLine(io, parts.join(' '));
    for (const warning of h.warnings) printLine(io, `      warning: ${warning}`);
    if (h.message) printLine(io, `      ${h.message}`);
  }
  if (report.vendor_map.length === 0) printLine(io, 'vendor_map: (empty)');
  else {
    printLine(io, 'vendor_map:');
    for (const v of report.vendor_map) {
      printLine(io, `  ${v.match}=${v.value} -> ${v.vendor} (${v.provider_type})${v.multiplier !== undefined ? ` x${v.multiplier}` : ''}`);
    }
  }
  printLine(io, `catalog: source=${report.catalog.source} version=${report.catalog.version}`);
  printLine(io, `outbox: pending=${report.outbox.pending} sent=${report.outbox.sent} quarantined=${report.outbox.quarantined} last_error=${report.last_error ?? 'none'}`);
  if (report.connectivity) {
    printLine(io, `connectivity: ${report.connectivity.ok ? 'ok' : 'failed'}${report.connectivity.status ? ` status=${report.connectivity.status}` : ''}${report.connectivity.latency_ms !== undefined ? ` latency=${report.connectivity.latency_ms}ms` : ''}${report.connectivity.error ? ` error=${report.connectivity.error}` : ''}`);
  } else {
    printLine(io, 'connectivity: not checked');
  }
}

// ——— Context helpers ———

interface CliContext {
  io: CliIO;
  env: NodeJS.ProcessEnv;
  cwd: string;
  flags: Record<string, FlagValue>;
  paths: ResolvedPaths;
  cliPath: string;
}

function engineFor(ctx: CliContext, config: CollectorConfig): Engine {
  return new Engine({
    paths: ctx.paths,
    config,
    env: ctx.env,
    platform: ctx.io.platform,
    homeDir: ctx.io.homeDir,
    fetchImpl: ctx.io.fetchImpl,
    now: ctx.io.now,
  });
}

/** Config used for mutating commands: reads config.json WITHOUT environment overrides so env never gets persisted. */
function loadStoredConfig(paths: ResolvedPaths): CollectorConfig {
  if (!configFileExists(paths)) throw new ConfigError('not_initialized', `config not found at ${paths.configPath}; run 'token-pulse init' first`);
  return normalizeConfig(readRawConfigObject(paths));
}

async function probeHealth(serverUrl: string, fetchImpl?: typeof fetch): Promise<{ ok: boolean; status?: number; error?: string }> {
  const doFetch = fetchImpl ?? fetch;
  try {
    const res = await doFetch(`${serverUrl}/health`, { method: 'GET', headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(2500) });
    return { ok: res.ok, status: res.status };
  } catch (error) {
    const err = error as Error & { cause?: { code?: string } };
    return { ok: false, error: err.name === 'TimeoutError' ? 'timeout' : err.cause?.code ?? err.name ?? 'error' };
  }
}

async function readStdinDefault(): Promise<string> {
  const chunks: Buffer[] = [];
  for await (const chunk of process.stdin) {
    chunks.push(typeof chunk === 'string' ? Buffer.from(chunk) : (chunk as Buffer));
  }
  return Buffer.concat(chunks).toString('utf8');
}

// ——— Commands ———

async function cmdInit(ctx: CliContext): Promise<number> {
  const { io, paths, flags, env } = ctx;
  const existing = configFileExists(paths) ? readRawConfigObject(paths) : {};
  const serverFlag = flagString(flags, 'server-url');
  const existingServer = typeof existing.server_url === 'string' && existing.server_url.trim() ? existing.server_url.trim() : '';
  const serverRaw = serverFlag ?? (existingServer || (env.TOKEN_PULSE_SERVER_URL ?? '').trim());
  if (!serverRaw) throw new CliUsageError('--server-url is required (e.g. http://127.0.0.1:8787)');
  let serverUrl: string;
  try {
    serverUrl = normalizeServerUrl(serverRaw);
  } catch (error) {
    throw new CliUsageError(error instanceof Error ? error.message : 'invalid --server-url');
  }
  const tokenFlag = flagString(flags, 'device-token');
  const existingToken = typeof existing.device_token === 'string' ? existing.device_token.trim() : '';
  const tokenRaw = (tokenFlag ?? (existingToken || (env.TOKEN_PULSE_DEVICE_TOKEN ?? '').trim())).trim();
  if (!tokenRaw) throw new CliUsageError('--device-token is required');
  if (/\s/.test(tokenRaw)) throw new CliUsageError('--device-token must not contain whitespace');
  const nameFlag = flagString(flags, 'device-name');
  const existingName = typeof existing.device_name === 'string' ? existing.device_name.trim() : '';
  const deviceName = (nameFlag ?? (existingName || (env.TOKEN_PULSE_DEVICE_NAME ?? '').trim() || os.hostname() || 'token-pulse-device')).trim().slice(0, 80);
  let interval = DEFAULT_INTERVAL_SECONDS;
  if (typeof existing.interval_seconds === 'number' && Number.isFinite(existing.interval_seconds)) interval = existing.interval_seconds;
  const intervalFlag = flagString(flags, 'interval');
  if (intervalFlag !== undefined) {
    const n = Number(intervalFlag);
    if (!Number.isInteger(n) || n < 1 || n > 86400) throw new CliUsageError('--interval must be an integer between 1 and 86400');
    interval = n;
  }
  const existingSalt = typeof existing.salt === 'string' && /^[a-f0-9]{64}$/i.test(existing.salt) ? existing.salt.toLowerCase() : null;
  const saltGenerated = existingSalt === null;
  const salt = existingSalt ?? generateSalt();
  const existingDeviceId = typeof existing.device_id === 'string' && /^[a-f0-9]{64}$/i.test(existing.device_id) ? existing.device_id.toLowerCase() : null;
  const deviceId = existingDeviceId ?? deriveDeviceId(salt);
  const raw: Record<string, unknown> = {
    ...existing,
    server_url: serverUrl,
    device_token: tokenRaw,
    device_name: deviceName,
    device_id: deviceId,
    salt,
    interval_seconds: interval,
    batch_size: existing.batch_size ?? DEFAULT_BATCH_SIZE,
  };
  delete raw.scan_interval_seconds;
  const config = normalizeConfig(raw);
  saveConfig(paths, config);
  const health = await probeHealth(serverUrl, io.fetchImpl);
  let catalog: { updated: boolean; version?: number; error?: string };
  try {
    const refreshed = await refreshCatalog({ config, paths, fetchImpl: io.fetchImpl, timeoutMs: 3000 });
    catalog = { updated: refreshed.updated, version: refreshed.version, error: refreshed.error };
    if (refreshed.catalog) {
      config.catalog = { version: refreshed.catalog.version, fetched_at: new Date().toISOString() };
      saveConfig(paths, config);
    }
  } catch {
    catalog = { updated: false, error: 'catalog_failed' };
  }
  const result = {
    ok: true,
    config_path: paths.configPath,
    data_dir: paths.dataDir,
    server_url: serverUrl,
    device_name: deviceName,
    device_id: deviceId,
    device_token: maskToken(tokenRaw),
    salt_generated: saltGenerated,
    interval_seconds: config.interval_seconds,
    health,
    catalog,
  };
  if (flagBool(flags, 'json')) printJson(io, result);
  else {
    printLine(io, 'TokenPulse initialized');
    printLine(io, `config: ${result.config_path}`);
    printLine(io, `server: ${result.server_url} (health: ${health.ok ? 'ok' : `unreachable (${health.error ?? health.status})`})`);
    printLine(io, `device: ${deviceName} (${deviceId})`);
    printLine(io, `token: ${result.device_token}`);
    printLine(io, `salt: ${saltGenerated ? 'generated' : 'kept existing'} (not printed)`);
    printLine(io, `interval: ${config.interval_seconds}s`);
    printLine(io, `catalog: version=${catalog.version ?? 'default'} ${catalog.updated ? '(updated)' : catalog.error ? `(${catalog.error}; using built-in defaults)` : '(unchanged)'}`);
  }
  return 0;
}

async function cmdDoctor(ctx: CliContext): Promise<number> {
  const config = loadConfig(ctx.paths, ctx.env);
  const engine = engineFor(ctx, config);
  try {
    const report = await engine.doctor();
    if (flagBool(ctx.flags, 'json')) printJson(ctx.io, report);
    else formatDoctorHuman(ctx.io, report);
    return 0;
  } finally {
    engine.close();
  }
}

async function cmdStatus(ctx: CliContext): Promise<number> {
  const config = loadConfig(ctx.paths, ctx.env);
  const engine = engineFor(ctx, config);
  try {
    const status = engine.status();
    const result = { ...status, daemon: daemonStatus(ctx.paths) };
    if (flagBool(ctx.flags, 'json')) printJson(ctx.io, result);
    else formatStatusHuman(ctx.io, result);
    return 0;
  } finally {
    engine.close();
  }
}

async function cmdScan(ctx: CliContext): Promise<number> {
  const { io, flags, paths, env } = ctx;
  if (!flagBool(flags, 'once')) throw new CliUsageError('scan requires --once (e.g. token-pulse scan --once)');
  const harnessRaw = flagString(flags, 'harness');
  const harnessId = harnessRaw ? resolveHarnessId(harnessRaw) : undefined;
  if (harnessRaw !== undefined && !isValidHarnessId(harnessId ?? '')) throw new CliUsageError('--harness: invalid harness id');
  const config = loadConfig(paths, env);
  const engine = engineFor(ctx, config);
  try {
    const dryRun = flagBool(flags, 'dry-run');
    const noSync = flagBool(flags, 'no-sync');
    let round: RoundResult;
    if (dryRun) {
      round = { scan: await engine.scanOnce({ harnessId, dryRun: true }) };
    } else {
      round = await engine.runRound({ harnessId, noSync, catalogTimeoutMs: 3000 });
    }
    if (flagBool(flags, 'json')) printJson(io, round);
    else formatRoundHuman(io, round);
    return 0;
  } finally {
    engine.close();
  }
}

async function cmdLocal(ctx: CliContext): Promise<number> {
  const { io, flags, paths, env, cwd } = ctx;
  const portRaw = flagString(flags, 'port');
  let port = LOCAL_DEFAULT_PORT;
  if (portRaw !== undefined) {
    const n = Number(portRaw);
    if (!Number.isInteger(n) || n < 0 || n > 65535) throw new CliUsageError('--port must be an integer between 0 and 65535');
    port = n;
  }
  const intervalRaw = flagString(flags, 'interval');
  let interval = DEFAULT_INTERVAL_SECONDS;
  if (intervalRaw !== undefined) {
    const n = Number(intervalRaw);
    if (!Number.isInteger(n) || n < 1 || n > 86400) throw new CliUsageError('--interval must be an integer between 1 and 86400');
    interval = n;
  }
  const webDirRaw = flagString(flags, 'web-dir');
  if (webDirRaw === '') throw new CliUsageError('--web-dir requires a directory');
  const noWeb = flagBool(flags, 'no-web');
  const once = flagBool(flags, 'once');
  const json = flagBool(flags, 'json');
  const parentPidRaw = flagString(flags, 'parent-pid');
  let parentPid: number | undefined;
  if (parentPidRaw !== undefined) {
    const n = Number(parentPidRaw);
    if (!Number.isInteger(n) || n < 1) throw new CliUsageError('--parent-pid must be a positive integer');
    parentPid = n;
  }
  const noOpen = flagBool(flags, 'no-open') || once || json;
  const noCloudSync = flagBool(flags, 'no-cloud-sync');
  const lanFlag = flagBool(flags, 'lan');
  const noLanFlag = flagBool(flags, 'no-lan');
  if (lanFlag && noLanFlag) throw new CliUsageError('--lan and --no-lan cannot be used together');
  let lanEnabled: boolean | undefined;
  if (lanFlag) lanEnabled = true;
  else if (noLanFlag) lanEnabled = false;
  else {
    const envLan = (env.TOKEN_PULSE_LAN ?? '').trim().toLowerCase();
    if (envLan === '1' || envLan === 'true' || envLan === 'yes' || envLan === 'on') lanEnabled = true;
    else if (envLan === '0' || envLan === 'false' || envLan === 'no' || envLan === 'off') lanEnabled = false;
  }
  const cloudUrlRaw = flagString(flags, 'cloud-url');
  const cloudTokenRaw = flagString(flags, 'cloud-token');
  let cloudSync: Partial<CloudSyncConfig> | null | undefined;
  if (noCloudSync) {
    cloudSync = null;
  } else if (cloudUrlRaw !== undefined || cloudTokenRaw !== undefined) {
    const cloudUrl = (cloudUrlRaw ?? '').trim();
    const cloudToken = (cloudTokenRaw ?? '').trim();
    if (!cloudUrl || !cloudToken) throw new CliUsageError('--cloud-url and --cloud-token must be passed together');
    cloudSync = { server_url: cloudUrl, device_token: cloudToken };
  }
  const log = (line: string): void => {
    io.stdout(line.endsWith('\n') ? line : line + '\n');
  };
  // Keep --json stdout machine-readable: session/engine log lines are informational only.
  const sessionLog = json ? (): void => {} : log;

  let session: LocalSession;
  try {
    session = await startLocalSession({
      paths,
      port,
      intervalSeconds: interval,
      webDir: noWeb ? null : webDirRaw,
      env,
      platform: io.platform,
      cwd,
      homeDir: io.homeDir,
      fetchImpl: io.fetchImpl,
      now: io.now,
      log: sessionLog,
      cloudSync,
      lanEnabled,
    });
  } catch (error) {
    if (error instanceof LocalModeError) {
      io.stderr('error: ' + error.message + '\n');
      return 1;
    }
    throw error;
  }

  const summary = {
    ok: true,
    mode: 'local' as const,
    server_url: session.serverUrl,
    web_ui_url: session.webUiUrl,
    web_root: session.webRoot,
    data_dir: session.localPaths.dataDir,
    config_path: session.localPaths.configPath,
    device_name: session.deviceName,
    device_id: session.deviceId,
    read_token: maskToken(session.readToken),
    device_token: maskToken(session.deviceToken),
    interval_seconds: session.intervalSeconds,
    lan_enabled: session.lanEnabled,
    lan_urls: session.lanUrls,
    cloud_sync: session.cloudSync
      ? {
          enabled: true,
          source: session.cloudSyncSource,
          server_url: session.cloudSync.server_url,
          device_id: session.cloudSync.device_id ?? null,
          device_name: session.cloudSync.device_name ?? null,
        }
      : { enabled: false },
  };

  if (once) {
    try {
      const round = await session.runOnce();
      if (json) printJson(io, { ...summary, round });
      else {
        printLine(io, 'TokenPulse local mode (one round)');
        printLine(io, 'server: ' + session.serverUrl + (session.webUiUrl ? ' (dashboard: ' + session.webUiUrl + ')' : ' (API only)'));
        printLine(io, 'data: ' + session.localPaths.dataDir);
        printLine(io, 'device: ' + session.deviceName + ' (' + session.deviceId + ')');
        formatRoundHuman(io, round);
      }
    } finally {
      await session.close();
    }
    return 0;
  }

  if (json) printJson(io, { ...summary, running: true });
  else {
    printLine(io, 'TokenPulse local mode');
    printLine(io, 'server: ' + session.serverUrl);
    printLine(
      io,
      session.webUiUrl
        ? 'dashboard: ' + session.webUiUrl
        : 'dashboard: not served (no Flutter web build found; pass --web-dir <dir> or run `flutter build web`)',
    );
    printLine(io, 'data: ' + session.localPaths.dataDir);
    printLine(io, 'device: ' + session.deviceName + ' (' + session.deviceId + ')');
    printLine(io, 'interval: ' + session.intervalSeconds + 's  (Ctrl+C to stop)');
    if (session.lanEnabled) {
      if (session.lanUrls.length > 0) {
        printLine(io, 'lan: enabled (same Wi-Fi) — phone server: ' + session.lanUrls.join(', '));
        printLine(io, 'lan read token: ' + session.readToken);
      } else {
        printLine(io, 'lan: enabled but no LAN IPv4 address was found; connect this computer to Wi-Fi or Ethernet');
      }
    } else {
      printLine(io, 'lan: off (loopback only; enable from the dashboard or with --lan)');
    }
    if (session.cloudSync) {
      printLine(io, 'cloud sync: ' + session.cloudSync.server_url + ' (hybrid mode; local database stays primary)');
    } else {
      printLine(io, 'cloud sync: off (pure local mode; nothing leaves this computer)');
    }
  }
  if (!noOpen && session.webUiUrl) {
    const opened = openLocalDashboard(session.webUiUrl, io.platform ?? process.platform);
    if (!opened) printLine(io, 'could not open a browser automatically; open the dashboard URL above manually');
  }

  const loop = startLocalLoop(session, {
    intervalSeconds: session.intervalSeconds,
    onRound: (round) => {
      const t = round.scan.totals;
      const s = round.sync;
      let line = 'round ' + round.scan.scanned_at + ': records=' + t.records + ' enqueued=' + t.enqueued;
      if (s) {
        line += ' sync_inserted=' + s.inserted + ' sync_dedup=' + s.deduplicated;
        if (s.error) line += ' sync_error=' + s.error;
      }
      if (round.catalog?.error) line += ' catalog_error=' + round.catalog.error;
      const c = round.cloud_sync;
      if (c) {
        line += ' cloud_inserted=' + c.inserted + ' cloud_pending=' + c.pending;
        if (c.error) line += ' cloud_error=' + c.error;
      }
      printLine(io, line);
    },
    onError: (error) => {
      io.stderr('round failed: ' + (error instanceof Error ? error.message : String(error)) + '\n');
    },
  });

  void loop.runNow();

  await new Promise<void>((resolve) => {
    let finished = false;
    let parentTimer: NodeJS.Timeout | null = null;
    const finish = (): void => {
      if (finished) return;
      finished = true;
      process.removeListener('SIGINT', finish);
      process.removeListener('SIGTERM', finish);
      if (parentTimer) {
        clearInterval(parentTimer);
        parentTimer = null;
      }
      void Promise.resolve(loop.stop())
        .catch(() => {})
        .then(() => session.close())
        .catch(() => {})
        .finally(() => resolve());
    };
    process.once('SIGINT', finish);
    process.once('SIGTERM', finish);
    if (parentPid !== undefined) {
      parentTimer = setInterval(() => {
        if (!isProcessAlive(parentPid)) finish();
      }, 1000);
      parentTimer.unref?.();
    }
  });
  return 0;
}

/**
 * Clear hybrid cloud-sync markers after a full local rescan so every event is re-uploaded with
 * its device-independent source_key_hash. Safe to run while the local backend is serving: it only
 * touches local_cloud_sync and backs up server.sqlite with VACUUM INTO first.
 */
async function cmdLocalResyncCloud(ctx: CliContext): Promise<number> {
  const { io, flags, paths } = ctx;
  const dryRun = flagBool(flags, 'dry-run');
  const yes = flagBool(flags, 'yes');
  const rescan = flagBool(flags, 'rescan');
  if (!dryRun && !yes) {
    throw new CliUsageError('local resync-cloud requires --yes (or --dry-run to inspect counts)');
  }
  const localPaths = resolveLocalPaths(paths);
  const dbPath = path.join(localPaths.dataDir, 'server.sqlite');
  if (!existsSync(dbPath)) {
    throw new CliUsageError(`local database not found at ${dbPath}; run token-pulse local once first`);
  }
  const db = new DatabaseSync(dbPath);
  try {
    db.exec('PRAGMA busy_timeout = 5000');
    const hasSyncTable = Boolean(
      db.prepare("SELECT 1 AS present FROM sqlite_master WHERE type = 'table' AND name = 'local_cloud_sync'").get(),
    );
    if (!hasSyncTable) throw new CliUsageError('local_cloud_sync table not found in the local database');
    const count = (sql: string): number => Number((db.prepare(sql).get() as { n?: number } | undefined)?.n ?? 0);
    const eventCount = count('SELECT COUNT(*) AS n FROM usage_events');
    const tracked = count('SELECT COUNT(*) AS n FROM local_cloud_sync');
    const untracked = count(
      'SELECT COUNT(*) AS n FROM usage_events u LEFT JOIN local_cloud_sync s ON s.event_id = u.event_id WHERE s.event_id IS NULL',
    );
    const columns = db.prepare('PRAGMA table_info(usage_events)').all() as Array<{ name?: string }>;
    const hasHashColumn = columns.some((column) => column.name === 'source_key_hash');
    const withHash = hasHashColumn ? count('SELECT COUNT(*) AS n FROM usage_events WHERE source_key_hash IS NOT NULL') : 0;
    const withoutHash = hasHashColumn ? eventCount - withHash : eventCount;
    const statePath = localPaths.statePath;
    const stateFiles = [statePath, `${statePath}-wal`, `${statePath}-shm`, `${statePath}-journal`].filter((file) => existsSync(file));
    let localBackendRunning = false;
    try {
      const localConfig = JSON.parse(readFileSync(localPaths.configPath, 'utf8')) as { server_url?: string };
      if (localConfig.server_url) {
        const response = await fetch(`${localConfig.server_url}/api/v1/local/pair`, { signal: AbortSignal.timeout(1000) });
        if (response.ok) {
          const body = (await response.json()) as { ok?: boolean; mode?: string };
          localBackendRunning = body.ok === true && body.mode === 'local';
        }
      }
    } catch {
      localBackendRunning = false;
    }
    const base = {
      ok: true,
      db_path: dbPath,
      events: eventCount,
      tracked,
      untracked,
      events_with_source_key_hash: withHash,
      events_without_source_key_hash: withoutHash,
      rescan,
      collector_state_files: stateFiles.map((file) => path.basename(file)),
      local_backend_running: localBackendRunning,
    };
    if (dryRun) {
      if (flagBool(flags, 'json')) printJson(io, { ...base, dry_run: true });
      else {
        printLine(io, 'TokenPulse local resync-cloud (dry run)');
        printLine(io, 'database: ' + dbPath);
        printLine(io, 'events: ' + eventCount + '  sync-markers: ' + tracked + '  untracked: ' + untracked);
        printLine(io, 'source_key_hash: ' + withHash + ' present, ' + withoutHash + ' missing');
        if (rescan) {
          printLine(io, 'collector state files: ' + (stateFiles.length ? stateFiles.map((file) => path.basename(file)).join(', ') : 'none'));
          if (localBackendRunning) printLine(io, 'local backend is running; stop it before --yes --rescan');
        }
        printLine(io, 'no changes written; re-run with --yes to back up and clear the sync markers' + (rescan ? ' and collector state' : ''));
      }
      return 0;
    }
    if (rescan && localBackendRunning) {
      throw new CliUsageError('local backend is still running; stop it before --yes --rescan so the collector state can be cleared safely');
    }
    const stamp = new Date(ctx.io.now ? ctx.io.now() : Date.now()).toISOString().replace(/[-:.TZ]/g, '');
    let backupPath = path.join(localPaths.dataDir, `server.sqlite.bak-${stamp}`);
    for (let suffix = 1; existsSync(backupPath); suffix += 1) {
      backupPath = path.join(localPaths.dataDir, `server.sqlite.bak-${stamp}-${suffix}`);
    }
    db.exec(`VACUUM INTO '${backupPath.replace(/'/g, "''")}'`);
    const result = db.prepare('DELETE FROM local_cloud_sync').run();
    const cleared = Number(result.changes);
    const clearedStateFiles: string[] = [];
    if (rescan) {
      for (const file of stateFiles) {
        unlinkSync(file);
        clearedStateFiles.push(path.basename(file));
      }
    }
    const output = { ...base, dry_run: false, backup_path: backupPath, cleared, cleared_state_files: clearedStateFiles };
    if (flagBool(flags, 'json')) printJson(io, output);
    else {
      printLine(io, 'TokenPulse local resync-cloud');
      printLine(io, 'backup: ' + backupPath);
      printLine(io, 'cleared sync markers: ' + cleared);
      if (rescan) printLine(io, 'cleared collector state: ' + (clearedStateFiles.length ? clearedStateFiles.join(', ') : 'none'));
      printLine(io, 'events queued for the next cloud sync round: ' + eventCount);
      if (withoutHash > 0) {
        printLine(io, rescan
          ? 'note: ' + withoutHash + ' events have no source_key_hash yet; the next local backend start will re-scan all logs and backfill them'
          : 'warning: ' + withoutHash + ' events have no source_key_hash yet; run a full rescan first');
      }
    }
    return 0;
  } finally {
    db.close();
  }
}

async function cmdRescan(ctx: CliContext): Promise<number> {
  const { io, flags, paths, env } = ctx;
  // Validate config before stopping the daemon or touching local state.
  const config = loadConfig(paths, env);
  const before = daemonStatus(paths);
  if (before.running) {
    const stopped = await stopDaemon(paths);
    if (!stopped.stopped && stopped.reason !== 'not_running' && stopped.reason !== 'stale_pid_removed') {
      throw new Error(`could not stop daemon before rescan: ${stopped.reason ?? 'unknown'}`);
    }
  }
  const removedStateFiles: string[] = [];
  let round: RoundResult;
  let daemonRestarted = false;
  let daemonError: string | undefined;
  try {
    for (const candidate of [paths.statePath, `${paths.statePath}-wal`, `${paths.statePath}-shm`, `${paths.statePath}-journal`]) {
      if (existsSync(candidate)) {
        try {
          await unlinkFileWithRetry(candidate);
        } catch (error) {
          const code = (error as NodeJS.ErrnoException).code;
          if (code === 'EBUSY' || code === 'EPERM' || code === 'EACCES') {
            throw new Error(`could not remove ${candidate}: file is locked (${code}); close other collector processes or run \`daemon stop\` and retry`);
          }
          throw error;
        }
        removedStateFiles.push(path.basename(candidate));
      }
    }
    const engine = engineFor(ctx, config);
    try {
      round = await engine.runRound({ catalogTimeoutMs: 3000 });
    } finally {
      engine.close();
    }
  } finally {
    if (before.running) {
      const started = await startDaemon({ paths, cliPath: ctx.cliPath, env });
      daemonRestarted = started.started || started.already_running === true;
      if (!daemonRestarted) daemonError = started.error ?? 'unknown';
    }
  }
  if (flagBool(flags, 'json')) {
    printJson(io, {
      ok: daemonError === undefined,
      daemon_stopped: before.running,
      removed_state_files: removedStateFiles,
      round,
      daemon_restarted: daemonRestarted,
      ...(daemonError ? { daemon_error: daemonError } : {}),
    });
  } else {
    if (removedStateFiles.length > 0) printLine(io, `local state cleared: ${removedStateFiles.join(', ')}`);
    formatRoundHuman(io, round);
    if (before.running) {
      if (daemonRestarted) printLine(io, 'daemon restarted');
      else printLine(io, `daemon restart failed: ${daemonError}`);
    }
  }
  return daemonError === undefined ? 0 : 1;
}

async function cmdDaemon(ctx: CliContext, args: string[]): Promise<number> {
  const sub = args[0];
  const { io, flags, paths, env } = ctx;
  if (!sub || flags.help) {
    printLine(io, COMMAND_HELP.daemon ?? '');
    return sub ? 0 : 2;
  }
  if (sub === 'start') {
    if (flagBool(flags, 'foreground')) {
      const config = loadConfig(paths, env);
      printLine(io, 'daemon running in foreground (Ctrl+C to stop)');
      await runDaemonLoop({ paths, config, env });
      return 0;
    }
    const result = await startDaemon({ paths, cliPath: ctx.cliPath, env });
    const ok = result.started || result.already_running === true;
    if (flagBool(flags, 'json')) printJson(io, { ok, ...result });
    else if (result.already_running) printLine(io, `daemon already running (pid ${result.running_pid})`);
    else if (result.started) printLine(io, `daemon started (pid ${result.pid})`);
    else printLine(io, `daemon failed to start: ${result.error ?? 'unknown'}`);
    return ok ? 0 : 1;
  }
  if (sub === 'stop') {
    const result = await stopDaemon(paths);
    const ok = result.stopped || result.reason === 'not_running' || result.reason === 'stale_pid_removed';
    if (flagBool(flags, 'json')) printJson(io, { ok, ...result });
    else if (result.stopped) printLine(io, `daemon stopped (pid ${result.pid})`);
    else if (result.reason === 'not_running') printLine(io, 'daemon is not running');
    else if (result.reason === 'stale_pid_removed') printLine(io, `removed stale pidfile (pid ${result.pid})`);
    else printLine(io, `daemon stop failed: ${result.reason ?? 'unknown'}`);
    return ok ? 0 : 1;
  }
  if (sub === 'status') {
    const status = daemonStatus(paths);
    if (flagBool(flags, 'json')) printJson(io, status);
    else printLine(io, status.running ? `daemon running (pid ${status.pid})` : status.pid ? `daemon not running (stale pid ${status.pid})` : 'daemon not running');
    return 0;
  }
  if (sub === 'run') {
    const config = loadConfig(paths, env);
    await runDaemonLoop({ paths, config, env });
    return 0;
  }
  throw new CliUsageError(`unknown daemon subcommand: ${sub} (expected start|stop|status|run)`);
}

interface HarnessListRow {
  id: string;
  display_name: string;
  base_adapter: string;
  adapter: string;
  enabled: boolean;
  origin: string;
  kind: string;
  builtin: boolean;
  custom: boolean;
  scan_paths: string[];
}

async function cmdHarness(ctx: CliContext, args: string[]): Promise<number> {
  const sub = args[0];
  const { io, flags, paths } = ctx;
  if (!sub || flags.help) {
    printLine(io, COMMAND_HELP.harness ?? '');
    return sub ? 0 : 2;
  }
  if (sub === 'add') {
    const rawId = args[1];
    if (!rawId) throw new CliUsageError('harness add requires <id>');
    const id = resolveHarnessId(rawId);
    if (!isValidHarnessId(id)) throw new CliUsageError(`invalid harness id '${rawId}': must match ^[a-z0-9][a-z0-9-]{1,63}$`);
    const adapterFlag = flagString(flags, 'adapter');
    if (adapterFlag !== undefined && !isBuiltinAdapterName(adapterFlag)) {
      throw new CliUsageError(`invalid --adapter '${adapterFlag}' (expected one of: ${BUILTIN_ADAPTERS.join(', ')})`);
    }
    const pathArgs = flagList(flags, 'path');
    for (const p of pathArgs) {
      const trimmed = p.trim();
      if (!trimmed) throw new CliUsageError('--path must not be empty');
      if (isSensitivePath(trimmed)) throw new CliUsageError(`--path refused: sensitive location (${trimmed})`);
      const resolved = path.resolve(ctx.cwd, trimmed.replace(/^~(?=$|[\\/])/, ctx.paths.userHome));
      const dataDirResolved = path.resolve(paths.dataDir);
      if (resolved === dataDirResolved || resolved.startsWith(dataDirResolved + path.sep)) {
        throw new CliUsageError('--path refused: path is inside the TokenPulse data directory');
      }
    }
    const stored = loadStoredConfig(paths);
    const existing = stored.custom_harnesses.find((c) => c.id === id);
    // Default adapter: explicit flag > existing custom entry > the built-in harness's own adapter > generic-hook.
    const builtinEntry = HARNESS_CATALOG.find((e) => e.id === id);
    const builtinDefault: BuiltinAdapterName =
      !builtinEntry || builtinEntry.adapter === 'planned' || builtinEntry.adapter === 'generic'
        ? 'generic-hook'
        : (builtinEntry.id as BuiltinAdapterName);
    const baseAdapter: BuiltinAdapterName = (adapterFlag as BuiltinAdapterName | undefined) ?? (existing?.base_adapter as BuiltinAdapterName | undefined) ?? builtinDefault;
    const nameFlag = flagString(flags, 'name');
    const entry = {
      id,
      display_name: nameFlag?.trim() || existing?.display_name,
      base_adapter: baseAdapter,
      scan_paths: pathArgs.length > 0 ? pathArgs : existing?.scan_paths,
      enabled: true,
    };
    stored.custom_harnesses = [...stored.custom_harnesses.filter((c) => c.id !== id), entry];
    saveConfig(paths, stored);
    const builtin = (HARNESS_IDS as readonly string[]).includes(id);
    const result = { ok: true, id, updated: Boolean(existing), builtin, harness: entry };
    if (flagBool(flags, 'json')) printJson(io, result);
    else printLine(io, `harness ${id} ${existing ? 'updated' : 'added'} (adapter=${baseAdapter}${entry.scan_paths?.length ? ` paths=${entry.scan_paths.join(', ')}` : ''})`);
    return 0;
  }
  if (sub === 'list') {
    const config = loadStoredConfig(paths);
    const bindings = listHarnessBindings(config);
    const rows: HarnessListRow[] = bindings.map((b) => ({
      id: b.id,
      display_name: b.display_name,
      base_adapter: b.base_adapter,
      adapter: b.base_adapter,
      enabled: b.enabled,
      origin: b.origin,
      kind: b.kind,
      builtin: b.builtin,
      custom: b.catalog_adapter === 'custom',
      scan_paths: b.scan_paths ?? [],
    }));
    if (flagBool(flags, 'json')) printJson(io, { harnesses: rows });
    else {
      for (const row of rows) {
        printLine(io, `${row.id}\t${row.display_name}\t${row.origin}/${row.kind}\tadapter=${row.adapter}\tenabled=${row.enabled}${row.scan_paths.length ? `\tpaths=${row.scan_paths.join(',')}` : ''}`);
      }
    }
    return 0;
  }
  if (sub === 'remove') {
    const rawId = args[1];
    if (!rawId) throw new CliUsageError('harness remove requires <id>');
    const id = resolveHarnessId(rawId);
    const stored = loadStoredConfig(paths);
    const existing = stored.custom_harnesses.find((c) => c.id === id);
    if (existing) {
      stored.custom_harnesses = stored.custom_harnesses.filter((c) => c.id !== id);
      saveConfig(paths, stored);
      if (flagBool(flags, 'json')) printJson(io, { ok: true, removed: true, id });
      else printLine(io, `harness ${id} removed`);
      return 0;
    }
    const builtin = (HARNESS_IDS as readonly string[]).includes(id);
    if (builtin) {
      const result = { ok: true, removed: false, id, reason: 'builtin_not_removable', message: 'built-in harnesses cannot be removed; use harness add to override scan paths' };
      if (flagBool(flags, 'json')) printJson(io, result);
      else printLine(io, result.message);
      return 0;
    }
    const result = { ok: false, removed: false, id, error: 'not_found' };
    if (flagBool(flags, 'json')) printJson(io, result);
    else printLine(io, `harness ${id} not found`);
    return 1;
  }
  throw new CliUsageError(`unknown harness subcommand: ${sub} (expected add|list|remove)`);
}

async function cmdVendorMap(ctx: CliContext, args: string[]): Promise<number> {
  const sub = args[0];
  const { io, flags, paths } = ctx;
  if (!sub || flags.help) {
    printLine(io, COMMAND_HELP['vendor-map'] ?? '');
    return sub ? 0 : 2;
  }
  if (sub === 'add') {
    const hostRaw = flagString(flags, 'host');
    const aliasRaw = flagString(flags, 'alias');
    if (!hostRaw && !aliasRaw) throw new CliUsageError('vendor-map add requires --host or --alias');
    const vendor = flagString(flags, 'vendor');
    if (!vendor || !vendor.trim()) throw new CliUsageError('--vendor is required');
    const providerType = flagString(flags, 'provider-type');
    if (!providerType) throw new CliUsageError(`--provider-type is required (${PROVIDER_TYPES.join('|')})`);
    const raw: Record<string, unknown> = { vendor: vendor.trim(), provider_type: providerType };
    if (hostRaw) raw.host = hostRaw.trim().toLowerCase();
    if (aliasRaw) raw.alias = aliasRaw.trim().toLowerCase();
    const multiplierRaw = flagString(flags, 'multiplier');
    if (multiplierRaw !== undefined) {
      const m = Number(multiplierRaw);
      if (!Number.isFinite(m)) throw new CliUsageError('--multiplier must be a positive number');
      raw.multiplier = m;
    }
    let entry: VendorMapEntry;
    try {
      entry = VendorMapEntrySchema.parse(raw) as VendorMapEntry;
    } catch (error) {
      const message = error instanceof Error ? error.message.split('\n')[0] ?? 'invalid entry' : 'invalid entry';
      throw new CliUsageError(`invalid vendor-map entry: ${message}`);
    }
    const stored = loadStoredConfig(paths);
    const before = stored.vendor_map.length;
    const filtered = stored.vendor_map.filter((e) => !((entry.host !== undefined && e.host === entry.host) || (entry.alias !== undefined && e.alias === entry.alias)));
    stored.vendor_map = [...filtered, entry];
    saveConfig(paths, stored);
    const result = { ok: true, entry, replaced: filtered.length < before };
    if (flagBool(flags, 'json')) printJson(io, result);
    else printLine(io, `vendor-map ${result.replaced ? 'updated' : 'added'}: ${entry.host ? `host=${entry.host}` : `alias=${entry.alias}`} -> ${entry.vendor} (${entry.provider_type})${entry.multiplier !== undefined ? ` x${entry.multiplier}` : ''}`);
    return 0;
  }
  if (sub === 'list') {
    const stored = loadStoredConfig(paths);
    if (flagBool(flags, 'json')) printJson(io, { vendor_map: stored.vendor_map });
    else if (stored.vendor_map.length === 0) printLine(io, '(vendor map is empty)');
    else {
      for (const e of stored.vendor_map) {
        printLine(io, `${e.host ? `host=${e.host}` : `alias=${e.alias}`}\t${e.vendor}\t${e.provider_type}${e.multiplier !== undefined ? `\tx${e.multiplier}` : ''}`);
      }
    }
    return 0;
  }
  if (sub === 'remove') {
    const hostRaw = flagString(flags, 'host');
    const aliasRaw = flagString(flags, 'alias');
    if (!hostRaw && !aliasRaw) throw new CliUsageError('vendor-map remove requires --host or --alias');
    const host = hostRaw?.trim().toLowerCase();
    const alias = aliasRaw?.trim().toLowerCase();
    const stored = loadStoredConfig(paths);
    const kept = stored.vendor_map.filter((e) => !((host !== undefined && e.host === host) || (alias !== undefined && e.alias === alias)));
    const removed = stored.vendor_map.length - kept.length;
    if (removed === 0) {
      if (flagBool(flags, 'json')) printJson(io, { ok: false, removed: 0, error: 'not_found' });
      else printLine(io, 'vendor-map entry not found');
      return 1;
    }
    stored.vendor_map = kept;
    saveConfig(paths, stored);
    if (flagBool(flags, 'json')) printJson(io, { ok: true, removed });
    else printLine(io, `vendor-map entry removed (${removed})`);
    return 0;
  }
  throw new CliUsageError(`unknown vendor-map subcommand: ${sub} (expected add|list|remove)`);
}

function hookError(io: CliIO, code: string, message: string): number {
  printLine(io, JSON.stringify({ ok: false, error: { code, message } }));
  return code === 'validation_error' ? 2 : 1;
}

async function cmdIngestHook(ctx: CliContext): Promise<number> {
  const { io, flags, paths, env } = ctx;
  const jsonFlag = flags.json;
  let rawText: string;
  if (typeof jsonFlag === 'string') rawText = jsonFlag;
  else if (jsonFlag === true) return hookError(io, 'validation_error', '--json requires a payload argument');
  else {
    try {
      rawText = await (io.readStdin ? io.readStdin() : readStdinDefault());
    } catch {
      return hookError(io, 'validation_error', 'failed to read stdin');
    }
  }
  if (!rawText.trim()) return hookError(io, 'validation_error', 'empty input: expected one JSON payload on stdin or via --json');
  let payload: unknown;
  try {
    payload = JSON.parse(rawText);
  } catch {
    return hookError(io, 'validation_error', 'invalid JSON payload');
  }
  let config: CollectorConfig;
  try {
    config = loadConfig(paths, env);
  } catch (error) {
    const code = error instanceof ConfigError ? error.code : 'error';
    return hookError(io, code, error instanceof Error ? error.message : 'config error');
  }
  const engine = engineFor(ctx, config);
  try {
    const harnessFlag = flagString(flags, 'harness');
    const result = await ingestHook(engine, payload, {
      harnessId: harnessFlag,
      env,
      platform: io.platform,
      nowMs: io.now ? io.now() : undefined,
      sync: flagBool(flags, 'sync'),
    });
    printLine(io, JSON.stringify(result));
    return 0;
  } catch (error) {
    if (error instanceof HookValidationError) return hookError(io, 'validation_error', error.message);
    if (error instanceof EngineError) return hookError(io, error.code, error.message);
    if (error instanceof ConfigError) return hookError(io, error.code, error.message);
    return hookError(io, 'error', error instanceof Error ? error.message : 'internal error');
  } finally {
    engine.close();
  }
}

// ——— Entry point ———

export async function runCli(argv: string[], io: CliIO): Promise<number> {
  const env = io.env ?? process.env;
  const cwd = io.cwd ?? process.cwd();
  const jsonPayloadMode = argv.includes('ingest-hook');
  let parsed: ParsedArgs;
  try {
    parsed = parseArgs(argv, jsonPayloadMode);
  } catch (error) {
    io.stderr(`error: ${error instanceof Error ? error.message : 'invalid arguments'}\n`);
    return 2;
  }
  const { positionals, flags } = parsed;
  const command = positionals[0];
  if (flags.config === true) {
    io.stderr('error: --config requires a path\n');
    return 2;
  }
  const configArg = flagString(flags, 'config');
  if (!command) {
    if (flags.version) {
      printLine(io, VERSION);
      return 0;
    }
    printLine(io, ROOT_HELP);
    return 0;
  }
  if (command === 'version') {
    if (flagBool(flags, 'json')) printJson(io, { name: 'token-pulse', version: VERSION });
    else printLine(io, VERSION);
    return 0;
  }
  if (command === 'help') {
    const target = positionals[1];
    if (target) {
      const text = COMMAND_HELP[target];
      if (!text) {
        io.stderr(`error: unknown command '${target}'\n`);
        return 2;
      }
      printLine(io, text);
    } else printLine(io, ROOT_HELP);
    return 0;
  }
  const knownCommands = new Set(['init', 'local', 'doctor', 'status', 'scan', 'rescan', 'daemon', 'harness', 'vendor-map', 'ingest-hook']);
  if (!knownCommands.has(command)) {
    io.stderr(`error: unknown command '${command}'\nRun 'token-pulse --help' for usage.\n`);
    return 2;
  }
  if (flagBool(flags, 'help')) {
    printLine(io, COMMAND_HELP[command] ?? ROOT_HELP);
    return 0;
  }
  if (flagBool(flags, 'version') && command !== 'version') {
    printLine(io, VERSION);
    return 0;
  }
  let paths: ResolvedPaths;
  try {
    paths = resolvePaths({ configArg, env, cwd, userHome: io.homeDir });
  } catch (error) {
    io.stderr(`error: ${error instanceof Error ? error.message : 'invalid config path'}\n`);
    return 2;
  }
  const defaultCliPath = path.join(path.dirname(fileURLToPath(import.meta.url)), 'cli.js');
  const ctx: CliContext = { io, env, cwd, flags, paths, cliPath: io.cliPath ?? defaultCliPath };
  try {
    switch (command) {
      case 'init':
        return await cmdInit(ctx);
      case 'local':
        if (positionals[1] === 'resync-cloud') return await cmdLocalResyncCloud(ctx);
        return await cmdLocal(ctx);
      case 'doctor':
        return await cmdDoctor(ctx);
      case 'status':
        return await cmdStatus(ctx);
      case 'scan':
        return await cmdScan(ctx);
      case 'rescan':
        return await cmdRescan(ctx);
      case 'daemon':
        return await cmdDaemon(ctx, positionals.slice(1));
      case 'harness':
        return await cmdHarness(ctx, positionals.slice(1));
      case 'vendor-map':
        return await cmdVendorMap(ctx, positionals.slice(1));
      case 'ingest-hook':
        return await cmdIngestHook(ctx);
      default:
        io.stderr(`error: unknown command '${command}'\n`);
        return 2;
    }
  } catch (error) {
    if (error instanceof CliUsageError) {
      io.stderr(`error: ${error.message}\n`);
      return 2;
    }
    if (error instanceof ConfigError) {
      io.stderr(`error: ${error.code}: ${error.message}\n`);
      return error.code.startsWith('invalid_') ? 2 : 1;
    }
    if (error instanceof EngineError) {
      io.stderr(`error: ${error.code}: ${error.message}\n`);
      return 1;
    }
    io.stderr(`error: ${error instanceof Error ? error.message : 'unexpected error'}\n`);
    return 1;
  }
}

export { ROOT_HELP, COMMAND_HELP };
