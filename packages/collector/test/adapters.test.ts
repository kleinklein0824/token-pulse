import { afterEach, describe, expect, it } from 'vitest';
import { appendFileSync, mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { zstdCompressSync } from 'node:zlib';
import { computeEventId, deriveDeviceId, generateSalt, saltedSha256, sha256Hex } from '@token-pulse/shared';
import { createAdapter, buildEnabledAdapters, listHarnessBindings } from '../src/adapters/registry.js';
import { parseCodexConfigToml } from '../src/adapters/codex.js';
import { normalizePathForHash } from '../src/pipeline.js';
import { USAGE_EVENT_KEYS } from '../src/pipeline.js';
import {
  CANARY,
  FIXED_NOW,
  cleanupTempDirs,
  createTempDir,
  makeTestContext,
  outboxPayloads,
  readOutbox,
  readStateText,
  writeJsonl,
} from './helpers.js';
import * as fx from './fixtures.js';

afterEach(() => cleanupTempDirs());

function findEvent(events: Array<Record<string, unknown>>, rawModel: string): Record<string, unknown> {
  const found = events.find((e) => e.raw_model === rawModel);
  if (!found) throw new Error(`event with raw_model ${rawModel} not found; got ${events.map((e) => String(e.raw_model)).join(', ')}`);
  return found;
}

describe('claude-code adapter', () => {
  it('parses assistant usage lines, skips malformed/synthetic/no-usage lines and hashes identifiers', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildClaudeFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'claude-code' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    expect(report.totals.parse_errors).toBe(1);
    const claudeReport = report.harnesses.find((h) => h.harness_id === 'claude-code');
    expect(claudeReport?.status).toBe('available');
    expect(claudeReport?.files_scanned).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = findEvent(events, 'claude-sonnet-4-5-20250929');
    expect(e1.harness_id).toBe('claude-code');
    expect(e1.harness_version).toBe('2.1.0');
    expect(e1.canonical_model).toBe('claude-sonnet-4.5');
    expect(e1.model_family).toBe('claude-4');
    expect(e1.provider_vendor).toBe('anthropic');
    expect(e1.provider_type).toBe('official');
    expect(e1.input_tokens).toBe(1000);
    expect(e1.output_tokens).toBe(200);
    expect(e1.cache_read_tokens).toBe(300);
    expect(e1.cache_write_tokens).toBe(50);
    expect(e1.reasoning_tokens).toBe(40);
    expect(e1.total_tokens).toBe(1550);
    expect(e1.is_unclassified_breakdown).toBe(false);
    expect(e1.pricing_matched).toBe(true);
    expect(e1.estimated_cost_usd as number).toBeCloseTo(0.006278, 9);
    expect(e1.timestamp_utc).toBe('2026-01-15T10:00:05.000Z');
    expect(e1.device_id).toBe(ctx.config.device_id);
    expect(e1.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.sessionId));
    expect(e1.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + normalizePathForHash(info.cwd, 'win32')));
    expect(e1.event_id).toBe(computeEventId(ctx.config.device_id, 'claude-code', info.messageId));
    expect(Object.keys(e1).sort()).toEqual([...USAGE_EVENT_KEYS].sort());
    const e2 = findEvent(events, 'claude-opus-4-1');
    expect(e2.canonical_model).toBe('claude-opus-4.1');
    expect(e2.input_tokens).toBe(400);
    expect(e2.output_tokens).toBe(80);
    expect(e2.total_tokens).toBe(480);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.prompt);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain('secret-project');
    expect(stateText).not.toContain(CANARY.session);
  });

  it('reads only ANTHROPIC_BASE_URL from Claude settings and ignores API keys', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    fx.buildClaudeFixture(ctx.home, { withSettings: true });
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'claude-code' });
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    for (const event of events) {
      expect(event.provider_vendor).toBe('relay-custom');
      expect(event.provider_type).toBe('relay');
    }
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.apiKey);
    expect(stateText).not.toContain(CANARY.relayHost);
    expect(stateText).not.toContain('ANTHROPIC_BASE_URL');
  });

  it('collapses content-block rows of one message and keeps the complete final usage with the first timestamp', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    fx.buildClaudeSplitUsageFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'claude-code' });
    engine.close();
    // 4 JSONL rows → 2 unique messages: msg_split (3 rows collapsed) and msg_single_zero.
    expect(report.totals.enqueued).toBe(2);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const split = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'claude-code', 'msg_split'));
    expect(split).toBeDefined();
    expect(split!.input_tokens).toBe(20);
    expect(split!.output_tokens).toBe(120);
    expect(split!.cache_read_tokens).toBe(100);
    expect(split!.cache_write_tokens).toBe(4);
    expect(split!.total_tokens).toBe(244);
    expect(split!.timestamp_utc).toBe('2026-01-15T10:00:05.000Z');
    expect(split!.canonical_model).toBe('deepseek-flash');
    // A lone zero-output record is still preserved (only duplicates with a larger snapshot are replaced).
    const single = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'claude-code', 'msg_single_zero'));
    expect(single?.total_tokens).toBe(12);
  });
});

