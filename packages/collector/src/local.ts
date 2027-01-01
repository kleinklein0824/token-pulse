import { randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { existsSync, mkdirSync, readFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { Worker } from 'node:worker_threads';
import { serve } from '@hono/node-server';
import { createServerContext } from '@token-pulse/server/app';
import type { ServerContext } from '@token-pulse/server/app';
import { deriveDeviceId, generateSalt } from '@token-pulse/shared';
import {
  DEFAULT_BATCH_SIZE,
  DEFAULT_INTERVAL_SECONDS,
  ensureDataDir,
  normalizeConfig,
  readRawConfigObject,
  writePrivateFile,
} from './config.js';
import type { CollectorConfig, ResolvedPaths } from './config.js';
import { Engine } from './engine.js';
import type { RoundResult } from './engine.js';
import { LocalCloudSync, cloudSyncFailure, normalizeCloudSyncConfig, resolveCloudSyncConfig } from './local-sync.js';
import type { CloudSyncConfig, CloudSyncSource } from './local-sync.js';

/** Sub-directory of the collector data directory used by local mode. */
export const LOCAL_DIR_NAME = 'local';
/** Default loopback port for `token-pulse local`. */
export const LOCAL_DEFAULT_PORT = 8787;
/** Local mode only ever binds the IPv4 loopback interface. */
export const LOCAL_HOST = '127.0.0.1';
/** Local mode CORS: allow the Flutter dev server / local web UI on loopback origins. */
export const LOCAL_CORS_ORIGIN = 'http://localhost:*,http://127.0.0.1:*';

const LOCAL_STATE_VERSION = 1;
const HEX64_RE = /^[a-f0-9]{64}$/i;

export class LocalModeError extends Error {
  readonly code: string;
  constructor(code: string, message: string) {
    super(message);
    this.name = 'LocalModeError';
    this.code = code;
  }
}

interface LocalPairPayload {
  server_url: string;
  read_token: string;
  device_name: string | null;
}

interface LocalStateFile {
  version: 1;
  port: number;
  server_url: string;
  device_token: string;
  device_token_id?: string;
  read_token: string;
  read_token_id?: string;
  device_id: string;
  salt: string;
  device_name: string;
  created_at: string;
  updated_at: string;
  /** Explicit cloud target persisted for hybrid mode (set with --cloud-url/--cloud-token). */
  cloud_sync?: CloudSyncConfig;
}

/**
 * Local mode keeps everything in <dataDir>/local/ so it never touches a cloud-mode config.json,
 * cursor database or outbox.
 */
export function resolveLocalPaths(base: ResolvedPaths): ResolvedPaths {
  const dir = path.join(base.dataDir, LOCAL_DIR_NAME);
  return {
    ...base,
    dataDir: dir,
    configPath: path.join(dir, 'local.json'),
    statePath: path.join(dir, 'collector-state.sqlite'),
    cacheDir: path.join(dir, 'cache'),
    catalogPath: path.join(dir, 'cache', 'catalog.json'),
    pidPath: path.join(dir, 'local.pid'),
    logPath: path.join(dir, 'local.log'),
  };
}

export interface DetectWebRootOptions {
  /** Explicit directory; null disables dashboard hosting; undefined/omitted auto-detects. */
  webDir?: string | null;
  env?: NodeJS.ProcessEnv;
  cwd?: string;
  /** Directory of the running module (used to find the repo's Flutter web build). */
  moduleDir?: string;
}

/**
 * Find the built Flutter web dashboard. Explicit --web-dir / TOKEN_PULSE_WEB_DIR wins and must
 * contain index.html; otherwise the repo layout and the current directory are probed.
 */
export function detectWebRoot(opts: DetectWebRootOptions = {}): string | null {
  const env = opts.env ?? process.env;
  const cwd = opts.cwd ?? process.cwd();
  const moduleDir = opts.moduleDir ?? path.dirname(fileURLToPath(import.meta.url));
  if (opts.webDir === null) return null;
  const explicitRaw = opts.webDir ?? (env.TOKEN_PULSE_WEB_DIR ?? '').trim();
  if (explicitRaw) {
    const explicit = path.resolve(cwd, explicitRaw);
    if (!existsSync(path.join(explicit, 'index.html'))) {
      throw new LocalModeError('invalid_web_dir', `web directory has no index.html: ${explicit}`);
    }
    return explicit;
  }
  const candidates = [
    path.resolve(moduleDir, '..', '..', '..', 'apps', 'ios_flutter', 'build', 'web'),
    path.resolve(cwd, 'apps', 'ios_flutter', 'build', 'web'),
    path.resolve(cwd, 'build', 'web'),
  ];
  for (const candidate of candidates) {
    if (existsSync(path.join(candidate, 'index.html'))) return candidate;
  }
  return null;
}

function readLocalState(configPath: string): LocalStateFile | null {
  if (!existsSync(configPath)) return null;
  try {
    const raw = JSON.parse(readFileSync(configPath, 'utf8')) as Partial<LocalStateFile>;
    if (
      raw &&
      raw.version === LOCAL_STATE_VERSION &&
      typeof raw.device_token === 'string' &&
      typeof raw.read_token === 'string' &&
      typeof raw.salt === 'string' &&
      typeof raw.device_id === 'string'
    ) {
      return raw as LocalStateFile;
    }
  } catch {
    /* corrupt local.json → regenerate tokens */
  }
  return null;
}

async function readJsonSafe(res: Response): Promise<unknown> {
  const text = await res.text().catch(() => '');
  if (!text) return null;
  try {
    return JSON.parse(text) as unknown;
  } catch {
    return null;
  }
}

async function tokenWorks(doFetch: typeof fetch, url: string, token: string): Promise<boolean> {
  let res: Response;
  try {
    res = await doFetch(url, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
      signal: AbortSignal.timeout(5000),
    });
  } catch (error) {
    throw new LocalModeError(
      'local_server_unreachable',
      `local server did not answer ${url}: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
  await res.text().catch(() => '');
  if (res.status === 401 || res.status === 403) return false;
  if (!res.ok) throw new LocalModeError('local_server_error', `local server returned ${res.status} for ${url}`);
  return true;
}

async function localAdmin(
  doFetch: typeof fetch,
  baseUrl: string,
  adminKey: string,
  method: string,
  apiPath: string,
  body?: unknown,
): Promise<unknown> {
  const headers: Record<string, string> = { 'X-Admin-Key': adminKey, Accept: 'application/json' };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  let res: Response;
  try {
    res = await doFetch(baseUrl + apiPath, {
      method,
      headers,
      ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
      signal: AbortSignal.timeout(5000),
    });
  } catch (error) {
    throw new LocalModeError(
      'local_admin_unreachable',
      `local admin request ${method} ${apiPath} failed: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
  const parsed = await readJsonSafe(res);
  if (!res.ok) {
    let message = '';
    if (typeof parsed === 'object' && parsed !== null && 'error' in parsed) {
      const error = (parsed as { error?: { message?: string } }).error;
      if (error && typeof error.message === 'string') message = error.message;
    }
    throw new LocalModeError('local_admin_failed', `local admin request ${method} ${apiPath} failed with ${res.status}${message ? `: ${message}` : ''}`);
  }
  return parsed;
}

interface CreatedToken {
  token: string;
  token_info: { id: string };
}

function parseCreatedToken(value: unknown): CreatedToken {
  if (typeof value === 'object' && value !== null) {
    const obj = value as { token?: unknown; token_info?: { id?: unknown } };
    if (typeof obj.token === 'string' && obj.token && typeof obj.token_info?.id === 'string') {
      return { token: obj.token, token_info: { id: obj.token_info.id } };
    }
  }
  throw new LocalModeError('local_admin_failed', 'local admin token response was malformed');
}

async function revokeLocalToken(doFetch: typeof fetch, baseUrl: string, adminKey: string, tokenId: string): Promise<void> {
  try {
    await localAdmin(doFetch, baseUrl, adminKey, 'DELETE', `/api/v1/admin/tokens/${encodeURIComponent(tokenId)}`);
  } catch {
    /* best effort: the old token stays unusable for us either way */
  }
}

export interface LocalSessionOptions {
  /** Base collector paths from resolvePaths(); local mode keeps its state in <dataDir>/local/. */
  paths: ResolvedPaths;
  port?: number;
  intervalSeconds?: number;
  /** Explicit web build directory; undefined auto-detects (env TOKEN_PULSE_WEB_DIR honoured), null disables hosting. */
  webDir?: string | null;
  env?: NodeJS.ProcessEnv;
  platform?: NodeJS.Platform;
  cwd?: string;
  homeDir?: string;
  fetchImpl?: typeof fetch;
  now?: () => number;
  log?: (line: string) => void;
  deviceName?: string;
  moduleDir?: string;
  /** Hybrid cloud target: undefined auto-detects, null stays purely local, object mirrors explicitly. */
  cloudSync?: Partial<CloudSyncConfig> | null;
}

export interface LocalSession {
  serverUrl: string;
  port: number;
  /** Dashboard URL when a web build is being served; null when API-only. */
  webUiUrl: string | null;
  webRoot: string | null;
  localPaths: ResolvedPaths;
  readToken: string;
  deviceToken: string;
  deviceId: string;
  deviceName: string;
  intervalSeconds: number;
  engine: Engine;
  /** Cloud mirror target when hybrid mode is active; null in pure local mode. */
  cloudSync: CloudSyncConfig | null;
  cloudSyncSource: CloudSyncSource;
  /** Internal per-process admin key for the local server (never printed or persisted). */
  adminKey: string;
  runOnce(): Promise<RoundResult>;
  close(): Promise<void>;
}

/**
 * Start the single-process local engine: Hono server on 127.0.0.1 + local SQLite + collector Engine.
 * Tokens are created through the loopback admin API with a per-start random admin key and reused
 * across restarts from local.json (owner-only permissions).
 */
export async function startLocalSession(opts: LocalSessionOptions): Promise<LocalSession> {
  const env = opts.env ?? process.env;
  const platform = opts.platform ?? process.platform;
  const cwd = opts.cwd ?? process.cwd();
  const doFetch = opts.fetchImpl ?? fetch;
  const now = opts.now ?? (() => Date.now());
  const log = opts.log ?? (() => {});
  const requestedPort = opts.port ?? LOCAL_DEFAULT_PORT;
  if (!Number.isInteger(requestedPort) || requestedPort < 0 || requestedPort > 65535) {
    throw new LocalModeError('invalid_port', '--port must be an integer between 0 and 65535');
  }
  const intervalSeconds = opts.intervalSeconds ?? DEFAULT_INTERVAL_SECONDS;
  if (!Number.isInteger(intervalSeconds) || intervalSeconds < 1 || intervalSeconds > 86400) {
    throw new LocalModeError('invalid_interval', '--interval must be an integer between 1 and 86400');
  }
  let explicitCloudSync: CloudSyncConfig | null | undefined;
  if (opts.cloudSync === null) {
    explicitCloudSync = null;
  } else if (opts.cloudSync !== undefined) {
    explicitCloudSync = normalizeCloudSyncConfig(opts.cloudSync);
    if (!explicitCloudSync) {
      throw new LocalModeError('invalid_cloud_sync', 'cloud sync requires both an http(s) --cloud-url and a --cloud-token');
    }
  }

  const localPaths = resolveLocalPaths(opts.paths);
  ensureDataDir(localPaths);
  mkdirSync(localPaths.cacheDir, { recursive: true, mode: 0o700 });

  const webRoot = detectWebRoot({ webDir: opts.webDir, env, cwd, moduleDir: opts.moduleDir });
  const adminKey = randomBytes(32).toString('hex');
  let pairInfo: LocalPairPayload | null = null;
  const serverCtx: ServerContext = createServerContext(
    {
      port: requestedPort,
      host: LOCAL_HOST,
      databasePath: path.join(localPaths.dataDir, 'server.sqlite'),
      adminKey,
      corsOrigin: env.CORS_ORIGIN?.trim() || LOCAL_CORS_ORIGIN,
      ingestRenormalize: true,
      nodeEnv: env.NODE_ENV ?? 'production',
      webRoot,
      localMode: true,
    },
    { localPair: () => pairInfo },
  );

  let server: ReturnType<typeof serve> | null = null;
  try {
    try {
      server = serve({ fetch: serverCtx.app.fetch, port: requestedPort, hostname: LOCAL_HOST });
      // Keep-alive must outlive a long first-time scan; otherwise a pooled
      // socket can be closed by the server before the sync POST reuses it.
      const httpServer = server as unknown as import('node:http').Server;
      httpServer.keepAliveTimeout = 120_000;
      httpServer.headersTimeout = 125_000;
      await once(server, 'listening');
    } catch (error) {
      const code = (error as NodeJS.ErrnoException | null)?.code;
      if (code === 'EADDRINUSE') {
        throw new LocalModeError(
          'port_in_use',
          `port ${requestedPort} on ${LOCAL_HOST} is already in use (another 'token-pulse local' may be running; pass --port <n>)`,
        );
      }
      throw new LocalModeError('server_start_failed', `could not start local server on ${LOCAL_HOST}:${requestedPort}: ${error instanceof Error ? error.message : String(error)}`);
    }
    const address = server.address() as AddressInfo | string | null;
    if (!address || typeof address === 'string') {
      throw new LocalModeError('server_start_failed', 'local server did not expose a TCP address');
    }
    const port = address.port;
    const serverUrl = `http://${LOCAL_HOST}:${port}`;

    const existing = readLocalState(localPaths.configPath);
    let salt: string;
    let deviceId: string;
    if (existing && HEX64_RE.test(existing.salt) && HEX64_RE.test(existing.device_id)) {
      salt = existing.salt.toLowerCase();
      deviceId = existing.device_id.toLowerCase();
    } else {
      salt = generateSalt();
      deviceId = deriveDeviceId(salt);
    }
    const deviceName =
      (opts.deviceName ?? existing?.device_name ?? (os.hostname() || 'token-pulse-local')).trim().slice(0, 80) || 'token-pulse-local';
    const cloudResolution = resolveCloudSyncConfig({
      explicit: explicitCloudSync,
      hasExplicit: opts.cloudSync !== undefined,
      stored: existing?.cloud_sync,
      env,
      baseRaw: readRawConfigObject(opts.paths),
    });
    const cloudSyncConfig = cloudResolution.config;
    const reusable =
      existing && existing.salt.toLowerCase() === salt && existing.device_id.toLowerCase() === deviceId ? existing : null;

    let readToken = '';
    let readTokenId: string | undefined;
    let deviceToken = '';
    let deviceTokenId: string | undefined;

    if (reusable) {
      const readOk = reusable.read_token ? await tokenWorks(doFetch, `${serverUrl}/api/v1/devices`, reusable.read_token) : false;
      if (readOk) {
        readToken = reusable.read_token;
        readTokenId = reusable.read_token_id;
      } else if (reusable.read_token_id) {
        await revokeLocalToken(doFetch, serverUrl, adminKey, reusable.read_token_id);
      }
      const deviceOk = reusable.device_token
        ? await tokenWorks(doFetch, `${serverUrl}/api/v1/config/catalog`, reusable.device_token)
        : false;
      if (deviceOk) {
        deviceToken = reusable.device_token;
        deviceTokenId = reusable.device_token_id;
      } else if (reusable.device_token_id) {
        await revokeLocalToken(doFetch, serverUrl, adminKey, reusable.device_token_id);
      }
    }

    if (!readToken) {
      const created = parseCreatedToken(
        await localAdmin(doFetch, serverUrl, adminKey, 'POST', '/api/v1/admin/tokens', { kind: 'read', label: 'local-dashboard' }),
      );
      readToken = created.token;
      readTokenId = created.token_info.id;
    }
    if (!deviceToken) {
      const created = parseCreatedToken(
        await localAdmin(doFetch, serverUrl, adminKey, 'POST', '/api/v1/admin/tokens', {
          kind: 'device',
          label: 'local-collector',
          device_name: deviceName,
        }),
      );
      deviceToken = created.token;
      deviceTokenId = created.token_info.id;
    }

    const storedCloudSync = normalizeCloudSyncConfig(existing?.cloud_sync);
    const persistedCloudSync =
      cloudResolution.source === 'explicit' && cloudSyncConfig ? cloudSyncConfig : storedCloudSync ?? undefined;
    const state: LocalStateFile = {
      version: LOCAL_STATE_VERSION,
      port,
      server_url: serverUrl,
      device_token: deviceToken,
      device_token_id: deviceTokenId,
      read_token: readToken,
      read_token_id: readTokenId,
      device_id: deviceId,
      salt,
      device_name: deviceName,
      created_at: reusable?.created_at ?? new Date(now()).toISOString(),
      updated_at: new Date(now()).toISOString(),
      ...(persistedCloudSync ? { cloud_sync: persistedCloudSync } : {}),
    };
    writePrivateFile(localPaths.configPath, `${JSON.stringify(state, null, 2)}\n`);
    pairInfo = { server_url: serverUrl, read_token: readToken, device_name: deviceName };

    const config: CollectorConfig = normalizeConfig({
      server_url: serverUrl,
      device_token: deviceToken,
      device_name: deviceName,
      device_id: deviceId,
      salt,
      interval_seconds: intervalSeconds,
      batch_size: DEFAULT_BATCH_SIZE,
    });
    const engine = new Engine({
      paths: localPaths,
      config,
      env,
      platform,
      homeDir: opts.homeDir,
      fetchImpl: doFetch,
      now,
      log,
    });
    const cloudSync = cloudSyncConfig
      ? new LocalCloudSync({
          ...cloudSyncConfig,
          localDbPath: path.join(localPaths.dataDir, 'server.sqlite'),
          localServerUrl: serverUrl,
          adminKey,
          localDeviceId: deviceId,
          localDeviceName: deviceName,
          batchSize: config.batch_size,
          fetchImpl: doFetch,
          now,
          log,
        })
      : null;

    let closed = false;
    const close = async (): Promise<void> => {
      if (closed) return;
      closed = true;
      pairInfo = null;
      try {
        engine.close();
      } catch {
        /* best effort */
      }
      try {
        cloudSync?.close();
      } catch {
        /* best effort */
      }
      try {
        serverCtx.hub.closeAll();
      } catch {
        /* best effort */
      }
      const srv = server;
      if (srv) {
        await new Promise<void>((resolve) => {
          let settled = false;
          const finish = (): void => {
            if (settled) return;
            settled = true;
            clearTimeout(force);
            resolve();
          };
          const force = setTimeout(finish, 1500);
          force.unref?.();
          try {
            srv.close(() => finish());
          } catch {
            finish();
            return;
          }
          const handle = srv as unknown as { closeIdleConnections?: () => void; closeAllConnections?: () => void };
          handle.closeIdleConnections?.();
          setTimeout(() => {
            try {
              handle.closeAllConnections?.();
            } catch {
              /* ignore */
            }
          }, 200).unref?.();
        });
      }
      try {
        serverCtx.close();
      } catch {
        /* best effort */
      }
    };

    return {
      serverUrl,
      port,
      webUiUrl: webRoot ? `${serverUrl}/` : null,
      webRoot,
      localPaths,
      readToken,
      deviceToken,
      deviceId,
      deviceName,
      intervalSeconds,
      engine,
      cloudSync: cloudSyncConfig,
      cloudSyncSource: cloudResolution.source,
      adminKey,
      runOnce: async (): Promise<RoundResult> => {
        const round = await engine.runRound({ catalogTimeoutMs: 5000 });
        if (cloudSync) {
          try {
            round.cloud_sync = await cloudSync.runRound();
          } catch (error) {
            round.cloud_sync = cloudSyncFailure(error);
          }
        }
        return round;
      },
      close,
    };
  } catch (error) {
    pairInfo = null;
    try {
      serverCtx.hub.closeAll();
    } catch {
      /* ignore */
    }
    if (server) {
      const srv = server;
      await new Promise<void>((resolve) => {
        let settled = false;
        const finish = (): void => {
          if (settled) return;
          settled = true;
          resolve();
        };
        try {
          srv.close(() => finish());
        } catch {
          finish();
          return;
        }
        setTimeout(finish, 500).unref?.();
        (srv as unknown as { closeAllConnections?: () => void }).closeAllConnections?.();
      });
    }
    try {
      serverCtx.close();
    } catch {
      /* ignore */
    }
    throw error;
  }
}

export interface LocalLoopOptions {
  intervalSeconds: number;
  onRound?: (round: RoundResult) => void;
  onError?: (error: unknown) => void;
}

export interface LocalLoop {
  stop(): void | Promise<void>;
  /** Run one round now unless one is already running or the loop is stopped. */
  runNow(): Promise<void>;
}

function cleanWorkerEnv(env: NodeJS.ProcessEnv): Record<string, string> {
  const copy: Record<string, string> = {};
  for (const [key, value] of Object.entries(env)) {
    if (typeof value === 'string') copy[key] = value;
  }
  return copy;
}

/**
 * Run scan/sync rounds on a worker thread so synchronous SQLite/file scanning never blocks the
 * loopback HTTP server that serves the dashboard and pairing endpoint. Falls back to the
 * in-process loop when the compiled worker entry is not available (source-mode tests).
 */
function startWorkerLoop(session: LocalSession, options: LocalLoopOptions, workerUrl: URL): LocalLoop {
  const worker = new Worker(workerUrl, {
    workerData: {
      paths: session.localPaths,
      config: session.engine.config,
      env: cleanWorkerEnv(process.env),
      platform: process.platform,
      homeDir: session.localPaths.userHome,
      intervalSeconds: Math.max(1, options.intervalSeconds),
      cloudSync: session.cloudSync
        ? {
            config: session.cloudSync,
            localServerUrl: session.serverUrl,
            localDbPath: path.join(session.localPaths.dataDir, 'server.sqlite'),
            adminKey: session.adminKey,
            batchSize: session.engine.config.batch_size,
          }
        : null,
    },
  });
  let stopped = false;
  let exited = false;
  const exitPromise = new Promise<void>((resolve) => {
    worker.once('exit', () => {
      exited = true;
      resolve();
    });
  });
  worker.on('message', (message: { type?: string; round?: RoundResult; message?: string } | null | undefined) => {
    if (!message || typeof message !== 'object') return;
    if (message.type === 'round' && message.round) options.onRound?.(message.round);
    else if (message.type === 'error') options.onError?.(new Error(message.message ?? 'local worker error'));
  });
  worker.on('error', (error) => {
    options.onError?.(error);
  });
  return {
    runNow(): Promise<void> {
      if (stopped || exited) return Promise.resolve();
      try {
        worker.postMessage({ type: 'runNow' });
      } catch {
        /* worker already gone */
      }
      return Promise.resolve();
    },
    async stop(): Promise<void> {
      if (stopped) return;
      stopped = true;
      if (!exited) {
        try {
          worker.postMessage({ type: 'shutdown' });
        } catch {
          /* ignore */
        }
        await Promise.race([exitPromise, new Promise<void>((resolve) => setTimeout(resolve, 900).unref?.())]);
      }
      if (!exited) {
        try {
          await worker.terminate();
        } catch {
          /* ignore */
        }
      }
    },
  };
}

/** Periodic scan/sync rounds for a local session; errors never stop the timer. */
export function startLocalLoop(session: LocalSession, options: LocalLoopOptions): LocalLoop {
  const workerUrl = new URL('./local-worker.js', import.meta.url);
  if (existsSync(fileURLToPath(workerUrl))) {
    try {
      return startWorkerLoop(session, options, workerUrl);
    } catch {
      /* fall back to the in-process loop */
    }
  }
  let running = false;
  let stopped = false;
  let timer: NodeJS.Timeout | null = null;
  const runNow = async (): Promise<void> => {
    if (running || stopped) return;
    running = true;
    try {
      const round = await session.runOnce();
      options.onRound?.(round);
    } catch (error) {
      options.onError?.(error);
    } finally {
      running = false;
    }
  };
  timer = setInterval(() => {
    void runNow();
  }, Math.max(1, options.intervalSeconds) * 1000);
  return {
    stop() {
      stopped = true;
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
    },
    runNow,
  };
}

/** Open the local dashboard in the default browser (best effort, detached). */
export function openLocalDashboard(url: string, platform: NodeJS.Platform = process.platform): boolean {
  try {
    let command: string;
    let args: string[];
    if (platform === 'win32') {
      command = 'rundll32.exe';
      args = ['url.dll,FileProtocolHandler', url];
    } else if (platform === 'darwin') {
      command = 'open';
      args = [url];
    } else {
      command = 'xdg-open';
      args = [url];
    }
    const child = spawn(command, args, { detached: true, stdio: 'ignore', windowsHide: true });
    child.on('error', () => {});
    child.unref();
    return true;
  } catch {
    return false;
  }
}
