import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  cloudDaemonDetail,
  ensureCloudDaemon,
  formatCloudDaemonStatus,
  isProcessAlive,
  normalizeCloudDaemonStatus,
  normalizeServerUrl,
  parseLauncherArgs,
  peekCloudDaemon,
  readCloudConfig,
  readDaemonStatus,
  resolveLauncherPaths,
  resolveLocalSyncTarget,
  runDaemonStart,
} from './local-launcher-cloud.mjs';

const scriptsDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(scriptsDir, '..');
const launcherScript = path.join(scriptsDir, 'local-launcher.mjs');
const SECRET = 'tp_dev_secret_abcdef123456';

function makeTempDir(prefix = 'tp-launcher-cloud-') {
  return mkdtempSync(path.join(tmpdir(), prefix));
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function writeJson(filePath, value) {
  mkdirSync(path.dirname(filePath), { recursive: true });
  writeFileSync(filePath, JSON.stringify(value));
}

function cloudConfig(overrides = {}) {
  return {
    server_url: 'https://cloud.example.test/',
    device_token: SECRET,
    salt: 'a'.repeat(64),
    device_id: 'b'.repeat(64),
    device_name: 'test-device',
    ...overrides,
  };
}

function testPaths(dir, extra = {}) {
  return {
    dataDir: dir,
    configPath: path.join(dir, 'config.json'),
    pidPath: path.join(dir, 'daemon.pid'),
    daemonLogPath: path.join(dir, 'daemon.log'),
    localJsonPath: path.join(dir, 'local', 'local.json'),
    launcherLogPath: path.join(dir, 'local-backend.log'),
    launcherPidPath: path.join(dir, 'launcher.pid'),
    ...extra,
  };
}

async function stopPid(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return;
  try {
    process.kill(pid);
  } catch {
    /* already gone */
  }
  const deadline = Date.now() + 3000;
  while (Date.now() < deadline && isProcessAlive(pid)) await sleep(50);
}

function removeDir(dir) {
  try {
    rmSync(dir, { recursive: true, force: true, maxRetries: 8, retryDelay: 100 });
  } catch {
    /* best effort on Windows file locks */
  }
}

function readPid(filePath) {
  try {
    const n = Number(readFileSync(filePath, 'utf8').trim());
    return Number.isInteger(n) && n > 0 ? n : null;
  } catch {
    return null;
  }
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const server = http.createServer();
    server.unref();
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const address = server.address();
      const port = typeof address === 'object' && address ? address.port : 0;
      server.close(() => resolve(port));
    });
  });
}

// Build a child-process environment for the isolated test run; strips inherited TokenPulse vars.
function testEnv(extra) {
  const result = {};
  for (const key of Object.keys(process.env)) {
    if (key.startsWith('TOKEN_PULSE_') || key === 'FAKE_CLI_STATE_DIR' || key === 'FAKE_LOCAL_PID_FILE') continue;
    result[key] = process.env[key];
  }
  for (const key of Object.keys(extra)) result[key] = extra[key];
  return result;
}

const FAKE_CLI_SOURCE = [
  "import { appendFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs';",
  "import http from 'node:http';",
  "import path from 'node:path';",
  "import { spawn } from 'node:child_process';",
  'const args = process.argv.slice(2);',
  "const stateDir = process.env.FAKE_CLI_STATE_DIR || '';",
  "const record = (line) => { if (stateDir) appendFileSync(path.join(stateDir, 'calls.log'), line + '\\n'); };",
  "if (args[0] === 'local') {",
  "  const i = args.indexOf('--port');",
  "  const port = Number(args[i + 1] || '0');",
  "  const server = http.createServer((req, res) => {",
  "    if (req.url === '/api/v1/local/pair') {",
  "      res.writeHead(200, { 'Content-Type': 'application/json' });",
  "      res.end(JSON.stringify({ ok: true, mode: 'local', port }));",
  "    } else {",
  "      res.writeHead(404, { 'Content-Type': 'application/json' });",
  "      res.end('{}');",
  "    }",
  "  });",
  "  server.listen(port, '127.0.0.1', () => {",
  "    const pidFile = process.env.FAKE_LOCAL_PID_FILE;",
  "    if (pidFile) writeFileSync(pidFile, String(process.pid));",
  "    record('local started ' + port);",
  "  });",
  "} else if (args[0] === '--config' && args[2] === 'daemon' && args[3] === 'start') {",
  "  const cfgPath = args[1];",
  "  record('daemon start');",
  "  let raw = {};",
  "  try { raw = JSON.parse(readFileSync(cfgPath, 'utf8')); } catch {}",
  "  const failFlag = stateDir ? path.join(stateDir, 'fail-daemon') : '';",
  "  if (failFlag && existsSync(failFlag)) {",
  "    process.stderr.write('error: simulated daemon start failure for token ' + String(raw.device_token || '') + '\\n');",
  "    process.exit(1);",
  "  }",
  "  const sleeper = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { detached: true, stdio: 'ignore', windowsHide: true });",
  "  sleeper.unref();",
  "  writeFileSync(path.join(path.dirname(cfgPath), 'daemon.pid'), String(sleeper.pid) + '\\n');",
  "  if (stateDir) writeFileSync(path.join(stateDir, 'daemon.pid'), String(sleeper.pid));",
  "  process.stdout.write(JSON.stringify({ ok: true, started: true, pid: sleeper.pid }) + '\\n');",
  "  process.exit(0);",
  "} else {",
  "  process.stderr.write('fake-cli: unsupported args ' + args.join(' ') + '\\n');",
  "  process.exit(2);",
  "}",
  '',
].join('\n');