describe('codex adapter', () => {
  it('maps token_usage_record, dedupes duplicate response_id, marks missing cache breakdown unclassified and keeps reported total', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildCodexFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'codex' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    expect(report.totals.duplicates).toBe(1);
    expect(report.totals.parse_errors).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'codex', 'resp_codex_1'));
    expect(e1).toBeDefined();
    expect(e1!.harness_version).toBe('0.42.0');
    expect(e1!.raw_model).toBe('gpt-5-codex');
    expect(e1!.canonical_model).toBe('gpt-5-codex');
    expect(e1!.provider_vendor).toBe('openai');
    expect(e1!.provider_type).toBe('official');
    expect(e1!.input_tokens).toBe(1000);
    expect(e1!.output_tokens).toBe(150);
    expect(e1!.cache_read_tokens).toBe(200);
    expect(e1!.cache_write_tokens).toBe(0);
    expect(e1!.reasoning_tokens).toBe(30);
    expect(e1!.total_tokens).toBe(1350);
    expect(e1!.is_unclassified_breakdown).toBe(false);
    expect(e1!.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.sessionId));
    expect(e1!.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + normalizePathForHash(info.cwd, 'win32')));
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'codex', 'resp_codex_2'));
    expect(e2).toBeDefined();
    expect(e2!.is_unclassified_breakdown).toBe(true);
    expect(e2!.total_tokens).toBe(1234);
    expect(e2!.input_tokens).toBe(800);
    expect(e2!.output_tokens).toBe(100);
    expect(e2!.cache_read_tokens).toBe(0);
    expect(e2!.pricing_matched).toBe(true);
    expect(e2!.estimated_cost_usd as number).toBeCloseTo(0.001543, 9);
  });

  it('uses config.toml model_provider + base_url for vendor inference without reading other keys', async () => {
    const parsed = parseCodexConfigToml([
      'model = "gpt-5-codex"',
      'model_provider = "myrelay"',
      'api_key = "' + CANARY.apiKey + '"',
      '[model_providers.myrelay]',
      'base_url = "https://' + CANARY.relayHost + '/v1" # comment',
      'env_key = "MYRELAY_API_KEY"',
      '',
    ].join('\n'));
    expect(parsed).toEqual({ modelProvider: 'myrelay', providerBaseUrls: { myrelay: `https://${CANARY.relayHost}/v1` } });
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildCodexRelayFixture(ctx.home);
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'codex' });
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const e = events[0]!;
    expect(e.raw_model).toBe('gpt-5-codex');
    expect(e.provider_vendor).toBe('relay-custom');
    expect(e.provider_type).toBe('relay');
    expect(e.harness_version).toBe('0.43.0');
    expect(e.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.sessionId));
    expect(e.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + normalizePathForHash(info.cwd, 'linux')));
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.apiKey);
    expect(stateText).not.toContain(CANARY.relayHost);
    expect(stateText).not.toContain(CANARY.oauth);
  });

  it('falls back to token_count events only when no token_usage_record exists', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildCodexFallbackFixture(ctx.home);
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'codex' });
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const usage1 = { input_tokens: 500, cached_input_tokens: 100, output_tokens: 50, reasoning_output_tokens: 10, total_tokens: 650 };
    const key1 = `token_count:${info.sessionId}:2026-01-16T10:00:05.000Z:${sha256Hex(JSON.stringify(usage1)).slice(0, 16)}`;
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'codex', key1));
    expect(e1).toBeDefined();
    expect(e1!.input_tokens).toBe(400);
    expect(e1!.cache_read_tokens).toBe(100);
    expect(e1!.output_tokens).toBe(50);
    expect(e1!.reasoning_tokens).toBe(10);
    expect(e1!.total_tokens).toBe(550);
    for (const event of events) {
      expect(event.provider_vendor).toBe('openai');
      expect(event.harness_version).toBe('0.43.0');
    }
  });
});

