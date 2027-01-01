import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { runCli } from '../src/cli-main.js';
import type { CliIO } from '../src/cli-main.js';
import { resolvePaths } from '../src/config.js';
import { LocalModeError, detectWebRoot, isVirtualLanInterface, listLanUrls, startLocalSession } from '../src/local.js';
import type { LocalSession } from '../src/local.js';
import { startDaemon } from '../src/daemon.js';
import { buildClaudeFixture } from './fixtures.js';
import { cleanupTempDirs, createTempDir } from './helpers.js';

const sessions: LocalSession[] = [];

afterEach(async () => {
  while (sessions.length > 0) {
    await sessions.pop()!.close();
  }
  cleanupTempDirs();
});

function basePaths(home: string) {
  const env: NodeJS.ProcessEnv = { ...process.env, TOKEN_PULSE_HOME: path.join(home, '.token-pulse') };
  return {
    env,
    paths: resolvePaths({ env, cwd: home, userHome: home }),
  };
}

function writeWeb(dir: string): void {
  mkdirSync(path.join(dir, 'assets'), { recursive: true });
  writeFileSync(path.join(dir, 'index.html'), '<!doctype html><title>Local Dashboard</title>');
  writeFileSync(path.join(dir, 'assets', 'app.js'), 'console.log("ok");');
}

