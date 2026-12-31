import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { buildUsageEvent, DEFAULT_CATALOG } from '../packages/shared/dist/index.js';

const port = 18987;
const base = `http://127.0.0.1:${port}`;
const adminKey = 'e2e-admin-' + Math.random().toString(36).slice(2);
const dataDir = mkdtempSync(path.join(tmpdir(), 'tp-repair-e2e-'));
const baseEnv = { PATH: process.env.PATH ?? '', SystemRoot: process.env.SystemRoot ?? '', TEMP: process.env.TEMP ?? '', TMP: process.env.TMP ?? '' };
const serverEnv = { ...baseEnv, PORT: String(port), HOST: '127.0.0.1', DATABASE_PATH: path.join(dataDir, 'e2e.sqlite'), TOKEN_PULSE_ADMIN_KEY: adminKey };
const repairEnv = { ...baseEnv, TOKEN_PULSE_ADMIN_KEY: adminKey };
const child = spawn(process.execPath, ['packages/server/dist/index.js'], { cwd: process.cwd(), env: serverEnv, stdio: ['ignore', 'pipe', 'pipe'] });
let logs = ''; child.stdout.on('data', d => logs += d); child.stderr.on('data', d => logs += d);
async function waitHealth() { for (let i = 0; i < 60; i++) { try { const r = await fetch(base + '/health'); if (r.ok) return; } catch {} await new Promise(r => setTimeout(r, 250)); } throw new Error('server not healthy: ' + logs); }
const adminHeaders = { 'X-Admin-Key': adminKey, 'Content-Type': 'application/json' };
let failed = false;
try {
  await waitHealth();
  const deviceId = 'c'.repeat(64);
  const event = buildUsageEvent({ deviceId, deviceName: 'E2E Device', harnessId: 'deepseek-harness', timestamp: '2026-12-31T02:00:00.000Z', localDate: '2026-12-30', utcOffsetMinutes: -480, sessionHash: 'a'.repeat(64), projectHash: 'b'.repeat(64), rawModel: 'deepseek-v4.1-flash', sourceKey: 'e2e-1', tokens: { input: 1000000, output: 0, cacheRead: 0, cacheWrite: 0 }, vendor: { provider_vendor: 'deepseek', provider_type: 'official' }, endpointUrl: 'https://api.deepseek.com' });
  const ingestRes = await fetch(base + '/api/v1/ingest/batch', { method: 'POST', headers: adminHeaders, body: JSON.stringify({ schema_version: 1, events: [event] }) });
  if (!ingestRes.ok) throw new Error('ingest failed ' + ingestRes.status + ' ' + await ingestRes.text());
  console.log('ingest', JSON.stringify(await ingestRes.json()));
  const rangeQuery = '?range=custom&from=2026-12-30&to=2026-12-30';
  const summaryBefore = await (await fetch(base + '/api/v1/summary' + rangeQuery, { headers: { 'X-Admin-Key': adminKey } })).json();
  console.log('summary_before', JSON.stringify({ range: summaryBefore.range, totals: summaryBefore.totals }));
  if (summaryBefore.totals.event_count !== 1 || Math.abs(summaryBefore.totals.estimated_cost_usd - 0.3) > 1e-9) throw new Error('peak-priced event missing before repair');
  const catRes = await fetch(base + '/api/v1/config/catalog', { headers: { 'X-Admin-Key': adminKey } });
  const etag = catRes.headers.get('etag');
  const current = await catRes.json();
  const stalePricing = { ...current.pricing }; delete stalePricing['gpt-6.3-astra'];
  const putRes = await fetch(base + '/api/v1/config/catalog', { method: 'PUT', headers: { ...adminHeaders, 'If-Match': etag }, body: JSON.stringify({ normalization: current.normalization, pricing: stalePricing }) });
  if (!putRes.ok) throw new Error('stale catalog PUT failed ' + putRes.status + ' ' + await putRes.text());
  const run = spawnSync(process.execPath, ['packages/server/dist/repair.js', '--base-url', base, '--device', deviceId], { env: repairEnv, encoding: 'utf8' });
  console.log('repair_stdout', run.stdout.trim());
  console.log('repair_stderr', (run.stderr || '').trim());
  if (run.status !== 0) throw new Error('repair exited ' + run.status);
  const out = JSON.parse(run.stdout);
  if (!out.ok || !out.catalog.updated || out.catalog.previous_version !== 2 || out.catalog.version !== 3) throw new Error('unexpected catalog result');
  if (out.devices.length !== 1 || out.devices[0].deleted_events !== 1) throw new Error('unexpected deleted events');
  const summaryAfter = await (await fetch(base + '/api/v1/summary' + rangeQuery, { headers: { 'X-Admin-Key': adminKey } })).json();
  console.log('summary_after', JSON.stringify(summaryAfter.totals));
  if (summaryAfter.totals.event_count !== 0) throw new Error('events not cleared');
  const catAfter = await (await fetch(base + '/api/v1/config/catalog', { headers: { 'X-Admin-Key': adminKey } })).json();
  if (JSON.stringify(catAfter.pricing['gpt-6.3-astra']) !== JSON.stringify(DEFAULT_CATALOG.pricing['gpt-6.3-astra'])) throw new Error('catalog not restored');
  const keep = spawnSync(process.execPath, ['packages/server/dist/repair.js', '--base-url', base, '--keep-catalog', '--device', deviceId], { env: repairEnv, encoding: 'utf8' });
  if (keep.status !== 0) throw new Error('keep-catalog repair failed: ' + keep.stderr);
  const keepOut = JSON.parse(keep.stdout);
  console.log('keep_catalog', JSON.stringify(keepOut.catalog));
  if (keepOut.catalog.updated) throw new Error('--keep-catalog should not update catalog');
  console.log('E2E_REPAIR_OK');
} catch (err) { failed = true; console.error('E2E_REPAIR_FAILED', err?.stack ?? err); console.error(logs.slice(-2000)); } finally {
  child.kill();
  await new Promise(r => setTimeout(r, 300));
  try { rmSync(dataDir, { recursive: true, force: true }); } catch {}
  process.exitCode = failed ? 1 : 0;
}