describe('deepseek-harness (dsh) adapter', () => {
  it('parses assistant/message, stream usage, compaction summary; skips inherited seed and duplicate attempt', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildDshFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    engine.close();
    expect(report.totals.enqueued).toBe(3);
    expect(report.totals.duplicates).toBe(0);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(3);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'msg_dsh_1'));
    expect(e1).toBeDefined();
    expect(e1!.harness_version).toBe('v1');
    expect(e1!.raw_model).toBe('deepseek-reasoner');
    expect(e1!.canonical_model).toBe('deepseek-reasoner');
    expect(e1!.provider_vendor).toBe('deepseek');
    expect(e1!.provider_type).toBe('official');
    expect(e1!.input_tokens).toBe(600);
    expect(e1!.output_tokens).toBe(150);
    expect(e1!.cache_read_tokens).toBe(50);
    expect(e1!.cache_write_tokens).toBe(10);
    expect(e1!.reasoning_tokens).toBe(50);
    expect(e1!.total_tokens).toBe(810);
    expect(e1!.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.sessionId));
    expect(e1!.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + normalizePathForHash(info.cwd, 'win32')));
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'msg_dsh_2'));
    expect(e2).toBeDefined();
    expect(e2!.raw_model).toBe('mystery-model-9000');
    expect(e2!.canonical_model).toBe('mystery-model');
    expect(e2!.model_family).toBe('mystery');
    expect(e2!.pricing_matched).toBe(false);
    expect(e2!.estimated_cost_usd).toBe(0);
    expect(e2!.input_tokens).toBe(100);
    expect(e2!.output_tokens).toBe(20);
    expect(e2!.total_tokens).toBe(120);
    expect(e2!.provider_vendor).toBe('deepseek');
    const e3 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'summary:cmp_1'));
    expect(e3).toBeDefined();
    expect(e3!.raw_model).toBe('deepseek-chat');
    expect(e3!.input_tokens).toBe(300);
    expect(e3!.output_tokens).toBe(60);
    expect(e3!.total_tokens).toBe(360);
    expect(events.some((e) => e.raw_model === 'deepseek-chat' && e.input_tokens === 999)).toBe(false);
    expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'msg_inherited_skip'))).toBe(false);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.prompt);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain(CANARY.session);
  });

  it('incrementally scans zstd frames and waits for incomplete trailing frames', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const dir = path.join(ctx.home, '.dsh', 'sessions', 'proj-zstd');
    const file = path.join(dir, 'session.v2.jsonl.zstd');
    const frame1 = zstdCompressSync(Buffer.from([JSON.stringify(fx.dshHeaderLine(2)), JSON.stringify(fx.dshMessageLine(1, 'msg_z1', 100, 10))].join('\n') + '\n', 'utf8'));
    const frame2 = zstdCompressSync(Buffer.from(JSON.stringify(fx.dshMessageLine(2, 'msg_z2', 200, 20)) + '\n', 'utf8'));
    writeJsonl(path.join(dir, 'unrelated.txt'), ['ignored']);
    writeFileSync(file, Buffer.concat([frame1, frame2]));
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r1.totals.enqueued).toBe(2);
    const frame3 = zstdCompressSync(Buffer.from(JSON.stringify(fx.dshMessageLine(3, 'msg_z3', 300, 30)) + '\n', 'utf8'));
    appendFileSync(file, frame3);
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r2.totals.enqueued).toBe(1);
    const frame4 = zstdCompressSync(Buffer.from(JSON.stringify(fx.dshMessageLine(4, 'msg_z4', 400, 40)) + '\n', 'utf8'));
    const half = Math.floor(frame4.length / 2);
    appendFileSync(file, frame4.subarray(0, half));
    ctx.clock.now += 5000;
    const r3 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r3.totals.enqueued).toBe(0);
    appendFileSync(file, frame4.subarray(half));
    ctx.clock.now += 5000;
    const r4 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r4.totals.enqueued).toBe(1);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(4);
    const ids = events.map((e) => e.event_id);
    for (const [seq, input] of [[1, 100], [2, 200], [3, 300], [4, 400]] as Array<[number, number]>) {
      expect(ids).toContain(computeEventId(ctx.config.device_id, 'deepseek-harness', `msg_z${seq}`));
      const e = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', `msg_z${seq}`));
      expect(e!.input_tokens).toBe(input);
      expect(e!.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:session-dsh-zstd'));
    }
    expect(events.every((e) => e.harness_version === 'v2')).toBe(true);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain('secret-project');
  });

  it('marks a zstd file without a session header as degraded without crashing', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const dir = path.join(ctx.home, '.dsh', 'sessions', 'proj-bad');
    mkdirSync(dir, { recursive: true });
    writeFileSync(path.join(dir, 'session.v3.jsonl.zstd'), zstdCompressSync(Buffer.from(JSON.stringify(fx.dshMessageLine(1, 'msg_x', 10, 5)) + '\n', 'utf8')));
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    engine.close();
    expect(report.totals.enqueued).toBe(0);
    const h = report.harnesses.find((x) => x.harness_id === 'deepseek-harness');
    expect(h?.degraded).toBe(true);
    expect(h?.warnings).toContain('session header missing');
  });

  it('uses DSH routing prefixes and official provider hints for vendor attribution', async () => {
    const ctx = makeTestContext({
      platform: 'linux',
      config: {
        vendor_map: [
          { alias: 'magpie', vendor: 'Magpie 网关', provider_type: 'relay' },
          { alias: 'd1', vendor: 'D1', provider_type: 'relay' },
          { alias: 'opendesign-go', vendor: 'OpenDesign Go', provider_type: 'aggregator' },
        ],
      },
    });
    const file = path.join(ctx.home, '.dsh', 'sessions', 'proj-route', 'session.v1.jsonl');
    const message = (seq: number, id: string, model: string, provider: string) => ({
      type: 'assistant/message',
      time: `2026-01-15T10:00:0${seq}.000Z`,
      seq,
      data: {
        turn: seq,
        step: 1,
        message: { id, role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model, provider } },
        usage: { inputTokens: 100, outputTokens: 20, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0 },
      },
    });
    writeJsonl(file, [
      { type: 'session', version: 1, id: CANARY.session, cwd: CANARY.posixPath, time: '2026-01-15T10:00:00.000Z' },
      message(1, 'msg_route_d1', 'd1/deepseek-v4.1-flash-1214', 'magpie'),
      message(2, 'msg_route_od', 'opendesign-go/deepseek-v4.1-flash-1214', 'magpie'),
      message(3, 'msg_route_official', 'deepseek-flash', 'deepseek-official'),
      message(4, 'msg_route_gateway', 'unknown-route/some-model', 'magpie'),
    ]);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    engine.close();
    expect(report.totals.enqueued).toBe(4);
    const events = outboxPayloads(ctx.paths.statePath);
    const d1 = findEvent(events, 'd1/deepseek-v4.1-flash-1214');
    expect(d1.provider_vendor).toBe('D1');
    expect(d1.provider_type).toBe('relay');
    const od = findEvent(events, 'opendesign-go/deepseek-v4.1-flash-1214');
    expect(od.provider_vendor).toBe('OpenDesign Go');
    expect(od.provider_type).toBe('aggregator');
    const official = findEvent(events, 'deepseek-flash');
    expect(official.provider_vendor).toBe('deepseek');
    expect(official.provider_type).toBe('official');
    const gateway = findEvent(events, 'unknown-route/some-model');
    expect(gateway.provider_vendor).toBe('Magpie 网关');
  });
});

