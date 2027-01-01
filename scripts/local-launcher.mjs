#!/usr/bin/env node
// TokenPulse 本机启动助手：让浏览器/桌面端一键启动本机服务与依赖。
// 仅监听 127.0.0.1，且只接受本机开发来源（localhost / 127.0.0.1）的调用。
import { spawn, spawnSync } from 'node:child_process';
import { closeSync, existsSync, mkdirSync, openSync, readFileSync, readdirSync, statSync, unlinkSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  cloudDaemonDetail,
  ensureCloudDaemon,
  formatCloudDaemonStatus,
  normalizeCloudDaemonStatus,
  parseLauncherArgs,
  peekCloudDaemon,
  resolveLauncherPaths,
} from './local-launcher-cloud.mjs';

const scriptPath = fileURLToPath(import.meta.url);
const repoRoot = path.resolve(path.dirname(scriptPath), '..');
const cliArgs = parseLauncherArgs(process.argv.slice(2));
if (cliArgs.configError) {
  console.error(cliArgs.configError);
  process.exit(2);
}
// Same data directory the collector uses (plus a launcher-only TOKEN_PULSE_DATA_DIR override).
const dataPaths = resolveLauncherPaths({
  configArg: cliArgs.configArg,
  env: process.env,
  cwd: process.cwd(),
  userHome: os.homedir(),
});
const launcherPort = Number(process.env.TOKEN_PULSE_LAUNCHER_PORT || 8790);
const backendPort = Number(process.env.TOKEN_PULSE_LOCAL_PORT || 8787);
const launcherUrl = `http://127.0.0.1:${launcherPort}`;
const backendUrl = `http://127.0.0.1:${backendPort}`;
const cliPath = (process.env.TOKEN_PULSE_LAUNCHER_CLI_PATH || '').trim() || path.join(repoRoot, 'packages', 'collector', 'dist', 'cli.js');
const logFile = dataPaths.launcherLogPath;
const extraOrigins = (process.env.TOKEN_PULSE_LAUNCHER_ORIGINS || '')
  .split(',')
  .map((item) => item.trim())
  .filter(Boolean);

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function isAllowedOrigin(origin) {
  if (!origin) return false;
  if (extraOrigins.includes(origin)) return true;
  try {
    const parsed = new URL(origin);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return false;
    const host = parsed.hostname.toLowerCase();
    return host === 'localhost' || host === '127.0.0.1' || host === '::1' || host === '[::1]';
  } catch {
    return false;
  }
}

function sendJson(res, status, body, origin) {
  const headers = { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' };
  if (origin) {
    headers['Access-Control-Allow-Origin'] = origin;
    headers['Vary'] = 'Origin';
  }
  res.writeHead(status, headers);
  res.end(JSON.stringify(body));
}

async function probeBackend() {
  try {
    const response = await fetch(`${backendUrl}/api/v1/local/pair`, { signal: AbortSignal.timeout(1500) });
    if (!response.ok) return false;
    const data = await response.json();
    return data && data.ok === true && data.mode === 'local';
  } catch {
    return false;
  }
}

async function probeLauncher() {
  try {
    const response = await fetch(`${launcherUrl}/health`, { signal: AbortSignal.timeout(1200) });
    if (!response.ok) return false;
    const data = await response.json();
    return data && data.ok === true && data.app === 'token-pulse-launcher';
  } catch {
    return false;
  }
}

function newestSourceMtime(dir) {
  let newest = 0;
  if (!existsSync(dir)) return newest;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      newest = Math.max(newest, newestSourceMtime(full));
    } else if (entry.name.endsWith('.ts') || entry.name.endsWith('.json')) {
      try {
        newest = Math.max(newest, statSync(full).mtimeMs);
      } catch {
        /* ignore */
      }
    }
  }
  return newest;
}

function distNeedsBuild() {
  if (!existsSync(cliPath)) return true;
  const builtAt = statSync(cliPath).mtimeMs;
  for (const pkg of ['shared', 'server', 'collector']) {
    const srcDir = path.join(repoRoot, 'packages', pkg, 'src');
    if (newestSourceMtime(srcDir) > builtAt) return true;
  }
  return false;
}

function runPnpm(args, label) {
  const result = spawnSync('pnpm', args, {
    cwd: repoRoot,
    shell: true,
    encoding: 'utf8',
    timeout: 300000,
    windowsHide: true,
    env: process.env,
  });
  if (result.error) {
    throw new Error(`${label}失败：${result.error.message}。请确认已安装 Node.js 20+ 与 pnpm。`);
  }
  if (result.status !== 0) {
    const tail = `${result.stdout || ''}${result.stderr || ''}`.trim().split(/\r?\n/).slice(-8).join(' | ');
    throw new Error(`${label}失败（退出码 ${result.status}）${tail ? `：${tail}` : ''}`);
  }
}

