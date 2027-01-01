import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import {
  DEFAULT_CATALOG,
  UsageEventSchema,
  parseIngestBatchRequest,
} from '@token-pulse/shared';
import { runCli } from '../src/cli-main.js';
import type { CliIO } from '../src/cli-main.js';
import { VERSION } from '../src/version.js';
import {
  CANARY,
  CANARY_STRINGS,
  cleanupTempDirs,
  createTempDir,
  outboxPayloads,
  readOutbox,
  readStateText,
} from './helpers.js';
import { buildClaudeFixture, buildCodexFixture } from './fixtures.js';

const pkgRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const distCli = path.join(pkgRoot, 'dist', 'cli.js');
const requireFromHere = createRequire(import.meta.url);

beforeAll(() => {
  if (existsSync(distCli)) return;
  const tsc = path.join(path.dirname(requireFromHere.resolve('typescript')), '..', 'bin', 'tsc');
  execFileSync(process.execPath, [tsc, '-p', path.join(pkgRoot, 'tsconfig.json')], { cwd: pkgRoot, stdio: 'ignore' });
  if (!existsSync(distCli)) throw new Error('failed to build dist/cli.js for CLI smoke tests');
}, 120000);

function jsonResponse(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), { status, headers: { 'content-type': 'application/json' } });
}

interface CliHarness {
  home: string;
  dataDir: string;
  env: NodeJS.ProcessEnv;
  io: CliIO;
  run: (argv: string[]) => Promise<number>;
  calls: Array<{ url: string; method: string; body: Buffer | null; headers: Record<string, string> }>;
  readonly stdout: string;
  readonly stderr: string;
  setStdin: (text: string) => void;
}

function makeCli(opts: { home?: string; env?: Record<string, string | undefined>; now?: number; platform?: NodeJS.Platform; cliPath?: string } = {}): CliHarness {
  const home = opts.home ?? createTempDir('tp-cli-');
  const dataDir = path.join(home, '.token-pulse');
  let stdout = '';
  let stderr = '';
  let stdin = '';
  const calls: CliHarness['calls'] = [];
  const mockFetch = async (input: unknown, init: RequestInit = {}): Promise<Response> => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : (input as { url: string }).url;
    const headers: Record<string, string> = {};
    if (init.headers && !(init.headers instanceof Headers) && !Array.isArray(init.headers)) {
      for (const [k, v] of Object.entries(init.headers)) headers[k.toLowerCase()] = String(v);
    }
    let body: Buffer | null = null;
    if (init.body !== undefined && init.body !== null) {
      if (typeof init.body === 'string') body = Buffer.from(init.body, 'utf8');
      else if (init.body instanceof Uint8Array) body = Buffer.from(init.body);
      else if (init.body instanceof ArrayBuffer) body = Buffer.from(new Uint8Array(init.body));
      else body = Buffer.from(String(init.body), 'utf8');
    }
    calls.push({ url, method: (init.method ?? 'GET').toUpperCase(), body, headers });
    if (url.endsWith('/health')) return jsonResponse({ ok: true, name: 'token-pulse', version: VERSION });
    if (url.endsWith('/api/v1/config/catalog')) return jsonResponse(DEFAULT_CATALOG);
    if (url.endsWith('/api/v1/ingest/batch')) {
      const batch = parseIngestBatchRequest(JSON.parse(gunzipSync(body!).toString('utf8')));
      return jsonResponse({ inserted: batch.events.length, deduplicated: 0, rejected: [] });
    }
    if (url.endsWith('/api/v1/devices/heartbeat')) return jsonResponse({ ok: true });
    return jsonResponse({ error: 'unexpected_url' }, 404);
  };
  const env: NodeJS.ProcessEnv = { TOKEN_PULSE_HOME: dataDir, ...opts.env };
  const io: CliIO = {
    stdout: (text: string): void => {
      stdout += text;
    },
    stderr: (text: string): void => {
      stderr += text;
    },
    readStdin: async (): Promise<string> => stdin,
    env,
    cwd: home,
    homeDir: home,
    platform: opts.platform ?? (process.platform === 'win32' ? 'win32' : 'linux'),
    fetchImpl: mockFetch as unknown as typeof fetch,
    now: () => opts.now ?? Date.now() + 10_000,
    cliPath: opts.cliPath ?? distCli,
  };
  return {
    home,
    dataDir,
    env,
    io,
    calls,
    async run(argv: string[]): Promise<number> {
      stdout = '';
      stderr = '';
      return runCli(argv, io);
    },
    get stdout(): string {
      return stdout;
    },
    get stderr(): string {
      return stderr;
    },
    setStdin(text: string): void {
      stdin = text;
    },
  };
}

async function initWith(cli: CliHarness, serverUrl = 'https://server.example.test', extra: string[] = []): Promise<void> {
  const code = await cli.run(['init', '--server-url', serverUrl, '--device-token', 'tp_dev_canary_token_0001', '--device-name', 'canary-laptop', '--json', ...extra]);
  expect(code, cli.stderr).toBe(0);
}

function assertNoCanary(text: string, label: string): void {
  for (const secret of CANARY_STRINGS) {
    if (text.includes(secret)) throw new Error(`${label} leaked canary: ${secret.slice(0, 20)}…`);
  }
}

