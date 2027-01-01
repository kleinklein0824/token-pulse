#!/usr/bin/env node
// Verify that the local TokenPulse dashboard and the cloud dashboard report the same
// usage for today/7d/30d at the phone's timezone offset (-480). Read-only: it never
// prints tokens or writes any data.
import { readFileSync, existsSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TZ = Number(process.env.TZ_OFFSET_MINUTES ?? -480);
const RANGES = ['today', '7d', '30d'];

function readJson(file) {
  return JSON.parse(readFileSync(file, 'utf8'));
}

function readCloudReadToken() {
  if (process.env.CLOUD_READ_TOKEN) return process.env.CLOUD_READ_TOKEN.trim();
  const candidates = [
    path.join(ROOT, 'local-secrets', 'TOKENS.md'),
    path.join(os.homedir(), '.token-pulse', 'cloud-read-token.txt'),
  ];
  for (const file of candidates) {
    if (!existsSync(file)) continue;
    const text = readFileSync(file, 'utf8');
    const m = text.match(/\| Read Token[^|]*\|\s*`([^`]+)`/);
    if (m) return m[1].trim();
  }
  return null;
}

function resolveTargets() {
  const home = process.env.TOKEN_PULSE_HOME || path.join(os.homedir(), '.token-pulse');
  const localPath = path.join(home, 'local', 'local.json');
  const cloudPath = path.join(home, 'config.json');
  if (!existsSync(localPath)) throw new Error(`local mode config not found: ${localPath}`);
  const localCfg = readJson(localPath);
  const cloudCfg = existsSync(cloudPath) ? readJson(cloudPath) : {};
  const cloudUrl = (process.env.CLOUD_URL || cloudCfg.server_url || '').replace(/\/+$/, '');
  // Read endpoints reject device tokens; prefer an explicitly configured read token.
  const cloudToken = (process.env.CLOUD_READ_TOKEN || readCloudReadToken() || cloudCfg.read_token || process.env.CLOUD_TOKEN || cloudCfg.device_token || '').trim();
  if (!localCfg.server_url || !localCfg.read_token) throw new Error('local.json is missing server_url/read_token');
  if (!cloudUrl || !cloudToken) throw new Error('cloud target not configured (set CLOUD_URL + CLOUD_TOKEN or ~/.token-pulse/config.json)');
  return {
    local: { label: 'local', url: localCfg.server_url.replace(/\/+$/, ''), token: localCfg.read_token },
    cloud: { label: 'cloud', url: cloudUrl, token: cloudToken },
  };
}

async function getJson(target, pathname) {
  const res = await fetch(target.url + pathname, {
    headers: { Authorization: 'Bearer ' + target.token, Accept: 'application/json', 'Cache-Control': 'no-cache' },
  });
  const text = await res.text();
  let body = null;
  try { body = text ? JSON.parse(text) : null; } catch { body = text.slice(0, 300); }
  return { status: res.status, body, cacheControl: res.headers.get('cache-control') };
}

function pickTotals(agg) {
  return { event_count: Number(agg?.event_count ?? 0), total_tokens: Number(agg?.total_tokens ?? 0) };
}

function harnessMap(overview) {
  const map = new Map();
  for (const item of overview?.harnesses ?? []) {
    map.set(item.harness_id, { event_count: Number(item.event_count ?? 0), total_tokens: Number(item.total_tokens ?? 0) });
  }
  return map;
}

function fmt(n) { return Number(n).toLocaleString('en-US'); }

const targets = resolveTargets();
let failed = false;
for (const range of RANGES) {
  const qs = `?range=${range}&tz_offset_minutes=${TZ}`;
  const [localSummary, cloudSummary, localHarnesses, cloudHarnesses] = await Promise.all([
    getJson(targets.local, '/api/v1/summary' + qs),
    getJson(targets.cloud, '/api/v1/summary' + qs),
    getJson(targets.local, '/api/v1/matrix/harness-overview' + qs),
    getJson(targets.cloud, '/api/v1/matrix/harness-overview' + qs),
  ]);
  for (const [name, res] of [['local summary', localSummary], ['cloud summary', cloudSummary], ['local harnesses', localHarnesses], ['cloud harnesses', cloudHarnesses]]) {
    if (res.status !== 200) {
      console.error(`FAIL ${range}: ${name} returned HTTP ${res.status}: ${JSON.stringify(res.body).slice(0, 300)}`);
      failed = true;
    }
  }
  if (localSummary.status !== 200 || cloudSummary.status !== 200 || localHarnesses.status !== 200 || cloudHarnesses.status !== 200) continue;
  const localTotals = pickTotals(localSummary.body?.totals);
  const cloudTotals = pickTotals(cloudSummary.body?.totals);
  const totalsEqual = localTotals.event_count === cloudTotals.event_count && localTotals.total_tokens === cloudTotals.total_tokens;
  if (!totalsEqual) failed = true;
  console.log(`${range} (tz ${TZ}): ${totalsEqual ? 'MATCH' : 'MISMATCH'}`);
  console.log(`  local  ${fmt(localTotals.event_count)} events / ${fmt(localTotals.total_tokens)} tokens`);
  console.log(`  cloud  ${fmt(cloudTotals.event_count)} events / ${fmt(cloudTotals.total_tokens)} tokens`);
  if (!totalsEqual) {
    console.log(`  diff   ${fmt(cloudTotals.event_count - localTotals.event_count)} events / ${fmt(cloudTotals.total_tokens - localTotals.total_tokens)} tokens`);
  }
  if (!/no-store/i.test(localSummary.cacheControl || '') || !/no-store/i.test(cloudSummary.cacheControl || '')) {
    console.log(`  cache-control: local=${localSummary.cacheControl} cloud=${cloudSummary.cacheControl} (new server should send no-store)`);
  }
  const lh = harnessMap(localHarnesses.body);
  const ch = harnessMap(cloudHarnesses.body);
  const ids = [...new Set([...lh.keys(), ...ch.keys()])].sort();
  let harnessDiff = false;
  for (const id of ids) {
    const a = lh.get(id) ?? { event_count: 0, total_tokens: 0 };
    const b = ch.get(id) ?? { event_count: 0, total_tokens: 0 };
    if (a.event_count !== b.event_count || a.total_tokens !== b.total_tokens) {
      harnessDiff = true;
      failed = true;
      console.log(`  harness ${id}: local ${fmt(a.event_count)}/${fmt(a.total_tokens)} vs cloud ${fmt(b.event_count)}/${fmt(b.total_tokens)}`);
    }
  }
  if (!harnessDiff) console.log(`  harness breakdown: MATCH (${ids.length} harnesses)`);
}

if (failed) {
  console.error('Sync parity check FAILED: cloud and local dashboards still differ.');
  process.exit(1);
}
console.log('Sync parity check PASSED: local and cloud match for today/7d/30d and every harness.');