function ensureBuilt() {
  if (!existsSync(path.join(repoRoot, 'node_modules'))) {
    runPnpm(['install'], '安装项目依赖');
  }
  if (distNeedsBuild()) {
    runPnpm(['build'], '构建项目');
  }
}

function readLogTail() {
  try {
    return readFileSync(logFile, 'utf8').trim().split(/\r?\n/).slice(-4).join(' | ');
  } catch {
    return '';
  }
}

function spawnBackend() {
  mkdirSync(path.dirname(logFile), { recursive: true });
  const logFd = openSync(logFile, 'a');
  let exitCode = null;
  let child;
  try {
    child = spawn(process.execPath, [cliPath, 'local', '--no-open', '--port', String(backendPort)], {
      cwd: repoRoot,
      detached: true,
      stdio: ['ignore', logFd, logFd],
      windowsHide: true,
      // Keep the local backend on the same data dir the launcher resolved (supports --config /
      // TOKEN_PULSE_DATA_DIR / TOKEN_PULSE_HOME overrides).
      env: { ...process.env, TOKEN_PULSE_HOME: dataPaths.dataDir },
    });
  } finally {
    closeSync(logFd);
  }
  child.once('exit', (code) => {
    exitCode = code ?? 1;
  });
  child.once('error', () => {
    exitCode = 1;
  });
  child.unref();
  return { child, getExitCode: () => exitCode };
}

async function waitForBackend(started, timeoutMs = 25000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await probeBackend()) return;
    const exitCode = started.getExitCode();
    if (exitCode !== null) {
      const tail = readLogTail();
      throw new Error(`本机后端启动后立即退出（退出码 ${exitCode}）${tail ? `：${tail}` : ''}`);
    }
    await sleep(300);
  }
  throw new Error(`本机后端未在 ${Math.round(timeoutMs / 1000)} 秒内就绪，请检查 ${backendPort} 端口是否被占用，或在终端运行 pnpm run local 查看日志`);
}

let launchInFlight = null;
let lastCloudDaemon = null;
let cloudEnsureInFlight = null;

async function launchBackend() {
  if (await probeBackend()) {
    return { ok: true, already_running: true, started: false, port: backendPort, server_url: backendUrl };
  }
  if (!launchInFlight) {
    launchInFlight = (async () => {
      ensureBuilt();
      const started = spawnBackend();
      await waitForBackend(started);
      return { ok: true, already_running: false, started: true, port: backendPort, server_url: backendUrl };
    })().finally(() => {
      launchInFlight = null;
    });
  }
  return launchInFlight;
}

// Ensure the cloud collector daemon is running (when cloud config exists). Never throws.
async function ensureCloudDaemonSafe(localBackendRunning) {
  if (!cloudEnsureInFlight) {
    cloudEnsureInFlight = (async () => {
      let result;
      try {
        result = await ensureCloudDaemon({
          dataPaths,
          env: process.env,
          localBackendRunning,
          cliPath,
          cwd: repoRoot,
          ensureBuiltImpl: ensureBuilt,
        });
      } catch (error) {
        result = { status: 'error', reason: 'unexpected_error', message: error instanceof Error ? error.message : String(error) };
      }
      result = { ...result, status: normalizeCloudDaemonStatus(result) };
      lastCloudDaemon = result;
      return result;
    })().finally(() => {
      cloudEnsureInFlight = null;
    });
  }
  return cloudEnsureInFlight;
}

// Read-only /health view; never exposes server_url or device_token.
function cloudDaemonView() {
  try {
    const snapshot = peekCloudDaemon({ dataPaths, env: process.env, last: lastCloudDaemon });
    const result = { ...snapshot, status: normalizeCloudDaemonStatus(snapshot) };
    return { cloud_daemon: result.status, cloud_daemon_detail: cloudDaemonDetail(result) };
  } catch {
    return { cloud_daemon: 'error', cloud_daemon_detail: { reason: 'unexpected_error' } };
  }
}

