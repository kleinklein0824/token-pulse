import { once } from 'node:events';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import path from 'node:path';
import { serve } from '@hono/node-server';
import { createServerContext } from '@token-pulse/server/app';
import { afterEach, describe, expect, it } from 'vitest';
import { runCli } from '../src/cli-main.js';
import type { CliIO } from '../src/cli-main.js';
import { resolvePaths } from '../src/config.js';
import { startLocalSession } from '../src/local.js';
import type { LocalSession } from '../src/local.js';
import { resolveCloudSyncConfig } from '../src/local-sync.js';
import { buildClaudeFixture } from './fixtures.js';
import { cleanupTempDirs, createTempDir } from './helpers.js';

const sessions: LocalSession[] = [];
const cloudClosers: Array<() => Promise<void>> = [];

afterEach(async () => {
  while (sessions.length > 0) {
    await sessions.pop()!.close();
  }
  while (cloudClosers.length > 0) {
    await cloudClosers.pop()!();
  }
  cleanupTempDirs();
});

function basePaths(home: string) {
  const env: NodeJS.ProcessEnv = { ...process.env, TOKEN_PULSE_HOME: path.join(home, '.token-pulse') };
  return { env, paths: resolvePaths({ env, cwd: home, userHome: home }) };
}

interface CloudServer {
  url: string;
  adminKey: string;
  deviceToken: string;
  readToken: string;
}