describe('local mode session', () => {
  it('starts loopback-only, creates tokens and syncs scanned events into the local database', async () => {
    const home = createTempDir('tp-local-');
    buildClaudeFixture(home);
    const { env, paths } = basePaths(home);
    const session = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(session);

    expect(session.serverUrl).toBe('http://127.0.0.1:' + String(session.port));
    expect(session.webUiUrl).toBeNull();
    const localDir = path.join(home, '.token-pulse', 'local');
    expect(session.localPaths.dataDir).toBe(localDir);
    expect(existsSync(path.join(localDir, 'local.json'))).toBe(true);
    expect(existsSync(path.join(home, '.token-pulse', 'config.json'))).toBe(false);

    const stored = JSON.parse(readFileSync(path.join(localDir, 'local.json'), 'utf8')) as Record<string, string>;
    expect(stored.read_token).toBe(session.readToken);
    expect(stored.device_token).toBe(session.deviceToken);
    expect(stored.device_id).toBe(session.deviceId);
    expect(stored.server_url).toBe(session.serverUrl);

    // Loopback pairing endpoint returns the local read token.
    const pairRes = await fetch(session.serverUrl + '/api/v1/local/pair');
    expect(pairRes.status).toBe(200);
    expect(pairRes.headers.get('cache-control')).toBe('no-store');
    const pair = (await pairRes.json()) as Record<string, unknown>;
    expect(pair).toEqual({
      ok: true,
      mode: 'local',
      server_url: session.serverUrl,
      read_token: session.readToken,
      device_name: session.deviceName,
      lan_enabled: false,
      lan_urls: [],
    });

    // Non-local browser origins are refused even from loopback.
    const evil = await fetch(session.serverUrl + '/api/v1/local/pair', { headers: { Origin: 'https://evil.example' } });
    expect(evil.status).toBe(403);
    const localOrigin = await fetch(session.serverUrl + '/api/v1/local/pair', { headers: { Origin: 'http://localhost:5173' } });
    expect(localOrigin.status).toBe(200);

    // Bad read token is rejected.
    const unauthorized = await fetch(session.serverUrl + '/api/v1/devices', { headers: { Authorization: 'Bearer tp_rd_wrong' } });
    expect(unauthorized.status).toBe(401);

    const round = await session.runOnce();
    expect(round.sync?.error).toBeUndefined();
    expect(round.sync?.inserted ?? 0).toBeGreaterThan(0);

    const summaryRes = await fetch(session.serverUrl + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      headers: { Authorization: 'Bearer ' + session.readToken },
    });
    expect(summaryRes.status).toBe(200);
    const summary = (await summaryRes.json()) as Record<string, unknown>;
    expect(JSON.stringify(summary)).toContain('"total_tokens":2030');

    const devicesRes = await fetch(session.serverUrl + '/api/v1/devices', {
      headers: { Authorization: 'Bearer ' + session.readToken },
    });
    expect(devicesRes.status).toBe(200);
    const devices = (await devicesRes.json()) as { devices?: Array<{ device_id: string }> };
    expect((devices.devices ?? []).some((d) => d.device_id === session.deviceId)).toBe(true);
  }, 30000);

  it('reuses identity and tokens across restarts and recovers from an invalid stored token', async () => {
    const home = createTempDir('tp-local-reuse-');
    const { env, paths } = basePaths(home);

    const first = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    const identity = {
      readToken: first.readToken,
      deviceToken: first.deviceToken,
      deviceId: first.deviceId,
      deviceName: first.deviceName,
    };
    await first.close();

    const second = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(second);
    expect(second.readToken).toBe(identity.readToken);
    expect(second.deviceToken).toBe(identity.deviceToken);
    expect(second.deviceId).toBe(identity.deviceId);
    expect(second.deviceName).toBe(identity.deviceName);
    expect(second.port).not.toBe(first.port); // port 0 asks the OS for a fresh port each start

    const ok = await fetch(second.serverUrl + '/api/v1/devices', { headers: { Authorization: 'Bearer ' + second.readToken } });
    expect(ok.status).toBe(200);
    await second.close();

    // Corrupt only the stored read token: the device token is still reused and a new read token is issued.
    const configPath = path.join(home, '.token-pulse', 'local', 'local.json');
    const state = JSON.parse(readFileSync(configPath, 'utf8')) as Record<string, unknown>;
    state.read_token = 'tp_rd_bogus';
    writeFileSync(configPath, JSON.stringify(state));

    const third = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(third);
    expect(third.readToken).not.toBe('tp_rd_bogus');
    expect(third.deviceToken).toBe(identity.deviceToken);
    expect(third.deviceId).toBe(identity.deviceId);
    const refreshed = JSON.parse(readFileSync(configPath, 'utf8')) as Record<string, unknown>;
    expect(refreshed.read_token).toBe(third.readToken);
  }, 30000);

  it('reports a friendly error when the port is already taken', async () => {
    const home = createTempDir('tp-local-busy-');
    const { env, paths } = basePaths(home);
    const first = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(first);
    await expect(
      startLocalSession({ paths, port: first.port, webDir: null, env, cwd: home, homeDir: home }),
    ).rejects.toMatchObject({ name: 'LocalModeError', code: 'port_in_use' });
  }, 30000);

it('toggles LAN access at runtime, persists it and keeps pairing loopback-only', async () => {
    const home = createTempDir('tp-local-lan-');
    const { env, paths } = basePaths(home);
    const session = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(session);
    expect(session.lanEnabled).toBe(false);
    expect(session.lanUrls).toEqual([]);

    const on = await fetch(session.serverUrl + '/api/v1/local/lan', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ enabled: true }),
    });
    expect(on.status).toBe(200);
    expect(on.headers.get('cache-control')).toBe('no-store');
    const onBody = (await on.json()) as { ok: boolean; lan_enabled: boolean; lan_urls: string[]; read_token: string };
    expect(onBody.ok).toBe(true);
    expect(onBody.lan_enabled).toBe(true);
    expect(onBody.lan_urls).toEqual(listLanUrls(session.port));
    expect(onBody.read_token).toBe(session.readToken);
    expect(session.lanEnabled).toBe(true);
    expect(session.lanUrls).toEqual(listLanUrls(session.port));

    const stored = JSON.parse(readFileSync(session.localPaths.configPath, 'utf8')) as Record<string, unknown>;
    expect(stored.lan_enabled).toBe(true);

    // Loopback still works while LAN is on, and the read-token API answers from the LAN address.
    const pair = (await (await fetch(session.serverUrl + '/api/v1/local/pair')).json()) as Record<string, unknown>;
    expect(pair.lan_enabled).toBe(true);
    expect(pair.lan_urls).toEqual(listLanUrls(session.port));
    if (session.lanUrls.length > 0) {
      const lanBase = session.lanUrls[0] as string;
      const summary = await fetch(lanBase + '/api/v1/devices', { headers: { Authorization: 'Bearer ' + session.readToken } });
      expect(summary.status).toBe(200);
      // A phone/LAN client can read data but can never read pairing secrets or switch LAN mode.
      const lanPair = await fetch(lanBase + '/api/v1/local/pair');
      expect(lanPair.status).toBe(403);
      const lanToggle = await fetch(lanBase + '/api/v1/local/lan', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ enabled: false }),
      });
      expect(lanToggle.status).toBe(403);
    }

    const off = await fetch(session.serverUrl + '/api/v1/local/lan', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ enabled: false }),
    });
    expect(off.status).toBe(200);
    expect((await off.json()) as Record<string, unknown>).toMatchObject({ lan_enabled: false, lan_urls: [] });
    expect(session.lanEnabled).toBe(false);
    if (session.lanUrls.length === 0) {
      const probe = await fetch(session.serverUrl + '/api/v1/devices', { headers: { Authorization: 'Bearer ' + session.readToken } });
      expect(probe.status).toBe(200);
    }
  }, 30000);

  it('honours --lan/--no-lan and persists the choice across restarts', async () => {
    const home = createTempDir('tp-local-lan-flag-');
    const { env, paths } = basePaths(home);
    const first = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home, lanEnabled: true });
    sessions.push(first);
    expect(first.lanEnabled).toBe(true);
    await first.close();
    sessions.pop();

    // A restart without --lan/--no-lan keeps the persisted LAN choice.
    const second = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(second);
    expect(second.lanEnabled).toBe(true);
    await second.close();
    sessions.pop();

    const third = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home, lanEnabled: false });
    sessions.push(third);
    expect(third.lanEnabled).toBe(false);
    const stored = JSON.parse(readFileSync(third.localPaths.configPath, 'utf8')) as Record<string, unknown>;
    expect(stored.lan_enabled).toBe(false);
  }, 30000);
});