async function waitForHealth(port, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  let lastError = null;
  while (Date.now() < deadline) {
    try {
      const response = await fetch(`http://127.0.0.1:${port}/health`, { signal: AbortSignal.timeout(1000) });
      if (response.ok) {
        const body = await response.json();
        if (body && body.ok === true && body.app === 'token-pulse-launcher') return body;
      }
    } catch (error) {
      lastError = error;
    }
    await sleep(100);
  }
  throw new Error(`launcher health timeout: ${lastError ? lastError.message : 'no response'}`);
}

test('parseLauncherArgs supports --ensure, --status and --config forms', () => {
  assert.deepEqual(parseLauncherArgs(['--ensure']), { ensure: true, status: false, configArg: undefined, configError: null });
  const withConfig = parseLauncherArgs(['--config', '/tmp/x.json', '--ensure']);
  assert.equal(withConfig.ensure, true);
  assert.equal(withConfig.configArg, '/tmp/x.json');
  assert.equal(withConfig.configError, null);
  assert.equal(parseLauncherArgs(['--config=/tmp/y']).configArg, '/tmp/y');
  assert.ok(parseLauncherArgs(['--config']).configError);
  assert.ok(parseLauncherArgs(['--config', '--ensure']).configError);
});

test('resolveLauncherPaths mirrors collector paths and supports data-dir overrides', () => {
  const home = path.join(path.sep, 'fake-home');
  const base = resolveLauncherPaths({ env: {}, cwd: '/work', userHome: home });
  assert.equal(base.dataDir, path.join(home, '.token-pulse'));
  assert.equal(base.configPath, path.join(home, '.token-pulse', 'config.json'));
  assert.equal(base.pidPath, path.join(home, '.token-pulse', 'daemon.pid'));
  assert.equal(base.localJsonPath, path.join(home, '.token-pulse', 'local', 'local.json'));

  const fromDataDir = resolveLauncherPaths({ env: { TOKEN_PULSE_DATA_DIR: 'data-dir', TOKEN_PULSE_HOME: 'home-dir' }, cwd: '/work', userHome: home });
  assert.equal(fromDataDir.dataDir, path.resolve('/work', 'data-dir'));

  const fromHome = resolveLauncherPaths({ env: { TOKEN_PULSE_HOME: 'home-dir' }, cwd: '/work', userHome: home });
  assert.equal(fromHome.dataDir, path.resolve('/work', 'home-dir'));

  const fromConfigFile = resolveLauncherPaths({ configArg: '/custom/cfg.json', env: {}, cwd: '/work', userHome: home });
  assert.equal(fromConfigFile.dataDir, path.resolve('/custom'));
  assert.equal(fromConfigFile.configPath, path.resolve('/custom', 'cfg.json'));
  assert.equal(fromConfigFile.pidPath, path.resolve('/custom', 'daemon.pid'));
  assert.equal(fromConfigFile.localJsonPath, path.resolve('/custom', 'local', 'local.json'));

  const fromConfigDir = resolveLauncherPaths({ configArg: '/custom/dir', env: {}, cwd: '/work', userHome: home });
  assert.equal(fromConfigDir.dataDir, path.resolve('/custom/dir'));
  assert.equal(fromConfigDir.configPath, path.resolve('/custom/dir', 'config.json'));
  assert.equal(fromConfigDir.pidPath, path.resolve('/custom/dir', 'daemon.pid'));
});