async function startCloud(): Promise<CloudServer> {
  const dir = createTempDir('tp-cloud-');
  const adminKey = 'cloud-test-admin-key';
  const ctx = createServerContext(
    {
      port: 0,
      host: '127.0.0.1',
      databasePath: path.join(dir, 'cloud.sqlite'),
      adminKey,
      corsOrigin: null,
      ingestRenormalize: true,
      nodeEnv: 'test',
    },
    { startHeartbeat: false },
  );
  const server = serve({ fetch: ctx.app.fetch, port: 0, hostname: '127.0.0.1' });
  await once(server, 'listening');
  const address = server.address() as AddressInfo;
  const url = `http://127.0.0.1:${address.port}`;
  const createToken = async (kind: 'device' | 'read'): Promise<string> => {
    const res = await fetch(`${url}/api/v1/admin/tokens`, {
      method: 'POST',
      headers: { 'X-Admin-Key': adminKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({ kind, label: `cloud-${kind}` }),
    });
    expect(res.status).toBe(201);
    const json = (await res.json()) as { token: string };
    return json.token;
  };
  const deviceToken = await createToken('device');
  const readToken = await createToken('read');
  cloudClosers.push(async () => {
    await new Promise<void>((resolve) => {
      let settled = false;
      const finish = (): void => {
        if (settled) return;
        settled = true;
        resolve();
      };
      server.close(() => finish());
      const handle = server as unknown as { closeIdleConnections?: () => void; closeAllConnections?: () => void };
      handle.closeIdleConnections?.();
      setTimeout(() => {
        handle.closeAllConnections?.();
        finish();
      }, 250).unref?.();
    });
    ctx.hub.closeAll();
    ctx.close();
  });
  return { url, adminKey, deviceToken, readToken };
}

async function getJson(url: string, headers: Record<string, string> = {}): Promise<{ status: number; body: unknown }> {
  const res = await fetch(url, { headers });
  const text = await res.text();
  return { status: res.status, body: text ? (JSON.parse(text) as unknown) : null };
}

describe('hybrid cloud sync', () => {
  it('mirrors local events to the cloud, rewrites the cloud identity, stays idempotent and persists the target', async () => {
    const home = createTempDir('tp-hybrid-');
    buildClaudeFixture(home);
    const cloud = await startCloud();
    const { env, paths } = basePaths(home);
    const cloudDeviceId = 'a'.repeat(64);
    const session = await startLocalSession({
      paths,
      port: 0,
      webDir: null,
      env,
      cwd: home,
      homeDir: home,
      cloudSync: { server_url: cloud.url, device_token: cloud.deviceToken, device_id: cloudDeviceId, device_name: 'Cloud Box' },
    });
    sessions.push(session);
    expect(session.cloudSync).not.toBeNull();
    expect(session.cloudSyncSource).toBe('explicit');

    const localJson = JSON.parse(readFileSync(path.join(home, '.token-pulse', 'local', 'local.json'), 'utf8')) as Record<string, unknown>;
    expect(localJson.cloud_sync).toEqual(session.cloudSync);

    const round = await session.runOnce();
    expect(round.cloud_sync?.configured).toBe(true);
    expect(round.cloud_sync?.error).toBeUndefined();
    expect(round.cloud_sync?.rejected).toBe(0);
    expect(round.cloud_sync?.pending).toBe(0);
    expect(round.cloud_sync?.inserted).toBeGreaterThan(0);
    expect(round.cloud_sync?.heartbeat).toBe(true);

    const cloudSummary = await getJson(cloud.url + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + cloud.readToken,
    });
    expect(cloudSummary.status).toBe(200);
    expect(JSON.stringify(cloudSummary.body)).toContain('"total_tokens":2030');
    const cloudDevices = await getJson(cloud.url + '/api/v1/devices', { Authorization: 'Bearer ' + cloud.readToken });
    const devices = (cloudDevices.body as { devices: Array<{ device_id: string; device_name: string }> }).devices;
    expect(devices.some((d) => d.device_id === cloudDeviceId && d.device_name === 'Cloud Box')).toBe(true);

    const localSummary = await getJson(session.serverUrl + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + session.readToken,
    });
    expect(localSummary.status).toBe(200);
    expect(JSON.stringify(localSummary.body)).toContain('"total_tokens":2030');

    // Second round: nothing new to mirror, nothing duplicated in the cloud.
    const second = await session.runOnce();
    expect(second.cloud_sync?.attempted).toBe(0);
    expect(second.cloud_sync?.pending).toBe(0);
    expect(second.cloud_sync?.error).toBeUndefined();
    expect(second.cloud_sync?.heartbeat).toBe(true);

    // Restart without flags: the explicit target kept in local.json is reused (source=stored).
    await session.close();
    sessions.pop();
    const restarted = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(restarted);
    expect(restarted.cloudSyncSource).toBe('stored');
    expect(restarted.cloudSync).toEqual(session.cloudSync);
  }, 30000);

  it('keeps the local dashboard working while the cloud is unreachable, then retries and recovers', async () => {
    const home = createTempDir('tp-hybrid-offline-');
    buildClaudeFixture(home);
    const cloud = await startCloud();
    const { env, paths } = basePaths(home);
    let offline = true;
    let resetOnce = false;
    let ingestAttempts = 0;
    const flakyFetch = (async (input: Parameters<typeof fetch>[0], init?: Parameters<typeof fetch>[1]): Promise<Response> => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
      if (url.startsWith(cloud.url)) {
        if (offline) {
          const err = new TypeError('fetch failed');
          (err as Error & { cause?: unknown }).cause = { code: 'ECONNREFUSED' };
          throw err;
        }
        if (url.endsWith('/api/v1/ingest/batch')) {
          ingestAttempts += 1;
          if (!resetOnce) {
            resetOnce = true;
            const err = new TypeError('fetch failed');
            (err as Error & { cause?: unknown }).cause = { code: 'ECONNRESET' };
            throw err;
          }
        }
      }
      return fetch(input, init);
    }) as typeof fetch;

    const session = await startLocalSession({
      paths,
      port: 0,
      webDir: null,
      env,
      cwd: home,
      homeDir: home,
      fetchImpl: flakyFetch,
      cloudSync: { server_url: cloud.url, device_token: cloud.deviceToken },
    });
    sessions.push(session);

    const first = await session.runOnce();
    expect(first.cloud_sync?.error).toBe('ECONNREFUSED');
    expect(first.cloud_sync?.pending).toBeGreaterThan(0);
    expect(first.cloud_sync?.inserted).toBe(0);
    const localSummary = await getJson(session.serverUrl + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + session.readToken,
    });
    expect(localSummary.status).toBe(200);
    expect(JSON.stringify(localSummary.body)).toContain('"total_tokens":2030');

    offline = false;
    const second = await session.runOnce();
    expect(second.cloud_sync?.error).toBeUndefined();
    expect(second.cloud_sync?.pending).toBe(0);
    expect(second.cloud_sync?.inserted).toBeGreaterThan(0);
    // First cloud POST hit a stale socket and was retried once (idempotent by event_id).
    expect(ingestAttempts).toBe(2);
    const cloudSummary = await getJson(cloud.url + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + cloud.readToken,
    });
    expect(JSON.stringify(cloudSummary.body)).toContain('"total_tokens":2030');
  }, 30000);

  it('pulls a newer cloud catalog (normalization + pricing) back into the local server', async () => {
    const home = createTempDir('tp-hybrid-catalog-');
    buildClaudeFixture(home);
    const cloud = await startCloud();
    const { env, paths } = basePaths(home);

    const cloudCatalogRes = await getJson(cloud.url + '/api/v1/config/catalog', { Authorization: 'Bearer ' + cloud.deviceToken });
    const cloudCatalog = cloudCatalogRes.body as {
      normalization: unknown;
      pricing: Record<string, { default: { input_per_mtok: number } }>;
    };
    cloudCatalog.pricing['o4-mini']!.default.input_per_mtok = 2.2;
    const putRes = await fetch(cloud.url + '/api/v1/config/catalog', {
      method: 'PUT',
      headers: { 'X-Admin-Key': cloud.adminKey, 'Content-Type': 'application/json', 'If-Match': '"1"' },
      body: JSON.stringify({ normalization: cloudCatalog.normalization, pricing: cloudCatalog.pricing }),
    });
    expect(putRes.status).toBe(200);
    const updatedCloud = (await putRes.json()) as { version: number };
    expect(updatedCloud.version).toBe(2);

    const session = await startLocalSession({
      paths,
      port: 0,
      webDir: null,
      env,
      cwd: home,
      homeDir: home,
      cloudSync: { server_url: cloud.url, device_token: cloud.deviceToken },
    });
    sessions.push(session);
    const round = await session.runOnce();
    expect(round.cloud_sync?.catalog?.updated).toBe(true);
    expect(round.cloud_sync?.catalog?.cloud_version).toBe(2);
    expect(round.cloud_sync?.catalog?.local_version).toBe(2);

    const localCatalogRes = await getJson(session.serverUrl + '/api/v1/config/catalog', { Authorization: 'Bearer ' + session.readToken });
    const localCatalog = localCatalogRes.body as { version: number; pricing: Record<string, { default: { input_per_mtok: number } }> };
    expect(localCatalog.version).toBe(2);
    expect(localCatalog.pricing['o4-mini']!.default.input_per_mtok).toBe(2.2);

    const second = await session.runOnce();
    expect(second.cloud_sync?.catalog?.updated).toBe(false);
    expect(second.cloud_sync?.catalog?.local_version).toBe(2);
    expect(second.catalog?.version).toBe(2);
  }, 30000);

  it('auto-detects an existing cloud config.json and can be forced back to pure local mode', async () => {
    const home = createTempDir('tp-hybrid-auto-');
    buildClaudeFixture(home);
    const cloud = await startCloud();
    const { env, paths } = basePaths(home);
    mkdirSync(path.dirname(paths.configPath), { recursive: true });
    writeFileSync(
      paths.configPath,
      JSON.stringify({ server_url: cloud.url, device_token: cloud.deviceToken, device_id: 'b'.repeat(64), device_name: 'Auto Cloud Box' }),
    );

    const auto = await startLocalSession({ paths, port: 0, webDir: null, env, cwd: home, homeDir: home });
    sessions.push(auto);
    expect(auto.cloudSyncSource).toBe('cloud-config');
    expect(auto.cloudSync).toMatchObject({ server_url: cloud.url, device_id: 'b'.repeat(64), device_name: 'Auto Cloud Box' });
    const round = await auto.runOnce();
    expect(round.cloud_sync?.error).toBeUndefined();
    expect(round.cloud_sync?.inserted).toBeGreaterThan(0);
    const cloudSummary = await getJson(cloud.url + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + cloud.readToken,
    });
    expect(JSON.stringify(cloudSummary.body)).toContain('"total_tokens":2030');

    // A second home with a cloud config but --no-cloud-sync / cloudSync:null stays purely local.
    const pureHome = createTempDir('tp-hybrid-pure-');
    buildClaudeFixture(pureHome);
    const pure = basePaths(pureHome);
    mkdirSync(path.dirname(pure.paths.configPath), { recursive: true });
    writeFileSync(
      pure.paths.configPath,
      JSON.stringify({ server_url: cloud.url, device_token: cloud.deviceToken, device_id: 'c'.repeat(64), device_name: 'Cloud Box' }),
    );
    const pureSession = await startLocalSession({
      paths: pure.paths,
      port: 0,
      webDir: null,
      env: pure.env,
      cwd: pureHome,
      homeDir: pureHome,
      cloudSync: null,
    });
    sessions.push(pureSession);
    expect(pureSession.cloudSync).toBeNull();
    expect(pureSession.cloudSyncSource).toBe('none');
    const pureRound = await pureSession.runOnce();
    expect(pureRound.cloud_sync).toBeUndefined();
    const pureSummary = await getJson(pureSession.serverUrl + '/api/v1/summary?range=custom&from=2026-01-01&to=2026-01-31', {
      Authorization: 'Bearer ' + pureSession.readToken,
    });
    expect(JSON.stringify(pureSummary.body)).toContain('"total_tokens":2030');
  }, 30000);

  it('resolves explicit, env, stored and base cloud targets in the documented precedence', () => {
    const baseRaw = { server_url: 'https://base.example/', device_token: 'tp_dev_base', device_id: 'd'.repeat(64), device_name: 'Base Box' };
    const env = { TOKEN_PULSE_CLOUD_SYNC_URL: 'https://env.example', TOKEN_PULSE_CLOUD_SYNC_TOKEN: 'tp_dev_env' };
    const explicit = resolveCloudSyncConfig({
      hasExplicit: true,
      explicit: { server_url: 'https://explicit.example/', device_token: 'tp_dev_explicit' },
      stored: { server_url: 'https://stored.example', device_token: 'tp_dev_stored' },
      env,
      baseRaw,
    });
    expect(explicit.source).toBe('explicit');
    expect(explicit.config?.server_url).toBe('https://explicit.example');
    expect(explicit.config?.device_token).toBe('tp_dev_explicit');

    const disabled = resolveCloudSyncConfig({ hasExplicit: true, explicit: null, env, baseRaw });
    expect(disabled).toEqual({ config: null, source: 'none' });

    const fromEnv = resolveCloudSyncConfig({ stored: { server_url: 'https://stored.example', device_token: 'tp_dev_stored' }, env, baseRaw });
    expect(fromEnv.source).toBe('env');
    expect(fromEnv.config?.device_id).toBeUndefined();

    const fromStored = resolveCloudSyncConfig({ stored: { server_url: 'https://stored.example/', device_token: 'tp_dev_stored' }, env: {}, baseRaw });
    expect(fromStored.source).toBe('stored');
    expect(fromStored.config?.server_url).toBe('https://stored.example');

    const fromBase = resolveCloudSyncConfig({ env: {}, baseRaw });
    expect(fromBase.source).toBe('cloud-config');
    expect(fromBase.config).toMatchObject({ device_id: 'd'.repeat(64), device_name: 'Base Box' });

    // Same server + token as the existing cloud config reuses its bound device identity.
    const enriched = resolveCloudSyncConfig({
      hasExplicit: true,
      explicit: { server_url: baseRaw.server_url, device_token: baseRaw.device_token },
      env: {},
      baseRaw,
    });
    expect(enriched.config?.device_id).toBe('d'.repeat(64));
    expect(enriched.config?.device_name).toBe('Base Box');

    expect(resolveCloudSyncConfig({ env: {}, baseRaw: null }).source).toBe('none');
  });
});