describe('opencode adapter', () => {
  it('reads assistant messages from sqlite with kv cursor and lookback window', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildOpenCodeDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r1.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const e = events[0]!;
    expect(e.harness_id).toBe('opencode');
    expect(e.harness_version).toBe('1.2.3');
    expect(e.raw_model).toBe('anthropic/claude-sonnet-4-5');
    expect(e.canonical_model).toBe('claude-sonnet-4.5');
    expect(e.provider_vendor).toBe('openrouter');
    expect(e.provider_type).toBe('aggregator');
    expect(e.input_tokens).toBe(400);
    expect(e.output_tokens).toBe(120);
    expect(e.reasoning_tokens).toBe(20);
    expect(e.cache_read_tokens).toBe(50);
    expect(e.cache_write_tokens).toBe(10);
    expect(e.total_tokens).toBe(580);
    expect(e.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.sessionId));
    expect(e.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + info.projectId));
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'opencode', 'msg_opencode_1'));
    fx.appendOpenCodeMessage(ctx.home, 'msg_opencode_2', FIXED_NOW + 1000, {
      role: 'assistant',
      providerID: 'deepseek',
      modelID: 'deepseek-chat',
      tokens: { input: 10, output: 5, reasoning: 0, cache: { read: 0, write: 0 } },
    });
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.records).toBe(1);
    engine.close();
    const all = outboxPayloads(ctx.paths.statePath);
    expect(all).toHaveLength(2);
    expect(all.some((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'opencode', 'msg_opencode_2'))).toBe(true);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.prompt);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain('ses_opencode_1');
    expect(stateText).not.toContain('proj_opencode_1');
  });

  it('degrades cleanly on sqlite schema mismatch', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const file = fx.openCodeDbPath(ctx.home);
    const { DatabaseSync } = await import('node:sqlite');
    const { mkdirSync } = await import('node:fs');
    mkdirSync(path.dirname(file), { recursive: true });
    const db = new DatabaseSync(file);
    db.exec('CREATE TABLE something_else (id TEXT)');
    db.close();
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'opencode' });
    engine.close();
    expect(report.totals.enqueued).toBe(0);
    const h = report.harnesses.find((x) => x.harness_id === 'opencode');
    expect(h?.degraded).toBe(true);
    expect(h?.warnings).toContain('opencode schema mismatch');
  });
});

