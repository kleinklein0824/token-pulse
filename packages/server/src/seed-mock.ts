import { gzipSync } from 'node:zlib';
import { DEFAULT_CATALOG, buildUsageEvent, normalizeModel, sha256Hex } from '@token-pulse/shared';
import type { CatalogConfig, CreateTokenResponse, DeviceHeartbeatResponse, IngestBatchResponse, UsageEvent } from '@token-pulse/shared';

interface SeedOptions {
  server: string;
  adminKey: string;
  days: number;
  seed: number;
  readToken: string | null;
}

const USAGE = [
  'Usage: pnpm --filter @token-pulse/server seed-mock -- [options]',
  '',
  'Seeds a running TokenPulse server with simulated usage:',
  '  4 harnesses x 3 canonical models x 4 vendors x N days (default 30).',
  '',
  'Options:',
  '  --server <url>       Server base URL (default: TOKEN_PULSE_SERVER or http://127.0.0.1:8787)',
  '  --admin-key <key>    Master admin key (default: TOKEN_PULSE_ADMIN_KEY)',
  '  --days <n>           Number of days to simulate (default: 30, max: 366)',
  '  --seed <n>           PRNG seed for reproducible values (default: 42)',
  '  --read-token <tok>   Reuse an existing read token instead of creating a new one',
  '  --help               Show this help',
].join('\n');

function parseArgs(argv: string[]): SeedOptions {
  const values = new Map<string, string>();
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i] as string;
    // Tolerate a bare `--` separator forwarded by package managers/scripts.
    if (arg === '--') continue;
    if (arg === '--help' || arg === '-h') {
      console.log(USAGE);
      process.exit(0);
    }
    if (!arg.startsWith('--')) throw new Error('Unexpected argument: ' + arg);
    const eq = arg.indexOf('=');
    if (eq >= 0) {
      values.set(arg.slice(2, eq), arg.slice(eq + 1));
    } else {
      const next = argv[i + 1];
      if (next === undefined) throw new Error('Missing value for ' + arg);
      values.set(arg.slice(2), next);
      i += 1;
    }
  }
  const server = (values.get('server') ?? process.env.TOKEN_PULSE_SERVER ?? 'http://127.0.0.1:8787').replace(/\/+$/, '');
  const adminKey = values.get('admin-key') ?? process.env.TOKEN_PULSE_ADMIN_KEY ?? '';
  if (!adminKey) throw new Error('--admin-key (or TOKEN_PULSE_ADMIN_KEY) is required');
  const days = Number(values.get('days') ?? '30');
  if (!Number.isInteger(days) || days < 1 || days > 366) throw new Error('--days must be an integer between 1 and 366');
  const seed = Number(values.get('seed') ?? '42');
  if (!Number.isInteger(seed)) throw new Error('--seed must be an integer');
  return { server, adminKey, days, seed, readToken: values.get('read-token') ?? null };
}

function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function pad2(n: number): string {
  return n < 10 ? '0' + String(n) : String(n);
}

function addDaysUtc(dateStr: string, delta: number): string {
  const d = new Date(dateStr + 'T00:00:00.000Z');
  d.setUTCDate(d.getUTCDate() + delta);
  return d.toISOString().slice(0, 10);
}

async function requestJson<T>(url: string, init: RequestInit = {}): Promise<T> {
  const res = await fetch(url, { ...init, signal: AbortSignal.timeout(30_000) });
  const text = await res.text();
  if (!res.ok) {
    throw new Error('HTTP ' + String(res.status) + ' ' + init.method + ' ' + url + ': ' + text.slice(0, 600));
  }
  return JSON.parse(text) as T;
}

interface HarnessSpec {
  id: string;
  version: string;
  factor: number;
  cache: number;
  reasoning: number;
}

const HARNESSES: HarnessSpec[] = [
  { id: 'claude-code', version: '2.1.0-seed', factor: 1.0, cache: 0.72, reasoning: 0.06 },
  { id: 'codex', version: '0.42.0-seed', factor: 0.78, cache: 0.56, reasoning: 0.28 },
  { id: 'deepseek-harness', version: '0.1.0-seed', factor: 0.56, cache: 0.66, reasoning: 0.22 },
  { id: 'opencode', version: '1.2.0-seed', factor: 0.36, cache: 0.32, reasoning: 0.12 },
];

const VENDORS: Array<{ vendor: string; type: 'official' | 'aggregator' | 'cloud_platform' | 'relay'; factor: number }> = [
  { vendor: 'anthropic', type: 'official', factor: 1.0 },
  { vendor: 'openrouter', type: 'aggregator', factor: 0.9 },
  { vendor: 'bedrock', type: 'cloud_platform', factor: 0.82 },
  { vendor: 'relay-custom', type: 'relay', factor: 0.7 },
];