test('normalizeServerUrl matches collector validation rules', () => {
  assert.deepEqual(normalizeServerUrl('https://Example.COM/base/'), { ok: true, url: 'https://example.com/base' });
  assert.equal(normalizeServerUrl('https://example.com/').url, 'https://example.com');
  for (const bad of ['', 'ftp://example.com', 'https://user:pw@example.com', 'https://example.com/?a=1', 'https://example.com/#x', 'not a url']) {
    assert.equal(normalizeServerUrl(bad).ok, false, bad);
  }
});

test('readCloudConfig: missing/invalid/no-token configs are not configured', () => {
  const dir = makeTempDir();
  try {
    const configPath = path.join(dir, 'config.json');
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'no_cloud_config' });
    writeFileSync(configPath, '{ not json');
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'cloud_config_invalid' });
    writeJson(configPath, [1, 2]);
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'cloud_config_invalid' });
    writeJson(configPath, { server_url: 'https://cloud.example.test', salt: 's', device_id: 'd' });
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'no_cloud_config' });
    writeJson(configPath, { device_token: 'tok', salt: 's', device_id: 'd' });
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'no_cloud_config' });
    writeJson(configPath, { server_url: 'ftp://cloud.example.test', device_token: 'tok' });
    assert.deepEqual(readCloudConfig({ configPath, env: {} }), { configured: false, reason: 'cloud_config_invalid' });
  } finally {
    removeDir(dir);
  }
});
+
// ——— end-to-end launcher tests with an isolated data dir and a fake collector CLI ———

test('launcher /launch and /health: skips duplicate cloud daemon for local hybrid sync, starts when stopped, survives failure', { timeout: 40000 }, async () => {
  const root = makeTempDir('tp-launcher-e2e-');
  const dataDir = path.join(root, 'data');
  const stateDir = path.join(root, 'state');
  mkdirSync(dataDir, { recursive: true });
  mkdirSync(stateDir, { recursive: true });
  const fakeCliPath = path.join(root, 'fake-cli.mjs');
  writeFileSync(fakeCliPath, FAKE_CLI_SOURCE);
  writeJson(path.join(dataDir, 'config.json'), cloudConfig());
  const launcherPort = await getFreePort();
  const backendPort = await getFreePort();
  const childEnv = testEnv({
    TOKEN_PULSE_DATA_DIR: dataDir,
    TOKEN_PULSE_LAUNCHER_CLI_PATH: fakeCliPath,
    TOKEN_PULSE_LAUNCHER_PORT: String(launcherPort),
    TOKEN_PULSE_LOCAL_PORT: String(backendPort),
    FAKE_CLI_STATE_DIR: stateDir,
    FAKE_LOCAL_PID_FILE: path.join(stateDir, 'local.pid'),
  });
  const child = spawn(process.execPath, [launcherScript], { cwd: repoRoot, env: childEnv, stdio: ['ignore', 'pipe', 'pipe'], windowsHide: true });
  let stdout = '';
  let stderr = '';
  child.stdout.on('data', (chunk) => (stdout += String(chunk)));
  child.stderr.on('data', (chunk) => (stderr += String(chunk)));
  const callsLog = path.join(stateDir, 'calls.log');
  const readCalls = () => (existsSync(callsLog) ? readFileSync(callsLog, 'utf8') : '');
  try {
    const health0 = await waitForHealth(launcherPort);
    assert.equal(health0.cloud_daemon, 'skipped');
    assert.equal(health0.cloud_daemon_detail.reason, 'daemon_not_running');
    assert.ok(!JSON.stringify(health0).includes(SECRET));

    const launch1Res = await fetch(`http://127.0.0.1:${launcherPort}/launch`, { method: 'POST', headers: { Origin: 'http://localhost:3000' } });
    const launch1Text = await launch1Res.text();
    assert.equal(launch1Res.status, 200, launch1Text);
    const launch1 = JSON.parse(launch1Text);
    assert.equal(launch1.ok, true);
    assert.equal(launch1.started, true);
    assert.equal(launch1.already_running, false);
    assert.equal(launch1.cloud_daemon, 'skipped');
    assert.equal(launch1.cloud_daemon_detail.reason, 'local_hybrid_sync');
    assert.ok(!launch1Text.includes(SECRET));
    assert.ok(readCalls().includes('local started'));
    assert.ok(!readCalls().includes('daemon start'));

    writeJson(path.join(dataDir, 'local', 'local.json'), {
      salt: 'a'.repeat(64),
      device_id: 'c'.repeat(64),
      cloud_sync: { server_url: 'https://other.example.test', device_token: 'tp_dev_other_token_98765' },
    });
    const launch2Res = await fetch(`http://127.0.0.1:${launcherPort}/launch`, { method: 'POST', headers: { Origin: 'http://localhost:3000' } });
    const launch2Text = await launch2Res.text();
    assert.equal(launch2Res.status, 200, launch2Text);
    const launch2 = JSON.parse(launch2Text);
    assert.equal(launch2.ok, true);
    assert.equal(launch2.already_running, true);
    assert.equal(launch2.started, false);
    assert.equal(launch2.cloud_daemon, 'started');
    assert.ok(Number.isInteger(launch2.cloud_daemon_detail.pid));
    assert.ok(!launch2Text.includes(SECRET));
    assert.ok(readCalls().includes('daemon start'));

    const health1 = await waitForHealth(launcherPort);
    assert.equal(health1.cloud_daemon, 'started');
    assert.equal(health1.cloud_daemon_detail.pid, launch2.cloud_daemon_detail.pid);
    assert.ok(!JSON.stringify(health1).includes(SECRET));

    const daemonPid = readPid(path.join(stateDir, 'daemon.pid'));
    assert.ok(daemonPid);
    await stopPid(daemonPid);
    writeFileSync(path.join(stateDir, 'fail-daemon'), '1');
    const launch3Res = await fetch(`http://127.0.0.1:${launcherPort}/launch`, { method: 'POST', headers: { Origin: 'http://localhost:3000' } });
    const launch3Text = await launch3Res.text();
    assert.equal(launch3Res.status, 200, launch3Text);
    const launch3 = JSON.parse(launch3Text);
    assert.equal(launch3.ok, true);
    assert.equal(launch3.cloud_daemon, 'error');
    assert.equal(launch3.cloud_daemon_detail.reason, 'daemon_start_failed');
    assert.ok(!launch3Text.includes(SECRET));
    assert.ok(launch3Text.includes('***'));

    const health2 = await waitForHealth(launcherPort);
    assert.equal(health2.cloud_daemon, 'error');
    assert.equal(health2.cloud_daemon_detail.reason, 'daemon_start_failed');
    assert.ok(!JSON.stringify(health2).includes(SECRET));
  } finally {
    await stopPid(readPid(path.join(stateDir, 'local.pid')));
    await stopPid(readPid(path.join(stateDir, 'daemon.pid')));
    await stopPid(child.pid);
    await stopPid(readPid(path.join(dataDir, 'launcher.pid')));
    try {
      child.kill();
      child.stdout.destroy();
      child.stderr.destroy();
    } catch {
      /* ignore */
    }
    removeDir(root);
  }
});