describe('minimax adapter', () => {
  it('reads whitelisted token columns, parses model forms, applies vendor-map multiplier and skips raw/cost', async () => {
    const ctx = makeTestContext({
      platform: 'linux',
      config: { vendor_map: [{ alias: 'myrelay', vendor: 'MyRelay', provider_type: 'relay', multiplier: 1.5 }] },
    });
    fx.buildMiniMaxDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'minimax' });
    expect(r1.totals.enqueued).toBe(3);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(3);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-1:1'));
    expect(e1).toBeDefined();
    expect(e1!.raw_model).toBe('MiniMax-M4');
    expect(e1!.canonical_model).toBe('minimax-m4');
    expect(e1!.provider_vendor).toBe('MyRelay');
    expect(e1!.provider_type).toBe('relay');
    expect(e1!.input_tokens).toBe(200);
    expect(e1!.output_tokens).toBe(30);
    expect(e1!.reasoning_tokens).toBe(10);
    expect(e1!.cache_read_tokens).toBe(5);
    expect(e1!.cache_write_tokens).toBe(0);
    expect(e1!.total_tokens).toBe(235);
    // (200*0.80 + 30*3.10 + 5*0.05) / 1e6 * 1.5 multiplier = 0.000379875 → 0.00038
    expect(e1!.estimated_cost_usd).toBe(0.00038);
    expect(e1!.harness_version).toBe('minimax-cli');
    expect(e1!.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:ses_minimax_1'));
    expect(e1!.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:unknown'));
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-2:2'));
    expect(e2).toBeDefined();
    expect(e2!.provider_vendor).toBe('minimax');
    expect(e2!.provider_type).toBe('official');
    expect(e2!.input_tokens).toBe(300);
    expect(e2!.output_tokens).toBe(40);
    expect(e2!.total_tokens).toBe(340);
    // (300*0.80 + 40*3.10) / 1e6 = 0.000364
    expect(e2!.estimated_cost_usd).toBe(0.000364);
    const e3 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-3:3'));
    expect(e3).toBeDefined();
    expect(e3!.output_tokens).toBe(25);
    expect(e3!.reasoning_tokens).toBe(25);
    expect(e3!.total_tokens).toBe(125);
    expect(e3!.provider_vendor).toBe('minimax');
    expect(events.some((e) => e.total_tokens === 1998)).toBe(false);
    fx.appendMiniMaxRow(ctx.home, { session_id: 'ses_minimax_1', turn_id: 'turn-4', model: 'builtin:minimax/MiniMax-M2', ts: FIXED_NOW + 1000, input: 50, output: 5 });
    fx.appendMiniMaxRow(ctx.home, { session_id: 'ses_minimax_1', turn_id: 'turn-5', model: 'custom_provider:magpie/workbuddy~MiniMax-M4', ts: FIXED_NOW + 2000, input: 100, output: 10 });
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'minimax' });
    expect(r2.totals.enqueued).toBe(2);
    engine.close();
    const all = outboxPayloads(ctx.paths.statePath);
    expect(all).toHaveLength(5);
    expect(all.some((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-4:5'))).toBe(true);
    const magpie = all.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-5:6'));
    expect(magpie).toBeDefined();
    expect(magpie!.raw_model).toBe('MiniMax-M4');
    expect(magpie!.canonical_model).toBe('minimax-m4');
    expect(magpie!.provider_vendor).toBe('workbuddy');
    expect(magpie!.provider_type).toBe('cloud_platform');
    expect(magpie!.pricing_matched).toBe(true);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.prompt);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain(CANARY.email);
    expect(stateText).not.toContain('ses_minimax_1');
  });
});

