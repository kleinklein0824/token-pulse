import { mkdtempSync, mkdirSync, writeFileSync, rmSync, readFileSync, existsSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { deriveDeviceId, generateSalt } from '@token-pulse/shared';
import { normalizeConfig, resolvePaths, saveConfig } from '../src/config.js';
import type { CollectorConfig, ResolvedPaths } from '../src/config.js';
import { Engine } from '../src/engine.js';
import type { EngineOptions } from '../src/engine.js';

/** Fixed wall clock for all fixtures (2026-01-15T12:00:00Z). */
export const FIXED_NOW = Date.UTC(2026, 0, 15, 12, 0, 0);

/** Fake canary values that must never reach the outbox, the state DB or any HTTP request. */
export const CANARY = {
  apiKey: 'sk-ant-api03-CANARY_API_KEY_ANTHROPIC_0000',
  bearer: 'Bearer eyJhbGciOi.CANARY.JWT',
  prompt: 'PROMPT_CANARY_请把这段文字原样输出_9f3a',
  response: 'RESPONSE_CANARY_model_reply_7c2e',
  winPath: 'C:\\Users\\canary-user\\secret-project\\src\\app.ts',
  winProject: 'C:\\Users\\canary-user\\secret-project',
  posixPath: '/home/canary-user/secret-project',
  email: 'canary-user@example.test',
  session: 'session-CANARY-7b1c',
  projectDir: 'CANARY_PROJECT_DIR',
  cookie: 'Cookie: session=CANARY_COOKIE_123',
  oauth: 'oauth CANARY_OAUTH_TOKEN',
  relayHost: 'relay.example.test',
} as const;

/** All strings that must never appear in outbox payloads / state sqlite / request bodies. */
export const CANARY_STRINGS: string[] = [
  CANARY.apiKey,
  CANARY.bearer,
  CANARY.prompt,
  CANARY.response,
  CANARY.winPath,
  CANARY.winProject,
  CANARY.posixPath,
  CANARY.email,
  CANARY.session,
  CANARY.projectDir,
  CANARY.cookie,
  CANARY.oauth,
  CANARY.relayHost,
  'CANARY_API_KEY_ANTHROPIC_0000',
  'CANARY_COOKIE_123',
  'CANARY_OAUTH_TOKEN',
  'PROMPT_CANARY',
  'RESPONSE_CANARY',
];

const tempDirs: string[] = [];

export function createTempDir(prefix: string = 'tp-collector-'): string {
  const dir = mkdtempSync(path.join(os.tmpdir(), prefix));
  tempDirs.push(dir);
  return dir;
}

export function cleanupTempDirs(): void {
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop()!;
    try {
      rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
    } catch {
      /* best effort on Windows */
    }
  }
}

export function writeText(filePath: string, content: string): void {
  mkdirSync(path.dirname(filePath), { recursive: true });
  writeFileSync(filePath, content, 'utf8');
}

export function writeJsonl(filePath: string, lines: Array<string | Record<string, unknown>>): void {
  const text = lines.map((line) => (typeof line === 'string' ? line : JSON.stringify(line))).join('\n') + '\n';
  writeText(filePath, text);
}

export function makeConfig(home: string, overrides: Record<string, unknown> = {}): CollectorConfig {
  const salt = typeof overrides.salt === 'string' ? overrides.salt : generateSalt();
  const raw: Record<string, unknown> = {
    server_url: 'http://127.0.0.1:9',
    device_token: 'tp_dev_test_token_0000',
    device_name: 'test-device',
    device_id: deriveDeviceId(salt),
    salt,
    interval_seconds: 30,
    batch_size: 200,
    ...overrides,
  };
  return normalizeConfig(raw);
}

export interface TestContext {
  home: string;
  dataDir: string;
  paths: ResolvedPaths;
  config: CollectorConfig;
  clock: { now: number };
  engine: (opts?: Partial<EngineOptions> & { config?: CollectorConfig }) => Engine;
  saveConfig: () => void;
}

export interface TestContextOptions {
  config?: Record<string, unknown>;
  home?: string;
  platform?: NodeJS.Platform;
  now?: number;
}

export function makeTestContext(opts: TestContextOptions = {}): TestContext {
  const home = opts.home ?? createTempDir();
  const dataDir = path.join(home, '.token-pulse');
  const paths = resolvePaths({ env: { TOKEN_PULSE_HOME: dataDir }, cwd: home, userHome: home });
  const config = makeConfig(home, opts.config ?? {});
  const clock = { now: opts.now ?? FIXED_NOW };
  const platform = opts.platform ?? (process.platform === 'win32' ? 'win32' : 'linux');
  const save = (): void => {
    saveConfig(paths, config);
  };
  const engine = (engineOpts: Partial<EngineOptions> & { config?: CollectorConfig } = {}): Engine => {
    const { config: cfgOverride, ...rest } = engineOpts;
    return new Engine({
      paths,
      config: cfgOverride ?? config,
      env: {},
      homeDir: home,
      platform,
      now: () => clock.now,
      ...rest,
    });
  };
  return { home, dataDir, paths, config, clock, engine, saveConfig: save };
}

export interface OutboxSnapshotRow {
  event_id: string;
  payload_json: string;
  created_at: string;
  attempts: number;
  next_retry_at: string | null;
  sent_at: string | null;
  last_error: string | null;
}

export function readOutbox(dbPath: string): OutboxSnapshotRow[] {
  const db = new DatabaseSync(dbPath, { readOnly: true });
  try {
    return db.prepare('SELECT event_id, payload_json, created_at, attempts, next_retry_at, sent_at, last_error FROM outbox ORDER BY created_at ASC, event_id ASC').all() as unknown as OutboxSnapshotRow[];
  } finally {
    db.close();
  }
}

export function readQuarantine(dbPath: string): Array<{ event_id: string; payload_json: string; reason: string; quarantined_at: string }> {
  const db = new DatabaseSync(dbPath, { readOnly: true });
  try {
    return db.prepare('SELECT event_id, payload_json, reason, quarantined_at FROM quarantine ORDER BY quarantined_at ASC').all() as unknown as Array<{ event_id: string; payload_json: string; reason: string; quarantined_at: string }>;
  } finally {
    db.close();
  }
}

/** Full text of the state DB (main file + WAL if present) for canary scans. */
export function readStateText(dbPath: string): string {
  let out = '';
  for (const file of [dbPath, `${dbPath}-wal`, `${dbPath}-shm`]) {
    if (existsSync(file)) out += readFileSync(file).toString('utf8');
  }
  return out;
}

export function outboxPayloads(dbPath: string): Array<Record<string, unknown>> {
  return readOutbox(dbPath).map((row) => JSON.parse(row.payload_json) as Record<string, unknown>);
}