test('launcher --ensure: no cloud config does nothing; with stopped daemon starts it once; second --ensure does not double-start', { timeout: 40000 }, async () => {
  const root = makeTempDir('tp-launcher-ensure-');
  const stateDir = path.join(root, 'state');
  mkdirSync(stateDir, { recursive: true });
  const fakeCliPath = path.join(root, 'fake-cli.mjs');
  writeFileSync(fakeCliPath, FAKE_CLI_SOURCE);
  const callsLog = path.join(stateDir, 'calls.log');
  const readCalls = () => (existsSync(callsLog) ? readFileSync(callsLog, 'utf8') : '');

  const noCloudDir = path.join(root, 'no-cloud');
  mkdirSync(noCloudDir, { recursive: true });
  const launcherPort1 = await getFreePort();
  const backendPort1 = await getFreePort();
  const env1 = testEnv({
    TOKEN_PULSE_DATA_DIR: noCloudDir,
    TOKEN_PULSE_LAUNCHER_CLI_PATH: fakeCliPath,
    TOKEN_PULSE_LAUNCHER_PORT: String(launcherPort1),
    TOKEN_PULSE_LOCAL_PORT: String(backendPort1),
    FAKE_CLI_STATE_DIR: stateDir,
  });
  try {
    const run1 = spawnSync(process.execPath, [launcherScript, '--ensure'], { cwd: repoRoot, env: env1, encoding: 'utf8', timeout: 30000, windowsHide: true });
    assert.equal(run1.status, 0, `stdout=${run1.stdout} stderr=${run1.stderr}`);
    assert.ok(run1.stdout.includes('云端采集器：已跳过（未配置云端'));
    assert.ok(!readCalls().includes('daemon start'));
    assert.ok(!existsSync(path.join(noCloudDir, 'daemon.pid')));
  } finally {
    await stopPid(readPid(path.join(noCloudDir, 'launcher.pid')));
    removeDir(noCloudDir);
  }

  const dataDir = path.join(root, 'with-cloud');
  mkdirSync(dataDir, { recursive: true });
  writeJson(path.join(dataDir, 'config.json'), cloudConfig());
  const launcherPort2 = await getFreePort();
  const backendPort2 = await getFreePort();
  const env2 = testEnv({
    TOKEN_PULSE_DATA_DIR: dataDir,
    TOKEN_PULSE_LAUNCHER_CLI_PATH: fakeCliPath,
    TOKEN_PULSE_LAUNCHER_PORT: String(launcherPort2),
    TOKEN_PULSE_LOCAL_PORT: String(backendPort2),
    FAKE_CLI_STATE_DIR: stateDir,
  });
  try {
    const run2 = spawnSync(process.execPath, [launcherScript, '--ensure'], { cwd: repoRoot, env: env2, encoding: 'utf8', timeout: 30000, windowsHide: true });
    assert.equal(run2.status, 0, `stdout=${run2.stdout} stderr=${run2.stderr}`);
    assert.ok(run2.stdout.includes('云端采集器：已启动'), run2.stdout);
    assert.ok(!run2.stdout.includes(SECRET) && !run2.stderr.includes(SECRET));
    const daemonPid = readPid(path.join(dataDir, 'daemon.pid'));
    assert.ok(daemonPid);
    assert.equal(isProcessAlive(daemonPid), true);
    assert.equal(readCalls().split('daemon start').length - 1, 1);

    const health = await waitForHealth(launcherPort2);
    assert.ok(['running', 'started'].includes(health.cloud_daemon), JSON.stringify(health));
    assert.ok(!JSON.stringify(health).includes(SECRET));

    const run3 = spawnSync(process.execPath, [launcherScript, '--ensure'], { cwd: repoRoot, env: env2, encoding: 'utf8', timeout: 30000, windowsHide: true });
    assert.equal(run3.status, 0, `stdout=${run3.stdout} stderr=${run3.stderr}`);
    assert.ok(run3.stdout.includes('云端采集器：已在运行'), run3.stdout);
    assert.equal(readCalls().split('daemon start').length - 1, 1);
  } finally {
    await stopPid(readPid(path.join(stateDir, 'daemon.pid')));
    await stopPid(readPid(path.join(dataDir, 'daemon.pid')));
    await stopPid(readPid(path.join(dataDir, 'launcher.pid')));
    removeDir(root);
  }
});