describe('kimi-code adapter', () => {
  it('parses wire.jsonl usage.record with profile.bind model alias and path-derived session', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    fx.buildKimiFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'kimi-code' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    expect(report.totals.duplicates).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = findEvent(events, 'kimi-k2-0905');
    expect(e1.harness_version).toBe('1.5.0');
    expect(e1.canonical_model).toBe('kimi-k2');
    expect(e1.provider_vendor).toBe('moonshot');
    expect(e1.provider_type).toBe('official');
    expect(e1.input_tokens).toBe(300);
    expect(e1.output_tokens).toBe(80);
    expect(e1.cache_read_tokens).toBe(100);
    expect(e1.cache_write_tokens).toBe(20);
    expect(e1.reasoning_tokens).toBe(0);
    expect(e1.total_tokens).toBe(500);
    expect(e1.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + CANARY.session));
    expect(e1.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + CANARY.posixPath));
    const e2 = findEvent(events, 'kimi-future-x');
    expect(e2.canonical_model).toBe('kimi-future-x');
    expect(e2.model_family).toBe('kimi');
    expect(e2.pricing_matched).toBe(false);
    expect(e2.estimated_cost_usd).toBe(0);
    expect(e2.provider_vendor).toBe('moonshot');
    expect(e2.input_tokens).toBe(10);
    expect(e2.output_tokens).toBe(5);
    expect(e2.total_tokens).toBe(15);
    const stateText = readStateText(ctx.paths.statePath);
    expect(stateText).not.toContain(CANARY.prompt);
    expect(stateText).not.toContain(CANARY.response);
    expect(stateText).not.toContain(CANARY.email);
    expect(stateText).not.toContain('ws-canary');
  });
});

