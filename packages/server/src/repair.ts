import { DEFAULT_CATALOG } from '@token-pulse/shared';

interface CatalogBody {
  version: number;
  updated_at: string;
  normalization: unknown;
  pricing: unknown;
}

interface DeviceRow {
  device_id: string;
  device_name?: string;
}

function argValue(argv: string[], name: string): string | undefined {
  const idx = argv.indexOf(name);
  return idx >= 0 ? argv[idx + 1] : undefined;
}

async function api(baseUrl: string, adminKey: string, method: string, path: string, body?: unknown, extraHeaders: Record<string, string> = {}): Promise<Response> {
  const headers: Record<string, string> = { 'X-Admin-Key': adminKey, ...extraHeaders };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const res = await fetch(baseUrl + path, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => '');
    throw new Error(`${method} ${path} failed with HTTP ${res.status}: ${text.slice(0, 500)}`);
  }
  return res;
}

function sameJson(a: unknown, b: unknown): boolean {
  return JSON.stringify(a) === JSON.stringify(b);
}

async function main(): Promise<void> {
  const argv = process.argv.slice(2);
  const adminKey = (process.env.TOKEN_PULSE_ADMIN_KEY ?? '').trim();
  if (!adminKey) throw new Error('TOKEN_PULSE_ADMIN_KEY is required in the environment');
  const baseUrl = (argValue(argv, '--base-url') ?? `http://127.0.0.1:${process.env.PORT ?? '8787'}`).replace(/\/$/, '');
  const onlyDevice = argValue(argv, '--device');
  const keepCatalog = argv.includes('--keep-catalog');

  let catalogInfo: { updated: boolean; previous_version: number; version: number } = {
    updated: false,
    previous_version: 0,
    version: 0,
  };
  if (!keepCatalog) {
    const getRes = await api(baseUrl, adminKey, 'GET', '/api/v1/config/catalog');
    const current = (await getRes.json()) as CatalogBody;
    const etag = getRes.headers.get('etag') ?? `"${current.version}"`;
    const same =
      sameJson(current.normalization, DEFAULT_CATALOG.normalization) &&
      sameJson(current.pricing, DEFAULT_CATALOG.pricing);
    if (same) {
      catalogInfo = { updated: false, previous_version: current.version, version: current.version };
    } else {
      const putRes = await api(
        baseUrl,
        adminKey,
        'PUT',
        '/api/v1/config/catalog',
        { normalization: DEFAULT_CATALOG.normalization, pricing: DEFAULT_CATALOG.pricing },
        { 'If-Match': etag },
      );
      const next = (await putRes.json()) as CatalogBody;
      catalogInfo = { updated: true, previous_version: current.version, version: next.version };
    }
  }

  const devicesRes = await api(baseUrl, adminKey, 'GET', '/api/v1/devices');
  const devicesBody = (await devicesRes.json()) as { devices?: DeviceRow[] };
  const devices = (devicesBody.devices ?? []).filter((d) => !onlyDevice || d.device_id === onlyDevice);
  const deleted: Array<{ device_id: string; device_name: string | null; deleted_events: number }> = [];
  for (const device of devices) {
    const delRes = await api(
      baseUrl,
      adminKey,
      'DELETE',
      `/api/v1/admin/devices/${encodeURIComponent(device.device_id)}/events`,
    );
    const delBody = (await delRes.json()) as { deleted_events?: number };
    deleted.push({
      device_id: device.device_id,
      device_name: device.device_name ?? null,
      deleted_events: Number(delBody.deleted_events ?? 0),
    });
  }

  console.log(
    JSON.stringify(
      {
        ok: true,
        catalog: catalogInfo,
        devices: deleted,
        next_steps: [
          'Stop the collector daemon, run `token-pulse rescan` on every device (or delete collector-state.sqlite* and run `token-pulse scan --once`), then start the daemon again.',
          'Check the dashboard once the rescan finishes; if event counts stay 0, ensure the collector uses a device token whose device_id matches the cleared device.',
        ],
      },
      null,
      2,
    ),
  );
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