test('readCloudConfig: valid config and TOKEN_PULSE_* env overrides', () => {
  const dir = makeTempDir();
  try {
    const configPath = path.join(dir, 'config.json');
    writeJson(configPath, cloudConfig({ server_url: 'https://Cloud.Example.test/' }));
    const fromFile = readCloudConfig({ configPath, env: {} });
    assert.equal(fromFile.configured, true);
    assert.equal(fromFile.target.server_url, 'https://cloud.example.test');
    assert.equal(fromFile.target.device_token, SECRET);

    const fromEnv = readCloudConfig({
      configPath,
      env: { TOKEN_PULSE_SERVER_URL: 'https://env.example.test/api/', TOKEN_PULSE_DEVICE_TOKEN: '  tp_env_token_xyz  ' },
    });
    assert.equal(fromEnv.configured, true);
    assert.equal(fromEnv.target.server_url, 'https://env.example.test/api');
    assert.equal(fromEnv.target.device_token, 'tp_env_token_xyz');
    assert.equal(fromEnv.target.source, 'env');

    writeJson(configPath, { server_url: '', device_token: '', salt: 's', device_id: 'd' });
    assert.equal(readCloudConfig({ configPath, env: {} }).configured, false);
    const completed = readCloudConfig({
      configPath,
      env: { TOKEN_PULSE_SERVER_URL: 'http://127.0.0.1:9999', TOKEN_PULSE_DEVICE_TOKEN: 'tok2' },
    });
    assert.equal(completed.configured, true);
    assert.equal(completed.target.server_url, 'http://127.0.0.1:9999');
    assert.equal(completed.target.device_token, 'tok2');

    const badEnv = readCloudConfig({ configPath, env: { TOKEN_PULSE_SERVER_URL: 'ftp://bad', TOKEN_PULSE_DEVICE_TOKEN: 'tok2' } });
    assert.deepEqual(badEnv, { configured: false, reason: 'cloud_config_invalid' });
  } finally {
    removeDir(dir);
  }
});