describe('antigravity adapter (experimental)', () => {
  it('decodes protobuf step metadata + gen_metadata StepUsage and model name', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildAntigravityDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'antigravity' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const e = events[0]!;
    expect(e.harness_id).toBe('antigravity');
    expect(e.raw_model).toBe('gemini-2.5-pro');
    expect(e.canonical_model).toBe('gemini-2.5-pro');
    expect(e.provider_vendor).toBe('google');
    expect(e.provider_type).toBe('official');
    expect(e.input_tokens).toBe(120);
    expect(e.output_tokens).toBe(40);
    expect(e.reasoning_tokens).toBe(5);
    expect(e.cache_read_tokens).toBe(20);
    expect(e.cache_write_tokens).toBe(10);
    expect(e.total_tokens).toBe(190);
    expect(e.timestamp_utc).toBe('2026-01-15T11:59:00.000Z');
    expect(e.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + info.uuid));
    expect(e.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:unknown'));
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:1:5`));
    expect(e.harness_version).toBe('unknown');
  });

  it('reports degraded on protobuf schema mismatch and emits no events', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    fx.buildAntigravityCorruptDb(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'antigravity' });
    engine.close();
    expect(report.totals.enqueued).toBe(0);
    const h = report.harnesses.find((x) => x.harness_id === 'antigravity');
    expect(h?.degraded).toBe(true);
    expect(h?.warnings).toContain('antigravity protobuf schema mismatch');
  });

  it('reads real-layout usage from top.1.4 and ignores step config limits and metadata field names', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildAntigravityRealisticDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'antigravity' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const e = events[0]!;
    expect(e.raw_model).toBe('gemini-4-hydrogen-high');
    expect(e.canonical_model).toBe('gemini-4-hydrogen');
    expect(e.provider_vendor).toBe('google');
    expect(e.provider_type).toBe('official');
    expect(e.input_tokens).toBe(2312);
    expect(e.output_tokens).toBe(3024);
    expect(e.reasoning_tokens).toBe(12);
    expect(e.cache_read_tokens).toBe(449452);
    expect(e.cache_write_tokens).toBe(0);
    expect(e.total_tokens).toBe(454788);
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:1:5`));
    expect(events.some((x) => /trajectory_source|cascade_id|model_enum|last_step_index/.test(String(x.raw_model)))).toBe(false);
  });
});

