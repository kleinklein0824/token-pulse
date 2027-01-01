import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { createServerContext } from '../src/app.js';
import type { ServerContext } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import type { ServerConfig } from '../src/config.js';
import { isAllowedLocalOrigin, isLoopbackAddress, isLoopbackHostname } from '../src/local-pair.js';
import type { LocalLanController, LocalPairInfo } from '../src/routes.js';

const ADMIN_KEY = 'test-admin-key-local-mode';
const dirs: string[] = [];
const contexts: ServerContext[] = [];

function tempDir(prefix: string): string {
  const dir = mkdtempSync(path.join(tmpdir(), prefix));
  dirs.push(dir);
  return dir;
}

function context(localPair?: () => LocalPairInfo | null, webRoot?: string | null, localLan?: LocalLanController): ServerContext {
  const dir = tempDir('token-pulse-local-');
  const config: ServerConfig = {
    port: 0,
    host: '127.0.0.1',
    databasePath: path.join(dir, 'test.sqlite'),
    adminKey: ADMIN_KEY,
    corsOrigin: null,
    ingestRenormalize: true,
    nodeEnv: 'test',
    ...(webRoot !== undefined ? { webRoot } : {}),
    localMode: localPair !== undefined,
  };
  const ctx = createServerContext(config, {
    startHeartbeat: false,
    ...(localPair ? { localPair } : {}),
    ...(localLan ? { localLan } : {}),
  });
  contexts.push(ctx);
  return ctx;
}

function conn(remoteAddress: string): Record<string, unknown> {
  return { incoming: { socket: { remoteAddress } } };
}

afterEach(() => {
  while (contexts.length > 0) contexts.pop()?.close();
  while (dirs.length > 0) rmSync(dirs.pop() as string, { recursive: true, force: true });
});

describe('local loopback helpers', () => {
  it('recognises loopback addresses and origins', () => {
    expect(isLoopbackAddress('127.0.0.1')).toBe(true);
    expect(isLoopbackAddress('127.8.9.10')).toBe(true);
    expect(isLoopbackAddress('::1')).toBe(true);
    expect(isLoopbackAddress('::ffff:127.0.0.1')).toBe(true);
    expect(isLoopbackAddress('192.168.1.20')).toBe(false);
    expect(isLoopbackAddress('::ffff:10.0.0.5')).toBe(false);
    expect(isLoopbackAddress('')).toBe(false);
    expect(isLoopbackHostname('localhost')).toBe(true);
    expect(isLoopbackHostname('[::1]')).toBe(true);
    expect(isLoopbackHostname('192.168.1.20')).toBe(false);
    expect(isAllowedLocalOrigin(undefined)).toBe(true);
    expect(isAllowedLocalOrigin('http://localhost:8787')).toBe(true);
    expect(isAllowedLocalOrigin('http://127.0.0.1:8787')).toBe(true);
    expect(isAllowedLocalOrigin('https://evil.example')).toBe(false);
    expect(isAllowedLocalOrigin('null')).toBe(false);
  });
});

describe('GET /api/v1/local/pair', () => {
  const info: LocalPairInfo = {
    server_url: 'http://127.0.0.1:8787',
    read_token: 'tp_rd_local_test',
    device_name: 'Test Device',
  };

  it('returns pairing info to loopback clients', async () => {
    const ctx = context(() => info);
    const res = await ctx.app.request('http://localhost/api/v1/local/pair', {}, conn('127.0.0.1'));
    expect(res.status).toBe(200);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(await res.json()).toEqual({ ok: true, mode: 'local', ...info, lan_enabled: false, lan_urls: [] });
  });

  it('rejects non-loopback clients', async () => {
    const ctx = context(() => info);
    const res = await ctx.app.request('http://localhost/api/v1/local/pair', {}, conn('10.0.0.5'));
    expect(res.status).toBe(403);
    const body = (await res.json()) as { error: { code: string; message: string } };
    expect(body.error.code).toBe('forbidden');
    expect(body.error.message).toBe('Local pairing is only available from this computer');
  });

  it('rejects remote browser origins even from loopback sockets', async () => {
    const ctx = context(() => info);
    const res = await ctx.app.request(
      'http://localhost/api/v1/local/pair',
      { headers: { Origin: 'https://evil.example' } },
      conn('127.0.0.1'),
    );
    expect(res.status).toBe(403);
    const ok = await ctx.app.request(
      'http://localhost/api/v1/local/pair',
      { headers: { Origin: 'http://localhost:8787' } },
      conn('127.0.0.1'),
    );
    expect(ok.status).toBe(200);
  });

  it('is 404 when the provider is not ready and absent when local mode is off', async () => {
    const notReady = await context(() => null).app.request('http://localhost/api/v1/local/pair', {}, conn('127.0.0.1'));
    expect(notReady.status).toBe(404);
    const off = await context(undefined).app.request('http://localhost/api/v1/local/pair', {}, conn('127.0.0.1'));
    expect(off.status).toBe(404);
  });
});