test('readDaemonStatus mirrors daemon.ts pidfile + liveness semantics', () => {
  const dir = makeTempDir();
  try {
    const pidPath = path.join(dir, 'daemon.pid');
    assert.deepEqual(readDaemonStatus({ pidPath, isAlive: () => true }), { pid: null, running: false });
    writeFileSync(pidPath, 'garbage\n');
    assert.deepEqual(readDaemonStatus({ pidPath, isAlive: () => true }), { pid: null, running: false });
    writeFileSync(pidPath, '-5\n');
    assert.deepEqual(readDaemonStatus({ pidPath, isAlive: () => true }), { pid: null, running: false });
    writeFileSync(pidPath, '4242\n');
    const alive = readDaemonStatus({ pidPath, isAlive: (pid) => pid === 4242 });
    assert.equal(alive.running, true);
    assert.equal(alive.pid, 4242);
    const stale = readDaemonStatus({ pidPath, isAlive: () => false });
    assert.equal(stale.running, false);
    assert.equal(stale.pid, 4242);
    assert.equal(stale.stale_pid, true);
    assert.equal(isProcessAlive(process.pid), true);
    assert.equal(isProcessAlive(-1), false);
    assert.equal(isProcessAlive(0), false);
  } finally {
    removeDir(dir);
  }
});

test('ensureCloudDaemon: no cloud config -> skipped, no build/start', async () => {
  const dir = makeTempDir();
  try {
    const events = [];
    const result = await ensureCloudDaemon({
      dataPaths: testPaths(dir),
      env: {},
      ensureBuiltImpl: () => events.push('build'),
      startImpl: () => {
        events.push('start');
        return Promise.resolve({ status: 'started', pid: 1 });
      },
    });
    assert.deepEqual(result, { status: 'skipped', reason: 'no_cloud_config' });
    assert.deepEqual(events, []);
  } finally {
    removeDir(dir);
  }
});

test('ensureCloudDaemon: running daemon is not started or built again', async () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    writeJson(paths.configPath, cloudConfig());
    writeFileSync(paths.pidPath, '777\n');
    const events = [];
    const result = await ensureCloudDaemon({
      dataPaths: paths,
      env: {},
      isAlive: (pid) => pid === 777,
      ensureBuiltImpl: () => events.push('build'),
      startImpl: () => {
        events.push('start');
        return Promise.resolve({ status: 'started', pid: 2 });
      },
    });
    assert.deepEqual(result, { status: 'running', pid: 777 });
    assert.deepEqual(events, []);
  } finally {
    removeDir(dir);
  }
});

test('ensureCloudDaemon: stopped daemon is built and started with the same config.json', async () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    writeJson(paths.configPath, cloudConfig());
    writeFileSync(paths.pidPath, '777\n');
    const events = [];
    let startArgs = null;
    const result = await ensureCloudDaemon({
      dataPaths: paths,
      env: {},
      cliPath: '/fake/cli.js',
      cwd: '/fake',
      isAlive: () => false,
      ensureBuiltImpl: () => events.push('build'),
      startImpl: (args) => {
        events.push('start');
        startArgs = args;
        return Promise.resolve({ status: 'started', pid: 4321 });
      },
    });
    assert.deepEqual(result, { status: 'started', pid: 4321 });
    assert.deepEqual(events, ['build', 'start']);
    assert.equal(startArgs.cliPath, '/fake/cli.js');
    assert.equal(startArgs.configPath, paths.configPath);
    assert.equal(startArgs.dataPaths.pidPath, paths.pidPath);
  } finally {
    removeDir(dir);
  }
});

test('ensureCloudDaemon: local backend hybrid-syncing to the same cloud is skipped to avoid double scanning', async () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    writeJson(paths.configPath, cloudConfig());
    let starts = 0;
    const base = { dataPaths: paths, env: {}, localBackendRunning: true, isAlive: () => false, ensureBuiltImpl: () => {}, startImpl: () => { starts += 1; return Promise.resolve({ status: 'started', pid: 5 }); } };

    const viaBase = await ensureCloudDaemon(base);
    assert.deepEqual(viaBase, { status: 'skipped', reason: 'local_hybrid_sync' });

    writeJson(paths.localJsonPath, { salt: 's', device_id: 'd', cloud_sync: { server_url: 'https://other.example.test', device_token: 'other-token' } });
    const viaOther = await ensureCloudDaemon(base);
    assert.deepEqual(viaOther, { status: 'started', pid: 5 });
    assert.equal(starts, 1);

    writeJson(paths.localJsonPath, { salt: 's', device_id: 'd', cloud_sync: { server_url: 'https://CLOUD.example.test/', device_token: SECRET } });
    const viaStored = await ensureCloudDaemon(base);
    assert.deepEqual(viaStored, { status: 'skipped', reason: 'local_hybrid_sync' });
    assert.equal(starts, 1);

    const envSame = { ...base, env: { TOKEN_PULSE_CLOUD_SYNC_URL: 'https://cloud.example.test', TOKEN_PULSE_CLOUD_SYNC_TOKEN: SECRET } };
    assert.deepEqual(await ensureCloudDaemon(envSame), { status: 'skipped', reason: 'local_hybrid_sync' });
    const envOther = { ...base, env: { TOKEN_PULSE_CLOUD_SYNC_URL: 'https://elsewhere.example.test', TOKEN_PULSE_CLOUD_SYNC_TOKEN: 'elsewhere-token' } };
    assert.deepEqual(await ensureCloudDaemon(envOther), { status: 'started', pid: 5 });
    assert.equal(starts, 2);

    const stoppedLocal = { ...base, localBackendRunning: false, env: { TOKEN_PULSE_CLOUD_SYNC_URL: 'https://elsewhere.example.test', TOKEN_PULSE_CLOUD_SYNC_TOKEN: 'elsewhere-token' } };
    assert.deepEqual(await ensureCloudDaemon(stoppedLocal), { status: 'started', pid: 5 });
    assert.equal(starts, 3);
  } finally {
    removeDir(dir);
  }
});

