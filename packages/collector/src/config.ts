import { execFileSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseVendorMapEntry } from '@token-pulse/shared';
import type { VendorMapEntry } from '@token-pulse/shared';
import { isBuiltinAdapterName } from './adapters/types.js';

export const DEFAULT_INTERVAL_SECONDS = 30;
export const DEFAULT_BATCH_SIZE = 200;
export const DEFAULT_HEARTBEAT_INTERVAL_SECONDS = 60;
export const DEFAULT_LOOKBACK_DAYS = { opencode: 30, minimax: 90 };
export const HARNESS_ID_RE = /^[a-z0-9][a-z0-9-]{1,63}$/;

export class ConfigError extends Error {
  readonly code: string;
  constructor(code: string, message: string) {
    super(message);
    this.name = 'ConfigError';
    this.code = code;
  }
}

export interface CustomHarnessConfig {
  id: string;
  display_name?: string;
  base_adapter: string;
  scan_paths?: string[];
  enabled: boolean;
}

export interface CollectorConfig {
  server_url: string;
  device_token: string;
  device_name: string;
  device_id: string;
  salt: string;
  interval_seconds: number;
  batch_size: number;
  scan_roots: Record<string, string>;
  custom_harnesses: CustomHarnessConfig[];
  vendor_map: VendorMapEntry[];
  catalog?: { version: number; fetched_at: string };
  heartbeat_interval_seconds?: number;
  enabled_harnesses?: string[];
  initial_lookback_days?: { opencode?: number; minimax?: number };
}

export interface ResolvedPaths {
  /** TokenPulse data directory (~/.token-pulse by default). */
  dataDir: string;
  configPath: string;
  statePath: string;
  cacheDir: string;
  catalogPath: string;
  pidPath: string;
  logPath: string;
  /** OS user home directory (for ~ expansion in scan paths). */
  userHome: string;
  /** True when the data directory came from --config / TOKEN_PULSE_HOME (kept for diagnostics). */
  isolated: boolean;
}

export interface ResolvePathsOptions {
  configArg?: string;
  env?: NodeJS.ProcessEnv;
  cwd?: string;
  userHome?: string;
}

export function resolvePaths(opts: ResolvePathsOptions = {}): ResolvedPaths {
  const env = opts.env ?? process.env;
  const userHome = opts.userHome ?? os.homedir();
  const cwd = opts.cwd ?? process.cwd();
  let dataDir: string;
  let configPath: string | undefined;
  let isolated = false;
  if (opts.configArg) {
    isolated = true;
    const resolved = path.resolve(cwd, opts.configArg);
    if (resolved.toLowerCase().endsWith('.json')) {
      configPath = resolved;
      dataDir = path.dirname(resolved);
    } else {
      dataDir = resolved;
    }
  } else if (env.TOKEN_PULSE_HOME && env.TOKEN_PULSE_HOME.trim()) {
    isolated = true;
    dataDir = path.resolve(cwd, env.TOKEN_PULSE_HOME.trim());
  } else {
    dataDir = path.join(userHome, '.token-pulse');
  }
  const finalConfigPath = configPath ?? path.join(dataDir, 'config.json');
  return {
    dataDir,
    configPath: finalConfigPath,
    statePath: path.join(dataDir, 'collector-state.sqlite'),
    cacheDir: path.join(dataDir, 'cache'),
    catalogPath: path.join(dataDir, 'cache', 'catalog.json'),
    pidPath: path.join(dataDir, 'daemon.pid'),
    logPath: path.join(dataDir, 'daemon.log'),
    userHome,
    isolated,
  };
}

/** Ensure the state directory exists with owner-only permissions (0700 on POSIX). */
export function ensureDataDir(paths: ResolvedPaths): void {
  mkdirSync(paths.dataDir, { recursive: true, mode: 0o700 });
  if (process.platform !== 'win32') {
    try {
      chmodSync(paths.dataDir, 0o700);
    } catch {
      /* best effort */
    }
  }
}

