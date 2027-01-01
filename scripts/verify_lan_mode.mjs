import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

const root = process.cwd();
const home = mkdtempSync(path.join(tmpdir(), 'tp-lan-verify-'));
const port = 8799;
const cli = path.join(root, 'packages', 'collector', 'dist', 'cli.js');
const child = spawn(process.execPath, [cli, 'local', '--lan', '--port', String(port), '--no-web', '--no-cloud-sync', '--no-open'], {
  cwd: root, env: { ...process.env, TOKEN_PULSE_HOME: home }, stdio: ['ignore', 'pipe', 'pipe']
});
let logs = ''; child.stdout.on('data', d => logs += d); child.stderr.on('data', d => logs += d);
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function waitReady() {
  for (let i = 0; i < 80; i++) {
    try { const r = await fetch(`http://127.0.0.1:${port}/api/v1/local/pair`); if (r.ok) return await r.json(); } catch {}
    await sleep(250);
  }
  throw new Error('local server did not start: ' + logs.slice(-1000));
}
try {
  const pair = await waitReady();
  const lanUrls = pair.lan_urls || [];
  const result = { home, lan_enabled: pair.lan_enabled, lan_urls: lanUrls, checks: {} };
  if (!pair.lan_enabled || lanUrls.length === 0) throw new Error('LAN mode not enabled: ' + JSON.stringify(pair));
  const lanBase = lanUrls[0].replace(/\/api\/v1$/, '');
  const devices = await fetch(`${lanBase}/api/v1/devices`, { headers: { Authorization: `Bearer ${pair.read_token}` } });
  result.checks.lan_devices_status = devices.status;
  const devBody = await devices.json();
  result.checks.lan_devices_has_devices = Array.isArray(devBody.devices);
  const lanPair = await fetch(`${lanBase}/api/v1/local/pair`);
  result.checks.lan_pair_status = lanPair.status;
  const lanToggle = await fetch(`${lanBase}/api/v1/local/lan`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: false }) });
  result.checks.lan_toggle_status = lanToggle.status;
  const off = await fetch(`http://127.0.0.1:${port}/api/v1/local/lan`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: false }) });
  result.checks.loopback_toggle_off_status = off.status;
  const pairOff = await (await fetch(`http://127.0.0.1:${port}/api/v1/local/pair`)).json();
  result.checks.after_off = { lan_enabled: pairOff.lan_enabled, lan_urls: pairOff.lan_urls };
  const persisted = JSON.parse(readFileSync(path.join(home, 'local', 'local.json'), 'utf8'));
  result.checks.persisted_lan_enabled = persisted.lan_enabled;
  let lanAfterOff = 'reachable';
  try { await fetch(`${lanBase}/api/v1/devices`, { signal: AbortSignal.timeout(1500) }); } catch { lanAfterOff = 'unreachable'; }
  result.checks.lan_after_off = lanAfterOff;
  result.pass = result.checks.lan_devices_status === 200 && result.checks.lan_devices_has_devices === true && result.checks.lan_pair_status === 403 && result.checks.lan_toggle_status === 403 && result.checks.loopback_toggle_off_status === 200 && result.checks.after_off.lan_enabled === false && result.checks.after_off.lan_urls.length === 0 && result.checks.persisted_lan_enabled === false && result.checks.lan_after_off === 'unreachable';
  console.log(JSON.stringify(result, null, 2));
  process.exitCode = result.pass ? 0 : 1;
} finally {
  child.kill();
  await sleep(400);
  try { rmSync(home, { recursive: true, force: true }); } catch {}
}
