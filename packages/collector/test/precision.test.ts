import { afterEach, describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import { statSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { computeEventId } from '@token-pulse/shared';
import { cleanupTempDirs, makeTestContext, outboxPayloads } from './helpers.js';
import * as fx from './fixtures.js';

afterEach(() => cleanupTempDirs());

describe('collector precision regressions', () => {
  it('rescans sqlite changes that only exist in the -wal file', async () => {
    const ctx = makeTestContext({ platform: 'linux', now: Date.now() + 60_000 });
    const now = ctx.clock.now;
    const info = fx.buildOpenCodeDb(ctx.home, now - 60_000);
    const writer = new DatabaseSync(info.file);
    try {
      writer.exec('PRAGMA journal_mode = WAL');
      writer.exec('PRAGMA wal_autocheckpoint = 0');
      const engine = ctx.engine();
      try {
        const r1 = await engine.scanOnce({ harnessId: 'opencode' });
        expect(r1.totals.enqueued).toBe(1);
        const mainBefore = statSync(info.file);
        writer
          .prepare('INSERT INTO message (id, session_id, time_created, time_updated, data) VALUES (?, ?, ?, ?, ?)')
          .run(
            'msg_wal_only',
            'ses_opencode_1',
            now - 2000,
            now - 2000,
            JSON.stringify({ role: 'assistant', providerID: 'deepseek', modelID: 'deepseek-chat', tokens: { input: 40, output: 4, reasoning: 0, cache: { read: 0, write: 0 } } }),
          );
        const mainAfter = statSync(info.file);
        // The row lives only in the WAL: the main DB stamp did not change.
        expect(mainAfter.size).toBe(mainBefore.size);
        expect(mainAfter.mtimeMs).toBe(mainBefore.mtimeMs);
        expect(statSync(info.file + '-wal').size).toBeGreaterThan(0);

        ctx.clock.now += 5000;
        const r2 = await engine.scanOnce({ harnessId: 'opencode' });
        expect(r2.totals.files_skipped).toBe(0);
        expect(r2.totals.enqueued).toBe(1);
        // Once the WAL stamp is recorded, an unchanged WAL is skipped.
        const r3 = await engine.scanOnce({ harnessId: 'opencode' });
        expect(r3.totals.files_skipped).toBe(1);
        expect(r3.totals.enqueued).toBe(0);
        const events = outboxPayloads(ctx.paths.statePath);
        const e = events.find((ev) => ev.event_id === computeEventId(ctx.config.device_id, 'opencode', 'msg_wal_only'));
        expect(e).toBeDefined();
        expect(e!.input_tokens).toBe(40);
        expect(e!.output_tokens).toBe(4);
        expect(e!.total_tokens).toBe(44);
      } finally {
        engine.close();
      }
    } finally {
      writer.close();
    }
  });

  it('derives local_date from the event-time offset (DST) rather than the scan-time offset', () => {
    const pipelineUrl = new URL('../dist/pipeline.js', import.meta.url).href;
    const sharedUrl = new URL('../../shared/dist/index.js', import.meta.url).href;
    const script = [
      `import { buildEventFromRaw, offsetMinutesAt } from ${JSON.stringify(pipelineUrl)};`,
      `import { DEFAULT_CATALOG } from ${JSON.stringify(sharedUrl)};`,
      "const ts = '2023-07-01T07:30:00.000Z';",
      "const raw = { source_key: 'k', timestamp_utc: ts, model_raw: 'gpt-5-codex', input_tokens: 10, output_tokens: 5, cache_read_tokens: 0, cache_write_tokens: 0, reasoning_tokens: 0, is_unclassified_breakdown: false };",
      "const opts = { salt: 's', deviceId: 'a'.repeat(64), deviceName: 'n', harnessId: 'claude-code', catalog: DEFAULT_CATALOG, vendor: { provider_vendor: 'openai', provider_type: 'official' }, localOffsetMinutes: -480, platform: 'linux' };",
      'const event = buildEventFromRaw(raw, opts);',
      "const kept = buildEventFromRaw({ ...raw, source_key: 'k2', local_date: '2023-06-30' }, opts);",
      "console.log(JSON.stringify({ offset: offsetMinutesAt(ts, -480), localDate: event.local_date, kept: kept.local_date, fallback: offsetMinutesAt('not-a-date', 123) }));",
    ].join('\n');
    const out = execFileSync(process.execPath, ['--input-type=module', '-e', script], {
      env: { ...process.env, TZ: 'America/Los_Angeles' },
      encoding: 'utf8',
    });
    expect(JSON.parse(out)).toEqual({ offset: -420, localDate: '2023-07-01', kept: '2023-06-30', fallback: 123 });
  });
});
