// TokenPulse cloud collector daemon helper for the local launcher.
// Pure(ish) functions so the launcher wiring can be unit tested without touching ~/.token-pulse.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export const CLOUD_DAEMON_STATUSES = Object.freeze(['running', 'started', 'skipped', 'error']);

/** Parse launcher CLI arguments (--ensure, --status, --config <dir|config.json>). */
export function parseLauncherArgs(argv) {
  const out = { ensure: false, status: false, configArg: undefined, configError: null };
  const list = Array.isArray(argv) ? argv : [];
  for (let i = 0; i < list.length; i += 1) {
    const token = list[i];
    if (token === '--ensure') out.ensure = true;
    else if (token === '--status') out.status = true;
    else if (token === '--config') {
      const next = list[i + 1];
      if (next === undefined || next.startsWith('--')) out.configError = '--config requires a path';
      else {
        out.configArg = next;
        i += 1;
      }
    } else if (token.startsWith('--config=')) {
      const value = token.slice('--config='.length).trim();
      if (!value) out.configError = '--config requires a path';
      else out.configArg = value;
    }
  }
  return out;
}

/**
 * Resolve the data directory the same way packages/collector/src/config.ts resolvePaths does,
 * plus a launcher-only TOKEN_PULSE_DATA_DIR alias. Precedence:
 * --config <dir|config.json> > TOKEN_PULSE_DATA_DIR > TOKEN_PULSE_HOME > <home>/.token-pulse.
 */
export function resolveLauncherPaths({ configArg, env = process.env, cwd = process.cwd(), userHome = os.homedir() } = {}) {
  let dataDir;
  let configPath;
  const arg = typeof configArg === 'string' ? configArg.trim() : '';
  if (arg) {
    const resolved = path.resolve(cwd, arg);
    if (arg.toLowerCase().endsWith('.json')) {
      configPath = resolved;
      dataDir = path.dirname(resolved);
    } else {
      dataDir = resolved;
    }
  } else {
    const dataDirEnv = typeof env.TOKEN_PULSE_DATA_DIR === 'string' ? env.TOKEN_PULSE_DATA_DIR.trim() : '';
    const homeEnv = typeof env.TOKEN_PULSE_HOME === 'string' ? env.TOKEN_PULSE_HOME.trim() : '';
    if (dataDirEnv) dataDir = path.resolve(cwd, dataDirEnv);
    else if (homeEnv) dataDir = path.resolve(cwd, homeEnv);
    else dataDir = path.join(userHome, '.token-pulse');
  }
  const resolvedConfigPath = configPath ?? path.join(dataDir, 'config.json');
  return {
    dataDir,
    configPath: resolvedConfigPath,
    pidPath: path.join(dataDir, 'daemon.pid'),
    daemonLogPath: path.join(dataDir, 'daemon.log'),
    localJsonPath: path.join(dataDir, 'local', 'local.json'),
    launcherLogPath: path.join(dataDir, 'local-backend.log'),
    launcherPidPath: path.join(dataDir, 'launcher.pid'),
  };
}

