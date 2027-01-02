import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { CANARY, writeJsonl, writeText } from './helpers.js';

// ———————————————————————— claude-code ————————————————————————

export interface ClaudeFixtureInfo {
  file: string;
  sessionId: string;
  cwd: string;
  messageId: string;
}

export function buildClaudeFixture(home: string, opts: { withSettings?: boolean } = {}): ClaudeFixtureInfo {
  const file = path.join(home, '.claude', 'projects', '-home-canary-secret', `${CANARY.session}.jsonl`);
  writeJsonl(file, [
    {
      type: 'user',
      timestamp: '2026-01-15T10:00:00.000Z',
      sessionId: CANARY.session,
      cwd: CANARY.winProject,
      uuid: 'u0',
      message: {
        role: 'user',
        content: [{ type: 'text', text: `${CANARY.prompt} ${CANARY.winPath} ${CANARY.email} ${CANARY.cookie} ${CANARY.oauth} ${CANARY.apiKey} ${CANARY.bearer} ${CANARY.projectDir}` }],
      },
    },
    {
      type: 'assistant',
      timestamp: '2026-01-15T10:00:05.000Z',
      sessionId: CANARY.session,
      cwd: CANARY.winProject,
      version: '2.1.0',
      uuid: 'u1',
      message: {
        id: 'msg_claude_1',
        type: 'message',
        role: 'assistant',
        model: 'claude-sonnet-4-5-20250929',
        content: [{ type: 'text', text: CANARY.response }],
        usage: {
          input_tokens: 1000,
          output_tokens: 200,
          cache_creation_input_tokens: 50,
          cache_read_input_tokens: 300,
          output_tokens_details: { thinking_tokens: 40 },
        },
      },
    },
    'this is not json {broken',
    {
      type: 'assistant',
      timestamp: '2026-01-15T10:00:06.000Z',
      sessionId: CANARY.session,
      cwd: CANARY.winProject,
      message: { id: 'msg_no_usage', role: 'assistant', model: 'claude-sonnet-4-5', content: [{ type: 'text', text: CANARY.response }] },
    },
    {
      type: 'assistant',
      timestamp: '2026-01-15T10:00:07.000Z',
      sessionId: CANARY.session,
      cwd: CANARY.winProject,
      message: { id: 'msg_synthetic', role: 'assistant', model: '<synthetic>', usage: { input_tokens: 5, output_tokens: 5 } },
    },
    {
      type: 'assistant',
      timestamp: '2026-01-15T10:00:08.000Z',
      sessionId: CANARY.session,
      cwd: CANARY.winProject,
      version: '2.1.0',
      uuid: 'u2',
      message: {
        id: 'msg_claude_2',
        role: 'assistant',
        model: 'claude-opus-4-1[1m]',
        content: [{ type: 'text', text: CANARY.response }],
        usage: { input_tokens: 400, output_tokens: 80 },
      },
    },
  ]);
  if (opts.withSettings) {
    writeText(
      path.join(home, '.claude', 'settings.json'),
      JSON.stringify({ env: { ANTHROPIC_BASE_URL: `https://${CANARY.relayHost}/anthropic`, ANTHROPIC_API_KEY: CANARY.apiKey } }),
    );
  }
  return { file, sessionId: CANARY.session, cwd: CANARY.winProject, messageId: 'msg_claude_1' };
}

/** Real-world Claude Code layout: one assistant message spans several content-block rows, and
 * the early rows carry output_tokens=0 while the final row carries the complete usage. */
export function buildClaudeSplitUsageFixture(home: string): { file: string; sessionId: string } {
  const file = path.join(home, '.claude', 'projects', '-home-canary-split', 'split-session.jsonl');
  const base = {
    type: 'assistant',
    sessionId: 'split-session',
    cwd: CANARY.winProject,
    version: '2.1.1',
    message: { id: 'msg_split', type: 'message', role: 'assistant', model: 'deepseek-v4-flash' },
  };
  writeJsonl(file, [
    { ...base, timestamp: '2026-01-15T10:00:05.000Z', uuid: 's1', message: { ...base.message, content: [{ type: 'thinking', thinking: 'x' }], usage: { input_tokens: 20, output_tokens: 0, cache_creation_input_tokens: 4, cache_read_input_tokens: 100 } } },
    { ...base, timestamp: '2026-01-15T10:00:06.000Z', uuid: 's2', message: { ...base.message, content: [{ type: 'tool_use', id: 't1' }], usage: { input_tokens: 20, output_tokens: 0, cache_creation_input_tokens: 4, cache_read_input_tokens: 100 } } },
    { ...base, timestamp: '2026-01-15T10:00:07.000Z', uuid: 's3', message: { ...base.message, content: [{ type: 'text', text: CANARY.response }], usage: { input_tokens: 20, output_tokens: 120, cache_creation_input_tokens: 4, cache_read_input_tokens: 100 } } },
    { ...base, timestamp: '2026-01-15T10:00:09.000Z', uuid: 's4', message: { ...base.message, id: 'msg_single_zero', content: [{ type: 'text', text: 'ok' }], usage: { input_tokens: 5, output_tokens: 0, cache_read_input_tokens: 7 } } },
  ]);
  return { file, sessionId: 'split-session' };
}