function startServer() {
  const server = http.createServer(async (req, res) => {
    const origin = req.headers.origin;
    const allowed = origin ? isAllowedOrigin(origin) : false;
    if (req.method === 'OPTIONS') {
      if (!allowed) {
        sendJson(res, 403, { ok: false, error: 'origin_not_allowed' });
        return;
      }
      res.writeHead(204, {
        'Access-Control-Allow-Origin': origin,
        'Vary': 'Origin',
        'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, X-TokenPulse-Launch',
        'Access-Control-Max-Age': '600',
      });
      res.end();
      return;
    }
    let pathname = '/';
    try {
      pathname = new URL(req.url || '/', launcherUrl).pathname;
    } catch {
      /* keep default */
    }
    if (req.method === 'GET' && pathname === '/health') {
      if (origin && !allowed) {
        sendJson(res, 403, { ok: false, error: 'origin_not_allowed' });
        return;
      }
      sendJson(
        res,
        200,
        {
          ok: true,
          app: 'token-pulse-launcher',
          launcher_port: launcherPort,
          backend_port: backendPort,
          backend_running: await probeBackend(),
          ...cloudDaemonView(),
        },
        allowed ? origin : null,
      );
      return;
    }
    if (req.method === 'POST' && pathname === '/launch') {
      if (!allowed) {
        sendJson(res, 403, { ok: false, error: 'origin_not_allowed', message: '仅允许本机开发页面（localhost / 127.0.0.1）调用本机启动助手' });
        return;
      }
      let result = null;
      let launchError = null;
      try {
        result = await launchBackend();
      } catch (error) {
        launchError = error;
      }
      let localRunning = !!result;
      if (!localRunning) {
        try {
          localRunning = await probeBackend();
        } catch {
          localRunning = false;
        }
      }
      // Cloud daemon maintenance must never break /launch; errors are reported as status only.
      let cloud;
      try {
        cloud = await ensureCloudDaemonSafe(localRunning);
      } catch {
        cloud = { status: 'error', reason: 'unexpected_error' };
      }
      const cloudFields = {
        cloud_daemon: normalizeCloudDaemonStatus(cloud),
        cloud_daemon_detail: cloudDaemonDetail(cloud),
      };
      if (launchError) {
        sendJson(
          res,
          500,
          { ok: false, error: 'launch_failed', message: launchError instanceof Error ? launchError.message : String(launchError), ...cloudFields },
          origin,
        );
      } else {
        sendJson(res, 200, { ...result, ...cloudFields }, origin);
      }
      return;
    }
    sendJson(res, 404, { ok: false, error: 'not_found' }, allowed ? origin : null);
  });
  server.on('error', (error) => {
    console.error(`TokenPulse 本机启动助手无法监听 ${launcherUrl}：${error.message}`);
    process.exit(1);
  });
  try {
    mkdirSync(dataPaths.dataDir, { recursive: true });
    writeFileSync(dataPaths.launcherPidPath, `${process.pid}\n`);
    process.once('exit', () => {
      try {
        if (readFileSync(dataPaths.launcherPidPath, 'utf8').trim() === String(process.pid)) unlinkSync(dataPaths.launcherPidPath);
      } catch {
        /* ignore */
      }
    });
  } catch {
    /* pidfile is only a convenience for tooling/tests */
  }
  server.listen(launcherPort, '127.0.0.1', () => {
    console.log(`TokenPulse 本机启动助手已就绪：${launcherUrl}（后端端口 ${backendPort}）`);
  });
}

async function ensureLauncherRunning() {
  if (await probeLauncher()) {
    console.log(`TokenPulse 本机启动助手已就绪：${launcherUrl}`);
    return;
  }
  const child = spawn(process.execPath, [scriptPath], {
    cwd: repoRoot,
    detached: true,
    stdio: 'ignore',
    windowsHide: true,
    env: { ...process.env },
  });
  child.unref();
  const deadline = Date.now() + 8000;
  while (Date.now() < deadline) {
    if (await probeLauncher()) {
      console.log(`TokenPulse 本机启动助手已启动：${launcherUrl}`);
      return;
    }
    await sleep(250);
  }
  console.error(`TokenPulse 本机启动助手未能在 8 秒内启动（端口 ${launcherPort} 可能被占用）`);
  process.exit(1);
}

if (cliArgs.ensure) {
  await ensureLauncherRunning();
  // After --ensure: if the local backend is not running, start the cloud collector daemon
  // (when config.json + env describe a valid cloud target). Failures only print a status line.
  let localRunning = false;
  try {
    localRunning = await probeBackend();
  } catch {
    localRunning = false;
  }
  let cloud;
  try {
    cloud = await ensureCloudDaemonSafe(localRunning);
  } catch {
    cloud = { status: 'error', reason: 'unexpected_error' };
  }
  console.log(formatCloudDaemonStatus(cloud));
} else if (cliArgs.status) {
  const running = await probeLauncher();
  console.log(JSON.stringify({ ok: running, launcher_url: launcherUrl, backend_running: running ? await probeBackend() : false }));
  process.exit(running ? 0 : 1);
} else {
  startServer();
}
