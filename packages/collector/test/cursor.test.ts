import { afterEach, describe, expect, it } from 'vitest';
import { appendFileSync, renameSync, statSync } from 'node:fs';
import path from 'node:path';
import { computeEventId } from '@token-pulse/shared';
import { cleanupTempDirs, makeTestContext, outboxPayloads, writeJsonl, writeText } from './helpers.js';

afterEach(() => cleanupTempDirs());

function claudeLine(id: string, ts: string, input: number, output: number): Record<string, unknown> {
  return {
    type: 'assistant',
    timestamp: ts,
    sessionId: 'session-cursor-1',
    cwd: '/home/canary-user/cursor-project',
    version: '1.0.0',
    message: { id, role: 'assistant', model: 'claude-sonnet-4-5-20250929', usage: { input_tokens: input, output_tokens: output } },
  };
}

function claudeFile(home: string): string {
  return path.join(home, '.claude', 'projects', 'proj-cursor', 'session-cursor.jsonl');
}

describe('incremental cursor', () => {
  it('appends only new lines, skips unchanged files and survives malformed lines', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    const file = claudeFile(ctx.home);
    writeJsonl(file, [claudeLine('msg_c1', '2026-01-15T10:00:00.000Z', 100, 10)]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.enqueued).toBe(1);
    expect(r1.totals.files_scanned).toBe(1);
    expect(r1.totals.files_skipped).toBe(0);
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.files_skipped).toBe(1);
    expect(r2.totals.files_scanned).toBe(0);
    expect(r2.totals.enqueued).toBe(0);
    appendFileSync(file, 'not json at all\n' + JSON.stringify(claudeLine('msg_c2', '2026-01-15T10:00:05.000Z', 200, 20)) + '\n');
    ctx.clock.now += 1000;
    const r3 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r3.totals.enqueued).toBe(1);
    expect(r3.totals.parse_errors).toBe(1);
    expect(r3.totals.files_scanned).toBe(1);
    ctx.clock.now += 1000;
    const r4 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r4.totals.files_skipped).toBe(1);
    const cursors = engine.state.listCursors('claude-code');
    expect(cursors).toHaveLength(1);
    expect(cursors[0]!.byte_offset).toBe(statSync(file).size);
    expect(cursors[0]!.line_offset).toBe(3);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events.map((e) => e.event_id).sort()).toEqual([
      computeEventId(ctx.config.device_id, 'claude-code', 'msg_c1'),
      computeEventId(ctx.config.device_id, 'claude-code', 'msg_c2'),
    ].sort());
  });

  it('does not consume a trailing line without newline until it is completed', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    const file = claudeFile(ctx.home);
    const line1 = JSON.stringify(claudeLine('msg_p1', '2026-01-15T10:00:00.000Z', 100, 10));
    const line2 = JSON.stringify(claudeLine('msg_p2', '2026-01-15T10:00:05.000Z', 200, 20));
    const line3 = JSON.stringify(claudeLine('msg_p3', '2026-01-15T10:00:10.000Z', 300, 30));
    writeText(file, line1 + '\n');
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.enqueued).toBe(1);
    appendFileSync(file, line2);
    ctx.clock.now += 1000;
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.enqueued).toBe(0);
    expect(r2.totals.records).toBe(0);
    const cursorAfterPartial = engine.state.listCursors('claude-code')[0]!;
    expect(cursorAfterPartial.byte_offset).toBe(Buffer.byteLength(line1 + '\n', 'utf8'));
    expect(cursorAfterPartial.line_offset).toBe(1);
    appendFileSync(file, '\n' + line3 + '\n');
    ctx.clock.now += 1000;
    const r3 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r3.totals.enqueued).toBe(2);
    const cursorFinal = engine.state.listCursors('claude-code')[0]!;
    expect(cursorFinal.byte_offset).toBe(statSync(file).size);
    expect(cursorFinal.line_offset).toBe(3);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(3);
    const ids = events.map((e) => e.event_id);
    for (const id of ['msg_p1', 'msg_p2', 'msg_p3']) {
      expect(ids).toContain(computeEventId(ctx.config.device_id, 'claude-code', id));
    }
  });

  it('rescans from zero on truncation and on rotation (inode change) without duplicating events', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    const file = claudeFile(ctx.home);
    writeJsonl(file, [claudeLine('msg_t1', '2026-01-15T10:00:00.000Z', 100, 10), claudeLine('msg_t2', '2026-01-15T10:00:05.000Z', 200, 20)]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.enqueued).toBe(2);
    const before = engine.state.listCursors('claude-code')[0]!;
    // Truncation: rewrite the same path with a much shorter file.
    writeJsonl(file, [claudeLine('msg_t3', '2026-01-15T10:01:00.000Z', 300, 30)]);
    ctx.clock.now += 1000;
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.enqueued).toBe(1);
    const afterTruncate = engine.state.listCursors('claude-code')[0]!;
    expect(afterTruncate.byte_offset).toBe(statSync(file).size);
    expect(afterTruncate.byte_offset).toBeLessThan(before.byte_offset);
    // Rotation: replace the file with a larger file at the same path (new inode).
    const temp = `${file}.new`;
    writeJsonl(temp, [claudeLine('msg_t4', '2026-01-15T10:02:00.000Z', 400, 40), claudeLine('msg_t5', '2026-01-15T10:02:05.000Z', 500, 50), claudeLine('msg_t6', '2026-01-15T10:02:10.000Z', 600, 60)]);
    renameSync(temp, file);
    ctx.clock.now += 1000;
    const r3 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r3.totals.enqueued).toBe(3);
    const afterRotate = engine.state.listCursors('claude-code')[0]!;
    expect(afterRotate.inode).not.toBe(afterTruncate.inode);
    expect(afterRotate.byte_offset).toBe(statSync(file).size);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(6);
    const ids = events.map((e) => e.event_id);
    for (const id of ['msg_t1', 'msg_t2', 'msg_t3', 'msg_t4', 'msg_t5', 'msg_t6']) {
      expect(ids).toContain(computeEventId(ctx.config.device_id, 'claude-code', id));
    }
    expect(new Set(ids).size).toBe(6);
  });

  it('re-parses hot files until they cool down, then skips unchanged files', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    const file = claudeFile(ctx.home);
    writeJsonl(file, [claudeLine('msg_h1', '2026-01-15T10:00:00.000Z', 100, 10)]);
    const mtime = statSync(file).mtimeMs;
    ctx.clock.now = mtime + 1000;
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.files_scanned).toBe(1);
    expect(r1.totals.enqueued).toBe(1);
    let cursor = engine.state.listCursors('claude-code')[0]!;
    expect(cursor.hot_on_last_scan).toBe(1);
    // Stamp is unchanged, but the previous scan marked the file hot → parse once more (dedupe by seen_sources).
    ctx.clock.now = mtime + 5000;
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.files_scanned).toBe(1);
    expect(r2.totals.files_skipped).toBe(0);
    expect(r2.totals.enqueued).toBe(0);
    expect(r2.totals.records).toBe(0);
    expect(r2.totals.duplicates).toBe(0);
    cursor = engine.state.listCursors('claude-code')[0]!;
    expect(cursor.hot_on_last_scan).toBe(0);
    ctx.clock.now = mtime + 10_000;
    const r3 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r3.totals.files_skipped).toBe(1);
    expect(r3.totals.files_scanned).toBe(0);
    engine.close();
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(1);
  });

  it('resets the offset when parser_version changes and dedupes by seen_sources', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    const file = claudeFile(ctx.home);
    writeJsonl(file, [claudeLine('msg_v1', '2026-01-15T10:00:00.000Z', 100, 10), claudeLine('msg_v2', '2026-01-15T10:00:05.000Z', 200, 20)]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.enqueued).toBe(2);
    const cursor = engine.state.listCursors('claude-code')[0]!;
    engine.state.putCursor({ ...cursor, parser_version: 0, hot_on_last_scan: 0 });
    ctx.clock.now += 1000;
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.files_scanned).toBe(1);
    expect(r2.totals.records).toBe(2);
    expect(r2.totals.duplicates).toBe(2);
    expect(r2.totals.enqueued).toBe(0);
    const after = engine.state.listCursors('claude-code')[0]!;
    expect(after.parser_version).toBe(1);
    expect(after.byte_offset).toBe(statSync(file).size);
    engine.close();
    expect(outboxPayloads(ctx.paths.statePath)).toHaveLength(2);
  });

  it('keeps state cursors keyed by hashed file key and never stores raw file paths', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    writeJsonl(claudeFile(ctx.home), [claudeLine('msg_k1', '2026-01-15T10:00:00.000Z', 10, 5)]);
    const engine = ctx.engine();
    await engine.scanOnce({ harnessId: 'claude-code' });
    const cursor = engine.state.listCursors('claude-code')[0]!;
    expect(cursor.file_key).toMatch(/^[0-9a-f]{64}$/);
    expect(cursor.file_key).not.toContain('session-cursor');
    expect(cursor.file_key).not.toContain(ctx.home);
    engine.close();
  });

  it('upgrades a queued or already-sent event when a later chunk has a larger snapshot for the same message', async () => {
    const ctx = makeTestContext({ platform: 'linux' });
    ctx.clock.now = Date.now() + 10_000;
    const file = claudeFile(ctx.home);
    writeJsonl(file, [claudeLine('msg_up', '2026-01-15T10:00:00.000Z', 100, 0)]);
    const engine = ctx.engine();
    const r1 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r1.totals.enqueued).toBe(1);
    // A streaming snapshot with more output arrives in a later chunk (same message id).
    appendFileSync(file, JSON.stringify(claudeLine('msg_up', '2026-01-15T10:00:05.000Z', 100, 120)) + '\n');
    ctx.clock.now += 1000;
    const r2 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r2.totals.enqueued).toBe(1);
    expect(r2.totals.duplicates).toBe(0);
    const eventId = computeEventId(ctx.config.device_id, 'claude-code', 'msg_up');
    // Simulate the first corrected snapshot having been sent already.
    engine.state.markSent([eventId], new Date(ctx.clock.now).toISOString());
    expect(engine.state.outboxCounts().pending).toBe(0);
    appendFileSync(file, JSON.stringify(claudeLine('msg_up', '2026-01-15T10:00:09.000Z', 100, 200)) + '\n');
    ctx.clock.now += 1000;
    const r3 = await engine.scanOnce({ harnessId: 'claude-code' });
    expect(r3.totals.enqueued).toBe(1);
    expect(engine.state.outboxCounts().pending).toBe(1);
    // Replaying every row (parser change) sees only equal or smaller snapshots → duplicates, no downgrade.
    const cursor = engine.state.listCursors('claude-code')[0]!;
    engine.state.putCursor({ ...cursor, parser_version: 0, hot_on_last_scan: 0 });
    ctx.clock.now += 1000;
    const r4 = await engine.scanOnce({ harnessId: 'claude-code' });
    // The adapter collapses the three rows in one chunk to the largest snapshot (300).
    expect(r4.totals.records).toBe(1);
    expect(r4.totals.duplicates).toBe(1);
    expect(r4.totals.enqueued).toBe(0);
    engine.close();
    const events = outboxPayloads(ctx.paths.statePath);
    expect(events).toHaveLength(1);
    expect(events[0]!.output_tokens).toBe(200);
    expect(events[0]!.total_tokens).toBe(300);
  });
});