/** Same normalization rules as collector normalizeServerUrl; returns {ok,url} or {ok:false,reason}. */
export function normalizeServerUrl(input) {
  const raw = String(input ?? '').trim();
  if (!raw) return { ok: false, reason: 'missing_server_url' };
  let url;
  try {
    url = new URL(raw);
  } catch {
    return { ok: false, reason: 'invalid_server_url' };
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return { ok: false, reason: 'invalid_server_url' };
  if (url.username || url.password || url.search || url.hash) return { ok: false, reason: 'invalid_server_url' };
  const pathname = url.pathname.replace(/\/+$/, '');
  return { ok: true, url: `${url.protocol}//${url.host}${pathname}` };
}

function readJsonObject(filePath) {
  if (!existsSync(filePath)) return { exists: false, ok: false, value: null };
  try {
    const parsed = JSON.parse(readFileSync(filePath, 'utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return { exists: true, ok: false, value: null };
    return { exists: true, ok: true, value: parsed };
  } catch {
    return { exists: true, ok: false, value: null };
  }
}

/**
 * Determine whether the collector cloud daemon is configured. Mirrors collector config:
 * config.json must exist, and env TOKEN_PULSE_SERVER_URL / TOKEN_PULSE_DEVICE_TOKEN override its fields.
 * The returned target contains device_token and must never be exposed in status/health responses.
 */
export function readCloudConfig({ configPath, env = process.env } = {}) {
  const file = readJsonObject(configPath);
  if (!file.exists) return { configured: false, reason: 'no_cloud_config' };
  if (!file.ok) return { configured: false, reason: 'cloud_config_invalid' };
  const raw = file.value;
  const envUrlRaw = typeof env.TOKEN_PULSE_SERVER_URL === 'string' ? env.TOKEN_PULSE_SERVER_URL.trim() : '';
  const envToken = typeof env.TOKEN_PULSE_DEVICE_TOKEN === 'string' ? env.TOKEN_PULSE_DEVICE_TOKEN.trim() : '';
  const fileUrlRaw = typeof raw.server_url === 'string' ? raw.server_url.trim() : '';
  const fileToken = typeof raw.device_token === 'string' ? raw.device_token.trim() : '';
  const urlRaw = envUrlRaw || fileUrlRaw;
  const token = envToken || fileToken;
  if (!urlRaw || !token) return { configured: false, reason: 'no_cloud_config' };
  const normalized = normalizeServerUrl(urlRaw);
  if (!normalized.ok) return { configured: false, reason: 'cloud_config_invalid' };
  return {
    configured: true,
    raw,
    target: {
      server_url: normalized.url,
      device_token: token,
      source: envUrlRaw || envToken ? 'env' : 'config',
    },
  };
}

function normalizeCloudSyncTarget(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const urlRaw = typeof raw.server_url === 'string' ? raw.server_url.trim() : '';
  const token = typeof raw.device_token === 'string' ? raw.device_token.trim() : '';
  if (!urlRaw || !token) return null;
  const normalized = normalizeServerUrl(urlRaw);
  if (!normalized.ok) return null;
  return { server_url: normalized.url, device_token: token };
}

/**
 * Mirror packages/collector/src/local-sync.ts resolveCloudSyncConfig() for a local-mode
 * collector launched by this helper (no explicit --cloud-url/--cloud-token flags).
 * Precedence: TOKEN_PULSE_CLOUD_SYNC_URL + TOKEN_PULSE_CLOUD_SYNC_TOKEN > local.json cloud_sync > base config.json.
 */
export function resolveLocalSyncTarget({ dataPaths, env = process.env, baseRaw } = {}) {
  const envUrl = typeof env.TOKEN_PULSE_CLOUD_SYNC_URL === 'string' ? env.TOKEN_PULSE_CLOUD_SYNC_URL.trim() : '';
  const envToken = typeof env.TOKEN_PULSE_CLOUD_SYNC_TOKEN === 'string' ? env.TOKEN_PULSE_CLOUD_SYNC_TOKEN.trim() : '';
  if (envUrl && envToken) {
    const fromEnv = normalizeCloudSyncTarget({ server_url: envUrl, device_token: envToken });
    if (fromEnv) return { target: fromEnv, source: 'env' };
  }
  const localRaw = dataPaths?.localJsonPath ? readJsonObject(dataPaths.localJsonPath) : { ok: false, value: null };
  if (localRaw.ok) {
    const stored = normalizeCloudSyncTarget(localRaw.value.cloud_sync);
    if (stored) return { target: stored, source: 'stored' };
  }
  const base = normalizeCloudSyncTarget(baseRaw);
  if (base) return { target: base, source: 'config' };
  return { target: null, source: 'none' };
}

function sameCloudTarget(a, b) {
  return !!(a && b && a.server_url === b.server_url && a.device_token === b.device_token);
}

export function isProcessAlive(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return !!error && error.code === 'EPERM';
  }
}

export function readDaemonPid(pidPath) {
  try {
    const text = readFileSync(pidPath, 'utf8').trim();
    if (!text) return null;
    const pid = Number(text.split(/\r?\n/)[0].trim());
    if (Number.isInteger(pid) && pid > 0) return pid;
  } catch {
    /* missing / unreadable pidfile */
  }
  return null;
}

/** Same semantics as packages/collector/src/daemon.ts daemonStatus(): pidfile + liveness check. */
export function readDaemonStatus({ pidPath, isAlive = isProcessAlive } = {}) {
  const pid = readDaemonPid(pidPath);
  if (pid === null) return { pid: null, running: false };
  if (isAlive(pid)) return { pid, running: true };
  return { pid, running: false, stale_pid: true };
}

export function redactSecrets(text, secrets = []) {
  let out = String(text ?? '');
  for (const secret of secrets) {
    const token = typeof secret === 'string' ? secret.trim() : '';
    if (token.length >= 3) out = out.split(token).join('***');
  }
  return out;
}

/** Spawn the collector CLI to start the cloud daemon using the same config.json. Never throws. */
export function runDaemonStart({
  cliPath,
  configPath,
  cwd = process.cwd(),
  env = process.env,
  secret,
  timeoutMs = 60000,
  spawnSyncImpl = spawnSync,
} = {}) {
  let result;
  try {
    result = spawnSyncImpl(process.execPath, [cliPath, '--config', configPath, 'daemon', 'start', '--json'], {
      cwd,
      encoding: 'utf8',
      timeout: timeoutMs,
      windowsHide: true,
      env: { ...env },
    });
  } catch (error) {
    return {
      status: 'error',
      reason: 'daemon_start_failed',
      message: redactSecrets(error instanceof Error ? error.message : String(error), [secret]).slice(0, 400),
    };
  }
  if (result && result.error) {
    const code = result.error.code;
    return {
      status: 'error',
      reason: code === 'ETIMEDOUT' ? 'daemon_start_timeout' : 'daemon_start_failed',
      message: redactSecrets(result.error.message, [secret]).slice(0, 400),
    };
  }
  const stdout = typeof result?.stdout === 'string' ? result.stdout : '';
  const stderr = typeof result?.stderr === 'string' ? result.stderr : '';
  let parsed = null;
  const parseObject = (text) => {
    try {
      const obj = JSON.parse(text);
      return obj && typeof obj === 'object' && !Array.isArray(obj) ? obj : null;
    } catch {
      return null;
    }
  };
  // `daemon start --json` prints pretty-printed multi-line JSON, so parse the
  // whole stdout first (optionally embedded after log lines), then fall back to
  // one-object-per-line output.
  const trimmedStdout = stdout.trim();
  if (trimmedStdout) {
    parsed = parseObject(trimmedStdout);
    if (!parsed) {
      const first = trimmedStdout.indexOf('{');
      const last = trimmedStdout.lastIndexOf('}');
      if (first >= 0 && last > first) parsed = parseObject(trimmedStdout.slice(first, last + 1));
    }
  }
  if (!parsed) {
    for (const line of stdout.split(/\r?\n/)) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      const obj = parseObject(trimmed);
      if (obj) {
        parsed = obj;
        break;
      }
    }
  }
  if (result?.status === 0 && parsed && parsed.ok === true) {
    if (parsed.already_running === true) {
      const pid = Number.isInteger(parsed.running_pid) ? parsed.running_pid : undefined;
      return pid !== undefined ? { status: 'running', pid } : { status: 'running' };
    }
    if (parsed.started === true) {
      const pid = Number.isInteger(parsed.pid) ? parsed.pid : undefined;
      return pid !== undefined ? { status: 'started', pid } : { status: 'started' };
    }
  }
  const tail = [stderr.trim(), stdout.trim()]
    .filter(Boolean)
    .join(' | ')
    .split(/\r?\n/)
    .slice(-6)
    .join(' | ');
  const detail = parsed && typeof parsed.error === 'string' ? `error=${parsed.error}` : '';
  const message = [detail, tail].filter(Boolean).join(' ');
  return {
    status: 'error',
    reason: 'daemon_start_failed',
    message: (redactSecrets(message, [secret]) || `cli exited with code ${result?.status ?? 'unknown'}`).slice(0, 400),
  };
}

/**
 * Ensure the cloud collector daemon is running when cloud config is present.
 * Never throws; returns { status: 'running'|'started'|'skipped'|'error', reason?, pid?, message? }.
 * The device token is never placed in the returned object.
 */
export async function ensureCloudDaemon({
  dataPaths,
  env = process.env,
  localBackendRunning = false,
  cliPath,
  cwd = process.cwd(),
  ensureBuiltImpl = () => {},
  startImpl,
  isAlive = isProcessAlive,
} = {}) {
  let secret;
  try {
    const cloud = readCloudConfig({ configPath: dataPaths.configPath, env });
    if (!cloud.configured) return { status: 'skipped', reason: cloud.reason };
    secret = cloud.target.device_token;

    if (localBackendRunning) {
      const local = resolveLocalSyncTarget({ dataPaths, env, baseRaw: cloud.raw });
      if (sameCloudTarget(local.target, cloud.target)) {
        // Local backend already hybrid-syncs to the same cloud; starting the cloud daemon too
        // would scan and upload the same events twice.
        return { status: 'skipped', reason: 'local_hybrid_sync' };
      }
    }

    const daemon = readDaemonStatus({ pidPath: dataPaths.pidPath, isAlive });
    if (daemon.running) return { status: 'running', pid: daemon.pid };

    try {
      await ensureBuiltImpl();
    } catch (error) {
      return {
        status: 'error',
        reason: 'build_failed',
        message: redactSecrets(error instanceof Error ? error.message : String(error), [secret]).slice(0, 400),
      };
    }

    const started = startImpl
      ? await startImpl({ cliPath, configPath: dataPaths.configPath, env, dataPaths })
      : runDaemonStart({ cliPath, configPath: dataPaths.configPath, cwd, env, secret });
    if (!started || typeof started !== 'object') {
      return { status: 'error', reason: 'daemon_start_failed', message: 'no result from daemon start' };
    }
    if (started.status === 'started' || started.status === 'running' || started.status === 'error') {
      const out = { status: started.status };
      if (Number.isInteger(started.pid)) out.pid = started.pid;
      if (typeof started.reason === 'string' && started.reason) out.reason = started.reason;
      if (typeof started.message === 'string' && started.message) {
        out.message = redactSecrets(started.message, [secret]).slice(0, 400);
      }
      return out;
    }
    return { status: 'error', reason: 'daemon_start_failed', message: 'unexpected daemon start result' };
  } catch (error) {
    return {
      status: 'error',
      reason: 'unexpected_error',
      message: redactSecrets(error instanceof Error ? error.message : String(error), [secret]).slice(0, 400),
    };
  }
}

/**
 * Read-only snapshot for /health. Never starts anything, never throws, never exposes token.
 * Keeps an in-memory last result (started / error / local_hybrid_sync skip) while it still applies.
 */
export function peekCloudDaemon({ dataPaths, env = process.env, isAlive = isProcessAlive, last = null } = {}) {
  try {
    const cloud = readCloudConfig({ configPath: dataPaths.configPath, env });
    if (!cloud.configured) return { status: 'skipped', reason: cloud.reason };
    const daemon = readDaemonStatus({ pidPath: dataPaths.pidPath, isAlive });
    if (daemon.running) {
      if (last && last.status === 'started') return { status: 'started', pid: daemon.pid };
      return { status: 'running', pid: daemon.pid };
    }
    if (last && last.status === 'error') {
      const out = { status: 'error' };
      if (last.reason) out.reason = last.reason;
      if (last.message) out.message = last.message;
      return out;
    }
    if (last && last.status === 'skipped' && last.reason === 'local_hybrid_sync') {
      return { status: 'skipped', reason: 'local_hybrid_sync' };
    }
    return { status: 'skipped', reason: 'daemon_not_running' };
  } catch {
    return { status: 'error', reason: 'unexpected_error' };
  }
}

export function cloudDaemonDetail(result) {
  const detail = {};
  if (!result || typeof result !== 'object') return { reason: 'unknown' };
  if (typeof result.reason === 'string' && result.reason) detail.reason = result.reason;
  if (Number.isInteger(result.pid)) detail.pid = result.pid;
  if (typeof result.message === 'string' && result.message) detail.message = result.message;
  return detail;
}

export function normalizeCloudDaemonStatus(result) {
  const status = result && typeof result === 'object' ? result.status : null;
  return CLOUD_DAEMON_STATUSES.includes(status) ? status : 'error';
}

/** Human-readable one-line status for --ensure output (never includes token/server_url). */
export function formatCloudDaemonStatus(result) {
  const r = result || {};
  const pid = Number.isInteger(r.pid) ? ` (pid ${r.pid})` : '';
  switch (r.status) {
    case 'running':
      return `云端采集器：已在运行${pid}`;
    case 'started':
      return `云端采集器：已启动${pid}`;
    case 'skipped':
      if (r.reason === 'local_hybrid_sync') return '云端采集器：已跳过（本机模式正在混合同步到同一云端，避免重复采集）';
      if (r.reason === 'no_cloud_config') return '云端采集器：已跳过（未配置云端 server_url / device_token）';
      if (r.reason === 'cloud_config_invalid') return '云端采集器：已跳过（云端配置无效）';
      if (r.reason === 'daemon_not_running') return '云端采集器：未在运行';
      return `云端采集器：已跳过${r.reason ? `（${r.reason}）` : ''}`;
    case 'error':
      return `云端采集器：启动失败${r.reason ? `（${r.reason}）` : ''}${r.message ? `：${r.message}` : ''}`;
    default:
      return '云端采集器：状态未知';
  }
}
