import { afterEach, describe, expect, it } from 'vitest';
import { appendFileSync, copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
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
  writeText,
} from './helpers.js';
import * as fx from './fixtures.js';
import { editorTasksDirs, taskSourceKey } from '../src/adapters/cline.js';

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

  it('keeps suppressing token_count across chunks and dedupes response_id snapshots', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const dir = path.join(ctx.home, '.codex', 'sessions', '2026', '01', '15');
    mkdirSync(dir, { recursive: true });
    const file = path.join(dir, 'rollout-cross-chunk.jsonl');
    const usage1 = { input_tokens: 1000, cached_input_tokens: 100, output_tokens: 100, reasoning_output_tokens: 20, total_tokens: 1100 };
    writeJsonl(file, [
      {
        timestamp: '2026-01-15T10:00:00.000Z',
        type: 'session_meta',
        payload: { id: 'session-codex-cross', timestamp: '2026-01-15T10:00:00.000Z', cwd: '/home/canary-user/codex-cross', cli_version: '0.43.0', model_provider: 'openai', model: 'gpt-5-codex' },
      },
      {
        timestamp: '2026-01-15T10:00:10.000Z',
        type: 'token_usage_record',
        payload: { response_id: 'resp_cross_1', session_id: 'session-codex-cross', model: 'gpt-5-codex', model_provider: 'openai', usage: usage1 },
      },
    ]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'codex' });
    expect(r1.totals.enqueued).toBe(1);
    expect(r1.totals.duplicates).toBe(0);

    // A later chunk adds: a token_count without response_id (must stay suppressed because a
    // token_usage_record was seen in an earlier chunk), a duplicate snapshot for resp_cross_1,
    // and a new token_usage_record resp_cross_2 that also shows up as a token_count carrying
    // its response_id (must not double count).
    appendFileSync(
      file,
      [
        JSON.stringify({
          timestamp: '2026-01-15T10:00:20.000Z',
          type: 'event_msg',
          payload: { type: 'token_count', session_id: 'session-codex-cross', info: { last_token_usage: { input_tokens: 777, cached_input_tokens: 0, output_tokens: 77, reasoning_output_tokens: 0, total_tokens: 854 } } },
        }),
        JSON.stringify({
          timestamp: '2026-01-15T10:00:10.000Z',
          type: 'token_usage_record',
          payload: { response_id: 'resp_cross_1', session_id: 'session-codex-cross', model: 'gpt-5-codex', model_provider: 'openai', usage: usage1 },
        }),
        JSON.stringify({
          timestamp: '2026-01-15T10:00:30.000Z',
          type: 'token_usage_record',
          payload: { response_id: 'resp_cross_2', session_id: 'session-codex-cross', model: 'gpt-5-codex', model_provider: 'openai', usage: { input_tokens: 200, output_tokens: 20, total_tokens: 220 } },
        }),
        JSON.stringify({
          timestamp: '2026-01-15T10:00:30.000Z',
          type: 'event_msg',
          payload: { type: 'token_count', response_id: 'resp_cross_2', session_id: 'session-codex-cross', info: { last_token_usage: { input_tokens: 200, output_tokens: 20, total_tokens: 220 } } },
        }),
      ].join('\n') + '\n',
      'utf8',
    );
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'codex' });
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.duplicates).toBe(1);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'codex', 'resp_cross_1'));
    expect(e1).toBeDefined();
    expect(e1!.input_tokens).toBe(900);
    expect(e1!.cache_read_tokens).toBe(100);
    expect(e1!.output_tokens).toBe(100);
    expect(e1!.reasoning_tokens).toBe(20);
    expect(e1!.total_tokens).toBe(1100);
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'codex', 'resp_cross_2'));
    expect(e2).toBeDefined();
    expect(e2!.input_tokens).toBe(200);
    expect(e2!.output_tokens).toBe(20);
    expect(e2!.total_tokens).toBe(220);
    expect(e2!.is_unclassified_breakdown).toBe(false);
    expect(events.some((e) => String(e.event_id).includes('token_count'))).toBe(false);
    expect(events.some((e) => e.input_tokens === 777)).toBe(false);
  });

  it('emits a token_count with a new response_id that no token_usage_record covers', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const dir = path.join(ctx.home, '.codex', 'sessions', '2026', '01', '15');
    mkdirSync(dir, { recursive: true });
    const file = path.join(dir, 'rollout-new-response.jsonl');
    writeJsonl(file, [
      {
        timestamp: '2026-01-15T10:00:00.000Z',
        type: 'session_meta',
        payload: { id: 'session-codex-new', timestamp: '2026-01-15T10:00:00.000Z', cwd: '/home/canary-user/codex-new', cli_version: '0.43.0', model_provider: 'openai', model: 'gpt-5-codex' },
      },
      {
        timestamp: '2026-01-15T10:00:10.000Z',
        type: 'token_usage_record',
        payload: { response_id: 'resp_known', session_id: 'session-codex-new', model: 'gpt-5-codex', model_provider: 'openai', usage: { input_tokens: 100, cached_input_tokens: 0, output_tokens: 10, total_tokens: 110 } },
      },
    ]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'codex' });
    expect(r1.totals.enqueued).toBe(1);
    appendFileSync(
      file,
      JSON.stringify({
        timestamp: '2026-01-15T10:00:20.000Z',
        type: 'event_msg',
        payload: {
          type: 'token_count',
          response_id: 'resp_new_only',
          session_id: 'session-codex-new',
          info: { last_token_usage: { input_tokens: 300, cached_input_tokens: 20, output_tokens: 30, reasoning_output_tokens: 5, total_tokens: 330 } },
        },
      }) + '\n',
      'utf8',
    );
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'codex' });
    engine.close();
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.duplicates).toBe(0);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'codex', 'resp_new_only'));
    expect(e).toBeDefined();
    expect(e!.input_tokens).toBe(280);
    expect(e!.cache_read_tokens).toBe(20);
    expect(e!.output_tokens).toBe(30);
    expect(e!.reasoning_tokens).toBe(5);
    expect(e!.total_tokens).toBe(330);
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

  it('upgrades an attempt placeholder into the assistant message with a larger snapshot across chunks', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const file = path.join(ctx.home, '.dsh', 'sessions', 'proj-cross', 'session.v1.jsonl');
    const header = { type: 'session', version: 1, id: 'session-dsh-cross', cwd: '/home/canary-user/dsh-cross', time: '2026-01-17T10:00:00.000Z' };
    const attempt1 = {
      type: 'assistant/attempt',
      time: '2026-01-17T10:00:10.000Z',
      seq: 1,
      data: { turn: 1, step: 1, model: 'deepseek-reasoner', provider: 'deepseek', usage: { inputTokens: 100, outputTokens: 10, reasoningTokens: 4 } },
    };
    writeJsonl(file, [header, attempt1]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r1.totals.enqueued).toBe(1);
    expect(r1.totals.duplicates).toBe(0);
    const attempt1Key = 'attempt:1:1:2026-01-17T10:00:10.000Z';
    let events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.event_id).toBe(computeEventId(ctx.config.device_id, 'deepseek-harness', attempt1Key));
    expect(events[0]!.total_tokens).toBe(110);
    expect(events[0]!.harness_version).toBe('v1');

    appendFileSync(
      file,
      JSON.stringify({
        type: 'assistant/message',
        time: '2026-01-17T10:00:12.000Z',
        seq: 2,
        data: {
          turn: 1,
          step: 1,
          message: { id: 'msg_dsh_chunk1', role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'deepseek-reasoner', provider: 'deepseek' } },
          usage: { inputTokens: 120, outputTokens: 20, cacheReadTokens: 5, cacheWriteTokens: 2, reasoningTokens: 5 },
        },
      }) + '\n',
      'utf8',
    );
    ctx.clock.now += 1000;
    const r2 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.duplicates).toBe(0);
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.event_id).toBe(computeEventId(ctx.config.device_id, 'deepseek-harness', attempt1Key));
    expect(events[0]!.input_tokens).toBe(120);
    expect(events[0]!.output_tokens).toBe(20);
    expect(events[0]!.cache_read_tokens).toBe(5);
    expect(events[0]!.cache_write_tokens).toBe(2);
    expect(events[0]!.reasoning_tokens).toBe(5);
    expect(events[0]!.total_tokens).toBe(147);

    // Turn 2: a usage-less message is ignored and does not block the attempt placeholder.
    appendFileSync(
      file,
      JSON.stringify({
        type: 'assistant/message',
        time: '2026-01-17T10:00:15.000Z',
        seq: 3,
        data: { turn: 2, step: 1, message: { id: 'msg_dsh_nousage', role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'deepseek-reasoner', provider: 'deepseek' } } },
      }) + '\n',
      'utf8',
    );
    ctx.clock.now += 1000;
    const r3 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r3.totals.enqueued).toBe(0);

    appendFileSync(
      file,
      JSON.stringify({
        type: 'assistant/attempt',
        time: '2026-01-17T10:00:20.000Z',
        seq: 4,
        data: { turn: 2, step: 1, model: 'deepseek-reasoner', provider: 'deepseek', usage: { inputTokens: 80, outputTokens: 8 } },
      }) + '\n',
      'utf8',
    );
    ctx.clock.now += 1000;
    const r4 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r4.totals.enqueued).toBe(1);
    const attempt2Key = 'attempt:2:1:2026-01-17T10:00:20.000Z';

    appendFileSync(
      file,
      JSON.stringify({
        type: 'assistant/message',
        time: '2026-01-17T10:00:22.000Z',
        seq: 5,
        data: {
          turn: 2,
          step: 1,
          message: { id: 'msg_dsh_nousage', role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'deepseek-reasoner', provider: 'deepseek' } },
          usage: { inputTokens: 90, outputTokens: 9, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0 },
        },
      }) + '\n',
      'utf8',
    );
    ctx.clock.now += 1000;
    const r5 = await engine.scanOnce({ harnessId: 'deepseek-harness' });
    expect(r5.totals.enqueued).toBe(1);
    engine.close();
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', attempt2Key));
    expect(e2).toBeDefined();
    expect(e2!.total_tokens).toBe(99);
    expect(e2!.input_tokens).toBe(90);
    expect(e2!.output_tokens).toBe(9);
    expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'msg_dsh_chunk1'))).toBe(false);
    expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'deepseek-harness', 'msg_dsh_nousage'))).toBe(false);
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

  it('keeps a per-database cursor so multiple opencode databases never skip rows', async () => {
    const home = createTempDir();
    const info = fx.buildOpenCodeDb(home, FIXED_NOW);
    const dbA = info.file;
    const dbB = path.join(home, 'opencode-secondary.db');
    copyFileSync(dbA, dbB);
    fx.appendOpenCodeMessage(home, 'msg_opencode_a', FIXED_NOW - 1000, {
      role: 'assistant',
      providerID: 'deepseek',
      modelID: 'deepseek-chat',
      tokens: { input: 10, output: 5, reasoning: 0, cache: { read: 0, write: 0 } },
    });
    {
      const db = new DatabaseSync(dbB);
      try {
        db.exec('DELETE FROM message');
        db.prepare('INSERT INTO message (id, session_id, time_created, data) VALUES (?, ?, ?, ?)').run(
          'msg_opencode_b',
          'ses_opencode_1',
          FIXED_NOW - 20000,
          JSON.stringify({ role: 'assistant', providerID: 'deepseek', modelID: 'deepseek-chat', tokens: { input: 20, output: 2, reasoning: 0, cache: { read: 0, write: 0 } } }),
        );
      } finally {
        db.close();
      }
    }
    const ctx = makeTestContext({
      home,
      platform: 'linux',
      config: { custom_harnesses: [{ id: 'opencode', display_name: 'OpenCode', base_adapter: 'opencode', enabled: true, scan_paths: [dbA, dbB] }] },
    });
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r1.totals.enqueued).toBe(3);
    let events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(3);
    for (const key of ['msg_opencode_1', 'msg_opencode_a', 'msg_opencode_b']) {
      expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'opencode', key))).toBe(true);
    }
    // A row older than db A's cursor (FIXED_NOW-1000) but newer than db B's cursor
    // (FIXED_NOW-20000) must still be picked up from db B on the next scan.
    {
      const db = new DatabaseSync(dbB);
      try {
        db.prepare('INSERT INTO message (id, session_id, time_created, data) VALUES (?, ?, ?, ?)').run(
          'msg_opencode_b2',
          'ses_opencode_1',
          FIXED_NOW - 15000,
          JSON.stringify({ role: 'assistant', providerID: 'deepseek', modelID: 'deepseek-chat', tokens: { input: 30, output: 3, reasoning: 0, cache: { read: 0, write: 0 } } }),
        );
      } finally {
        db.close();
      }
    }
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r2.totals.enqueued).toBe(1);
    engine.close();
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(4);
    const e = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'opencode', 'msg_opencode_b2'));
    expect(e).toBeDefined();
    expect(e!.input_tokens).toBe(30);
    expect(e!.output_tokens).toBe(3);
  });

  it('re-reads an in-place message update through time_updated and upgrades its outbox snapshot', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildOpenCodeDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r1.totals.enqueued).toBe(1);
    const updatedAt = FIXED_NOW + 2000;
    const db = new DatabaseSync(info.file);
    try {
      db.prepare('UPDATE message SET data = ?, time_updated = ? WHERE id = ?').run(
        JSON.stringify({
          role: 'assistant',
          providerID: 'openrouter',
          modelID: 'anthropic/claude-sonnet-4-5',
          tokens: { input: 600, output: 150, reasoning: 20, cache: { read: 50, write: 10 } },
        }),
        updatedAt,
        'msg_opencode_1',
      );
    } finally {
      db.close();
    }
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'opencode' });
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.duplicates).toBe(0);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.input_tokens).toBe(600);
    expect(events[0]!.output_tokens).toBe(170);
    expect(events[0]!.reasoning_tokens).toBe(20);
    expect(events[0]!.total_tokens).toBe(830);
    const state = new DatabaseSync(ctx.paths.statePath, { readOnly: true });
    try {
      const row = state.prepare("SELECT value FROM kv WHERE key LIKE 'opencode.cursor:%'").get() as Record<string, unknown>;
      expect(JSON.parse(String(row.value))).toEqual([updatedAt, 'msg_opencode_1']);
    } finally {
      state.close();
    }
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

  it('keeps a per-database last_id cursor so multiple minimax databases never skip rows', async () => {
    const home = createTempDir();
    const dbA = fx.buildMiniMaxDb(home, FIXED_NOW).file;
    const dbB = path.join(home, 'minimax-secondary.sqlite');
    copyFileSync(dbA, dbB);
    {
      const db = new DatabaseSync(dbB);
      try {
        db.exec('DELETE FROM local_runtime_token_usage');
        db.prepare(
          'INSERT INTO local_runtime_token_usage (id, session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens, raw, cost_usd) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        ).run(1, 'ses_minimax_b', 'coder', 'minimax-cli', 'b-1', 'MiniMax-M4', FIXED_NOW - 20 * 86400000, 50, 5, 0, 0, 0, null, 0);
      } finally {
        db.close();
      }
    }
    const ctx = makeTestContext({
      home,
      platform: 'linux',
      config: { custom_harnesses: [{ id: 'minimax', display_name: 'MiniMax', base_adapter: 'minimax', enabled: true, scan_paths: [dbA, dbB] }] },
    });
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'minimax' });
    expect(r1.totals.enqueued).toBe(4);
    let events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(4);
    expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_b:b-1:1'))).toBe(true);
    expect(events.some((e) => e.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_1:turn-1:1'))).toBe(true);
    // db A's cursor sits at id 4; this new db B row (id 2) must not be skipped by it.
    {
      const db = new DatabaseSync(dbB);
      try {
        db.prepare(
          'INSERT INTO local_runtime_token_usage (id, session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens, raw, cost_usd) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        ).run(2, 'ses_minimax_b', 'coder', 'minimax-cli', 'b-2', 'MiniMax-M4', FIXED_NOW - 19 * 86400000, 60, 6, 0, 0, 0, null, 0);
      } finally {
        db.close();
      }
    }
    ctx.clock.now += 5000;
    const r2 = await engine.scanOnce({ harnessId: 'minimax' });
    expect(r2.totals.enqueued).toBe(1);
    engine.close();
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(5);
    const e2 = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'minimax', 'ses_minimax_b:b-2:2'));
    expect(e2).toBeDefined();
    expect(e2!.input_tokens).toBe(60);
    expect(e2!.output_tokens).toBe(6);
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
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:5`));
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
    expect(e.event_id).toBe(computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:0`));
    expect(e.timestamp_utc).toBe('2026-01-15T11:59:00.000Z');
    expect(events.some((x) => /trajectory_source|cascade_id|model_enum|last_step_index/.test(String(x.raw_model)))).toBe(false);
  });

  it('counts cancelled generation steps and links them via trajectory + last_step_index', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildAntigravityCancelledDb(ctx.home, FIXED_NOW);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'antigravity' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    const events = outboxPayloads(ctx.paths.statePath).sort((a, b) => String(a.timestamp_utc).localeCompare(String(b.timestamp_utc)));
    expect(events).toHaveLength(2);
    expect(events.map((e) => e.event_id)).toEqual([
      computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:5`),
      computeEventId(ctx.config.device_id, 'antigravity', `${info.uuid}:6`),
    ]);
    expect(events[0]!.timestamp_utc).toBe('2026-01-15T11:58:00.000Z');
    expect(events[1]!.timestamp_utc).toBe('2026-01-15T11:59:30.000Z');
    for (const e of events) {
      expect(e.total_tokens).toBe(160);
      expect(e.output_tokens).toBe(20);
      expect(e.reasoning_tokens).toBe(4);
    }
  });
});

describe('gemini-cli adapter', () => {
  it('parses session jsonl, splits cached/thoughts usage and attributes google official', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    fx.buildGeminiCliFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'gemini-cli' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    expect(report.totals.parse_errors).toBe(0);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'gemini-cli', 'gemini_msg_1'))!;
    expect(e1).toBeDefined();
    expect(e1.harness_id).toBe('gemini-cli');
    expect(e1.raw_model).toBe('gemini-2.5-pro');
    expect(e1.input_tokens).toBe(900);
    expect(e1.output_tokens).toBe(190);
    expect(e1.cache_read_tokens).toBe(300);
    expect(e1.cache_write_tokens).toBe(0);
    expect(e1.reasoning_tokens).toBe(40);
    expect(e1.total_tokens).toBe(1390);
    expect(e1.is_unclassified_breakdown).toBe(false);
    expect(e1.provider_vendor).toBe('google');
    expect(e1.provider_type).toBe('official');
    expect(e1.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + CANARY.session));
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'gemini-cli', 'gemini_msg_2'))!;
    expect(e2.input_tokens).toBe(500);
    expect(e2.output_tokens).toBe(100);
    expect(e2.reasoning_tokens).toBe(0);
    expect(e2.total_tokens).toBe(600);
  });

  it('skips unchanged files, reads only new bytes and upgrades a message snapshot without doubling', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const file = path.join(ctx.home, '.gemini', 'tmp', 'inc-hash', 'chats', 'session-2026-01-15T10-00-00-inc.jsonl');
    writeJsonl(file, [
      { sessionId: CANARY.session, projectHash: 'inc-hash', startTime: '2026-01-15T10:00:00.000Z', kind: 'main' },
      {
        id: 'g-dup',
        timestamp: '2026-01-15T10:00:05.000Z',
        type: 'gemini',
        content: 'first body',
        model: 'gemini-2.5-pro',
        tokens: { input: 200, output: 10, cached: 0, thoughts: 0, total: 210 },
      },
    ]);
    const engine = ctx.engine();
    let report = await engine.scanOnce({ harnessId: 'gemini-cli' });
    expect(report.totals.enqueued).toBe(1);
    let events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.input_tokens).toBe(200);

    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'gemini-cli' });
    expect(report.totals.enqueued).toBe(0);
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(1);

    appendFileSync(
      file,
      JSON.stringify({
        id: 'g-dup',
        timestamp: '2026-01-15T10:00:07.000Z',
        type: 'gemini',
        content: 'updated body',
        model: 'gemini-2.5-pro',
        tokens: { input: 200, output: 30, cached: 50, thoughts: 10, total: 240 },
      }) + '\n' +
        JSON.stringify({
          id: 'g-new',
          timestamp: '2026-01-15T10:00:08.000Z',
          type: 'gemini',
          content: 'second body',
          tokens: { input: 100, output: 5, cached: 0, thoughts: 0, total: 105 },
        }) + '\n',
    );
    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'gemini-cli' });
    engine.close();
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const upgraded = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'gemini-cli', 'g-dup'))!;
    expect(upgraded.input_tokens).toBe(150);
    expect(upgraded.output_tokens).toBe(40);
    expect(upgraded.cache_read_tokens).toBe(50);
    expect(upgraded.reasoning_tokens).toBe(10);
    expect(upgraded.total_tokens).toBe(240);
    // Cross-chunk snapshot upgrades keep the newer raw record's timestamp (the engine collapses per chunk).
    expect(upgraded.timestamp_utc).toBe('2026-01-15T10:00:07.000Z');
    const fresh = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'gemini-cli', 'g-new'))!;
    expect(fresh).toBeDefined();
    expect(fresh.raw_model).toBe('gemini-2.5-pro');
    expect(fresh.input_tokens).toBe(100);
    expect(fresh.output_tokens).toBe(5);
  });

  it('reads only whitelisted base URL / auth type from ~/.gemini/settings.json for vendor attribution', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    writeText(
      path.join(ctx.home, '.gemini', 'settings.json'),
      JSON.stringify({
        security: { auth: { selectedType: 'gemini-api-key' } },
        env: { GOOGLE_GEMINI_BASE_URL: 'https://' + CANARY.relayHost + '/gemini', GEMINI_API_KEY: CANARY.apiKey },
      }),
    );
    writeJsonl(path.join(ctx.home, '.gemini', 'tmp', 'relay-hash', 'chats', 'session-relay.jsonl'), [
      { sessionId: 'gemini-relay-session', projectHash: 'relay-hash', kind: 'main' },
      {
        id: 'g-relay',
        timestamp: '2026-01-15T10:00:05.000Z',
        type: 'gemini',
        model: 'gemini-2.5-pro',
        tokens: { input: 100, output: 20, cached: 0, thoughts: 0, total: 120 },
      },
    ]);
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'gemini-cli' });
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.provider_vendor).toBe('relay-custom');
    expect(events[0]!.provider_type).toBe('relay');
    expect(readStateText(ctx.paths.statePath)).not.toContain(CANARY.apiKey);

    const ctxVertex = makeTestContext({ platform: 'linux' });
    writeText(path.join(ctxVertex.home, '.gemini', 'settings.json'), JSON.stringify({ security: { auth: { selectedType: 'vertex-ai' } } }));
    writeJsonl(path.join(ctxVertex.home, '.gemini', 'tmp', 'vertex-hash', 'chats', 'session-vertex.jsonl'), [
      { sessionId: 'gemini-vertex-session', projectHash: 'vertex-hash', kind: 'main' },
      {
        id: 'g-vertex',
        timestamp: '2026-01-15T10:00:05.000Z',
        type: 'gemini',
        model: 'gemini-2.5-pro',
        tokens: { input: 100, output: 20, cached: 0, thoughts: 0, total: 120 },
      },
    ]);
    const vertexEngine = ctxVertex.engine();
    await vertexEngine.scanOnce({ harnessId: 'gemini-cli' });
    vertexEngine.close();
    const vertexEvents = outboxPayloads(ctxVertex.paths.statePath);
    expect(vertexEvents).toHaveLength(1);
    expect(vertexEvents[0]!.provider_vendor).toBe('vertex');
    expect(vertexEvents[0]!.provider_type).toBe('cloud_platform');
  });
});

describe('cline adapter', () => {
  it('parses v3 and v4 api_req_started usage and attributes OpenRouter via task_metadata', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildClineFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'cline' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    expect(report.totals.parse_errors).toBe(0);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const firstKey = taskSourceKey('cline', 'canary-cline-task-1', info.firstTs);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'cline', firstKey))!;
    expect(e1).toBeDefined();
    expect(e1.harness_id).toBe('cline');
    expect(e1.raw_model).toBe('anthropic/claude-sonnet-4.5');
    expect(e1.provider_vendor).toBe('openrouter');
    expect(e1.provider_type).toBe('aggregator');
    expect(e1.input_tokens).toBe(1000);
    expect(e1.output_tokens).toBe(200);
    expect(e1.cache_read_tokens).toBe(300);
    expect(e1.cache_write_tokens).toBe(50);
    expect(e1.reasoning_tokens).toBe(0);
    expect(e1.total_tokens).toBe(1550);
    expect(e1.is_unclassified_breakdown).toBe(true);
    expect(e1.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:canary-cline-task-1'));

    const secondKey = taskSourceKey('cline', 'canary-task-2', info.secondTs);
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'cline', secondKey))!;
    expect(e2).toBeDefined();
    expect(e2.raw_model).toBe('unknown');
    expect(e2.input_tokens).toBe(100);
    expect(e2.output_tokens).toBe(20);
    expect(e2.cache_read_tokens).toBe(10);
    expect(e2.cache_write_tokens).toBe(5);
    expect(e2.total_tokens).toBe(135);
    expect(e2.is_unclassified_breakdown).toBe(true);
  });

  it('skips unchanged files and incrementally appends new api_req_started entries without duplicates', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildClineFixture(ctx.home);
    const engine = ctx.engine();
    let report = await engine.scanOnce({ harnessId: 'cline' });
    expect(report.totals.enqueued).toBe(2);
    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'cline' });
    expect(report.totals.enqueued).toBe(0);
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(2);

    const uiPath = path.join(info.secondTaskDir, 'ui_messages.json');
    const messages = JSON.parse(readFileSync(uiPath, 'utf8')) as Array<Record<string, unknown>>;
    messages.push({
      ts: info.secondTs + 1000,
      type: 'say',
      say: 'api_req_started',
      text: JSON.stringify({ tokensIn: 7, tokensOut: 3, cacheReads: 0, cacheWrites: 0, cost: 0 }),
    });
    writeFileSync(uiPath, JSON.stringify(messages), 'utf8');
    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'cline' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(3);
    const newKey = taskSourceKey('cline', 'canary-task-2', info.secondTs + 1000);
    const e3 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'cline', newKey))!;
    expect(e3).toBeDefined();
    expect(e3.input_tokens).toBe(7);
    expect(e3.output_tokens).toBe(3);
    expect(e3.total_tokens).toBe(10);
  });

  it('resolves editor globalStorage task dirs on Windows APPDATA, macOS and Linux XDG_CONFIG_HOME', () => {
    expect(editorTasksDirs('win32', '/home/u', { APPDATA: '/appdata' }, 'ext')[0]).toBe(
      path.join('/appdata', 'Code', 'User', 'globalStorage', 'ext', 'tasks'),
    );
    expect(editorTasksDirs('win32', '/home/u', {}, 'ext')[0]).toBe(
      path.join('/home/u', 'AppData', 'Roaming', 'Code', 'User', 'globalStorage', 'ext', 'tasks'),
    );
    expect(editorTasksDirs('darwin', '/Users/u', {}, 'ext')[0]).toBe(
      path.join('/Users/u', 'Library', 'Application Support', 'Code', 'User', 'globalStorage', 'ext', 'tasks'),
    );
    expect(editorTasksDirs('linux', '/home/u', { XDG_CONFIG_HOME: '/xdg' }, 'ext')[0]).toBe(
      path.join('/xdg', 'Code', 'User', 'globalStorage', 'ext', 'tasks'),
    );
    expect(editorTasksDirs('linux', '/home/u', {}, 'ext')).toContain(
      path.join('/home/u', '.config', 'Cursor', 'User', 'globalStorage', 'ext', 'tasks'),
    );
  });
});

describe('roo-code adapter', () => {
  it('subtracts cache from Roo tokensIn, keeps unknown model, hashes workspace and skips placeholders', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    const info = fx.buildRooCodeFixture(ctx.home);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'roo-code' });
    engine.close();
    expect(report.totals.enqueued).toBe(1);
    expect(report.totals.parse_errors).toBe(0);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    const key = taskSourceKey('roo-code', 'canary-roo-task-1', info.ts);
    const e = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'roo-code', key))!;
    expect(e).toBeDefined();
    expect(e.harness_id).toBe('roo-code');
    expect(e.raw_model).toBe('unknown');
    expect(e.input_tokens).toBe(350);
    expect(e.output_tokens).toBe(120);
    expect(e.cache_read_tokens).toBe(100);
    expect(e.cache_write_tokens).toBe(50);
    expect(e.reasoning_tokens).toBe(0);
    expect(e.total_tokens).toBe(620);
    expect(e.is_unclassified_breakdown).toBe(true);
    expect(e.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:canary-roo-task-1'));
    expect(e.project_hash).toBe(saltedSha256(ctx.config.salt, 'project:' + normalizePathForHash(CANARY.winProject, 'win32')));
  });

  it('keeps deduplicating on unchanged rescans', async () => {
    const ctx = makeTestContext({ platform: 'win32' });
    fx.buildRooCodeFixture(ctx.home);
    const engine = ctx.engine();
    expect((await engine.scanOnce({ harnessId: 'roo-code' })).totals.enqueued).toBe(1);
    ctx.clock.now += 5000;
    expect((await engine.scanOnce({ harnessId: 'roo-code' })).totals.enqueued).toBe(0);
    engine.close();
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(1);
  });
});

describe('qwen-code adapter', () => {
  it('parses qwen-oauth usageMetadata and attributes the Alibaba vendor', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const info = fx.buildQwenCodeFixture(ctx.home);
    expect(info.sessionId).toBe(CANARY.session);
    const engine = ctx.engine();
    const report = await engine.scanOnce({ harnessId: 'qwen-code' });
    engine.close();
    expect(report.totals.enqueued).toBe(2);
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const e1 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'qwen-code', 'qwen_msg_1'))!;
    expect(e1).toBeDefined();
    expect(e1.harness_id).toBe('qwen-code');
    expect(e1.raw_model).toBe('qwen3-coder-plus');
    expect(e1.input_tokens).toBe(900);
    expect(e1.output_tokens).toBe(200);
    expect(e1.reasoning_tokens).toBe(50);
    expect(e1.cache_read_tokens).toBe(100);
    expect(e1.cache_write_tokens).toBe(0);
    expect(e1.total_tokens).toBe(1200);
    expect(e1.is_unclassified_breakdown).toBe(false);
    expect(e1.provider_vendor).toBe('alibaba');
    expect(e1.provider_type).toBe('cloud_platform');
    expect(e1.session_hash).toBe(saltedSha256(ctx.config.salt, 'session:' + CANARY.session));
    const e2 = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'qwen-code', 'qwen_msg_2'))!;
    expect(e2.input_tokens).toBe(400);
    expect(e2.output_tokens).toBe(80);
    expect(e2.reasoning_tokens).toBe(20);
    expect(e2.total_tokens).toBe(480);
  });

  it('applies openai/gemini/vertex/anthropic usage semantics by authType and flags missing cache creation', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const file = path.join(ctx.home, '.qwen', 'projects', '-home-canary-secret', 'chats', 'auth-modes.jsonl');
    writeJsonl(file, [
      {
        uuid: 'q-openai',
        sessionId: 'qwen-auth-session',
        timestamp: '2026-01-15T10:00:01.000Z',
        type: 'assistant',
        model: 'qwen3-coder-plus',
        executionContext: { authType: 'openai' },
        usageMetadata: { promptTokenCount: 1000, candidatesTokenCount: 300, thoughtsTokenCount: 50, cachedContentTokenCount: 200, totalTokenCount: 1300 },
      },
      {
        uuid: 'q-gemini',
        sessionId: 'qwen-auth-session',
        timestamp: '2026-01-15T10:00:02.000Z',
        type: 'assistant',
        model: 'qwen3-coder-plus',
        executionContext: { authType: 'gemini' },
        usageMetadata: { promptTokenCount: 1000, candidatesTokenCount: 300, thoughtsTokenCount: 50, cachedContentTokenCount: 200, totalTokenCount: 1350 },
      },
      {
        uuid: 'q-anthropic',
        sessionId: 'qwen-auth-session',
        timestamp: '2026-01-15T10:00:03.000Z',
        type: 'assistant',
        executionContext: { authType: 'anthropic', modelId: 'claude-sonnet-4.5' },
        usageMetadata: { promptTokenCount: 1000, candidatesTokenCount: 150, cachedContentTokenCount: 200, totalTokenCount: 1150 },
      },
      {
        uuid: 'q-vertex',
        sessionId: 'qwen-auth-session',
        timestamp: '2026-01-15T10:00:04.000Z',
        type: 'assistant',
        model: 'qwen3-coder-plus',
        executionContext: { authType: 'vertex-ai' },
        usageMetadata: { promptTokenCount: 500, candidatesTokenCount: 100, thoughtsTokenCount: 20, cachedContentTokenCount: 50, totalTokenCount: 620 },
      },
    ]);
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'qwen-code' });
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(4);
    const get = (uuid: string): Record<string, unknown> =>
      events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'qwen-code', uuid))!;
    const openai = get('q-openai');
    expect(openai.input_tokens).toBe(800);
    expect(openai.output_tokens).toBe(300);
    expect(openai.reasoning_tokens).toBe(50);
    expect(openai.cache_read_tokens).toBe(200);
    expect(openai.total_tokens).toBe(1300);
    expect(openai.is_unclassified_breakdown).toBe(false);
    expect(openai.provider_vendor).toBe('openai');

    const gemini = get('q-gemini');
    expect(gemini.input_tokens).toBe(800);
    expect(gemini.output_tokens).toBe(350);
    expect(gemini.reasoning_tokens).toBe(50);
    expect(gemini.total_tokens).toBe(1350);
    expect(gemini.is_unclassified_breakdown).toBe(false);
    expect(gemini.provider_vendor).toBe('google');

    const anthropic = get('q-anthropic');
    expect(anthropic.raw_model).toBe('claude-sonnet-4.5');
    expect(anthropic.input_tokens).toBe(800);
    expect(anthropic.output_tokens).toBe(150);
    expect(anthropic.cache_read_tokens).toBe(200);
    expect(anthropic.cache_write_tokens).toBe(0);
    expect(anthropic.total_tokens).toBe(1150);
    expect(anthropic.is_unclassified_breakdown).toBe(true);
    expect(anthropic.provider_vendor).toBe('anthropic');

    const vertex = get('q-vertex');
    expect(vertex.input_tokens).toBe(450);
    expect(vertex.output_tokens).toBe(120);
    expect(vertex.reasoning_tokens).toBe(20);
    expect(vertex.total_tokens).toBe(620);
    expect(vertex.provider_vendor).toBe('vertex');
    expect(vertex.provider_type).toBe('cloud_platform');
  });

  it('honors QWEN_HOME/QWEN_RUNTIME_DIR, reads only base URL from settings, carries state across chunks and dedupes', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const qwenHome = path.join(ctx.home, 'custom-qwen');
    const runtimeDir = path.join(ctx.home, 'custom-qwen-runtime');
    writeText(
      path.join(qwenHome, 'settings.json'),
      JSON.stringify({
        security: { auth: { selectedType: 'openai' } },
        env: { OPENAI_BASE_URL: 'https://' + CANARY.relayHost + '/v1', OPENAI_API_KEY: CANARY.apiKey },
      }),
    );
    const file = path.join(runtimeDir, 'projects', '-proj', 'chats', 'qwen-inc.jsonl');
    writeJsonl(file, [
      {
        uuid: 'q-inc-1',
        sessionId: 'qwen-inc',
        timestamp: '2026-01-15T10:00:01.000Z',
        type: 'assistant',
        model: 'qwen3-coder-plus',
        usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 20, thoughtsTokenCount: 5, totalTokenCount: 120 },
      },
    ]);
    const engine = ctx.engine({ env: { QWEN_HOME: qwenHome, QWEN_RUNTIME_DIR: runtimeDir } });
    let report = await engine.scanOnce({ harnessId: 'qwen-code' });
    expect(report.totals.enqueued).toBe(1);
    let events = outboxPayloads(ctx.paths.statePath);
    const first = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'qwen-code', 'q-inc-1'))!;
    expect(first.provider_vendor).toBe('relay-custom');
    expect(first.provider_type).toBe('relay');
    expect(first.raw_model).toBe('qwen3-coder-plus');
    expect(first.input_tokens).toBe(100);
    expect(first.output_tokens).toBe(20);
    expect(first.reasoning_tokens).toBe(5);
    expect(first.total_tokens).toBe(120);

    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'qwen-code' });
    expect(report.totals.enqueued).toBe(0);

    appendFileSync(
      file,
      JSON.stringify({
        uuid: 'q-inc-2',
        sessionId: 'qwen-inc',
        timestamp: '2026-01-15T10:00:02.000Z',
        type: 'assistant',
        usageMetadata: { promptTokenCount: 200, candidatesTokenCount: 40, thoughtsTokenCount: 10, totalTokenCount: 240 },
      }) + '\n',
    );
    ctx.clock.now += 5000;
    report = await engine.scanOnce({ harnessId: 'qwen-code' });
    engine.close();
    events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(2);
    const second = events.find((e) => e.event_id === computeEventId(ctx.config.device_id, 'qwen-code', 'q-inc-2'))!;
    expect(second).toBeDefined();
    expect(second.raw_model).toBe('qwen3-coder-plus');
    expect(second.provider_vendor).toBe('relay-custom');
    expect(second.input_tokens).toBe(200);
    expect(second.output_tokens).toBe(40);
    expect(second.reasoning_tokens).toBe(10);
    expect(second.total_tokens).toBe(240);
    expect(readStateText(ctx.paths.statePath)).not.toContain(CANARY.apiKey);
  });
});

describe('harness registry and custom harnesses', () => {
  it('lists 36 builtin bindings with 12 enabled adapters and respects enabled_harnesses', async () => {
    const ctx = makeTestContext();
    const bindings = listHarnessBindings(ctx.config);
    expect(bindings).toHaveLength(36);
    const enabled = buildEnabledAdapters(ctx.config);
    expect(enabled.map((a) => a.id).sort()).toEqual([
      'antigravity',
      'claude-code',
      'cline',
      'codex',
      'deepseek-harness',
      'gemini-cli',
      'generic-hook',
      'kimi-code',
      'minimax',
      'opencode',
      'qwen-code',
      'roo-code',
    ]);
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