describe('POST /api/v1/local/lan', () => {
  const info: LocalPairInfo = {
    server_url: 'http://127.0.0.1:8787',
    read_token: 'tp_rd_local_test',
    device_name: 'Test Device',
  };

  it('toggles LAN access from loopback and returns the new state', async () => {
    const calls: boolean[] = [];
    let enabled = false;
    const lan: LocalLanController = {
      async setEnabled(next) {
        calls.push(next);
        enabled = next;
        return { enabled, urls: enabled ? ['http://192.168.1.20:8787'] : [] };
      },
    };
    const ctx = context(() => ({ ...info, lan_enabled: enabled, lan_urls: enabled ? ['http://192.168.1.20:8787'] : [] }), undefined, lan);
    const res = await ctx.app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: 'http://localhost:8787' }, body: JSON.stringify({ enabled: true }) },
      conn('127.0.0.1'),
    );
    expect(res.status).toBe(200);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(calls).toEqual([true]);
    expect(await res.json()).toEqual({
      ok: true,
      mode: 'local',
      lan_enabled: true,
      lan_urls: ['http://192.168.1.20:8787'],
      server_url: info.server_url,
      read_token: info.read_token,
      device_name: info.device_name,
    });
    const off = await ctx.app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: false }) },
      conn('127.0.0.1'),
    );
    expect(off.status).toBe(200);
    expect(calls).toEqual([true, false]);
    expect((await off.json()) as { lan_enabled: boolean; lan_urls: string[] }).toMatchObject({ lan_enabled: false, lan_urls: [] });
  });

  it('rejects non-loopback clients, remote origins and invalid bodies', async () => {
    const lan: LocalLanController = { async setEnabled(next) { return { enabled: next, urls: [] }; } };
    const ctx = context(() => info, undefined, lan);
    const remote = await ctx.app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: true }) },
      conn('192.168.1.30'),
    );
    expect(remote.status).toBe(403);
    const origin = await ctx.app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: 'http://192.168.1.30:8787' }, body: JSON.stringify({ enabled: true }) },
      conn('127.0.0.1'),
    );
    expect(origin.status).toBe(403);
    const bad = await ctx.app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: 'yes' }) },
      conn('127.0.0.1'),
    );
    expect(bad.status).toBe(400);
    const off = await context(() => info).app.request(
      'http://localhost/api/v1/local/lan',
      { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: true }) },
      conn('127.0.0.1'),
    );
    expect(off.status).toBe(404);
  });
});

describe('static web hosting', () => {
  function webDir(): string {
    const dir = tempDir('token-pulse-web-');
    mkdirSync(path.join(dir, 'assets'), { recursive: true });
    writeFileSync(path.join(dir, 'index.html'), '<!doctype html><title>Token Pulse</title><div id="app"></div>');
    writeFileSync(path.join(dir, 'assets', 'app.js'), 'console.log("dashboard");');
    writeFileSync(path.join(dir, 'flutter_bootstrap.js'), 'window.__boot = true;');
    return dir;
  }

  it('serves the dashboard, assets and SPA fallbacks', async () => {
    const ctx = context(undefined, webDir());
    const index = await ctx.app.request('http://localhost/');
    expect(index.status).toBe(200);
    expect(index.headers.get('content-type')).toContain('text/html');
    expect(await index.text()).toContain('Token Pulse');

    const deep = await ctx.app.request('http://localhost/overview/details');
    expect(deep.status).toBe(200);
    expect(deep.headers.get('cache-control')).toBe('no-cache');
    expect(await deep.text()).toContain('Token Pulse');

    const js = await ctx.app.request('http://localhost/assets/app.js');
    expect(js.status).toBe(200);
    expect(js.headers.get('content-type')).toContain('text/javascript');
    expect(js.headers.get('x-content-type-options')).toBe('nosniff');
    expect(await js.text()).toContain('dashboard');

    const head = await ctx.app.request('http://localhost/assets/app.js', { method: 'HEAD' });
    expect(head.status).toBe(200);
    expect(await head.text()).toBe('');
  });

  it('keeps missing assets and API routes as JSON 404s', async () => {
    const ctx = context(undefined, webDir());
    const missing = await ctx.app.request('http://localhost/assets/missing.js');
    expect(missing.status).toBe(404);
    expect(missing.headers.get('content-type')).toContain('application/json');
    const api = await ctx.app.request('http://localhost/api/v1/unknown');
    expect(api.status).toBe(404);
    expect(await api.json()).toEqual({ error: { code: 'not_found', message: 'Not found' } });
  });

  it('never escapes the web root', async () => {
    const dir = webDir();
    writeFileSync(path.join(dir, '..', 'token-pulse-secret.txt'), 'top-secret');
    const ctx = context(undefined, dir);
    const res = await ctx.app.request('http://localhost/..%2ftoken-pulse-secret.txt');
    expect(res.status).toBe(404);
    expect(await res.text()).not.toContain('top-secret');
  });

  it('returns JSON 404 without a web root', async () => {
    const ctx = context(undefined, null);
    const res = await ctx.app.request('http://localhost/');
    expect(res.status).toBe(404);
    expect(res.headers.get('content-type')).toContain('application/json');
  });
});

describe('server config for local hosting', () => {
  it('reads web root and local mode flags from env', () => {
    const cwd = process.cwd();
    const config = loadConfig({
      TOKEN_PULSE_ADMIN_KEY: 'k'.repeat(32),
      WEB_ROOT: path.join(cwd, 'apps', 'ios_flutter', 'build', 'web'),
      TOKEN_PULSE_LOCAL_MODE: '1',
    });
    expect(config.webRoot).toBe(path.resolve(cwd, 'apps', 'ios_flutter', 'build', 'web'));
    expect(config.localMode).toBe(true);
    const fallback = loadConfig({ TOKEN_PULSE_ADMIN_KEY: 'k'.repeat(32), TOKEN_PULSE_WEB_DIR: 'dist-web' });
    expect(fallback.webRoot).toBe(path.resolve(cwd, 'dist-web'));
    expect(fallback.localMode).toBe(false);
  });
});