const hookPayload = {
  harness_id: 'generic-hook',
  timestamp_utc: '2026-01-15T10:00:00.000Z',
  model: 'claude-sonnet-4-5',
  session_id: 'hook-session-CANARY-1',
  project_path: CANARY.posixPath,
  usage: { input_tokens: 100, output_tokens: 20, cache_read_tokens: 10, cache_write_tokens: 5, reasoning_tokens: 4 },
  prompt: CANARY.prompt,
  response: CANARY.response,
  api_key: CANARY.apiKey,
  authorization: CANARY.bearer,
  cookie: CANARY.cookie,
  email: CANARY.email,
  messages: [{ role: 'user', content: CANARY.prompt }],
};

afterEach(() => {
  cleanupTempDirs();
});

describe('CLI: help, version and exit codes', () => {
  it('prints help/version and returns non-zero for unknown commands or missing arguments', async () => {
    const cli = makeCli();
    expect(await cli.run(['--help'])).toBe(0);
    expect(cli.stdout).toContain('Usage: token-pulse');
    expect(cli.stdout).toContain('ingest-hook');
    expect(cli.stdout).toContain('Privacy:');
    expect(await cli.run(['help', 'scan'])).toBe(0);
    expect(cli.stdout).toContain('token-pulse scan --once');
    expect(await cli.run(['scan', '--help'])).toBe(0);
    expect(cli.stdout).toContain('--once');
    expect(await cli.run(['help', 'nope'])).toBe(2);
    expect(cli.stderr).toContain("unknown command 'nope'");
    expect(await cli.run(['--version'])).toBe(0);
    expect(cli.stdout.trim()).toBe(VERSION);
    expect(await cli.run(['version', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toEqual({ name: 'token-pulse', version: VERSION });
    expect(await cli.run(['frobnicate'])).toBe(2);
    expect(cli.stderr).toContain("unknown command 'frobnicate'");
    expect(await cli.run(['init'])).toBe(2);
    expect(cli.stderr).toContain('--server-url is required');
    expect(await cli.run(['status'])).toBe(1);
    expect(cli.stderr).toContain('not_initialized');
    expect(await cli.run(['harness'])).toBe(2);
    expect(await cli.run(['vendor-map'])).toBe(2);
    expect(await cli.run(['daemon'])).toBe(2);
    expect(await cli.run(['daemon', 'bogus'])).toBe(2);
    expect(await cli.run(['harness', 'bogus'])).toBe(2);
    expect(await cli.run(['vendor-map', 'bogus'])).toBe(2);
  });

  it('runs the built dist/cli.js with node', () => {
    const help = spawnSync(process.execPath, [distCli, '--help'], { encoding: 'utf8', timeout: 30000 });
    expect(help.status).toBe(0);
    expect(help.stdout).toContain('Usage: token-pulse');
    const version = spawnSync(process.execPath, [distCli, '--version'], { encoding: 'utf8', timeout: 30000 });
    expect(version.status).toBe(0);
    expect(version.stdout.trim()).toBe(VERSION);
    const bad = spawnSync(process.execPath, [distCli, 'nope'], { encoding: 'utf8', timeout: 30000 });
    expect(bad.status).toBe(2);
    expect(bad.stderr).toContain("unknown command 'nope'");
  });
});

describe('CLI: init, doctor, status', () => {
  it('init writes config.json with generated salt/device id and never prints the raw token or salt', async () => {
    const cli = makeCli();
    const code = await cli.run(['init', '--server-url', 'https://server.example.test/', '--device-token', 'tp_dev_canary_token_0001', '--device-name', 'canary-laptop', '--interval', '15', '--json']);
    expect(code, cli.stderr).toBe(0);
    const result = JSON.parse(cli.stdout) as Record<string, any>;
    expect(result.ok).toBe(true);
    expect(result.config_path).toBe(path.join(cli.dataDir, 'config.json'));
    expect(result.data_dir).toBe(cli.dataDir);
    expect(result.server_url).toBe('https://server.example.test');
    expect(result.device_name).toBe('canary-laptop');
    expect(result.device_id).toMatch(/^[a-f0-9]{64}$/);
    expect(result.device_token).toBe('tp_dev_****');
    expect(result.salt_generated).toBe(true);
    expect(result.interval_seconds).toBe(15);
    expect(result.health.ok).toBe(true);
    expect(result.catalog.updated).toBe(true);
    expect(cli.stdout).not.toContain('tp_dev_canary_token_0001');

    const raw = JSON.parse(readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(raw.server_url).toBe('https://server.example.test');
    expect(raw.device_token).toBe('tp_dev_canary_token_0001');
    expect(raw.salt).toMatch(/^[a-f0-9]{64}$/);
    expect(raw.device_id).toBe(result.device_id);
    expect(raw.device_name).toBe('canary-laptop');
    expect(raw.interval_seconds).toBe(15);
    expect(raw.scan_interval_seconds).toBeUndefined();
    expect(raw.batch_size).toBe(200);
    expect(raw.custom_harnesses).toEqual([]);
    expect(raw.vendor_map).toEqual([]);
    expect(cli.stdout).not.toContain(raw.salt);

    // Second init without flags keeps the existing salt, device id and token.
    const code2 = await cli.run(['init', '--json']);
    expect(code2, cli.stderr).toBe(0);
    const result2 = JSON.parse(cli.stdout) as Record<string, any>;
    expect(result2.salt_generated).toBe(false);
    expect(result2.device_id).toBe(result.device_id);
    expect(result2.device_token).toBe('tp_dev_****');
    const raw2 = JSON.parse(readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(raw2.salt).toBe(raw.salt);
    expect(raw2.device_token).toBe('tp_dev_canary_token_0001');

    // Human output never leaks secrets either.
    expect(await cli.run(['init', '--interval', '20'])).toBe(0);
    expect(cli.stdout).toContain('TokenPulse initialized');
    expect(cli.stdout).toContain('salt: kept existing (not printed)');
    expect(cli.stdout).not.toContain(raw.salt);
    expect(cli.stdout).not.toContain('tp_dev_canary_token_0001');

    // Invalid inputs are usage errors.
    expect(await cli.run(['init', '--server-url', 'ftp://example.test', '--device-token', 'x'])).toBe(2);
    expect(await cli.run(['init', '--server-url', 'https://server.example.test', '--device-token', 'has space'])).toBe(2);
    expect(await cli.run(['init', '--interval', '0'])).toBe(2);
  });

  it('doctor and status report config, harnesses, outbox and connectivity without leaking secrets', async () => {
    const cli = makeCli();
    await initWith(cli);
    const config = JSON.parse(readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;

    expect(await cli.run(['doctor', '--json'])).toBe(0);
    const doctor = JSON.parse(cli.stdout) as Record<string, any>;
    expect(doctor.version).toBe(VERSION);
    expect(doctor.config.exists).toBe(true);
    expect(doctor.config.valid).toBe(true);
    expect(doctor.config.device_token).toBe('tp_dev_****');
    expect(doctor.config.salt_present).toBe(true);
    expect(doctor.harnesses).toHaveLength(36);
    expect(doctor.harnesses.map((h: any) => h.id)).toContain('claude-code');
    const claude = doctor.harnesses.find((h: any) => h.id === 'claude-code');
    expect(claude.enabled).toBe(true);
    expect(claude.base_adapter).toBe('claude-code');
    expect(claude.builtin).toBe(true);
    expect(doctor.connectivity?.ok).toBe(true);
    expect(doctor.outbox).toEqual({ pending: 0, sent: 0, quarantined: 0 });
    assertNoCanary(cli.stdout, 'doctor --json');
    expect(cli.stdout).not.toContain(config.device_token);
    expect(cli.stdout).not.toContain(config.salt);

    expect(await cli.run(['doctor'])).toBe(0);
    expect(cli.stdout).toContain('TokenPulse doctor');
    expect(cli.stdout).toContain('tp_dev_****');
    expect(cli.stdout).not.toContain('tp_dev_canary_token_0001');
    expect(cli.stdout).not.toContain(config.salt);

    expect(await cli.run(['status', '--json'])).toBe(0);
    const status = JSON.parse(cli.stdout) as Record<string, any>;
    expect(status.config.config_path).toBe(path.join(cli.dataDir, 'config.json'));
    expect(status.config.server_url).toBe('https://server.example.test');
    expect(status.config.device_token).toBe('tp_dev_****');
    expect(status.config.salt_present).toBe(true);
    expect(status.outbox).toEqual({ pending: 0, sent: 0, quarantined: 0 });
    expect(status.daemon).toEqual({ pid: null, running: false });
    expect(status.catalog.source).toBe('cache');
    assertNoCanary(cli.stdout, 'status --json');
    expect(cli.stdout).not.toContain(config.device_token);
    expect(cli.stdout).not.toContain(config.salt);

    expect(await cli.run(['status'])).toBe(0);
    expect(cli.stdout).toContain('TokenPulse collector');
    expect(cli.stdout).toContain('outbox: pending=0 sent=0 quarantined=0');
    expect(cli.stdout).toContain('daemon: not running');
    expect(cli.stdout).not.toContain('tp_dev_canary_token_0001');
  });
});

describe('CLI: scan --once', () => {
  it('scans fixtures, syncs the outbox and sends heartbeat via the configured server', async () => {
    const cli = makeCli();
    await initWith(cli);
    cli.calls.length = 0;
    buildClaudeFixture(cli.home);

    // --dry-run parses and builds events without writing the outbox or syncing.
    const dry = await cli.run(['scan', '--once', '--harness', 'claude-code', '--dry-run', '--json']);
    expect(dry, cli.stderr).toBe(0);
    const dryRound = JSON.parse(cli.stdout) as Record<string, any>;
    expect(dryRound.scan.dry_run).toBe(true);
    expect(dryRound.scan.events).toHaveLength(2);
    expect(dryRound.sync).toBeUndefined();
    expect(dryRound.heartbeat).toBeUndefined();
    expect(dryRound.catalog).toBeUndefined();
    expect(readOutbox(path.join(cli.dataDir, 'collector-state.sqlite'))).toHaveLength(0);
    expect(cli.calls).toHaveLength(0);

    const code = await cli.run(['scan', '--once', '--harness', 'claude-code', '--json']);
    expect(code, cli.stderr).toBe(0);
    const round = JSON.parse(cli.stdout) as Record<string, any>;
    expect(round.scan.dry_run).toBe(false);
    expect(round.scan.totals.enqueued).toBe(2);
    expect(round.scan.harnesses).toHaveLength(1);
    expect(round.scan.harnesses[0].harness_id).toBe('claude-code');
    expect(round.scan.harnesses[0].parse_errors).toBe(1);
    expect(round.sync.inserted).toBe(2);
    expect(round.sync.retried).toBe(0);
    expect(round.sync.quarantined).toBe(0);
    expect(round.heartbeat.sent).toBe(true);
    expect(round.catalog.updated).toBe(true);
    const paths = new Set(cli.calls.map((c) => new URL(c.url).pathname));
    expect(paths).toEqual(new Set(['/api/v1/config/catalog', '/api/v1/ingest/batch', '/api/v1/devices/heartbeat']));
    for (const call of cli.calls) expect(call.url.startsWith('https://server.example.test/')).toBe(true);
    const rows = readOutbox(path.join(cli.dataDir, 'collector-state.sqlite'));
    expect(rows).toHaveLength(2);
    expect(rows.every((r) => r.sent_at !== null)).toBe(true);
    expect(cli.stdout).not.toContain('tp_dev_canary_token_0001');

    // Human output.
    expect(await cli.run(['scan', '--once', '--harness', 'claude-code'])).toBe(0);
    expect(cli.stdout).toContain('totals:');
    expect(cli.stdout).toContain('sync:');
    expect(cli.stdout).toContain('heartbeat:');

    // --no-sync enqueues without syncing.
    buildCodexFixture(cli.home);
    const noSync = await cli.run(['scan', '--once', '--harness', 'codex', '--no-sync', '--json']);
    expect(noSync, cli.stderr).toBe(0);
    const noSyncRound = JSON.parse(cli.stdout) as Record<string, any>;
    expect(noSyncRound.scan.totals.enqueued).toBe(2);
    expect(noSyncRound.sync).toBeUndefined();
    expect(noSyncRound.heartbeat).toBeUndefined();
    expect(noSyncRound.catalog).toBeUndefined();
    expect(readOutbox(path.join(cli.dataDir, 'collector-state.sqlite')).filter((r) => r.sent_at === null)).toHaveLength(2);
  });

  it('requires --once, validates --harness and requires init', async () => {
    const cli = makeCli();
    expect(await cli.run(['scan', '--once'])).toBe(1);
    expect(cli.stderr).toContain('not_initialized');
    await initWith(cli);
    expect(await cli.run(['scan'])).toBe(2);
    expect(cli.stderr).toContain('scan requires --once');
    expect(await cli.run(['scan', '--once', '--harness', '!!'])).toBe(2);
    expect(cli.stderr).toContain('invalid harness id');
  });
});

describe('CLI: rescan', () => {
  it('clears local scan/outbox state and re-uploads every event from scratch', async () => {
    const cli = makeCli();
    await initWith(cli);
    buildClaudeFixture(cli.home);
    const statePath = path.join(cli.dataDir, 'collector-state.sqlite');

    expect(await cli.run(['scan', '--once', '--harness', 'claude-code', '--json'])).toBe(0);
    expect(readOutbox(statePath)).toHaveLength(2);

    cli.calls.length = 0;
    const code = await cli.run(['rescan', '--json']);
    expect(code, cli.stderr).toBe(0);
    const result = JSON.parse(cli.stdout) as Record<string, any>;
    expect(result.ok).toBe(true);
    expect(result.daemon_stopped).toBe(false);
    expect(result.removed_state_files).toContain('collector-state.sqlite');
    expect(result.round.scan.totals.enqueued).toBe(2);
    expect(result.round.sync.inserted).toBe(2);
    expect(result.daemon_restarted).toBe(false);
    const paths = cli.calls.map((c) => new URL(c.url).pathname);
    expect(paths).toContain('/api/v1/ingest/batch');
    expect(paths).toContain('/api/v1/config/catalog');
    expect(paths).toContain('/api/v1/devices/heartbeat');
    expect(readOutbox(statePath)).toHaveLength(2);

    const help = await cli.run(['help', 'rescan']);
    expect(help).toBe(0);
    expect(cli.stdout).toContain('token-pulse rescan');
  });
});

describe('CLI: ingest-hook', () => {
  it('reads one JSON payload from stdin, drops sensitive extras, queues and syncs with --sync', async () => {
    const cli = makeCli();
    await initWith(cli);
    cli.setStdin(JSON.stringify(hookPayload));
    const code = await cli.run(['ingest-hook', '--harness', 'claude-code']);
    expect(code, cli.stderr).toBe(0);
    const result = JSON.parse(cli.stdout) as Record<string, any>;
    expect(result.ok).toBe(true);
    expect(result.event_id).toMatch(/^[a-f0-9]{64}$/);
    expect(result.queued).toBe(true);
    const statePath = path.join(cli.dataDir, 'collector-state.sqlite');
    const events = outboxPayloads(statePath);
    expect(events).toHaveLength(1);
    expect(Object.keys(events[0]!)).toHaveLength(24);
    expect(() => UsageEventSchema.parse(events[0])).not.toThrow();
    expect(events[0]!.harness_id).toBe('claude-code');
    expect(events[0]!.raw_model).toBe('claude-sonnet-4-5');
    expect(events[0]!.total_tokens).toBe(135);
    const stateText = readStateText(statePath);
    assertNoCanary(stateText, 'state after hook');
    expect(stateText).not.toContain(cli.home);

    // Idempotent re-delivery: same event id, queued=false.
    cli.setStdin(JSON.stringify(hookPayload));
    expect(await cli.run(['ingest-hook', '--harness', 'claude-code'])).toBe(0);
    const again = JSON.parse(cli.stdout) as Record<string, any>;
    expect(again.ok).toBe(true);
    expect(again.event_id).toBe(result.event_id);
    expect(again.queued).toBe(false);
    expect(outboxPayloads(statePath)).toHaveLength(1);

    // --json <payload> inline + --sync posts immediately.
    const payload2 = { ...hookPayload, request_id: 'req-hook-2', harness_id: 'codex' };
    expect(await cli.run(['ingest-hook', '--sync', '--json', JSON.stringify(payload2)])).toBe(0);
    const synced = JSON.parse(cli.stdout) as Record<string, any>;
    expect(synced.ok).toBe(true);
    expect(synced.queued).toBe(true);
    expect(synced.sync.inserted).toBe(2);
    expect(synced.sync.retried).toBe(0);
    const rows = readOutbox(statePath);
    expect(rows).toHaveLength(2);
    expect(rows.every((r) => r.sent_at !== null)).toBe(true);
    expect(outboxPayloads(statePath)[1]!.harness_id).toBe('codex');
    const ingestCall = cli.calls.find((c) => c.url.endsWith('/api/v1/ingest/batch'));
    expect(ingestCall).toBeDefined();
    const batch = parseIngestBatchRequest(JSON.parse(gunzipSync(ingestCall!.body!).toString('utf8')));
    expect(batch.events).toHaveLength(2);
    assertNoCanary(gunzipSync(ingestCall!.body!).toString('utf8'), 'hook ingest body');
  });

  it('rejects invalid payloads with exit code 2 and {ok:false}', async () => {
    const cli = makeCli();
    await initWith(cli);
    cli.setStdin('');
    expect(await cli.run(['ingest-hook'])).toBe(2);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, error: { code: 'validation_error' } });
    cli.setStdin('{not json');
    expect(await cli.run(['ingest-hook'])).toBe(2);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, error: { code: 'validation_error' } });
    cli.setStdin(JSON.stringify({ ...hookPayload, usage: { input_tokens: 10, output_tokens: 5, total_tokens: 99 } }));
    expect(await cli.run(['ingest-hook'])).toBe(2);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, error: { code: 'validation_error' } });
    cli.setStdin(JSON.stringify({ ...hookPayload, usage: { input_tokens: 0, output_tokens: 0 } }));
    expect(await cli.run(['ingest-hook'])).toBe(2);
    cli.setStdin(JSON.stringify(hookPayload));
    expect(await cli.run(['ingest-hook', '--harness', '!!'])).toBe(2);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, error: { code: 'validation_error' } });
    expect(readOutbox(path.join(cli.dataDir, 'collector-state.sqlite'))).toHaveLength(0);

    const uninitialized = makeCli();
    uninitialized.setStdin(JSON.stringify(hookPayload));
    expect(await uninitialized.run(['ingest-hook'])).toBe(1);
    expect(JSON.parse(uninitialized.stdout)).toMatchObject({ ok: false, error: { code: 'not_initialized' } });
  });
});