it('ranks physical LAN adapters before virtual ones', () => {
  expect(isVirtualLanInterface('vEthernet (WSL)')).toBe(true);
  expect(isVirtualLanInterface('VMware Network Adapter VMnet8')).toBe(true);
  expect(isVirtualLanInterface('Mihomo')).toBe(true);
  expect(isVirtualLanInterface('以太网')).toBe(false);
  expect(isVirtualLanInterface('WLAN')).toBe(false);
  expect(isVirtualLanInterface('Wi-Fi')).toBe(false);
  for (const url of listLanUrls(8787)) {
    expect(url).toMatch(/^http:\/\/\d{1,3}(\.\d{1,3}){3}:8787$/);
  }
});
describe('local command', () => {
  it('runs --once, keeps tokens out of output and persists events; later sessions host the dashboard', async () => {
    const home = createTempDir('tp-local-cli-');
    buildClaudeFixture(home);
    const webDir = path.join(home, 'web-build');
    writeWeb(webDir);
    const { env, paths } = basePaths(home);
    let stdout = '';
    let stderr = '';
    const io: CliIO = {
      stdout: (text: string): void => {
        stdout += text;
      },
      stderr: (text: string): void => {
        stderr += text;
      },
      env,
      cwd: home,
      homeDir: home,
      platform: process.platform,
    };

    const code = await runCli(['local', '--once', '--json', '--port', '0', '--web-dir', webDir], io);
    expect(stderr).toBe('');
    expect(code).toBe(0);
    const result = JSON.parse(stdout) as {
      ok: boolean;
      mode: string;
      server_url: string;
      web_ui_url: string | null;
      web_root: string | null;
      data_dir: string;
      read_token: string;
      device_token: string;
      round: { scan: { totals: { records: number } }; sync?: { inserted: number; error?: string } };
    };
    expect(result.ok).toBe(true);
    expect(result.mode).toBe('local');
    expect(result.server_url).toMatch(/^http:\/\/127\.0\.0\.1:\d+$/);
    expect(result.web_ui_url).toBe(result.server_url + '/');
    expect(result.web_root).toBe(webDir);
    expect(result.data_dir).toBe(path.join(home, '.token-pulse', 'local'));
    expect(result.round.sync?.error).toBeUndefined();
    expect(result.round.sync?.inserted ?? 0).toBeGreaterThan(0);
    const stored = JSON.parse(readFileSync(path.join(result.data_dir, 'local.json'), 'utf8')) as Record<string, string>;
    expect(result.read_token).not.toBe(stored.read_token);
    expect(result.device_token).not.toBe(stored.device_token);
    expect(stdout).not.toContain(stored.read_token);
    expect(stdout).not.toContain(stored.device_token);
    expect(existsSync(path.join(home, '.token-pulse', 'config.json'))).toBe(false);

    // A later session on the same local dir serves the built dashboard and the persisted data.
    const session = await startLocalSession({ paths, port: 0, webDir, env, cwd: home, homeDir: home });
    sessions.push(session);
    expect(session.readToken).toBe(stored.read_token);
    expect(session.webUiUrl).toBe(session.serverUrl + '/');
    const index = await fetch(session.serverUrl + '/');
    expect(index.status).toBe(200);
    expect(index.headers.get('content-type')).toContain('text/html');
    expect(await index.text()).toContain('Local Dashboard');
    const spa = await fetch(session.serverUrl + '/overview');
    expect(spa.status).toBe(200);
    expect(await spa.text()).toContain('Local Dashboard');
    const js = await fetch(session.serverUrl + '/assets/app.js');
    expect(js.status).toBe(200);
    expect(js.headers.get('content-type')).toContain('text/javascript');
    const missing = await fetch(session.serverUrl + '/assets/nope.js');
    expect(missing.status).toBe(404);

    const summary = await fetch(session.serverUrl + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      headers: { Authorization: 'Bearer ' + session.readToken },
    });
    expect(summary.status).toBe(200);
    expect(JSON.stringify(await summary.json())).toContain('"total_tokens":2030');
  }, 45000);

  it('rejects invalid options with a usage error', async () => {
    const home = createTempDir('tp-local-usage-');
    const { env } = basePaths(home);
    let stderr = '';
    const io: CliIO = {
      stdout: () => {},
      stderr: (text: string): void => {
        stderr += text;
      },
      env,
      cwd: home,
      homeDir: home,
    };
    const code = await runCli(['local', '--once', '--port', '70000'], io);
    expect(code).toBe(2);
    expect(stderr).toContain('--port');
  });

  it('stops a cloud daemon using the same target when local hybrid sync takes over', async () => {
    const home = createTempDir('tp-local-hybrid-stop-');
    const { env, paths } = basePaths(home);
    mkdirSync(path.dirname(paths.configPath), { recursive: true });
    writeFileSync(
      paths.configPath,
      JSON.stringify({
        server_url: 'https://cloud.example',
        device_token: 'tp_dev_shared',
        device_id: 'a'.repeat(64),
        salt: 'b'.repeat(64),
        device_name: 'workstation',
      }),
    );
    const stopCalls: Array<{ dataDir: string; pidPath: string }> = [];
    const session = await startLocalSession({
      paths,
      port: 0,
      webDir: null,
      env,
      cwd: home,
      homeDir: home,
      stopDaemonImpl: async (targetPaths) => {
        stopCalls.push({ dataDir: targetPaths.dataDir, pidPath: targetPaths.pidPath });
        return { stopped: true, pid: 12345 };
      },
    });
    sessions.push(session);

    expect(session.cloudSyncSource).toBe('cloud-config');
    expect(session.cloudSync?.server_url).toBe('https://cloud.example');
    expect(stopCalls).toEqual([{ dataDir: paths.dataDir, pidPath: paths.pidPath }]);
    const lockPath = path.join(paths.dataDir, 'local', 'hybrid.lock');
    expect(existsSync(lockPath)).toBe(true);
    const blocked = await startDaemon({ paths, cliPath: path.join(home, 'missing-cli.js'), env });
    expect(blocked).toEqual({ started: false, error: 'local_hybrid_sync' });
    await session.close();
    expect(existsSync(lockPath)).toBe(false);

    const otherHome = createTempDir('tp-local-hybrid-other-');
    const other = basePaths(otherHome);
    mkdirSync(path.dirname(other.paths.configPath), { recursive: true });
    writeFileSync(other.paths.configPath, JSON.stringify({ server_url: 'https://cloud.example', device_token: 'tp_dev_shared' }));
    let otherStopCalls = 0;
    const explicit = await startLocalSession({
      paths: other.paths,
      port: 0,
      webDir: null,
      env: other.env,
      cwd: otherHome,
      homeDir: otherHome,
      cloudSync: { server_url: 'https://other.example', device_token: 'tp_dev_other' },
      stopDaemonImpl: async () => {
        otherStopCalls += 1;
        return { stopped: false, reason: 'not_running' };
      },
    });
    sessions.push(explicit);
    expect(explicit.cloudSyncSource).toBe('explicit');
    expect(otherStopCalls).toBe(0);
  }, 30000);
});

describe('detectWebRoot', () => {
  it('honours an explicit directory, disables with null and auto-detects the repo layout', () => {
    const home = createTempDir('tp-local-webroot-');
    const explicit = path.join(home, 'explicit');
    writeWeb(explicit);
    expect(detectWebRoot({ webDir: explicit, env: {}, cwd: home })).toBe(explicit);
    expect(detectWebRoot({ webDir: null, env: {}, cwd: home })).toBeNull();
    expect(() => detectWebRoot({ webDir: path.join(home, 'missing'), env: {}, cwd: home })).toThrow(LocalModeError);

    const fakeRepo = path.join(home, 'repo');
    const fakeWeb = path.join(fakeRepo, 'apps', 'ios_flutter', 'build', 'web');
    writeWeb(fakeWeb);
    const fakeModuleDir = path.join(fakeRepo, 'packages', 'collector', 'dist');
    mkdirSync(fakeModuleDir, { recursive: true });
    expect(detectWebRoot({ env: {}, cwd: home, moduleDir: fakeModuleDir })).toBe(fakeWeb);
    expect(detectWebRoot({ env: {}, cwd: home, moduleDir: path.join(home, 'nowhere', 'dist') })).toBeNull();
  });
});