test('resolveLocalSyncTarget mirrors collector precedence env > stored > config', () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    const baseRaw = { server_url: 'https://base.example.test/', device_token: 'base-token' };
    assert.equal(resolveLocalSyncTarget({ dataPaths: paths, env: {}, baseRaw }).source, 'config');
    writeJson(paths.localJsonPath, { cloud_sync: { server_url: 'https://stored.example.test', device_token: 'stored-token' } });
    const stored = resolveLocalSyncTarget({ dataPaths: paths, env: {}, baseRaw });
    assert.equal(stored.source, 'stored');
    assert.equal(stored.target.server_url, 'https://stored.example.test');
    const fromEnv = resolveLocalSyncTarget({ dataPaths: paths, env: { TOKEN_PULSE_CLOUD_SYNC_URL: 'https://env.example.test/', TOKEN_PULSE_CLOUD_SYNC_TOKEN: 'env-token' }, baseRaw });
    assert.equal(fromEnv.source, 'env');
    assert.equal(fromEnv.target.server_url, 'https://env.example.test');
    const fallthrough = resolveLocalSyncTarget({ dataPaths: paths, env: { TOKEN_PULSE_CLOUD_SYNC_URL: 'ftp://bad', TOKEN_PULSE_CLOUD_SYNC_TOKEN: 'env-token' }, baseRaw });
    assert.equal(fallthrough.source, 'stored');
    assert.equal(resolveLocalSyncTarget({ dataPaths: testPaths(path.join(dir, 'empty')), env: {}, baseRaw: null }).source, 'none');
  } finally {
    removeDir(dir);
  }
});

test('ensureCloudDaemon: build failure and start failure return error without leaking token', async () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    writeJson(paths.configPath, cloudConfig());

    const buildFailed = await ensureCloudDaemon({
      dataPaths: paths,
      env: {},
      isAlive: () => false,
      ensureBuiltImpl: () => {
        throw new Error(`pnpm build failed while reading ${SECRET}`);
      },
      startImpl: () => {
        throw new Error('must not start after build failure');
      },
    });
    assert.equal(buildFailed.status, 'error');
    assert.equal(buildFailed.reason, 'build_failed');
    assert.ok(!JSON.stringify(buildFailed).includes(SECRET));
    assert.ok(buildFailed.message.includes('***'));

    const startFailed = await ensureCloudDaemon({
      dataPaths: paths,
      env: {},
      isAlive: () => false,
      ensureBuiltImpl: () => {},
      startImpl: () => {
        throw new Error(`spawn exploded for token ${SECRET}`);
      },
    });
    assert.equal(startFailed.status, 'error');
    assert.equal(startFailed.reason, 'unexpected_error');
    assert.ok(!JSON.stringify(startFailed).includes(SECRET));
    assert.ok(startFailed.message.includes('***'));

    const returnedError = await ensureCloudDaemon({
      dataPaths: paths,
      env: {},
      isAlive: () => false,
      ensureBuiltImpl: () => {},
      startImpl: () => Promise.resolve({ status: 'error', reason: 'daemon_start_failed', message: `bad ${SECRET}` }),
    });
    assert.equal(returnedError.status, 'error');
    assert.equal(returnedError.reason, 'daemon_start_failed');
    assert.ok(!JSON.stringify(returnedError).includes(SECRET));
  } finally {
    removeDir(dir);
  }
});

