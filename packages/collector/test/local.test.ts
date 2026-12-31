import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { runCli } from '../src/cli-main.js';
import type { CliIO } from '../src/cli-main.js';
import { resolvePaths } from '../src/config.js';
import { LocalModeError, detectWebRoot, startLocalSession } from '../src/local.js';
import type { LocalSession } from '../src/local.js';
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