/** Best-effort owner-only ACL for a file on Windows (DESIGN §11.1). */
export function restrictFilePermissionsWindows(filePath: string): void {
  if (process.platform !== 'win32') return;
  const user = process.env.USERNAME || process.env.USER || '';
  if (!user) return;
  try {
    execFileSync('icacls', [filePath, '/inheritance:r', '/grant:r', `${user}:F`], {
      stdio: 'ignore',
      timeout: 5000,
      windowsHide: true,
    });
  } catch {
    /* ACL hardening is best effort; never fail config writes because of it */
  }
}

/** Write a file with owner-only permissions (0600 / icacls on Windows) using tmp + rename. */
export function writePrivateFile(filePath: string, content: string): void {
  const dir = path.dirname(filePath);
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tmp = `${filePath}.${process.pid}.tmp`;
  writeFileSync(tmp, content, { encoding: 'utf8', mode: 0o600 });
  if (process.platform !== 'win32') {
    try {
      chmodSync(tmp, 0o600);
    } catch {
      /* best effort */
    }
  }
  renameSync(tmp, filePath);
  if (process.platform === 'win32') {
    restrictFilePermissionsWindows(filePath);
  } else {
    try {
      chmodSync(filePath, 0o600);
    } catch {
      /* best effort */
    }
  }
}

/** Validate and normalize `server_url`: http/https only, no credentials, no trailing slash. */
export function normalizeServerUrl(input: string): string {
  const raw = String(input ?? '').trim();
  if (!raw) throw new ConfigError('invalid_server_url', 'server_url is required');
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new ConfigError('invalid_server_url', 'server_url must be a valid URL');
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    throw new ConfigError('invalid_server_url', 'server_url must use http: or https:');
  }
  if (url.username || url.password) {
    throw new ConfigError('invalid_server_url', 'server_url must not contain credentials');
  }
  if (url.search || url.hash) {
    throw new ConfigError('invalid_server_url', 'server_url must not contain a query or fragment');
  }
  const pathname = url.pathname.replace(/\/+$/, '');
  return `${url.protocol}//${url.host}${pathname}`;
}

/** Mask a device token for status / doctor / logs (e.g. tp_dev_****). */
export function maskToken(token: string | undefined | null): string {
  const value = String(token ?? '');
  if (!value) return '(not set)';
  const match = /^(tp_[a-z]+_)/.exec(value);
  if (match) return `${match[1]}****`;
  return `${value.slice(0, 4)}****`;
}

export function isValidHarnessId(id: string): boolean {
  return HARNESS_ID_RE.test(id);
}

export function normalizeCustomHarness(input: unknown, index: number): CustomHarnessConfig {
  if (typeof input !== 'object' || input === null || Array.isArray(input)) {
    throw new ConfigError('invalid_config', `custom_harnesses[${index}] must be an object`);
  }
  const obj = input as Record<string, unknown>;
  const id = typeof obj.id === 'string' ? obj.id.trim() : '';
  if (!isValidHarnessId(id)) {
    throw new ConfigError('invalid_config', `custom_harnesses[${index}].id is not a valid harness slug`);
  }
  const baseAdapter = typeof obj.base_adapter === 'string' ? obj.base_adapter.trim() : 'generic-hook';
  if (!isBuiltinAdapterName(baseAdapter)) {
    throw new ConfigError('invalid_config', `custom_harnesses[${index}].base_adapter is not a built-in adapter`);
  }
  const result: CustomHarnessConfig = {
    id,
    base_adapter: baseAdapter,
    enabled: obj.enabled === undefined ? true : obj.enabled === true,
  };
  if (typeof obj.display_name === 'string' && obj.display_name.trim()) {
    result.display_name = obj.display_name.trim().slice(0, 128);
  }
  if (Array.isArray(obj.scan_paths)) {
    const paths = obj.scan_paths.filter((p): p is string => typeof p === 'string' && p.trim() !== '');
    if (paths.length > 0) result.scan_paths = paths.map((p) => p.trim());
  }
  return result;
}

export function normalizeVendorMap(input: unknown): VendorMapEntry[] {
  if (input === undefined) return [];
  if (!Array.isArray(input)) throw new ConfigError('invalid_config', 'vendor_map must be an array');
  const out: VendorMapEntry[] = [];
  for (let i = 0; i < input.length; i += 1) {
    try {
      out.push(parseVendorMapEntry(input[i]));
    } catch {
      throw new ConfigError('invalid_config', `vendor_map[${i}] is not a valid vendor-map entry`);
    }
  }
  return out;
}