test('runDaemonStart parses CLI json, uses --config and redacts errors', () => {
  const calls = [];
  const fakeSpawn = (cmd, args, options) => {
    calls.push({ cmd, args, options });
    return { status: 0, stdout: JSON.stringify({ ok: true, started: true, pid: 777 }) + '\n', stderr: '' };
  };
  const started = runDaemonStart({ cliPath: '/x/cli.js', configPath: '/data/config.json', cwd: '/work', env: { A: '1' }, secret: SECRET, spawnSyncImpl: fakeSpawn });
  assert.deepEqual(started, { status: 'started', pid: 777 });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].cmd, process.execPath);
  assert.deepEqual(calls[0].args, ['/x/cli.js', '--config', '/data/config.json', 'daemon', 'start', '--json']);
  assert.equal(calls[0].options.cwd, '/work');
  assert.equal(calls[0].options.env.A, '1');

  const already = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => ({ status: 0, stdout: JSON.stringify({ ok: true, already_running: true, running_pid: 888 }) + '\n', stderr: '' }),
  });
  assert.deepEqual(already, { status: 'running', pid: 888 });

  const pretty = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => ({ status: 0, stdout: JSON.stringify({ ok: true, started: true, pid: 999 }, null, 2) + '\n', stderr: '' }),
  });
  assert.deepEqual(pretty, { status: 'started', pid: 999 });

  const prefixed = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => ({ status: 0, stdout: 'starting...\n' + JSON.stringify({ ok: true, started: true, pid: 1001 }, null, 2) + '\n', stderr: '' }),
  });
  assert.deepEqual(prefixed, { status: 'started', pid: 1001 });

  const failed = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => ({ status: 1, stdout: JSON.stringify({ ok: false, error: 'spawn_failed' }) + '\n', stderr: `error: bad token ${SECRET}\n` }),
  });
  assert.equal(failed.status, 'error');
  assert.equal(failed.reason, 'daemon_start_failed');
  assert.ok(!JSON.stringify(failed).includes(SECRET));
  assert.ok(failed.message.includes('***'));
  assert.ok(failed.message.includes('spawn_failed'));

  const timedOut = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => ({ status: null, error: { code: 'ETIMEDOUT', message: 'timeout' }, stdout: '', stderr: '' }),
  });
  assert.equal(timedOut.status, 'error');
  assert.equal(timedOut.reason, 'daemon_start_timeout');

  const threw = runDaemonStart({
    cliPath: '/x/cli.js',
    configPath: '/data/config.json',
    secret: SECRET,
    spawnSyncImpl: () => {
      throw new Error(`spawn EACCES ${SECRET}`);
    },
  });
  assert.equal(threw.status, 'error');
  assert.equal(threw.reason, 'daemon_start_failed');
  assert.ok(!JSON.stringify(threw).includes(SECRET));
});

test('peekCloudDaemon is read-only and never leaks secrets', () => {
  const dir = makeTempDir();
  try {
    const paths = testPaths(dir);
    assert.deepEqual(peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: () => false }), { status: 'skipped', reason: 'no_cloud_config' });
    writeJson(paths.configPath, cloudConfig());
    assert.deepEqual(peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: () => false }), { status: 'skipped', reason: 'daemon_not_running' });
    assert.deepEqual(peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: () => false, last: { status: 'started' } }), { status: 'skipped', reason: 'daemon_not_running' });
    writeFileSync(paths.pidPath, '555\n');
    assert.deepEqual(peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: (pid) => pid === 555 }), { status: 'running', pid: 555 });
    assert.deepEqual(peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: (pid) => pid === 555, last: { status: 'started', pid: 555 } }), { status: 'started', pid: 555 });
    const errored = peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: () => false, last: { status: 'error', reason: 'daemon_start_failed', message: 'boom' } });
    assert.deepEqual(errored, { status: 'error', reason: 'daemon_start_failed', message: 'boom' });
    const detail = cloudDaemonDetail(errored);
    assert.equal(detail.reason, 'daemon_start_failed');
    assert.ok(!JSON.stringify(detail).includes(SECRET));
    const skipped = peekCloudDaemon({ dataPaths: paths, env: {}, isAlive: () => false, last: { status: 'skipped', reason: 'local_hybrid_sync' } });
    assert.deepEqual(skipped, { status: 'skipped', reason: 'local_hybrid_sync' });
    assert.equal(normalizeCloudDaemonStatus({ status: 'bogus' }), 'error');
    assert.equal(normalizeCloudDaemonStatus(null), 'error');
    const line = formatCloudDaemonStatus({ status: 'error', reason: 'daemon_start_failed', message: 'boom' });
    assert.ok(line.includes('云端采集器'));
    assert.ok(!line.includes(SECRET));
    assert.ok(!line.includes('cloud.example.test'));
  } finally {
    removeDir(dir);
  }
});