// ———————————————————————— codex ————————————————————————

export interface CodexFixtureInfo {
  file: string;
  sessionId: string;
  cwd: string;
}

export function buildCodexFixture(home: string): CodexFixtureInfo {
  const file = path.join(home, '.codex', 'sessions', '2026', '01', '15', `rollout-${CANARY.session}.jsonl`);
  const usage1 = { input_tokens: 1200, cached_input_tokens: 200, output_tokens: 150, reasoning_output_tokens: 30, total_tokens: 1380 };
  writeJsonl(file, [
    {
      timestamp: '2026-01-15T10:00:00.000Z',
      type: 'session_meta',
      payload: { id: CANARY.session, timestamp: '2026-01-15T10:00:00.000Z', cwd: CANARY.winProject, originator: 'codex_cli_rs', cli_version: '0.42.0', model_provider: 'openai', model: 'gpt-5-codex' },
    },
    {
      timestamp: '2026-01-15T10:00:01.000Z',
      type: 'response_item',
      payload: { type: 'message', role: 'user', content: [{ type: 'input_text', text: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.email} ${CANARY.cookie}` }] },
    },
    { timestamp: '2026-01-15T10:00:02.000Z', type: 'turn_context', payload: { cwd: CANARY.winProject, model: 'gpt-5-codex', model_provider: 'openai' } },
    { timestamp: '2026-01-15T10:00:10.000Z', type: 'token_usage_record', payload: { response_id: 'resp_codex_1', session_id: CANARY.session, model: 'gpt-5-codex', model_provider: 'openai', usage: usage1 } },
    { timestamp: '2026-01-15T10:00:10.000Z', type: 'token_usage_record', payload: { response_id: 'resp_codex_1', session_id: CANARY.session, model: 'gpt-5-codex', model_provider: 'openai', usage: usage1 } },
    {
      timestamp: '2026-01-15T10:01:00.000Z',
      type: 'event_msg',
      payload: { type: 'token_usage_record', response_id: 'resp_codex_2', session_id: CANARY.session, model: 'gpt-5-codex', model_provider: 'openai', usage: { input_tokens: 800, output_tokens: 100, total_tokens: 1234 } },
    },
    {
      timestamp: '2026-01-15T10:02:00.000Z',
      type: 'event_msg',
      payload: { type: 'token_count', session_id: CANARY.session, info: { last_token_usage: { input_tokens: 500, cached_input_tokens: 100, output_tokens: 50, reasoning_output_tokens: 10, total_tokens: 650 } } },
    },
    'not-json-line',
  ]);
  return { file, sessionId: CANARY.session, cwd: CANARY.winProject };
}

export function buildCodexRelayFixture(home: string): { file: string; sessionId: string; cwd: string } {
  writeText(
    path.join(home, '.codex', 'config.toml'),
    [
      'model = "gpt-5-codex"',
      'model_provider = "myrelay"',
      'api_key = "' + CANARY.apiKey + '"',
      '',
      '[model_providers.myrelay]',
      'name = "My Relay"',
      'base_url = "https://' + CANARY.relayHost + '/v1"',
      'env_key = "MYRELAY_API_KEY"',
      'experimental_bearer_token = "' + CANARY.oauth + '"',
      '',
    ].join('\n'),
  );
  const file = path.join(home, '.codex', 'sessions', '2026', '01', '15', 'rollout-relay.jsonl');
  writeJsonl(file, [
    { timestamp: '2026-01-15T10:10:00.000Z', type: 'session_meta', payload: { id: 'session-codex-relay', cwd: CANARY.posixPath, cli_version: '0.43.0' } },
    { timestamp: '2026-01-15T10:10:01.000Z', type: 'turn_context', payload: { model: 'gpt-5-codex' } },
    { timestamp: '2026-01-15T10:10:02.000Z', type: 'token_usage_record', payload: { response_id: 'resp_codex_relay_1', session_id: 'session-codex-relay', usage: { input_tokens: 100, output_tokens: 20 } } },
  ]);
  return { file, sessionId: 'session-codex-relay', cwd: CANARY.posixPath };
}

export function buildCodexFallbackFixture(home: string): { file: string; sessionId: string } {
  const file = path.join(home, '.codex', 'sessions', '2026', '01', '16', 'rollout-fallback.jsonl');
  writeJsonl(file, [
    { timestamp: '2026-01-16T10:00:00.000Z', type: 'session_meta', payload: { id: 'session-codex-fallback', cwd: '/home/canary-user/fallback', cli_version: '0.43.0', model_provider: 'openai', model: 'gpt-5-codex' } },
    { timestamp: '2026-01-16T10:00:05.000Z', type: 'event_msg', payload: { type: 'token_count', session_id: 'session-codex-fallback', info: { last_token_usage: { input_tokens: 500, cached_input_tokens: 100, output_tokens: 50, reasoning_output_tokens: 10, total_tokens: 650 } } } },
    { timestamp: '2026-01-16T10:00:09.000Z', type: 'event_msg', payload: { type: 'token_count', session_id: 'session-codex-fallback', info: { last_token_usage: { input_tokens: 700, cached_input_tokens: 0, output_tokens: 70, reasoning_output_tokens: 0, total_tokens: 770 } } } },
  ]);
  return { file, sessionId: 'session-codex-fallback' };
}

// ———————————————————————— deepseek-harness (dsh) ————————————————————————

export interface DshFixtureInfo {
  file: string;
  sessionId: string;
  cwd: string;
}

export function buildDshFixture(home: string): DshFixtureInfo {
  const file = path.join(home, '.dsh', 'sessions', 'proj-dsh', 'session.v1.jsonl');
  writeJsonl(file, [
    { type: 'session', version: 1, id: CANARY.session, cwd: CANARY.winProject, time: '2026-01-15T10:00:00.000Z' },
    {
      type: 'assistant/message',
      time: '2026-01-15T10:00:01.000Z',
      seq: 1,
      data: { turn: 9, step: 9, message: { id: 'msg_inherited_skip', role: 'assistant', content: [{ type: 'text', text: CANARY.prompt }], source: { model: 'deepseek-chat', provider: 'deepseek' } }, usage: { inputTokens: 999, outputTokens: 999 } },
    },
    { type: 'session/end-seed', time: '2026-01-15T10:00:02.000Z', seq: 2, data: { inherited: true } },
    { type: 'request/context', time: '2026-01-15T10:00:03.000Z', seq: 3, data: { provider: 'deepseek', messages: [{ role: 'user', content: CANARY.prompt }] } },
    {
      type: 'assistant/attempt',
      time: '2026-01-15T10:00:10.000Z',
      seq: 4,
      data: { turn: 1, step: 1, model: 'deepseek-chat', provider: 'deepseek', usage: { inputTokens: 500, outputTokens: 120, cacheReadTokens: 80, cacheWriteTokens: 0, reasoningTokens: 30 } },
    },
    {
      type: 'assistant/message',
      time: '2026-01-15T10:00:12.000Z',
      seq: 5,
      data: {
        turn: 1,
        step: 1,
        message: { id: 'msg_dsh_1', role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'deepseek-reasoner', provider: 'deepseek' } },
        usage: { inputTokens: 600, outputTokens: 150, cacheReadTokens: 50, cacheWriteTokens: 10, reasoningTokens: 50 },
      },
    },
    {
      type: 'assistant/message',
      time: '2026-01-15T10:00:30.000Z',
      seq: 6,
      data: {
        turn: 2,
        step: 1,
        message: { id: 'msg_dsh_2', role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'mystery-model-9000', provider: 'deepseek' } },
        stream: [{ type: 'text', text: CANARY.response }, { type: 'usage', usage: { inputTokens: 100, outputTokens: 20, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0 } }],
      },
    },
    {
      type: 'compaction/summary',
      time: '2026-01-15T10:00:40.000Z',
      seq: 7,
      data: { compactionId: 'cmp_1', model: 'deepseek-chat', provider: 'deepseek', usage: { inputTokens: 300, outputTokens: 60, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0 } },
    },
  ]);
  return { file, sessionId: CANARY.session, cwd: CANARY.winProject };
}

export function dshHeaderLine(version: number = 2): Record<string, unknown> {
  return { type: 'session', version, id: 'session-dsh-zstd', cwd: '/home/canary-user/secret-project', time: '2026-01-15T11:00:00.000Z' };
}

export function dshMessageLine(seq: number, id: string, input: number, output: number): Record<string, unknown> {
  return {
    type: 'assistant/message',
    time: `2026-01-15T11:00:${String(seq).padStart(2, '0')}.000Z`,
    seq,
    data: { turn: seq, step: 1, message: { id, role: 'assistant', content: [{ type: 'text', text: CANARY.response }], source: { model: 'deepseek-chat', provider: 'deepseek' } }, usage: { inputTokens: input, outputTokens: output, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0 } },
  };
}

// ———————————————————————— opencode ————————————————————————

export interface OpenCodeFixtureInfo {
  file: string;
  sessionId: string;
  projectId: string;
}

export function openCodeDbPath(home: string): string {
  return path.join(home, '.local', 'share', 'opencode', 'opencode.db');
}

export function buildOpenCodeDb(home: string, nowMs: number): OpenCodeFixtureInfo {
  const file = openCodeDbPath(home);
  mkdirSync(path.dirname(file), { recursive: true });
  const db = new DatabaseSync(file);
  try {
    db.exec('CREATE TABLE session (id TEXT PRIMARY KEY, version TEXT, project_id TEXT)');
    db.exec('CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, time_updated INTEGER, data TEXT)');
    db.prepare('INSERT INTO session (id, version, project_id) VALUES (?, ?, ?)').run('ses_opencode_1', '1.2.3', 'proj_opencode_1');
    const insM = db.prepare('INSERT INTO message (id, session_id, time_created, time_updated, data) VALUES (?, ?, ?, ?, ?)');
    insM.run(
      'msg_opencode_1',
      'ses_opencode_1',
      nowMs - 5000,
      nowMs - 5000,
      JSON.stringify({ role: 'assistant', providerID: 'openrouter', modelID: 'anthropic/claude-sonnet-4-5', tokens: { input: 400, output: 100, reasoning: 20, cache: { read: 50, write: 10 } }, content: CANARY.response, prompt: CANARY.prompt }),
    );
    insM.run('msg_opencode_user', 'ses_opencode_1', nowMs - 4000, nowMs - 4000, JSON.stringify({ role: 'user', content: `${CANARY.prompt} ${CANARY.email}` }));
    insM.run('msg_opencode_zero', 'ses_opencode_1', nowMs - 3000, nowMs - 3000, JSON.stringify({ role: 'assistant', providerID: 'openrouter', modelID: 'anthropic/claude-sonnet-4-5', tokens: { input: 0, output: 0, reasoning: 0, cache: { read: 0, write: 0 } } }));
  } finally {
    db.close();
  }
  return { file, sessionId: 'ses_opencode_1', projectId: 'proj_opencode_1' };
}

export function appendOpenCodeMessage(home: string, id: string, timeCreated: number, data: Record<string, unknown>, timeUpdated?: number): void {
  const db = new DatabaseSync(openCodeDbPath(home));
  try {
    db.prepare('INSERT INTO message (id, session_id, time_created, time_updated, data) VALUES (?, ?, ?, ?, ?)').run(id, 'ses_opencode_1', timeCreated, timeUpdated ?? timeCreated, JSON.stringify(data));
  } finally {
    db.close();
  }
}

// ———————————————————————— minimax ————————————————————————

export function miniMaxDbPath(home: string): string {
  return path.join(home, '.minimax', 'v2', 'sqlite', 'runtime-state.sqlite');
}

export function buildMiniMaxDb(home: string, nowMs: number): { file: string } {
  const file = miniMaxDbPath(home);
  mkdirSync(path.dirname(file), { recursive: true });
  const db = new DatabaseSync(file);
  try {
    db.exec(
      'CREATE TABLE local_runtime_token_usage (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, agent_name TEXT, framework_type TEXT, turn_id TEXT, model TEXT, ts INTEGER, input_tokens INTEGER, output_tokens INTEGER, reasoning_tokens INTEGER, cache_read_tokens INTEGER, cache_write_tokens INTEGER, raw TEXT, cost_usd REAL)',
    );
    const ins = db.prepare(
      'INSERT INTO local_runtime_token_usage (session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens, raw, cost_usd) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
    );
    ins.run('ses_minimax_1', 'coder', 'minimax-cli', 'turn-1', 'custom_provider:myrelay/MiniMax-M4', nowMs - 10000, 200, 30, 10, 5, 0, JSON.stringify({ prompt: CANARY.prompt, reply: CANARY.response, email: CANARY.email, cookie: CANARY.cookie }), 99);
    ins.run('ses_minimax_1', 'coder', 'minimax-cli', 'turn-2', 'builtin:minimax/MiniMax-M4', nowMs - 9000, 300, 40, 0, 0, 0, CANARY.prompt, 0.5);
    ins.run('ses_minimax_1', 'coder', 'minimax-cli', 'turn-3', 'MiniMax-M4', nowMs - 8000, 100, 0, 25, 0, 0, null, 0);
    ins.run('ses_minimax_1', 'coder', 'minimax-cli', 'turn-old', 'MiniMax-M4', nowMs - 100 * 24 * 3600 * 1000, 999, 999, 0, 0, 0, null, 0);
  } finally {
    db.close();
  }
  return { file };
}

export function appendMiniMaxRow(home: string, row: { session_id: string; turn_id: string; model: string; ts: number; input: number; output: number; reasoning?: number; cacheRead?: number; cacheWrite?: number }): void {
  const db = new DatabaseSync(miniMaxDbPath(home));
  try {
    db.prepare(
      'INSERT INTO local_runtime_token_usage (session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens, raw, cost_usd) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
    ).run(row.session_id, 'coder', 'minimax-cli', row.turn_id, row.model, row.ts, row.input, row.output, row.reasoning ?? 0, row.cacheRead ?? 0, row.cacheWrite ?? 0, null, 0);
  } finally {
    db.close();
  }
}

// ———————————————————————— kimi-code ————————————————————————

export function buildKimiFixture(home: string): { file: string } {
  const file = path.join(home, '.kimi-code', 'sessions', 'ws-canary', CANARY.session, 'agents', 'main', 'wire.jsonl');
  const usage = { inputOther: 300, output: 80, inputCacheRead: 100, inputCacheCreation: 20 };
  writeJsonl(file, [
    { type: 'metadata', protocol_version: '1.5.0' },
    { type: 'profile.bind', modelAlias: 'moonshot/kimi-k2-0905', environmentDisclosure: { cwd: CANARY.posixPath } },
    { type: 'usage.record', time: 1768471200000, model: 'kimi-k2-0905', agentId: 'main', prompt: CANARY.prompt, response: CANARY.response, email: CANARY.email, usage },
    { type: 'usage.record', time: 1768471200000, model: 'kimi-k2-0905', agentId: 'main', usage },
    { type: 'usage.record', time: 1768471300000, model: 'kimi-future-x', agentId: 'main', usage: { inputOther: 10, output: 5 } },
  ]);
  return { file };
}

// ———————————————————————— antigravity (protobuf) ————————————————————————

function varint(value: number): Buffer {
  const bytes: number[] = [];
  let v = value;
  while (v >= 0x80) {
    bytes.push((v & 0x7f) | 0x80);
    v = Math.floor(v / 128);
  }
  bytes.push(v);
  return Buffer.from(bytes);
}

export function protoVarintField(field: number, value: number): Buffer {
  return Buffer.concat([varint((field << 3) | 0), varint(value)]);
}

export function protoBytesField(field: number, data: Buffer): Buffer {
  return Buffer.concat([varint((field << 3) | 2), varint(data.length), data]);
}

function protoTimestampField(ms: number): Buffer {
  const seconds = Math.floor(ms / 1000);
  const nanos = Math.round((ms - seconds * 1000) * 1_000_000);
  return protoBytesField(1, Buffer.concat([protoVarintField(1, seconds), protoVarintField(2, nanos)]));
}

function protoStepIdentityField(trajectoryId: string, stepIndex: number, generationIdx: number | null): Buffer {
  const parts = [
    protoBytesField(1, Buffer.from(trajectoryId, 'utf8')),
    protoVarintField(2, stepIndex),
  ];
  if (generationIdx !== null) parts.push(protoVarintField(3, generationIdx));
  return protoBytesField(20, Buffer.concat(parts));
}

export function buildAntigravityDb(home: string, nowMs: number): { file: string; uuid: string } {
  const uuid = 'agy_session_1';
  const file = path.join(home, '.gemini', 'antigravity', 'conversations', `${uuid}.db`);
  mkdirSync(path.dirname(file), { recursive: true });
  const metadata = Buffer.concat([
    protoTimestampField(nowMs - 60000),
    protoStepIdentityField('trajectory-1', 1, 5),
  ]);
  const usage = Buffer.concat([
    protoVarintField(2, 120),
    protoVarintField(3, 40),
    protoVarintField(4, 10),
    protoVarintField(5, 20),
    protoVarintField(9, 5),
    protoVarintField(10, 35),
  ]);
  const genData = Buffer.concat([protoBytesField(1, usage), protoBytesField(2, Buffer.from('gemini-2.5-pro', 'utf8'))]);
  const db = new DatabaseSync(file);
  try {
    db.exec('CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, metadata BLOB)');
    db.exec('CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER)');
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(1, 15, 3, metadata);
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(2, 15, 1, metadata);
    db.prepare('INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)').run(5, genData, genData.length);
  } finally {
    db.close();
  }
  return { file, uuid };
}

export function buildAntigravityCorruptDb(home: string): { file: string } {
  const file = path.join(home, '.gemini', 'antigravity-cli', 'conversations', 'agy_corrupt.db');
  mkdirSync(path.dirname(file), { recursive: true });
  const db = new DatabaseSync(file);
  try {
    db.exec('CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, metadata BLOB)');
    db.exec('CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, timestamp INTEGER)');
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(1, 15, 3, Buffer.from([0xff, 0xff, 0xff, 0x01]));
  } finally {
    db.close();
  }
  return { file };
}

/**
 * Mirrors the current Antigravity schema (gen_metadata v2): the real StepUsage lives
 * at top.1.4, the model at step metadata (top.3.28) and/or top.1.19, while top.3.32
 * carries limit/config counters (max_output=200000, ...) that must never be read as usage.
 */
export function buildAntigravityRealisticDb(home: string, nowMs: number): { file: string; uuid: string } {
  const uuid = 'agy_real_layout';
  const file = path.join(home, '.gemini', 'antigravity', 'conversations', `${uuid}.db`);
  mkdirSync(path.dirname(file), { recursive: true });
  const metadata = Buffer.concat([
    protoTimestampField(nowMs - 60000),
    protoStepIdentityField('trajectory-real', 1, 0),
  ]);
  const usage = Buffer.concat([
    protoVarintField(1, 1525),
    protoVarintField(2, 2312),
    protoVarintField(3, 3024),
    protoVarintField(5, 449452),
    protoVarintField(6, 24),
    protoVarintField(9, 12),
    protoVarintField(10, 3012),
  ]);
  const generation = Buffer.concat([
    protoBytesField(4, usage),
    protoBytesField(19, Buffer.from('gemini-4-hydrogen', 'utf8')),
    protoBytesField(21, Buffer.from('Gemini 4 Hydrogen (High)', 'utf8')),
  ]);
  const stepConfig = Buffer.concat([
    protoVarintField(1, 0),
    protoVarintField(2, 1018),
    protoVarintField(3, 200000),
    protoVarintField(4, 20),
    protoVarintField(5, 10000),
    protoVarintField(6, 20),
    protoVarintField(7, 20),
    protoVarintField(8, 100),
    protoVarintField(9, 1000),
  ]);
  const stepMeta = Buffer.concat([
    protoBytesField(28, Buffer.from('gemini-4-hydrogen-high', 'utf8')),
    protoBytesField(32, stepConfig),
  ]);
  const genData = Buffer.concat([
    protoBytesField(1, generation),
    protoBytesField(3, stepMeta),
    protoBytesField(4, Buffer.from(uuid, 'utf8')),
  ]);
  const db = new DatabaseSync(file);
  try {
    db.exec('CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, metadata BLOB)');
    db.exec('CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER)');
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(1, 15, 3, metadata);
    db.prepare('INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)').run(0, genData, genData.length);
  } finally {
    db.close();
  }
  return { file, uuid };
}

function protoGenIdentityField(entries: Array<[string, string]>): Buffer {
  return Buffer.concat(
    entries.map(([key, value]) =>
      protoBytesField(20, Buffer.concat([
        protoBytesField(1, Buffer.from(key, 'utf8')),
        protoBytesField(2, Buffer.from(value, 'utf8')),
      ])),
    ),
  );
}

/**
 * Two real generations in one database: gen 5 has an explicit step link and
 * gen 6 is a cancelled (status 5) step that omits field 20.3 and must be
 * matched through trajectory_id + last_step_index instead of being dropped.
 */
export function buildAntigravityCancelledDb(home: string, nowMs: number): { file: string; uuid: string } {
  const uuid = 'agy_cancelled';
  const file = path.join(home, '.gemini', 'antigravity', 'conversations', `${uuid}.db`);
  mkdirSync(path.dirname(file), { recursive: true });
  const usage = Buffer.concat([
    protoVarintField(2, 100),
    protoVarintField(3, 20),
    protoVarintField(5, 40),
    protoVarintField(9, 4),
    protoVarintField(10, 16),
  ]);
  const makeGen = (entries: Array<[string, string]>): Buffer => Buffer.concat([
    protoBytesField(1, Buffer.concat([
      protoBytesField(4, usage),
      protoBytesField(19, Buffer.from('gemini-4-neon', 'utf8')),
      protoGenIdentityField(entries),
    ])),
  ]);
  const gen5 = makeGen([['trajectory_id', 'traj-cancelled'], ['last_step_index', '0']]);
  const gen6 = makeGen([['trajectory_id', 'traj-cancelled'], ['last_step_index', '2'], ['request_id', 'traj-cancelled-6']]);
  const step5 = Buffer.concat([
    protoTimestampField(nowMs - 120000),
    protoStepIdentityField('traj-cancelled', 1, 5),
  ]);
  const step6 = Buffer.concat([
    protoTimestampField(nowMs - 30000),
    protoStepIdentityField('traj-cancelled', 3, null),
  ]);
  const db = new DatabaseSync(file);
  try {
    db.exec('CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, metadata BLOB)');
    db.exec('CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER)');
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(1, 15, 3, step5);
    db.prepare('INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, ?, ?)').run(3, 15, 5, step6);
    db.prepare('INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)').run(5, gen5, gen5.length);
    db.prepare('INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)').run(6, gen6, gen6.length);
  } finally {
    db.close();
  }
  return { file, uuid };
}

export function buildAllFixtures(home: string, nowMs: number): void {
  buildClaudeFixture(home, { withSettings: true });
  buildCodexFixture(home);
  buildDshFixture(home);
  buildOpenCodeDb(home, nowMs);
  buildMiniMaxDb(home, nowMs);
  buildKimiFixture(home);
  buildAntigravityDb(home, nowMs);
  buildGeminiCliFixture(home);
  buildClineFixture(home);
  buildRooCodeFixture(home);
  buildQwenCodeFixture(home);
}

// ———————————————————————— gemini-cli ————————————————————————

export interface GeminiCliFixtureInfo {
  file: string;
  sessionId: string;
}

export function buildGeminiCliFixture(home: string): GeminiCliFixtureInfo {
  const file = path.join(
    home,
    '.gemini',
    'tmp',
    'canary-project-hash',
    'chats',
    'session-2026-01-15T10-00-00-canary.jsonl',
  );
  writeJsonl(file, [
    {
      sessionId: CANARY.session,
      projectHash: 'canary-project-hash',
      startTime: '2026-01-15T10:00:00.000Z',
      lastUpdated: '2026-01-15T10:00:09.000Z',
      kind: 'main',
    },
    {
      id: 'gemini-user-1',
      timestamp: '2026-01-15T10:00:01.000Z',
      type: 'user',
      content: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.winPath} ${CANARY.cookie}`,
    },
    {
      id: 'gemini_msg_1',
      timestamp: '2026-01-15T10:00:05.000Z',
      type: 'gemini',
      content: CANARY.response,
      model: 'gemini-2.5-pro',
      tokens: { input: 1200, output: 150, cached: 300, thoughts: 40, total: 1390 },
    },
    { $set: { summary: CANARY.response } },
    {
      id: 'gemini_msg_2',
      timestamp: '2026-01-15T10:00:09.000Z',
      type: 'gemini',
      content: CANARY.response,
      model: 'gemini-2.5-pro',
      tokens: { input: 500, output: 100, cached: 0, thoughts: 0, total: 600 },
    },
    { $patch: { id: 'gemini_msg_2', content: CANARY.response } },
  ]);
  return { file, sessionId: CANARY.session };
}

// ———————————————————————— cline ————————————————————————

export interface ClineFixtureInfo {
  tasksDir: string;
  firstTaskDir: string;
  secondTaskDir: string;
  firstTs: number;
  secondTs: number;
}

export function buildClineFixture(home: string): ClineFixtureInfo {
  const tasksDir = path.join(home, 'AppData', 'Roaming', 'Code', 'User', 'globalStorage', 'saoudrizwan.claude-dev', 'tasks');
  const firstTaskDir = path.join(tasksDir, 'canary-cline-task-1');
  const secondTaskDir = path.join(tasksDir, 'canary-task-2');
  const firstTs = Date.UTC(2026, 0, 15, 10, 0, 5);
  const secondTs = Date.UTC(2026, 0, 15, 10, 1, 0);
  writeText(path.join(firstTaskDir, 'ui_messages.json'), JSON.stringify([
    { ts: firstTs - 1000, type: 'say', say: 'text', text: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.winPath}` },
    {
      ts: firstTs,
      type: 'say',
      say: 'api_req_started',
      text: JSON.stringify({
        request: `${CANARY.prompt} ${CANARY.winPath} ${CANARY.cookie} ${CANARY.oauth}`,
        tokensIn: 1000,
        tokensOut: 200,
        cacheReads: 300,
        cacheWrites: 50,
        cost: 0.0123,
      }),
    },
    { ts: firstTs + 1000, type: 'say', say: 'completion_result', text: CANARY.response },
  ]));
  writeText(
    path.join(firstTaskDir, 'task_metadata.json'),
    JSON.stringify({
      files_in_context: [{ path: CANARY.winPath, content: CANARY.response }],
      model_usage: [
        { ts: firstTs, model_id: 'anthropic/claude-sonnet-4.5', model_provider_id: 'openrouter', mode: 'act' },
      ],
      environment_history: [{ os_name: 'windows', path: CANARY.winPath }],
    }),
  );
  writeText(path.join(secondTaskDir, 'ui_messages.json'), JSON.stringify([
    {
      ts: secondTs,
      type: 'say',
      say: 'api_req_started',
      text: JSON.stringify({ tokensIn: 100, tokensOut: 20, cacheReads: 10, cacheWrites: 5, cost: 0 }),
    },
  ]));
  return { tasksDir, firstTaskDir, secondTaskDir, firstTs, secondTs };
}

// ———————————————————————— roo-code ————————————————————————

export interface RooCodeFixtureInfo {
  tasksDir: string;
  taskDir: string;
  ts: number;
}

export function buildRooCodeFixture(home: string): RooCodeFixtureInfo {
  const tasksDir = path.join(home, 'AppData', 'Roaming', 'Code', 'User', 'globalStorage', 'rooveterinaryinc.roo-cline', 'tasks');
  const taskDir = path.join(tasksDir, 'canary-roo-task-1');
  const ts = Date.UTC(2026, 0, 15, 10, 2, 0);
  writeText(path.join(taskDir, 'ui_messages.json'), JSON.stringify([
    { ts: ts - 2000, type: 'say', say: 'api_req_started', text: JSON.stringify({ apiProtocol: 'anthropic' }) },
    {
      ts,
      type: 'say',
      say: 'api_req_started',
      text: JSON.stringify({
        request: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.email}`,
        tokensIn: 500,
        tokensOut: 120,
        cacheReads: 100,
        cacheWrites: 50,
        cost: 0.02,
        cancelReason: 'streaming_failed',
        streamingFailedMessage: `${CANARY.bearer} ${CANARY.cookie}`,
      }),
    },
  ]));
  writeText(
    path.join(taskDir, 'history_item.json'),
    JSON.stringify({
      id: 'canary-roo-task-1',
      number: 1,
      ts,
      task: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.winPath}`,
      tokensIn: 500,
      tokensOut: 120,
      cacheWrites: 50,
      cacheReads: 100,
      totalCost: 0.02,
      workspace: CANARY.winProject,
    }),
  );
  // api_conversation_history.json is never scanned or read by the adapter.
  writeText(path.join(taskDir, 'api_conversation_history.json'), JSON.stringify([
    { role: 'user', content: [{ type: 'text', text: `${CANARY.prompt} ${CANARY.apiKey}` }] },
    { role: 'assistant', content: [{ type: 'text', text: CANARY.response }] },
  ]));
  return { tasksDir, taskDir, ts };
}

// ———————————————————————— qwen-code ————————————————————————

export interface QwenCodeFixtureInfo {
  file: string;
  sessionId: string;
}

export function buildQwenCodeFixture(home: string): QwenCodeFixtureInfo {
  const file = path.join(home, '.qwen', 'projects', '-home-canary-secret', 'chats', `${CANARY.session}.jsonl`);
  writeJsonl(file, [
    {
      uuid: 'qwen-user-1',
      parentUuid: null,
      sessionId: CANARY.session,
      timestamp: '2026-01-15T10:00:00.000Z',
      type: 'user',
      cwd: CANARY.winProject,
      version: '0.9.0',
      message: { role: 'user', parts: [{ text: `${CANARY.prompt} ${CANARY.apiKey} ${CANARY.winPath}` }] },
      executionContext: { modelId: 'qwen3-coder-plus', authType: 'qwen-oauth', approvalMode: 'default' },
    },
    {
      uuid: 'qwen_msg_1',
      parentUuid: 'qwen-user-1',
      sessionId: CANARY.session,
      timestamp: '2026-01-15T10:00:05.000Z',
      type: 'assistant',
      model: 'qwen3-coder-plus',
      message: { role: 'model', parts: [{ text: CANARY.response }] },
      usageMetadata: {
        promptTokenCount: 1000,
        candidatesTokenCount: 200,
        thoughtsTokenCount: 50,
        cachedContentTokenCount: 100,
        totalTokenCount: 1200,
      },
    },
    {
      uuid: 'qwen_msg_2',
      parentUuid: 'qwen_msg_1',
      sessionId: CANARY.session,
      timestamp: '2026-01-15T10:00:09.000Z',
      type: 'assistant',
      model: 'qwen3-coder-plus',
      message: { role: 'model', parts: [{ text: CANARY.response }] },
      usageMetadata: {
        promptTokenCount: 400,
        candidatesTokenCount: 80,
        thoughtsTokenCount: 20,
        cachedContentTokenCount: 0,
        totalTokenCount: 480,
      },
    },
  ]);
  return { file, sessionId: CANARY.session };
}