const MODELS: Array<{ canonical: string; factor: number; raws: Record<string, string> }> = [
  {
    canonical: 'claude-sonnet-4',
    factor: 1.0,
    raws: {
      anthropic: 'claude-sonnet-4-20250514',
      openrouter: 'anthropic/claude-sonnet-4',
      bedrock: 'us.anthropic.claude-sonnet-4-v1:0',
      'relay-custom': 'relay-custom/claude-sonnet-4',
    },
  },
  {
    canonical: 'gpt-5',
    factor: 0.85,
    raws: {
      anthropic: 'openai/gpt-5',
      openrouter: 'openai/gpt-5',
      bedrock: 'us.openai.gpt-5-v1:0',
      'relay-custom': 'azure/gpt-5',
    },
  },
  {
    canonical: 'deepseek-chat',
    factor: 1.15,
    raws: {
      anthropic: 'deepseek/deepseek-chat',
      openrouter: 'openrouter/deepseek/deepseek-chat',
      bedrock: 'deepseek-chat',
      'relay-custom': 'deepseek-chat-2025-01-20',
    },
  },
];

async function main(): Promise<void> {
  const opts = parseArgs(process.argv.slice(2));
  const adminHeaders = { 'X-Admin-Key': opts.adminKey, 'Content-Type': 'application/json' };
  console.log('TokenPulse seed-mock -> ' + opts.server);

  const health = await requestJson<{ ok: boolean; name: string; version: string }>(opts.server + '/health');
  if (!health.ok) throw new Error('Server health check failed');
  console.log('health: ok (' + health.name + ' ' + health.version + ')');

  const catalog = await requestJson<CatalogConfig>(opts.server + '/api/v1/config/catalog', { headers: adminHeaders });
  console.log('catalog: version ' + String(catalog.version) + ', ' + String(Object.keys(catalog.pricing).length) + ' priced models');

  // Sanity check: all raw model variants must normalize to the intended canonical model.
  for (const model of MODELS) {
    for (const vendor of VENDORS) {
      const raw = model.raws[vendor.vendor] as string;
      const normalized = normalizeModel(raw, catalog.normalization);
      if (normalized.canonical_model !== model.canonical) {
        throw new Error('Raw model ' + raw + ' normalized to ' + normalized.canonical_model + ', expected ' + model.canonical);
      }
    }
  }

  interface SeedDevice {
    name: string;
    platform: string;
    deviceId: string;
    token: string;
  }

  const devices: SeedDevice[] = [];
  for (const spec of [
    { name: 'Workstation-Win', platform: 'win32', label: 'seed-workstation-win' },
    { name: 'MacBook-Pro', platform: 'darwin', label: 'seed-macbook-pro' },
  ]) {
    const created = await requestJson<CreateTokenResponse>(opts.server + '/api/v1/admin/tokens', {
      method: 'POST',
      headers: adminHeaders,
      body: JSON.stringify({ kind: 'device', label: spec.label, device_name: spec.name }),
    });
    // Device tokens are bound on first use (heartbeat or ingest with X-Device-Id).
    // Derive a stable 64-hex seed device id so every seeded event is deterministic.
    const deviceId = created.token_info.device_id ?? sha256Hex('token-pulse-seed-device:' + spec.name);
    devices.push({ name: spec.name, platform: spec.platform, deviceId, token: created.token });
  }

  let readToken = opts.readToken;
  if (!readToken) {
    const created = await requestJson<CreateTokenResponse>(opts.server + '/api/v1/admin/tokens', {
      method: 'POST',
      headers: adminHeaders,
      body: JSON.stringify({ kind: 'read', label: 'seed-ios-read' }),
    });
    readToken = created.token;
  }

  const now = new Date();
  const today = now.toISOString().slice(0, 10);
  const startDate = addDaysUtc(today, -(opts.days - 1));
  const rng = mulberry32(opts.seed);

  // Register heartbeats with all four harnesses enabled on both devices.
  for (const device of devices) {
    const hb = await requestJson<DeviceHeartbeatResponse>(opts.server + '/api/v1/devices/heartbeat', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + device.token,
        'X-Device-Id': device.deviceId,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        harnesses: HARNESSES.map((h) => h.id),
        collector_version: '0.1.0-seed',
        platform: device.platform,
      }),
    });
    if (!hb.ok) throw new Error('Heartbeat failed for ' + device.name);
  }

  const eventsByDevice = new Map<string, UsageEvent[]>();
  for (const device of devices) eventsByDevice.set(device.deviceId, []);
  let unclassifiedCount = 0;
  let comboIndex = 0;

  for (let dayIdx = 0; dayIdx < opts.days; dayIdx += 1) {
    const date = addDaysUtc(today, -dayIdx);
    for (const harness of HARNESSES) {
      for (const model of MODELS) {
        for (const vendor of VENDORS) {
          comboIndex += 1;
          const baseInput = Math.round((900 + rng() * 5200) * harness.factor * vendor.factor * model.factor);
          const cacheRead = Math.round(baseInput * harness.cache * (0.5 + rng() * 0.7));
          const cacheWrite = Math.round(baseInput * (0.08 + rng() * 0.2));
          const output = Math.round((180 + rng() * 1400) * harness.factor * (0.7 + model.factor * 0.3));
          const reasoning = Math.round(output * harness.reasoning * rng());
          const unclassified = rng() < 0.05;
          if (unclassified) unclassifiedCount += 1;
          const tokens = unclassified
            ? { unclassified: true, reportedTotal: baseInput + cacheRead + cacheWrite + output + reasoning }
            : { input: baseInput, output, cacheRead, cacheWrite, reasoning };
          const primaryDevice = harness.id === 'claude-code' || harness.id === 'deepseek-harness' ? devices[0] : devices[1];
          const otherDevice = primaryDevice === devices[0] ? devices[1] : devices[0];
          const device = rng() < 0.25 ? (otherDevice as SeedDevice) : (primaryDevice as SeedDevice);
          const hour = 8 + Math.floor(rng() * 15);
          const minute = Math.floor(rng() * 60);
          const second = Math.floor(rng() * 60);
          const timestamp = date + 'T' + pad2(hour) + ':' + pad2(minute) + ':' + pad2(second) + 'Z';
          const rawModel = model.raws[vendor.vendor] as string;
          const sourceKey = 'seed:' + String(opts.seed) + ':' + date + ':' + harness.id + ':' + model.canonical + ':' + vendor.vendor;
          const sessionHash = sha256Hex('seed-session:' + String(opts.seed) + ':' + harness.id + ':' + date + ':' + String(comboIndex % 4));
          const projectHash = sha256Hex('seed-project:' + String(opts.seed) + ':' + model.canonical + ':' + harness.id);
          const event = buildUsageEvent({
            deviceId: device.deviceId,
            deviceName: device.name,
            harnessId: harness.id,
            harnessVersion: harness.version,
            timestamp,
            localDate: date,
            utcOffsetMinutes: 0,
            sessionHash,
            projectHash,
            rawModel,
            sourceKey,
            tokens,
            vendor: { provider_vendor: vendor.vendor, provider_type: vendor.type },
            catalog: catalog ?? DEFAULT_CATALOG,
          });
          eventsByDevice.get(device.deviceId)?.push(event);
        }
      }
    }
  }

  let totalInserted = 0;
  let totalDeduplicated = 0;
  let totalRejected = 0;
  const batchSize = 250;
  let batchSeq = 0;
  for (const device of devices) {
    const list = eventsByDevice.get(device.deviceId) ?? [];
    for (let offset = 0; offset < list.length; offset += batchSize) {
      const chunk = list.slice(offset, offset + batchSize);
      batchSeq += 1;
      const payload = JSON.stringify({
        schema_version: 1,
        batch_id: 'seed-' + String(opts.seed) + '-' + device.name + '-' + String(batchSeq),
        events: chunk,
      });
      const gz = gzipSync(Buffer.from(payload, 'utf8'));
      const result = await requestJson<IngestBatchResponse>(opts.server + '/api/v1/ingest/batch', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + device.token,
          'Content-Type': 'application/json',
          'Content-Encoding': 'gzip',
          'X-Device-Id': device.deviceId,
        },
        body: gz,
      });
      totalInserted += result.inserted;
      totalDeduplicated += result.deduplicated;
      totalRejected += result.rejected.length;
      if (result.rejected.length > 0) {
        console.warn('batch rejected events: ' + JSON.stringify(result.rejected.slice(0, 3)));
      }
    }
  }

  console.log('');
  console.log('Devices and tokens (shown once):');
  for (const device of devices) {
    console.log('  ' + device.name + '  device_id=' + device.deviceId + '  token=' + device.token);
  }
  console.log('  read token: ' + readToken);
  console.log('');
  console.log(
    'Generated ' +
      String(comboIndex) +
      ' combos x ' +
      String(opts.days) +
      ' days? -> ' +
      String(totalInserted + totalDeduplicated + totalRejected) +
      ' events over ' +
      String(opts.days) +
      ' days (' +
      startDate +
      ' .. ' +
      today +
      '), unclassified=' +
      String(unclassifiedCount),
  );
  console.log(
    'Ingest result: inserted=' +
      String(totalInserted) +
      ' deduplicated=' +
      String(totalDeduplicated) +
      ' rejected=' +
      String(totalRejected),
  );
  console.log('Done. Use the read token above for GET APIs, SSE (?token=...) and the Flutter app.');
}

main().catch((err: unknown) => {
  console.error('[seed-mock] failed: ' + (err instanceof Error ? err.message : String(err)));
  process.exit(1);
});