describe('local command hybrid flags', () => {
  it('mirrors in --once --json and never prints raw tokens', async () => {
    const home = createTempDir('tp-hybrid-cli-');
    buildClaudeFixture(home);
    const cloud = await startCloud();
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
    const code = await runCli(
      ['local', '--once', '--json', '--no-web', '--port', '0', '--cloud-url', cloud.url, '--cloud-token', cloud.deviceToken],
      io,
    );
    expect(code).toBe(0);
    expect(stderr).toBe('');
    expect(stdout).not.toContain(cloud.deviceToken);
    expect(stdout).not.toContain(cloud.readToken);
    const result = JSON.parse(stdout) as {
      ok: boolean;
      cloud_sync: { enabled: boolean; source: string; server_url: string };
      round: { cloud_sync?: { inserted: number; pending: number; error?: string } };
    };
    expect(result.ok).toBe(true);
    expect(result.cloud_sync).toMatchObject({ enabled: true, source: 'explicit', server_url: cloud.url });
    expect(result.round.cloud_sync?.inserted).toBeGreaterThan(0);
    expect(result.round.cloud_sync?.pending).toBe(0);
    expect(result.round.cloud_sync?.error).toBeUndefined();

    const stored = JSON.parse(readFileSync(path.join(paths.dataDir, 'local', 'local.json'), 'utf8')) as { cloud_sync?: { device_token: string } };
    expect(stored.cloud_sync?.device_token).toBe(cloud.deviceToken);

    let missingErr = '';
    const missing = await runCli(
      ['local', '--once', '--json', '--cloud-url', cloud.url],
      { ...io, stdout: () => {}, stderr: (text: string) => { missingErr += text; } },
    );
    expect(missing).toBe(2);
    expect(missingErr).toContain('--cloud-url and --cloud-token');
  }, 30000);
});