describe('CLI: harness and vendor-map management', () => {
  it('adds, lists, overrides and removes harness bindings', async () => {
    const cli = makeCli();
    await initWith(cli);
    expect(await cli.run(['harness', 'list', '--json'])).toBe(0);
    const initial = JSON.parse(cli.stdout) as { harnesses: Array<Record<string, any>> };
    expect(initial.harnesses).toHaveLength(36);
    expect(initial.harnesses.find((h) => h.id === 'claude-code')).toMatchObject({ adapter: 'claude-code', base_adapter: 'claude-code', builtin: true, custom: false, enabled: true });
    expect(initial.harnesses.find((h) => h.id === 'generic-hook')).toMatchObject({ adapter: 'generic-hook', base_adapter: 'generic-hook' });

    expect(await cli.run(['harness', 'add', 'my-tool', '--adapter', 'generic-hook', '--path', '~/my-tool/*.jsonl', '--name', 'My Tool', '--json'])).toBe(0);
    const added = JSON.parse(cli.stdout) as Record<string, any>;
    expect(added).toMatchObject({
      ok: true,
      id: 'my-tool',
      updated: false,
      builtin: false,
      harness: { id: 'my-tool', display_name: 'My Tool', base_adapter: 'generic-hook', scan_paths: ['~/my-tool/*.jsonl'], enabled: true },
    });
    const config = JSON.parse(readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(config.custom_harnesses).toHaveLength(1);
    expect(config.custom_harnesses[0]).toMatchObject({ id: 'my-tool', base_adapter: 'generic-hook', scan_paths: ['~/my-tool/*.jsonl'], enabled: true });

    expect(await cli.run(['harness', 'list', '--json'])).toBe(0);
    const listed = JSON.parse(cli.stdout) as { harnesses: Array<Record<string, any>> };
    expect(listed.harnesses).toHaveLength(37);
    const mine = listed.harnesses.find((h) => h.id === 'my-tool')!;
    expect(mine).toMatchObject({ adapter: 'generic-hook', base_adapter: 'generic-hook', custom: true, builtin: false, origin: 'custom', scan_paths: ['~/my-tool/*.jsonl'] });

    // Update keeps the adapter and replaces paths.
    expect(await cli.run(['harness', 'add', 'my-tool', '--path', '/home/canary-user/logs/*.jsonl', '--path', '/home/canary-user/alt/*.jsonl', '--json'])).toBe(0);
    const updated = JSON.parse(cli.stdout) as Record<string, any>;
    expect(updated.updated).toBe(true);
    expect(updated.harness.base_adapter).toBe('generic-hook');
    expect(updated.harness.scan_paths).toEqual(['/home/canary-user/logs/*.jsonl', '/home/canary-user/alt/*.jsonl']);
    expect(updated.harness.display_name).toBe('My Tool');

    // Override a built-in harness scan path.
    expect(await cli.run(['harness', 'add', 'claude-code', '--path', path.join(cli.home, 'custom-claude', '*.jsonl'), '--json'])).toBe(0);
    const override = JSON.parse(cli.stdout) as Record<string, any>;
    expect(override.builtin).toBe(true);
    expect(override.harness.base_adapter).toBe('claude-code');
    expect(await cli.run(['harness', 'list', '--json'])).toBe(0);
    const listed2 = JSON.parse(cli.stdout) as { harnesses: Array<Record<string, any>> };
    const claude = listed2.harnesses.find((h) => h.id === 'claude-code')!;
    expect(claude.custom).toBe(true);
    expect(claude.adapter).toBe('claude-code');
    expect(claude.scan_paths).toEqual([path.join(cli.home, 'custom-claude', '*.jsonl')]);

    // Human list output.
    expect(await cli.run(['harness', 'list'])).toBe(0);
    expect(cli.stdout).toContain('my-tool\tMy Tool');

    // Validation failures.
    expect(await cli.run(['harness', 'add', '!!', '--adapter', 'generic-hook'])).toBe(2);
    expect(await cli.run(['harness', 'add', 'bad-adapter', '--adapter', 'nope'])).toBe(2);
    expect(cli.stderr).toContain('invalid --adapter');
    expect(await cli.run(['harness', 'add', 'bad-path', '--path', '~/.ssh/*'])).toBe(2);
    expect(cli.stderr).toContain('sensitive location');
    expect(await cli.run(['harness', 'add', 'bad-path', '--path', path.join(cli.dataDir, '*.jsonl')])).toBe(2);
    expect(cli.stderr).toContain('inside the TokenPulse data directory');
    expect(await cli.run(['harness', 'add'])).toBe(2);

    // Remove custom harness; built-ins are not removable; unknown ids exit 1.
    expect(await cli.run(['harness', 'remove', 'my-tool', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, removed: true, id: 'my-tool' });
    expect(await cli.run(['harness', 'remove', 'my-tool', '--json'])).toBe(1);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, removed: false, error: 'not_found' });
    expect(await cli.run(['harness', 'remove', 'codex', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, removed: false, id: 'codex', reason: 'builtin_not_removable' });
    expect(await cli.run(['harness', 'remove'])).toBe(2);
    const after = JSON.parse(readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(after.custom_harnesses.map((c: any) => c.id)).toEqual(['claude-code']);
  });

  it('manages vendor-map entries and never persists unrecognized secret options', async () => {
    const cli = makeCli();
    expect(await cli.run(['vendor-map', 'add', '--host', 'relay.example.test', '--vendor', 'MyRelay', '--provider-type', 'relay'])).toBe(1);
    expect(cli.stderr).toContain('not_initialized');
    await initWith(cli);

    expect(await cli.run(['vendor-map', 'add', '--host', 'Relay.Example.Test', '--vendor', 'MyRelay', '--provider-type', 'relay', '--multiplier', '1.5', '--api-key', CANARY.apiKey, '--json'])).toBe(0);
    const added = JSON.parse(cli.stdout) as Record<string, any>;
    expect(added).toMatchObject({ ok: true, replaced: false, entry: { host: 'relay.example.test', vendor: 'MyRelay', provider_type: 'relay', multiplier: 1.5 } });
    expect(Object.keys(added.entry).sort()).toEqual(['host', 'multiplier', 'provider_type', 'vendor']);
    const configText = readFileSync(path.join(cli.dataDir, 'config.json'), 'utf8');
    expect(configText).not.toContain(CANARY.apiKey);
    expect(configText).not.toContain('api-key');

    expect(await cli.run(['vendor-map', 'add', '--alias', 'myrelay', '--vendor', 'MyRelay', '--provider-type', 'relay', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, entry: { alias: 'myrelay', vendor: 'MyRelay', provider_type: 'relay' } });
    // Same host replaces the previous entry.
    expect(await cli.run(['vendor-map', 'add', '--host', 'relay.example.test', '--vendor', 'MyRelay2', '--provider-type', 'aggregator', '--multiplier', '2', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, replaced: true, entry: { host: 'relay.example.test', vendor: 'MyRelay2', provider_type: 'aggregator', multiplier: 2 } });

    expect(await cli.run(['vendor-map', 'list', '--json'])).toBe(0);
    const listed = JSON.parse(cli.stdout) as { vendor_map: Array<Record<string, any>> };
    expect(listed.vendor_map).toHaveLength(2);
    expect(listed.vendor_map.map((e) => e.host ?? e.alias).sort()).toEqual(['myrelay', 'relay.example.test']);
    expect(await cli.run(['vendor-map', 'list'])).toBe(0);
    expect(cli.stdout).toContain('host=relay.example.test\tMyRelay2\taggregator\tx2');

    // Invalid entries are usage errors and leave the config untouched.
    expect(await cli.run(['vendor-map', 'add', '--host', 'relay.example.test', '--provider-type', 'relay'])).toBe(2);
    expect(await cli.run(['vendor-map', 'add', '--host', 'relay.example.test', '--vendor', 'X', '--provider-type', 'bogus'])).toBe(2);
    expect(cli.stderr).toContain('invalid vendor-map entry');
    expect(await cli.run(['vendor-map', 'add', '--host', 'relay.example.test', '--vendor', 'X', '--provider-type', 'relay', '--multiplier', '-1'])).toBe(2);
    expect(await cli.run(['vendor-map', 'add', '--vendor', 'X', '--provider-type', 'relay'])).toBe(2);

    expect(await cli.run(['vendor-map', 'remove', '--host', 'relay.example.test', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toEqual({ ok: true, removed: 1 });
    expect(await cli.run(['vendor-map', 'remove', '--alias', 'myrelay', '--json'])).toBe(0);
    expect(await cli.run(['vendor-map', 'remove', '--alias', 'myrelay', '--json'])).toBe(1);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: false, removed: 0, error: 'not_found' });
    expect(await cli.run(['vendor-map', 'list', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toEqual({ vendor_map: [] });
    expect(await cli.run(['vendor-map', 'list'])).toBe(0);
    expect(cli.stdout).toContain('(vendor map is empty)');
    expect(await cli.run(['vendor-map', 'remove'])).toBe(2);
  });
});

describe('CLI: daemon lifecycle', () => {
  it('starts a detached daemon, reports status, stops it and cleans stale pidfiles', async () => {
    const cli = makeCli();
    // Port 9 (discard) refuses connections locally so the child never reaches any external host.
    await initWith(cli, 'http://127.0.0.1:9');
    const pidPath = path.join(cli.dataDir, 'daemon.pid');
    const logPath = path.join(cli.dataDir, 'daemon.log');
    expect(await cli.run(['daemon', 'status', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toEqual({ pid: null, running: false });
    expect(await cli.run(['daemon', 'stop', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, stopped: false, reason: 'not_running' });

    let startedPid: number | null = null;
    try {
      const startCode = await cli.run(['daemon', 'start', '--json']);
      expect(startCode, cli.stderr).toBe(0);
      const started = JSON.parse(cli.stdout) as Record<string, any>;
      expect(started.ok).toBe(true);
      expect(started.started).toBe(true);
      expect(typeof started.pid).toBe('number');
      startedPid = started.pid as number;
      expect(existsSync(pidPath)).toBe(true);
      expect(readFileSync(pidPath, 'utf8').trim()).toBe(String(startedPid));
      expect(() => process.kill(startedPid!, 0)).not.toThrow();

      // Wait for the child to write its startup log line.
      let logText = '';
      for (let i = 0; i < 40; i += 1) {
        if (existsSync(logPath)) {
          logText = readFileSync(logPath, 'utf8');
          if (logText.includes('daemon started')) break;
        }
        await new Promise((r) => setTimeout(r, 100));
      }
      expect(logText).toContain('daemon started');
      expect(logText).toContain(`pid=${startedPid}`);

      expect(await cli.run(['daemon', 'status', '--json'])).toBe(0);
      expect(JSON.parse(cli.stdout)).toMatchObject({ pid: startedPid, running: true });
      expect(await cli.run(['daemon', 'status'])).toBe(0);
      expect(cli.stdout).toContain(`daemon running (pid ${startedPid})`);

      // Starting again reports the running daemon instead of spawning a second one.
      expect(await cli.run(['daemon', 'start', '--json'])).toBe(0);
      expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, started: false, already_running: true, running_pid: startedPid });
      expect(await cli.run(['daemon', 'start'])).toBe(0);
      expect(cli.stdout).toContain(`daemon already running (pid ${startedPid})`);

      const stopCode = await cli.run(['daemon', 'stop', '--json']);
      expect(stopCode, cli.stderr).toBe(0);
      const stopped = JSON.parse(cli.stdout) as Record<string, any>;
      expect(stopped).toMatchObject({ ok: true, stopped: true, pid: startedPid });
      startedPid = null;
      expect(existsSync(pidPath)).toBe(false);
      expect(() => process.kill(started.pid, 0)).toThrow();
      expect(await cli.run(['daemon', 'status', '--json'])).toBe(0);
      expect(JSON.parse(cli.stdout)).toEqual({ pid: null, running: false });
    } finally {
      if (startedPid !== null) {
        try {
          process.kill(startedPid, 'SIGKILL');
        } catch {
          /* already gone */
        }
      }
    }

    // Stale pidfile: status flags it and stop removes it.
    let deadPid = 0;
    for (let candidate = 4_000_000; candidate < 4_000_200; candidate += 1) {
      try {
        process.kill(candidate, 0);
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === 'ESRCH') {
          deadPid = candidate;
          break;
        }
      }
    }
    expect(deadPid).toBeGreaterThan(0);
    writeFileSync(pidPath, `${deadPid}\n`, 'utf8');
    expect(await cli.run(['daemon', 'status', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toEqual({ pid: deadPid, running: false, stale_pid: true });
    expect(await cli.run(['daemon', 'stop', '--json'])).toBe(0);
    expect(JSON.parse(cli.stdout)).toMatchObject({ ok: true, stopped: false, pid: deadPid, reason: 'stale_pid_removed' });
    expect(existsSync(pidPath)).toBe(false);
  }, 60000);
});

describe('CLI: config isolation and env overrides', () => {
  it('honours --config <dir> and TOKEN_PULSE_* environment overrides', async () => {
    const cli = makeCli();
    const otherDir = path.join(cli.home, 'other-data');
    mkdirSync(otherDir, { recursive: true });
    expect(await cli.run(['--config', otherDir, 'init', '--server-url', 'https://other.example.test', '--device-token', 'tp_dev_other_token_0002', '--json'])).toBe(0);
    const initOut = JSON.parse(cli.stdout) as Record<string, any>;
    expect(initOut.config_path).toBe(path.join(otherDir, 'config.json'));
    expect(existsSync(path.join(otherDir, 'config.json'))).toBe(true);
    expect(existsSync(path.join(cli.dataDir, 'config.json'))).toBe(false);
    expect(await cli.run(['--config', otherDir, 'status', '--json'])).toBe(0);
    const status = JSON.parse(cli.stdout) as Record<string, any>;
    expect(status.config.config_path).toBe(path.join(otherDir, 'config.json'));
    expect(status.config.server_url).toBe('https://other.example.test');
    // Default data dir is still uninitialized.
    expect(await cli.run(['status', '--json'])).toBe(1);
    expect(cli.stderr).toContain('not_initialized');
    // Explicit config.json path works too.
    expect(await cli.run(['--config', path.join(otherDir, 'config.json'), 'status', '--json'])).toBe(0);
    // A config path pointing at a non-existent directory is treated as a data directory.
    const missingDir = path.join(cli.home, 'missing-data');
    expect(await cli.run(['--config', missingDir, 'status', '--json'])).toBe(1);
    expect(cli.stderr).toContain(path.join(missingDir, 'config.json'));

    // Environment overrides apply at init and at load time, but are never persisted by later commands.
    const envCli = makeCli({
      env: {
        TOKEN_PULSE_SERVER_URL: 'https://env-server.example.test',
        TOKEN_PULSE_DEVICE_TOKEN: 'tp_dev_env_token_9999',
        TOKEN_PULSE_DEVICE_NAME: 'env-device',
        TOKEN_PULSE_INTERVAL_SECONDS: '45',
      },
    });
    expect(await envCli.run(['init', '--json'])).toBe(0);
    const envInit = JSON.parse(envCli.stdout) as Record<string, any>;
    expect(envInit.ok).toBe(true);
    expect(envInit.server_url).toBe('https://env-server.example.test');
    expect(envInit.device_name).toBe('env-device');
    expect(envInit.device_token).toBe('tp_dev_****');
    const stored = JSON.parse(readFileSync(path.join(envCli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(stored.server_url).toBe('https://env-server.example.test');
    expect(stored.device_token).toBe('tp_dev_env_token_9999');
    expect(stored.device_name).toBe('env-device');
    expect(stored.interval_seconds).toBe(30);
    expect(await envCli.run(['status', '--json'])).toBe(0);
    const envStatus = JSON.parse(envCli.stdout) as Record<string, any>;
    expect(envStatus.config.server_url).toBe('https://env-server.example.test');
    expect(envStatus.config.interval_seconds).toBe(45);
    expect(envStatus.config.device_token).toBe('tp_dev_****');
    // Changing the env token changes the effective token without rewriting config.json.
    const envCli2 = makeCli({ home: envCli.home, env: { TOKEN_PULSE_HOME: envCli.dataDir, TOKEN_PULSE_DEVICE_TOKEN: 'tp_dev_rotated_1111' } });
    expect(await envCli2.run(['status', '--json'])).toBe(0);
    expect(JSON.parse(envCli2.stdout).config.device_token).toBe('tp_dev_****');
    const stillStored = JSON.parse(readFileSync(path.join(envCli.dataDir, 'config.json'), 'utf8')) as Record<string, any>;
    expect(stillStored.device_token).toBe('tp_dev_env_token_9999');
  });
});