describe('harness registry and custom harnesses', () => {
  it('lists 36 builtin bindings with 8 enabled adapters and respects enabled_harnesses', async () => {
    const ctx = makeTestContext();
    const bindings = listHarnessBindings(ctx.config);
    expect(bindings).toHaveLength(36);
    const enabled = buildEnabledAdapters(ctx.config);
    expect(enabled.map((a) => a.id).sort()).toEqual(['antigravity', 'claude-code', 'codex', 'deepseek-harness', 'generic-hook', 'kimi-code', 'minimax', 'opencode']);
    const onlyClaude = buildEnabledAdapters({ ...ctx.config, enabled_harnesses: ['claude-code'] });
    expect(onlyClaude.map((a) => a.id)).toEqual(['claude-code']);
    const generic = createAdapter('generic-hook', { id: 'generic-hook', displayName: 'Generic Hook' });
    const detected = await generic.detect({ harnessId: 'generic-hook', baseAdapter: 'generic-hook', scanPaths: [], scanRoot: undefined, homeDir: ctx.home, env: {}, platform: 'linux', nowMs: FIXED_NOW });
    expect(detected.status).toBe('not_found');
    expect(detected.message).toContain('ingest-hook');
  });

  it('supports custom harness with builtin adapter and glob scan path', async () => {
    const ctx = makeTestContext({
      platform: 'linux',
      config: {
        custom_harnesses: [
          { id: 'my-tool', display_name: 'My Tool', base_adapter: 'claude-code', scan_paths: [path.join('HOME', 'custom-logs', '*.jsonl')], enabled: true },
        ],
      },
    });
    // expand HOME placeholder relative to fixture home: build the custom path with the real home
    ctx.config.custom_harnesses[0]!.scan_paths = [path.join(ctx.home, 'custom-logs', '*.jsonl')];
    const file = path.join(ctx.home, 'custom-logs', 'session.jsonl');
    writeJsonl(file, [
      {
        type: 'assistant',
        timestamp: '2026-01-15T10:20:00.000Z',
        sessionId: 'session-custom-1',
        cwd: '/home/canary-user/custom-project',
        version: '9.9.9',
        message: { id: 'msg_custom_1', role: 'assistant', model: 'claude-sonnet-4-5-20250929', usage: { input_tokens: 100, output_tokens: 20 } },
      },
    ]);
    // default claude fixture must NOT be scanned by my-tool (paths are explicit)
    fx.buildClaudeFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'my-tool' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const e = events[0]!;
    expect(e.harness_id).toBe('my-tool');
    expect(e.harness_version).toBe('9.9.9');
    expect(e.input_tokens).toBe(100);
    expect(e.output_tokens).toBe(20);
    expect(e.total_tokens).toBe(120);
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'my-tool', 'msg_custom_1'));
    const bindings = listHarnessBindings(ctx.config);
    const custom = bindings.find((b) => b.id === 'my-tool');
    expect(custom?.origin).toBe('custom');
    expect(custom?.base_adapter).toBe('claude-code');
    expect(custom?.enabled).toBe(true);
  });

  it('allows overriding a builtin harness scan paths via custom_harnesses and keeps default paths untouched', async () => {
    const ctx = makeTestContext({
      platform: 'linux',
      config: {
        custom_harnesses: [
          { id: 'claude-code', base_adapter: 'claude-code', scan_paths: ['OVERRIDE_PLACEHOLDER'], enabled: true },
        ],
      },
    });
    ctx.config.custom_harnesses[0]!.scan_paths = [path.join(ctx.home, 'override-logs', '*.jsonl')];
    fx.buildClaudeFixture(ctx.home);
    writeJsonl(path.join(ctx.home, 'override-logs', 'custom.jsonl'), [
      {
        type: 'assistant',
        timestamp: '2026-01-15T10:30:00.000Z',
        sessionId: 'session-override-1',
        cwd: '/home/canary-user/override-project',
        version: '3.0.0',
        message: { id: 'msg_override_1', role: 'assistant', model: 'claude-sonnet-4-5-20250929', usage: { input_tokens: 77, output_tokens: 7 } },
      },
    ]);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'claude-code' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.event_id).toBe(computeEventId(ctx.config.device_id, 'claude-code', 'msg_override_1'));
    expect(events[0]!.harness_version).toBe('3.0.0');
  });

  it('keeps hashes device-salted: different salts produce different hashes and never raw/sha256(raw)', async () => {
    const ctxA = makeTestContext({ platform: 'win32' });
    const ctxB = makeTestContext({ platform: 'win32' });
    expect(ctxA.config.salt).not.toBe(ctxB.config.salt);
    fx.buildClaudeFixture(ctxA.home);
    fx.buildClaudeFixture(ctxB.home);
    const eA = ctxA.engine();
    await eA.scanOnce({ harnessId: 'claude-code' });
    eA.close();
    const eB = ctxB.engine();
    await eB.scanOnce({ harnessId: 'claude-code' });
    eB.close();
    const a = findEvent(outboxPayloads(ctxA.paths.statePath), 'claude-sonnet-4-5-20250929');
    const b = findEvent(outboxPayloads(ctxB.paths.statePath), 'claude-sonnet-4-5-20250929');
    expect(a.session_hash).not.toBe(b.session_hash);
    expect(a.project_hash).not.toBe(b.project_hash);
    expect(a.session_hash).toBe(saltedSha256(ctxA.config.salt, 'session:' + CANARY.session));
    expect(a.session_hash).not.toBe(CANARY.session);
    expect(a.session_hash).not.toBe(sha256Hex(CANARY.session));
    expect(a.project_hash).not.toBe(CANARY.winProject);
    expect(a.project_hash).not.toBe(sha256Hex(CANARY.winProject));
    expect(a.project_hash).not.toBe(sha256Hex(normalizePathForHash(CANARY.winProject, 'win32')));
    expect(a.device_id).toBe(ctxA.config.device_id);
    expect(a.device_id).not.toBe(b.device_id);
  });
});