function clampInt(value: unknown, fallback: number, min: number, max: number): number {
  const n = typeof value === 'number' ? value : Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, Math.floor(n)));
}

/** Validate / normalize a raw config object (already parsed JSON). */
export function normalizeConfig(raw: unknown): CollectorConfig {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    throw new ConfigError('invalid_config', 'config.json must contain a JSON object');
  }
  const obj = raw as Record<string, unknown>;
  const serverUrlRaw = typeof obj.server_url === 'string' ? obj.server_url.trim() : '';
  const server_url = serverUrlRaw ? normalizeServerUrl(serverUrlRaw) : '';
  const device_token = typeof obj.device_token === 'string' ? obj.device_token.trim() : '';
  const device_name = typeof obj.device_name === 'string' ? obj.device_name.trim().slice(0, 128) : '';
  const device_id = typeof obj.device_id === 'string' ? obj.device_id.trim() : '';
  const salt = typeof obj.salt === 'string' ? obj.salt.trim() : '';
  if (!salt) throw new ConfigError('invalid_config', 'config.json is missing salt (run `token-pulse init`)');
  if (!device_id) throw new ConfigError('invalid_config', 'config.json is missing device_id (run `token-pulse init`)');
  const intervalRaw = obj.interval_seconds !== undefined ? obj.interval_seconds : obj.scan_interval_seconds;
  const interval_seconds = clampInt(intervalRaw, DEFAULT_INTERVAL_SECONDS, 1, 86400);
  const batch_size = clampInt(obj.batch_size, DEFAULT_BATCH_SIZE, 1, 1000);
  const scan_roots: Record<string, string> = {};
  if (obj.scan_roots && typeof obj.scan_roots === 'object' && !Array.isArray(obj.scan_roots)) {
    for (const [key, value] of Object.entries(obj.scan_roots as Record<string, unknown>)) {
      if (typeof value === 'string' && value.trim()) scan_roots[key] = value.trim();
    }
  }
  const custom_harnesses: CustomHarnessConfig[] = [];
  if (obj.custom_harnesses !== undefined) {
    if (!Array.isArray(obj.custom_harnesses)) throw new ConfigError('invalid_config', 'custom_harnesses must be an array');
    obj.custom_harnesses.forEach((entry, index) => custom_harnesses.push(normalizeCustomHarness(entry, index)));
  }
  const vendor_map = normalizeVendorMap(obj.vendor_map);
  const config: CollectorConfig = {
    server_url,
    device_token,
    device_name,
    device_id,
    salt,
    interval_seconds,
    batch_size,
    scan_roots,
    custom_harnesses,
    vendor_map,
  };
  if (obj.catalog && typeof obj.catalog === 'object' && !Array.isArray(obj.catalog)) {
    const cat = obj.catalog as Record<string, unknown>;
    const version = Number(cat.version);
    if (Number.isFinite(version) && version >= 1) {
      config.catalog = { version: Math.floor(version), fetched_at: typeof cat.fetched_at === 'string' ? cat.fetched_at : '' };
    }
  }
  if (obj.heartbeat_interval_seconds !== undefined) {
    config.heartbeat_interval_seconds = clampInt(obj.heartbeat_interval_seconds, DEFAULT_HEARTBEAT_INTERVAL_SECONDS, 1, 86400);
  }
  if (Array.isArray(obj.enabled_harnesses)) {
    const list = obj.enabled_harnesses.filter((v): v is string => typeof v === 'string' && v.trim() !== '');
    if (list.length > 0) config.enabled_harnesses = list;
  }
  if (obj.initial_lookback_days && typeof obj.initial_lookback_days === 'object' && !Array.isArray(obj.initial_lookback_days)) {
    const lb = obj.initial_lookback_days as Record<string, unknown>;
    const out: { opencode?: number; minimax?: number } = {};
    if (lb.opencode !== undefined) out.opencode = clampInt(lb.opencode, DEFAULT_LOOKBACK_DAYS.opencode, 1, 3650);
    if (lb.minimax !== undefined) out.minimax = clampInt(lb.minimax, DEFAULT_LOOKBACK_DAYS.minimax, 1, 3650);
    config.initial_lookback_days = out;
  }
  return config;
}

/** Apply environment-variable overrides in memory (never persisted). */
export function applyEnvOverrides(config: CollectorConfig, env: NodeJS.ProcessEnv): CollectorConfig {
  const out: CollectorConfig = { ...config };
  if (env.TOKEN_PULSE_SERVER_URL && env.TOKEN_PULSE_SERVER_URL.trim()) {
    out.server_url = normalizeServerUrl(env.TOKEN_PULSE_SERVER_URL);
  }
  if (env.TOKEN_PULSE_DEVICE_TOKEN && env.TOKEN_PULSE_DEVICE_TOKEN.trim()) {
    out.device_token = env.TOKEN_PULSE_DEVICE_TOKEN.trim();
  }
  if (env.TOKEN_PULSE_DEVICE_NAME && env.TOKEN_PULSE_DEVICE_NAME.trim()) {
    out.device_name = env.TOKEN_PULSE_DEVICE_NAME.trim().slice(0, 128);
  }
  if (env.TOKEN_PULSE_INTERVAL_SECONDS && env.TOKEN_PULSE_INTERVAL_SECONDS.trim()) {
    out.interval_seconds = clampInt(env.TOKEN_PULSE_INTERVAL_SECONDS, out.interval_seconds, 1, 86400);
  }
  return out;
}

export function configFileExists(paths: ResolvedPaths): boolean {
  return existsSync(paths.configPath);
}

/** Load config.json, apply defaults + env overrides. Throws ConfigError when missing or invalid. */
export function loadConfig(paths: ResolvedPaths, env: NodeJS.ProcessEnv = process.env): CollectorConfig {
  if (!existsSync(paths.configPath)) {
    throw new ConfigError('not_initialized', `config not found at ${paths.configPath}; run \`token-pulse init\``);
  }
  let raw: unknown;
  try {
    raw = JSON.parse(readFileSync(paths.configPath, 'utf8'));
  } catch {
    throw new ConfigError('invalid_config', 'config.json is not valid JSON');
  }
  const normalized = normalizeConfig(raw);
  return applyEnvOverrides(normalized, env);
}

/** Persist config.json with owner-only permissions. */
export function saveConfig(paths: ResolvedPaths, config: CollectorConfig): void {
  ensureDataDir(paths);
  writePrivateFile(paths.configPath, `${JSON.stringify(config, null, 2)}\n`);
}

/** Read the raw config file object (for updating while preserving unknown-but-safe fields is NOT done: config is normalized). */
export function readRawConfigObject(paths: ResolvedPaths): Record<string, unknown> {
  if (!existsSync(paths.configPath)) return {};
  try {
    const parsed = JSON.parse(readFileSync(paths.configPath, 'utf8')) as unknown;
    if (typeof parsed === 'object' && parsed !== null && !Array.isArray(parsed)) return parsed as Record<string, unknown>;
  } catch {
    /* fallthrough */
  }
  return {};
}

export interface DirPermissionInfo {
  path: string;
  exists: boolean;
  mode_octal?: string;
  owner_only?: boolean;
}

export function inspectDirPermissions(paths: ResolvedPaths): DirPermissionInfo {
  if (!existsSync(paths.dataDir)) return { path: paths.dataDir, exists: false };
  if (process.platform === 'win32') {
    return { path: paths.dataDir, exists: true, owner_only: true };
  }
  try {
    const mode = statSync(paths.dataDir).mode & 0o777;
    return { path: paths.dataDir, exists: true, mode_octal: mode.toString(8).padStart(4, '0'), owner_only: (mode & 0o077) === 0 };
  } catch {
    return { path: paths.dataDir, exists: true };
  }
}

export function inspectFilePermissions(filePath: string): { exists: boolean; mode_octal?: string; owner_only?: boolean } {
  if (!existsSync(filePath)) return { exists: false };
  if (process.platform === 'win32') return { exists: true, owner_only: true };
  try {
    const mode = statSync(filePath).mode & 0o777;
    return { exists: true, mode_octal: mode.toString(8).padStart(4, '0'), owner_only: (mode & 0o077) === 0 };
  } catch {
    return { exists: true };
  }
}
