import { gunzipSync } from 'node:zlib';
import type { Database } from 'better-sqlite3';
import { and, eq } from 'drizzle-orm';
import type { Context, Hono } from 'hono';
import { cors } from 'hono/cors';
import { streamSSE } from 'hono/streaming';
import { ZodError, z } from 'zod';
import {
  DEVICE_ONLINE_WINDOW_SECONDS,
  HEX64_RE,
  MAX_INGEST_BATCH_EVENTS,
  estimateUsageCost,
  normalizeModel,
  parseBudgetConfig,
  parseBudgetTestRequest,
  parseCreateTokenRequest,
  parseDeviceHeartbeatRequest,
  resolveHarnessId,
  resolveRatesAt,
  safeParseUsageEvent,
} from '@token-pulse/shared';
import type {
  Aggregates,
  CatalogConfig,
  DeviceHeartbeatResponse,
  DeviceInfo,
  DevicesResponse,
  HeatmapDay,
  HeatmapResponse,
  HeatmapYearsResponse,
  HarnessOverviewResponse,
  IngestBatchResponse,
  IngestRejectedEvent,
  LiveUsageEvent,
  ModelOverviewResponse,
  ModelVendorsResponse,
  ProjectOverviewResponse,
  SummaryResponse,
  TokenListResponse,
  TrendPoint,
  UsageEvent,
  VendorOverviewResponse,
} from '@token-pulse/shared';
import {
  aggregateForWhere,
  buildHarnessOverview,
  buildModelOverview,
  buildModelVendors,
  buildProjectOverview,
  buildVendorOverview,
  queryGroups,
  trendsFromGroups,
  type PairHarnessRow,
} from './aggregates.js';
import {
  authorize,
  authorizeSse,
  bindDeviceToken,
  createApiToken,
  listApiTokens,
  revokeApiToken,
  toApiTokenInfo,
} from './auth.js';
import type { AuthDeps } from './auth.js';
import { findWebhookById } from './budget.js';
import type { BudgetService } from './budget.js';
import { applyCatalogUpdate, etagForVersion, loadCatalog, parseVersionHeader } from './catalog.js';
import { SERVER_VERSION, type ServerConfig } from './config.js';
import type { AppDb } from './db/client.js';
import { ingestLog, usageEvents } from './db/schema.js';
import type { UsageEventRow } from './db/schema.js';
import { ApiError, errorResponseBody, handleError, zodIssueDetails } from './errors.js';
import { isAllowedLocalOrigin, isLoopbackAddress } from './local-pair.js';
import type { SseHub } from './sse.js';
import { readStaticAsset } from './web-static.js';
import {
  addDays,
  buildFilterSql,
  formatDateUTC,
  listDates,
  localDateBoundsUtc,
  parseFilters,
  parseRange,
  parseTzOffset,
  tzModifier,
} from './time.js';

/** Pairing payload returned only to loopback clients of a local-mode server. */
export interface LocalPairInfo {
  server_url: string;
  read_token: string;
  device_name?: string | null;
  /** Whether the local server is currently listening on the LAN interface. */
  lan_enabled?: boolean;
  /** LAN URLs a phone on the same network can use while LAN access is on. */
  lan_urls?: string[];
}

/** Read the current pairing payload; null while the local engine is still starting. */
export type LocalPairProvider = () => LocalPairInfo | null;

export interface LocalLanState {
  enabled: boolean;
  urls: string[];
}

/** Loopback-only controller that switches the local server between loopback and LAN binding. */
export interface LocalLanController {
  setEnabled(enabled: boolean): Promise<LocalLanState>;
}

export interface RouteDeps {
  db: AppDb;
  sqlite: Database;
  config: ServerConfig;
  hub: SseHub;
  budget: BudgetService;
  now: () => Date;
  localPair?: LocalPairProvider;
  localLan?: LocalLanController;
}

const MAX_INGEST_BYTES = 8 * 1024 * 1024;
const MAX_BODY_BYTES = 1024 * 1024;

const IngestEnvelopeSchema = z
  .object({
    schema_version: z.literal(1).optional(),
    batch_id: z.string().min(1).max(128).optional(),
    events: z.array(z.unknown()).min(1).max(MAX_INGEST_BATCH_EVENTS),
  })
  .strict();

function toAuthDeps(deps: RouteDeps): AuthDeps {
  return { db: deps.db, adminKey: deps.config.adminKey, now: deps.now };
}

interface ReadJsonOptions {
  maxBytes?: number;
  malformedStatus?: 400 | 422;
  malformedCode?: 'invalid_request' | 'validation_error';
}

async function readJsonBody(c: Context, options: ReadJsonOptions = {}): Promise<unknown> {
  const maxBytes = options.maxBytes ?? MAX_BODY_BYTES;
  const malformedStatus = options.malformedStatus ?? 422;
  const malformedCode = options.malformedCode ?? 'validation_error';
  const contentLength = c.req.header('content-length');
  if (contentLength !== undefined && Number(contentLength) > maxBytes) {
    throw new ApiError(413, 'payload_too_large', 'Request body exceeds the size limit');
  }
  const buf = Buffer.from(await c.req.arrayBuffer());
  if (buf.length > maxBytes) {
    throw new ApiError(413, 'payload_too_large', 'Request body exceeds the size limit');
  }
  if (buf.length === 0) {
    throw new ApiError(malformedStatus, malformedCode, 'Request body must be valid JSON');
  }
  try {
    return JSON.parse(buf.toString('utf8')) as unknown;
  } catch {
    throw new ApiError(malformedStatus, malformedCode, 'Request body must be valid JSON');
  }
}

function rejectionFromError(index: number, error: ZodError): IngestRejectedEvent {
  const issues = error.issues;
  const code = issues.length > 0 && issues.every((issue) => issue.code === 'custom') ? 'invariant_violation' : 'validation_error';
  const message =
    issues
      .map((issue) => {
        const path = issue.path.map((p) => String(p)).join('.');
        return (path || '(root)') + ': ' + issue.message;
      })
      .join('; ')
      .slice(0, 400) || 'Invalid event';
  return { index, code, message };
}

function parseEnabledHarnesses(raw: string): string[] {
  try {
    const parsed: unknown = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      return parsed.filter((item): item is string => typeof item === 'string');
    }
  } catch {
    // fall through to empty list
  }
  return [];
}

function compareIsoDesc(a: string | null, b: string | null): number {
  if (a && b) return b.localeCompare(a);
  if (a) return -1;
  if (b) return 1;
  return 0;
}

const ROUTE_METHODS: Array<{ method: string; pattern: RegExp }> = [
  { method: 'GET', pattern: /^\/health$/ },
  { method: 'POST', pattern: /^\/api\/v1\/ingest\/batch$/ },
  { method: 'GET', pattern: /^\/api\/v1\/summary$/ },
  { method: 'GET', pattern: /^\/api\/v1\/matrix\/model-vendors$/ },
  { method: 'GET', pattern: /^\/api\/v1\/matrix\/model-overview$/ },
  { method: 'GET', pattern: /^\/api\/v1\/matrix\/vendor-overview$/ },
  { method: 'GET', pattern: /^\/api\/v1\/matrix\/harness-overview$/ },
  { method: 'GET', pattern: /^\/api\/v1\/matrix\/projects$/ },
  { method: 'GET', pattern: /^\/api\/v1\/heatmap$/ },
  { method: 'GET', pattern: /^\/api\/v1\/heatmap\/years$/ },
  { method: 'GET', pattern: /^\/api\/v1\/config\/catalog$/ },
  { method: 'PUT', pattern: /^\/api\/v1\/config\/catalog$/ },
  { method: 'GET', pattern: /^\/api\/v1\/devices$/ },
  { method: 'POST', pattern: /^\/api\/v1\/devices\/heartbeat$/ },
  { method: 'GET', pattern: /^\/api\/v1\/budget\/status$/ },
  { method: 'GET', pattern: /^\/api\/v1\/admin\/budget$/ },
  { method: 'PUT', pattern: /^\/api\/v1\/admin\/budget$/ },
  { method: 'POST', pattern: /^\/api\/v1\/admin\/budget\/test$/ },
  { method: 'GET', pattern: /^\/api\/v1\/admin\/tokens$/ },
  { method: 'POST', pattern: /^\/api\/v1\/admin\/tokens$/ },
  { method: 'DELETE', pattern: /^\/api\/v1\/admin\/tokens\/[^/]+$/ },
  { method: 'GET', pattern: /^\/api\/v1\/local\/pair$/ },
  { method: 'POST', pattern: /^\/api\/v1\/local\/lan$/ },
  { method: 'GET', pattern: /^\/api\/v1\/stream\/live$/ },
];

export function knownMethodsForPath(path: string): string[] {
  const methods = new Set<string>();
  for (const route of ROUTE_METHODS) {
    if (route.pattern.test(path)) methods.add(route.method);
  }
  return Array.from(methods);
}

/**
 * Match a browser Origin against one configured CORS pattern.
 * Exact origins match literally; a pattern ending with `:*` matches the same
 * scheme + host on any numeric port (for example `http://localhost:*` lets a
 * local Flutter dev server run on a random localhost port).
 */
export function matchesOriginPattern(pattern: string, origin: string): boolean {
  if (!pattern.endsWith(':*')) return pattern === origin;
  const prefix = pattern.slice(0, -2);
  if (!origin.startsWith(`${prefix}:`)) return false;
  const port = origin.slice(prefix.length + 1);
  return /^[1-9]\d{0,4}$/.test(port) && Number(port) <= 65535;
}

export function registerRoutes(app: Hono, deps: RouteDeps): void {
  const authDeps = toAuthDeps(deps);

  // Budget administration accepts an Admin Key everywhere. The desktop's local mode also lets
  // loopback pages manage it without the random admin key, which the desktop client never sees.
  const authorizeBudgetAdmin = (c: Context): void => {
    if (c.req.header('x-admin-key')) {
      authorize(c, authDeps, 'admin');
      return;
    }
    if (deps.config.localMode === true) {
      const env = c.env as unknown as { incoming?: { socket?: { remoteAddress?: string | null } } } | undefined;
      const remoteAddress = env?.incoming?.socket?.remoteAddress ?? '';
      if (!isLoopbackAddress(remoteAddress)) {
        throw new ApiError(403, 'forbidden', 'Budget settings can only be managed from this computer');
      }
      if (!isAllowedLocalOrigin(c.req.header('origin'))) {
        throw new ApiError(403, 'forbidden', 'Budget settings can only be managed from local pages');
      }
      return;
    }
    authorize(c, authDeps, 'admin');
  };

  if (deps.config.corsOrigin) {
    const allowed = deps.config.corsOrigin
      .split(',')
      .map((s) => s.trim())
      .filter((s) => s.length > 0);
    const isAllowedOrigin = (origin: string): boolean => {
      if (allowed.includes('*') || allowed.includes(origin)) return true;
      return allowed.some((pattern) => matchesOriginPattern(pattern, origin));
    };
    app.use(
      '*',
      cors({
        origin: (origin: string) => {
          if (allowed.includes('*')) return '*';
          return isAllowedOrigin(origin) ? origin : undefined;
        },
        allowMethods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
        allowHeaders: [
          'Authorization',
          'X-Admin-Key',
          'Content-Type',
          'Content-Encoding',
          'X-Device-Id',
          'If-Match',
          'If-None-Match',
          'Cache-Control',
          'Pragma',
        ],
        exposeHeaders: ['ETag'],
        maxAge: 600,
      }),
    );
  }

  app.get('/health', (c) => {
  return c.json({ ok: true, name: 'token-pulse', version: SERVER_VERSION, time: deps.now().toISOString() });
  });

  // Usage snapshots are live data: never let browsers, proxies or the mobile client serve a
  // stale cached response after an ingest/backfill. SSE keeps its own streaming headers.
  app.use('/api/v1/*', async (c, next) => {
    await next();
    if (!c.req.path.startsWith('/api/v1/stream/')) {
      c.res.headers.set('Cache-Control', 'no-store');
    }
  });

  if (deps.localPair) {
    app.get('/api/v1/local/pair', (c) => {
      const info = deps.localPair?.();
      if (!info) {
        return c.json(errorResponseBody('not_found', 'Not found'), 404);
      }
      const env = c.env as unknown as { incoming?: { socket?: { remoteAddress?: string | null } } } | undefined;
      const remoteAddress = env?.incoming?.socket?.remoteAddress ?? '';
      if (!isLoopbackAddress(remoteAddress)) {
        throw new ApiError(403, 'forbidden', 'Local pairing is only available from this computer');
      }
      if (!isAllowedLocalOrigin(c.req.header('origin'))) {
        throw new ApiError(403, 'forbidden', 'Local pairing is only available to local pages');
      }
      c.header('Cache-Control', 'no-store');
      return c.json({
        ok: true,
        mode: 'local',
        server_url: info.server_url,
        read_token: info.read_token,
        device_name: info.device_name ?? null,
        lan_enabled: info.lan_enabled === true,
        lan_urls: info.lan_enabled === true ? (info.lan_urls ?? []) : [],
      });
    });
  }

  const localLan = deps.localLan;
  if (localLan) {
    app.post('/api/v1/local/lan', async (c) => {
      const env = c.env as unknown as { incoming?: { socket?: { remoteAddress?: string | null } } } | undefined;
      const remoteAddress = env?.incoming?.socket?.remoteAddress ?? '';
      if (!isLoopbackAddress(remoteAddress)) {
        throw new ApiError(403, 'forbidden', 'LAN access can only be switched from this computer');
      }
      if (!isAllowedLocalOrigin(c.req.header('origin'))) {
        throw new ApiError(403, 'forbidden', 'LAN access can only be switched from local pages');
      }
      let body: unknown;
      try {
        body = await c.req.json();
      } catch {
        throw new ApiError(400, 'invalid_request', 'request body must be JSON');
      }
      const enabled = typeof body === 'object' && body !== null ? (body as { enabled?: unknown }).enabled : undefined;
      if (typeof enabled !== 'boolean') {
        throw new ApiError(400, 'invalid_request', 'enabled must be a boolean');
      }
      let state: LocalLanState;
      try {
        state = await localLan.setEnabled(enabled);
      } catch (error) {
        throw new ApiError(500, 'internal_error', error instanceof Error ? error.message : String(error));
      }
      const info = deps.localPair?.();
      c.header('Cache-Control', 'no-store');
      return c.json({
        ok: true,
        mode: 'local',
        lan_enabled: state.enabled,
        lan_urls: state.enabled ? state.urls : [],
        ...(info
          ? {
              server_url: info.server_url,
              read_token: info.read_token,
              device_name: info.device_name ?? null,
            }
          : {}),
      });
    });
  }

  app.post('/api/v1/ingest/batch', async (c) => {
    const startedAt = Date.now();
    const principal = authorize(c, authDeps, 'device');
    const tokenRow = principal.type === 'device' ? principal.token : null;

    const rawBuf = Buffer.from(await c.req.arrayBuffer());
    if (rawBuf.length > MAX_INGEST_BYTES) {
      throw new ApiError(413, 'payload_too_large', 'Ingest payload exceeds 8 MiB');
    }
    const contentEncoding = (c.req.header('content-encoding') ?? '').trim().toLowerCase();
    let bodyBuf: Buffer;
    if (contentEncoding === 'gzip' || contentEncoding === 'x-gzip') {
      if (rawBuf.length === 0) throw new ApiError(422, 'validation_error', 'Empty request body');
      try {
        bodyBuf = gunzipSync(rawBuf, { maxOutputLength: MAX_INGEST_BYTES });
      } catch (err) {
        const code = (err as NodeJS.ErrnoException | undefined)?.code;
        if (code === 'ERR_BUFFER_TOO_LARGE') {
          throw new ApiError(413, 'payload_too_large', 'Decompressed ingest payload exceeds 8 MiB');
        }
        throw new ApiError(422, 'validation_error', 'Request body is not valid gzip data');
      }
    } else if (contentEncoding === '' || contentEncoding === 'identity') {
      bodyBuf = rawBuf;
    } else {
      throw new ApiError(422, 'validation_error', 'Unsupported Content-Encoding; use gzip or identity');
    }
    if (bodyBuf.length === 0) throw new ApiError(422, 'validation_error', 'Request body must be valid JSON');
    if (bodyBuf.length > MAX_INGEST_BYTES) {
      throw new ApiError(413, 'payload_too_large', 'Ingest payload exceeds 8 MiB');
    }

    let json: unknown;
    try {
      json = JSON.parse(bodyBuf.toString('utf8')) as unknown;
    } catch {
      throw new ApiError(422, 'validation_error', 'Request body must be valid JSON');
    }
    if (json !== null && typeof json === 'object' && !Array.isArray(json)) {
      const maybeEvents = (json as { events?: unknown }).events;
      if (Array.isArray(maybeEvents) && maybeEvents.length > MAX_INGEST_BATCH_EVENTS) {
        throw new ApiError(422, 'validation_error', 'Too many events in batch', [
          {
            code: 'max_batch_size',
            max: MAX_INGEST_BATCH_EVENTS,
            path: 'events',
            message: 'events must contain at most ' + String(MAX_INGEST_BATCH_EVENTS) + ' items',
          },
        ]);
      }
    }
    const envelope = IngestEnvelopeSchema.safeParse(json);
    if (!envelope.success) {
      throw new ApiError(422, 'validation_error', 'Invalid ingest batch request', zodIssueDetails(envelope.error));
    }
    const rawEvents = envelope.data.events;
    const batchId = envelope.data.batch_id;

    const rejected: IngestRejectedEvent[] = [];
    const accepted: Array<{ index: number; event: UsageEvent }> = [];
    for (let i = 0; i < rawEvents.length; i += 1) {
      const parsed = safeParseUsageEvent(rawEvents[i]);
      if (parsed.success) accepted.push({ index: i, event: parsed.data });
      else rejected.push(rejectionFromError(i, parsed.error));
    }

    const headerDeviceId = c.req.header('x-device-id')?.trim() || null;
    let boundDeviceId: string | null = tokenRow?.deviceId ?? null;
    if (tokenRow) {
      if (boundDeviceId) {
        if (headerDeviceId && headerDeviceId !== boundDeviceId) {
          throw new ApiError(403, 'forbidden', 'X-Device-Id does not match the device bound to this token');
        }
      } else {
        const candidate = headerDeviceId ?? accepted[0]?.event.device_id ?? null;
        if (candidate) {
          bindDeviceToken(authDeps, tokenRow, candidate);
          boundDeviceId = candidate;
        }
      }
    }

    const candidates: Array<{ index: number; event: UsageEvent }> = [];
    for (const item of accepted) {
      if (tokenRow && boundDeviceId && item.event.device_id !== boundDeviceId) {
        rejected.push({
          index: item.index,
          code: 'device_mismatch',
          message: 'event device_id does not match the device bound to this token',
        });
      } else {
        candidates.push(item);
      }
    }
    rejected.sort((a, b) => a.index - b.index);

    const now = deps.now();
    const nowIso = now.toISOString();
    const catalog = loadCatalog(deps.sqlite);
    const preparedRows: Array<{ row: UsageEventRow; event: UsageEvent }> = [];
    for (const item of candidates) {
      const event = item.event;
      const harnessId = resolveHarnessId(event.harness_id);
      let canonicalModel = event.canonical_model;
      let modelFamily = event.model_family;
      if (deps.config.ingestRenormalize) {
        const normalized = normalizeModel(event.raw_model, catalog.normalization);
        canonicalModel = normalized.canonical_model;
        modelFamily = normalized.model_family;
      }
      const totals = {
        input_tokens: event.input_tokens,
        output_tokens: event.output_tokens,
        cache_read_tokens: event.cache_read_tokens,
        cache_write_tokens: event.cache_write_tokens,
        reasoning_tokens: event.reasoning_tokens,
        total_tokens: event.total_tokens,
        is_unclassified_breakdown: event.is_unclassified_breakdown,
      };
      const pricedAt = resolveRatesAt(catalog, canonicalModel, event.provider_vendor, event.timestamp_utc);
      const pricingTier = pricedAt?.tier_id ?? 'default';
      const cost = estimateUsageCost(catalog, canonicalModel, event.provider_vendor, totals, { tierId: pricingTier });
      const row: UsageEventRow = {
        eventId: event.event_id,
        sourceKeyHash: event.source_key_hash ?? null,
        deviceId: event.device_id,
        deviceName: event.device_name,
        timestampUtc: new Date(event.timestamp_utc).toISOString(),
        localDate: event.local_date,
        harnessId,
        harnessVersion: event.harness_version,
        sessionHash: event.session_hash,
        projectHash: event.project_hash,
        rawModel: event.raw_model,
        canonicalModel,
        modelFamily,
        providerVendor: event.provider_vendor,
        providerType: event.provider_type,
        inputTokens: event.input_tokens,
        outputTokens: event.output_tokens,
        cacheReadTokens: event.cache_read_tokens,
        cacheWriteTokens: event.cache_write_tokens,
        reasoningTokens: event.reasoning_tokens,
        totalTokens: event.total_tokens,
        isUnclassifiedBreakdown: event.is_unclassified_breakdown,
        estimatedCostUsd: cost.estimated_cost_usd,
        pricingMatched: cost.pricing_matched,
        pricingTier,
        ingestedAt: nowIso,
      };
      preparedRows.push({ row, event });
    }

    let inserted = 0;
    let deduplicated = 0;
    let corrected = 0;
    const changedEvents: UsageEvent[] = [];
    const insertTx = deps.sqlite.transaction(() => {
      let hasLocalCloudSync = false;
      try {
        hasLocalCloudSync = Boolean(
          deps.sqlite.prepare("SELECT 1 AS present FROM sqlite_master WHERE type = 'table' AND name = 'local_cloud_sync'").get(),
        );
      } catch {
        hasLocalCloudSync = false;
      }
      for (const item of preparedRows) {
        const byEventId = deps.db.select().from(usageEvents).where(eq(usageEvents.eventId, item.row.eventId)).get();
        // Different uploaders can derive different event_ids for the same physical record
        // (e.g. a local hybrid mirror rewrites device_id but keeps event_id). Match the
        // device-independent source_key_hash as a second identity before inserting.
        const existing =
          byEventId ??
          (item.row.sourceKeyHash
            ? deps.db
                .select()
                .from(usageEvents)
                .where(
                  and(
                    eq(usageEvents.deviceId, item.row.deviceId),
                    eq(usageEvents.harnessId, item.row.harnessId),
                    eq(usageEvents.sourceKeyHash, item.row.sourceKeyHash),
                  ),
                )
                .get()
            : undefined);

        if (!existing) {
          const res = deps.db.insert(usageEvents).values(item.row).onConflictDoNothing().run();
          if (res.changes > 0) {
            inserted += 1;
            changedEvents.push(item.event);
            continue;
          }
          // Defensive fallback for a concurrent writer: resolve the conflict row and
          // treat this item as a duplicate rather than double counting it.
          deduplicated += 1;
          continue;
        }

        deduplicated += 1;
        const existingId = existing.eventId;
        const largerSnapshot = (item.row.totalTokens ?? 0) > existing.totalTokens;
        const needsHashBackfill = !existing.sourceKeyHash && Boolean(item.row.sourceKeyHash);
        if (largerSnapshot || needsHashBackfill) {
          const patch: Partial<UsageEventRow> = {};
          if (largerSnapshot) {
            Object.assign(patch, {
              rawModel: item.row.rawModel,
              canonicalModel: item.row.canonicalModel,
              modelFamily: item.row.modelFamily,
              providerVendor: item.row.providerVendor,
              providerType: item.row.providerType,
              inputTokens: item.row.inputTokens,
              outputTokens: item.row.outputTokens,
              cacheReadTokens: item.row.cacheReadTokens,
              cacheWriteTokens: item.row.cacheWriteTokens,
              reasoningTokens: item.row.reasoningTokens,
              totalTokens: item.row.totalTokens,
              isUnclassifiedBreakdown: item.row.isUnclassifiedBreakdown,
              estimatedCostUsd: item.row.estimatedCostUsd,
              pricingMatched: item.row.pricingMatched,
              pricingTier: item.row.pricingTier,
              ingestedAt: item.row.ingestedAt,
            });
          }
          if (needsHashBackfill) patch.sourceKeyHash = item.row.sourceKeyHash;
          deps.db.update(usageEvents).set(patch).where(eq(usageEvents.eventId, existingId)).run();
          if (largerSnapshot) {
            corrected += 1;
            changedEvents.push(item.event);
          }
          // A locally hybrid-synced event that was already uploaded is marked in
          // local_cloud_sync. A larger snapshot correction or first-time hash backfill
          // must clear that marker so the updated row is synced to the cloud again.
          if (hasLocalCloudSync) {
            deps.sqlite.prepare('DELETE FROM local_cloud_sync WHERE event_id = ?').run(existingId);
          }
        }
      }
    });
    insertTx();

    const deviceNames = new Map<string, string>();
    for (const item of preparedRows) {
      deviceNames.set(item.event.device_id, item.event.device_name);
    }
    if (boundDeviceId && tokenRow && !deviceNames.has(boundDeviceId)) {
      deviceNames.set(boundDeviceId, '');
    }
    if (deviceNames.size > 0) {
      const upsertDeviceStmt = deps.sqlite.prepare(
        "INSERT INTO devices (device_id, device_name, token_id, last_sync_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(device_id) DO UPDATE SET device_name = CASE WHEN excluded.device_name <> '' THEN excluded.device_name ELSE devices.device_name END, token_id = COALESCE(devices.token_id, excluded.token_id), last_sync_at = excluded.last_sync_at, updated_at = excluded.updated_at",
      );
      const tokenId = tokenRow?.tokenId ?? null;
      const upsertDevices = deps.sqlite.transaction(() => {
        for (const [deviceId, deviceName] of deviceNames) {
          upsertDeviceStmt.run(deviceId, deviceName, tokenId, nowIso, nowIso, nowIso);
        }
      });
      upsertDevices();
    }

    const logDeviceId =
      boundDeviceId ??
      headerDeviceId ??
      preparedRows[0]?.event.device_id ??
      (principal.type === 'admin' ? 'admin' : 'unknown');
    deps.db
      .insert(ingestLog)
      .values({
        deviceId: logDeviceId,
        receivedAt: nowIso,
        eventCount: rawEvents.length,
        insertedCount: inserted,
        deduplicatedCount: deduplicated,
        rejectedCount: rejected.length,
        batchId: batchId ?? null,
        catalogVersion: catalog.version,
        requestBytes: bodyBuf.length,
        durationMs: Date.now() - startedAt,
      })
      .run();

    if (changedEvents.length > 0) {
      const primary = changedEvents[0] as UsageEvent;
      const harnessIds = Array.from(new Set(changedEvents.map((e) => resolveHarnessId(e.harness_id))));
      deps.hub.broadcastWith<LiveUsageEvent>('usage', (conn) => {
        const localDate = formatDateUTC(new Date(now.getTime() + conn.tzOffsetMinutes * 60_000));
        const bounds = localDateBoundsUtc(localDate, localDate, conn.tzOffsetMinutes);
        const todayAgg = aggregateForWhere(deps.sqlite, catalog, 'timestamp_utc >= ? AND timestamp_utc < ?', [
          bounds.fromUtc,
          bounds.toUtcExclusive,
        ]);
        return {
          type: 'usage',
          at: nowIso,
          date: localDate,
          device_id: primary.device_id,
          device_name: primary.device_name,
          inserted,
          deduplicated,
          harness_ids: harnessIds,
          summary: {
            today_total_tokens: todayAgg.total_tokens,
            today_estimated_cost_usd: todayAgg.estimated_cost_usd,
            today_event_count: todayAgg.event_count,
          },
        };
      });
      // Budget/spike evaluation runs after rows are committed; webhook delivery is
      // fire-and-forget so ingest latency never depends on external endpoints.
      deps.budget.evaluateAfterIngest(now);
    }

    const response: IngestBatchResponse = corrected > 0 ? { inserted, deduplicated, rejected, corrected } : { inserted, deduplicated, rejected };
    return c.json(response);
  });

  app.get('/api/v1/summary', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const tz = parsed.range.tz_offset_minutes;
    const where = buildFilterSql(filters, parsed.range.from_date, parsed.range.to_date, tz);
    const catalog = loadCatalog(deps.sqlite);
    const totals: Aggregates = aggregateForWhere(deps.sqlite, catalog, where.clause, where.params);
    const dailyGroups = queryGroups(deps.sqlite, {
      selectExtra: "strftime('%Y-%m-%d', datetime(timestamp_utc, ?)) AS bucket",
      selectParams: [tzModifier(tz)],
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'bucket, canonical_model, provider_vendor, pricing_tier',
    });
    const daily = trendsFromGroups(dailyGroups, catalog, parsed.dates);
    let hourly: TrendPoint[] = [];
    if (parsed.singleDay) {
      const modifier = tzModifier(tz);
      const hourlyGroups = queryGroups(deps.sqlite, {
        selectExtra: "strftime('%Y-%m-%dT%H', datetime(timestamp_utc, ?)) AS bucket",
        selectParams: [modifier],
        whereClause: where.clause,
        whereParams: where.params,
        groupBy: 'bucket, canonical_model, provider_vendor, pricing_tier',
      });
      const hours: string[] = [];
      for (let h = 0; h < 24; h += 1) {
        hours.push(parsed.range.from_date + 'T' + String(h).padStart(2, '0'));
      }
      hourly = trendsFromGroups(hourlyGroups, catalog, hours);
    }
    const response: SummaryResponse = {
      range: parsed.range,
      totals,
      trend: { daily, hourly },
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/matrix/model-vendors', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const canonicalModel = (query.canonical_model ?? '').trim();
    if (canonicalModel.length === 0 || canonicalModel.length > 80) {
      throw new ApiError(422, 'validation_error', 'canonical_model query parameter is required', [
        { path: 'canonical_model', message: 'required non-empty canonical model (max 80 chars)' },
      ]);
    }
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const base = buildFilterSql(
      { harness: filters.harness, device: filters.device },
      parsed.range.from_date,
      parsed.range.to_date,
      parsed.range.tz_offset_minutes,
    );
    const clause = base.clause + ' AND canonical_model = ?';
    const params = [...base.params, canonicalModel];
    const catalog = loadCatalog(deps.sqlite);
    const rows = queryGroups(deps.sqlite, {
      whereClause: clause,
      whereParams: params,
      groupBy: 'provider_vendor, canonical_model, pricing_tier',
    });
    const harnessRows = deps.sqlite
      .prepare(
        'SELECT provider_vendor AS provider_vendor, harness_id AS harness_id, SUM(total_tokens) AS total_tokens FROM usage_events WHERE ' +
          clause +
          ' GROUP BY provider_vendor, harness_id',
      )
      .all(...params) as Array<{ provider_vendor: string; harness_id: string; total_tokens: number }>;
    const comp = buildModelVendors(rows, catalog, harnessRows);
    const response: ModelVendorsResponse = {
      canonical_model: canonicalModel,
      model_family: comp.model_family,
      range: parsed.range,
      overall: comp.overall,
      vendors: comp.vendors,
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/matrix/harness-overview', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const where = buildFilterSql(
      { device: filters.device },
      parsed.range.from_date,
      parsed.range.to_date,
      parsed.range.tz_offset_minutes,
    );
    const catalog = loadCatalog(deps.sqlite);
    const rows = queryGroups(deps.sqlite, {
      selectExtra: 'harness_id AS harness_id',
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'harness_id, canonical_model, provider_vendor, pricing_tier',
    });
    const comp = buildHarnessOverview(rows, catalog);
    const response: HarnessOverviewResponse = {
      range: parsed.range,
      overall: comp.overall,
      harnesses: comp.harnesses,
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/matrix/model-overview', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const where = buildFilterSql(filters, parsed.range.from_date, parsed.range.to_date, parsed.range.tz_offset_minutes);
    const catalog = loadCatalog(deps.sqlite);
    const rows = queryGroups(deps.sqlite, {
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'canonical_model, provider_vendor, pricing_tier',
    });
    const harnessRows = deps.sqlite
      .prepare(
        'SELECT canonical_model AS canonical_model, provider_vendor AS provider_vendor, harness_id AS harness_id, SUM(total_tokens) AS total_tokens FROM usage_events WHERE ' +
          where.clause +
          ' GROUP BY canonical_model, provider_vendor, harness_id',
      )
      .all(...where.params) as PairHarnessRow[];
    const comp = buildModelOverview(rows, catalog, harnessRows);
    const response: ModelOverviewResponse = {
      range: parsed.range,
      overall: comp.overall,
      models: comp.models,
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/matrix/projects', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const limitRaw = (query.limit ?? '').trim();
    let limit = 20;
    if (limitRaw.length > 0) {
      if (!/^[0-9]+$/.test(limitRaw) || Number(limitRaw) < 1 || Number(limitRaw) > 100) {
        throw new ApiError(422, 'validation_error', 'limit query parameter must be an integer between 1 and 100', [
          { path: 'limit', message: 'integer 1..100 required' },
        ]);
      }
      limit = Number(limitRaw);
    }
    const where = buildFilterSql(filters, parsed.range.from_date, parsed.range.to_date, parsed.range.tz_offset_minutes);
    const catalog = loadCatalog(deps.sqlite);
    const rows = queryGroups(deps.sqlite, {
      selectExtra: 'project_hash AS project_hash, harness_id AS harness_id',
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'project_hash, harness_id, canonical_model, provider_vendor, pricing_tier',
    });
    // Session hashes never leave SQLite: only the distinct count per project is selected.
    const sessionRows = deps.sqlite
      .prepare(
        'SELECT project_hash AS project_hash, COUNT(DISTINCT session_hash) AS session_count FROM usage_events WHERE ' +
          where.clause +
          ' GROUP BY project_hash',
      )
      .all(...where.params) as Array<{ project_hash: string; session_count: number }>;
    const sessionCounts = new Map<string, number>();
    for (const row of sessionRows) sessionCounts.set(row.project_hash, Number(row.session_count));
    const comp = buildProjectOverview(rows, catalog, sessionCounts, limit);
    const response: ProjectOverviewResponse = {
      range: parsed.range,
      overall: comp.overall,
      projects: comp.projects,
      total_projects: comp.total_projects,
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/matrix/vendor-overview', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const query = c.req.query();
    const parsed = parseRange(query, now);
    const filters = parseFilters(query);
    const where = buildFilterSql(filters, parsed.range.from_date, parsed.range.to_date, parsed.range.tz_offset_minutes);
    const catalog = loadCatalog(deps.sqlite);
    const rows = queryGroups(deps.sqlite, {
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'canonical_model, provider_vendor, pricing_tier',
    });
    const harnessRows = deps.sqlite
      .prepare(
        'SELECT canonical_model AS canonical_model, provider_vendor AS provider_vendor, harness_id AS harness_id, SUM(total_tokens) AS total_tokens FROM usage_events WHERE ' +
          where.clause +
          ' GROUP BY canonical_model, provider_vendor, harness_id',
      )
      .all(...where.params) as PairHarnessRow[];
    const comp = buildVendorOverview(rows, catalog, harnessRows);
    const response: VendorOverviewResponse = {
      range: parsed.range,
      overall: comp.overall,
      vendors: comp.vendors,
      generated_at: now.toISOString(),
    };
    return c.json(response);
  });

  app.get('/api/v1/heatmap', (c) => {
    authorize(c, authDeps, 'read');
    const query = c.req.query();
    const yearRaw = (query.year ?? '').trim();
    if (!/^[0-9]{4}$/.test(yearRaw)) {
      throw new ApiError(422, 'validation_error', 'year query parameter must be a four-digit year', [
        { path: 'year', message: 'YYYY required' },
      ]);
    }
    const year = Number(yearRaw);
    if (year < 1970 || year > 9999) {
      throw new ApiError(422, 'validation_error', 'year must be between 1970 and 9999', [
        { path: 'year', message: 'out of range' },
      ]);
    }
    const filters = parseFilters(query);
    const tz = parseTzOffset(query.tz_offset_minutes);
    const catalog = loadCatalog(deps.sqlite);
    const from = yearRaw + '-01-01';
    const to = yearRaw + '-12-31';
    const where = buildFilterSql(filters, from, to, tz);
    const rows = queryGroups(deps.sqlite, {
      selectExtra: "strftime('%Y-%m-%d', datetime(timestamp_utc, ?)) AS bucket",
      selectParams: [tzModifier(tz)],
      whereClause: where.clause,
      whereParams: where.params,
      groupBy: 'bucket, canonical_model, provider_vendor, pricing_tier',
    });
    const points = trendsFromGroups(rows, catalog, listDates(from, to));
    const days: HeatmapDay[] = points.map((p) => ({
      date: p.key,
      total_tokens: p.total_tokens,
      estimated_cost_usd: p.estimated_cost_usd,
      event_count: p.event_count,
    }));
    let maxTokens = 0;
    for (const day of days) {
      if (day.total_tokens > maxTokens) maxTokens = day.total_tokens;
    }
    const response: HeatmapResponse = { year, max_tokens: maxTokens, days };
    return c.json(response);
  });

  app.get('/api/v1/heatmap/years', (c) => {
    authorize(c, authDeps, 'read');
    const query = c.req.query();
    const tz = parseTzOffset(query.tz_offset_minutes);
    const now = deps.now();
    const currentYear = Number(formatDateUTC(new Date(now.getTime() + tz * 60_000)).slice(0, 4));
    // Distinct years of all stored events, bucketed with the caller's offset, plus the caller's
    // current year (so an empty instance still offers a selectable year). Unknown query params
    // (including heatmap filters) are intentionally ignored: this endpoint lists all years.
    const rows = deps.sqlite
      .prepare("SELECT DISTINCT strftime('%Y', datetime(timestamp_utc, ?)) AS year FROM usage_events")
      .all(tzModifier(tz)) as Array<{ year: string | null }>;
    const years = new Set<number>([currentYear]);
    for (const row of rows) {
      const value = Number(row.year);
      if (row.year !== null && Number.isInteger(value) && value >= 1970 && value <= 9999) years.add(value);
    }
    const response: HeatmapYearsResponse = { years: Array.from(years).sort((a, b) => a - b) };
    return c.json(response);
  });

  app.get('/api/v1/config/catalog', (c) => {
    // Device tokens are allowed to read (never write) the catalog so collectors can
    // cache hot-updated normalization rules and pricing (DESIGN.md §9.1 / §11).
    authorize(c, authDeps, 'read', { allowDevice: true });
    const catalog: CatalogConfig = loadCatalog(deps.sqlite);
    const etag = etagForVersion(catalog.version);
    c.header('ETag', etag);
    const ifNoneMatch = c.req.header('if-none-match');
    if (ifNoneMatch) {
      const version = parseVersionHeader(ifNoneMatch);
      if (version !== null && version === catalog.version) {
        return c.body(null, 304);
      }
    }
    return c.json(catalog);
  });

  app.put('/api/v1/config/catalog', async (c) => {
    authorize(c, authDeps, 'read');
    const raw = await readJsonBody(c, { maxBytes: MAX_BODY_BYTES, malformedStatus: 422, malformedCode: 'validation_error' });
    const ifMatch = c.req.header('if-match') ?? null;
    const catalog = applyCatalogUpdate(deps.sqlite, raw, ifMatch, deps.now());
    c.header('ETag', etagForVersion(catalog.version));
    deps.hub.broadcast('catalog', { type: 'catalog', version: catalog.version });
    return c.json(catalog);
  });

  app.get('/api/v1/devices', (c) => {
    authorize(c, authDeps, 'read');
    const now = deps.now();
    const nowMs = now.getTime();
    const nowIso = now.toISOString();
    const cutoff = new Date(nowMs - 30 * 86_400_000).toISOString();
    const deviceRows = deps.sqlite.prepare('SELECT * FROM devices').all() as Array<{
      device_id: string;
      device_name: string;
      platform: string | null;
      collector_version: string | null;
      enabled_harnesses: string | null;
      last_heartbeat_at: string | null;
      last_sync_at: string | null;
      created_at: string;
    }>;
    const harnessRows = deps.sqlite
      .prepare('SELECT device_id, harness_id FROM usage_events WHERE timestamp_utc >= ? GROUP BY device_id, harness_id ORDER BY harness_id')
      .all(cutoff) as Array<{ device_id: string; harness_id: string }>;
    const countRows = deps.sqlite
      .prepare('SELECT device_id, COUNT(*) AS event_count FROM usage_events WHERE timestamp_utc >= ? GROUP BY device_id')
      .all(cutoff) as Array<{ device_id: string; event_count: number }>;
    const harnessMap = new Map<string, string[]>();
    for (const row of harnessRows) {
      const list = harnessMap.get(row.device_id) ?? [];
      list.push(row.harness_id);
      harnessMap.set(row.device_id, list);
    }
    const countMap = new Map<string, number>();
    for (const row of countRows) countMap.set(row.device_id, row.event_count);
    const windowMs = DEVICE_ONLINE_WINDOW_SECONDS * 1000;
    const devices: DeviceInfo[] = deviceRows.map((row) => {
      const ref = row.last_heartbeat_at ?? row.last_sync_at;
      let online = false;
      if (ref) {
        const diff = nowMs - Date.parse(ref);
        online = Number.isFinite(diff) && diff <= windowMs && diff >= -windowMs;
      }
      return {
        device_id: row.device_id,
        device_name: row.device_name ?? '',
        online,
        last_sync_at: row.last_sync_at,
        last_heartbeat_at: row.last_heartbeat_at,
        collector_version: row.collector_version ?? null,
        platform: row.platform ?? null,
        harnesses: harnessMap.get(row.device_id) ?? [],
        enabled_harnesses: parseEnabledHarnesses(row.enabled_harnesses ?? '[]'),
        event_count_30d: countMap.get(row.device_id) ?? 0,
        created_at: row.created_at,
      };
    });
    devices.sort((a, b) => {
      const byHeartbeat = compareIsoDesc(a.last_heartbeat_at, b.last_heartbeat_at);
      if (byHeartbeat !== 0) return byHeartbeat;
      const bySync = compareIsoDesc(a.last_sync_at, b.last_sync_at);
      if (bySync !== 0) return bySync;
      return b.created_at.localeCompare(a.created_at);
    });
    const response: DevicesResponse = {
      devices,
      online_window_seconds: DEVICE_ONLINE_WINDOW_SECONDS,
      generated_at: nowIso,
    };
    return c.json(response);
  });

  app.post('/api/v1/devices/heartbeat', async (c) => {
    const principal = authorize(c, authDeps, 'device');
    const tokenRow = principal.type === 'device' ? principal.token : null;
    const raw = await readJsonBody(c, { malformedStatus: 400, malformedCode: 'invalid_request' });
    let body;
    try {
      body = parseDeviceHeartbeatRequest(raw);
    } catch (err) {
      if (err instanceof ZodError) {
        throw new ApiError(400, 'invalid_request', 'Invalid heartbeat request', zodIssueDetails(err));
      }
      throw err;
    }
    const headerDeviceId = c.req.header('x-device-id')?.trim() || null;
    let deviceId: string;
    if (tokenRow) {
      if (tokenRow.deviceId) {
        if (headerDeviceId && headerDeviceId !== tokenRow.deviceId) {
          throw new ApiError(403, 'forbidden', 'X-Device-Id does not match the device bound to this token');
        }
        deviceId = tokenRow.deviceId;
      } else {
        if (!headerDeviceId) {
          throw new ApiError(422, 'validation_error', 'X-Device-Id header is required for an unbound device token', [
            { path: 'X-Device-Id', message: 'required' },
          ]);
        }
        bindDeviceToken(authDeps, tokenRow, headerDeviceId);
        deviceId = headerDeviceId;
      }
    } else {
      if (!headerDeviceId) {
        throw new ApiError(422, 'validation_error', 'X-Device-Id header is required', [
          { path: 'X-Device-Id', message: 'required' },
        ]);
      }
      deviceId = headerDeviceId;
    }
    const nowIso = deps.now().toISOString();
    const existing = deps.sqlite
      .prepare('SELECT device_id, device_name, platform, collector_version, token_id FROM devices WHERE device_id = ?')
      .get(deviceId) as
      | { device_id: string; device_name: string; platform: string | null; collector_version: string | null; token_id: string | null }
      | undefined;
    const platform = body.platform ?? existing?.platform ?? 'unknown';
    const collectorVersion = body.collector_version ?? existing?.collector_version ?? 'unknown';
    const deviceName = body.device_name || existing?.device_name || tokenRow?.deviceNameHint || '';
    deps.sqlite
      .prepare(
        "INSERT INTO devices (device_id, device_name, platform, collector_version, enabled_harnesses, token_id, last_heartbeat_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(device_id) DO UPDATE SET device_name = CASE WHEN excluded.device_name <> '' THEN excluded.device_name ELSE devices.device_name END, platform = excluded.platform, collector_version = excluded.collector_version, enabled_harnesses = excluded.enabled_harnesses, token_id = COALESCE(devices.token_id, excluded.token_id), last_heartbeat_at = excluded.last_heartbeat_at, updated_at = excluded.updated_at",
      )
      .run(
        deviceId,
        deviceName,
        platform,
        collectorVersion,
        JSON.stringify(body.harnesses),
        existing?.token_id ?? tokenRow?.tokenId ?? null,
        nowIso,
        nowIso,
        nowIso,
      );
    const response: DeviceHeartbeatResponse = { ok: true, device_id: deviceId, server_time: nowIso };
    return c.json(response);
  });

  app.get('/api/v1/budget/status', (c) => {
    authorize(c, authDeps, 'read');
    const tzOffsetMinutes = parseTzOffset(c.req.query('tz_offset_minutes'));
    const status = deps.budget.computeStatus(deps.now(), tzOffsetMinutes);
    return c.json(status);
  });

  app.get('/api/v1/admin/budget', (c) => {
    authorizeBudgetAdmin(c);
    return c.json(deps.budget.getAdminResponse());
  });

  app.put('/api/v1/admin/budget', async (c) => {
    authorizeBudgetAdmin(c);
    const raw = await readJsonBody(c, { maxBytes: MAX_BODY_BYTES, malformedStatus: 422, malformedCode: 'validation_error' });
    let config;
    try {
      config = parseBudgetConfig(raw);
    } catch (err) {
      if (err instanceof ZodError) {
        throw new ApiError(422, 'validation_error', 'Invalid budget configuration', zodIssueDetails(err));
      }
      throw err;
    }
    const response = deps.budget.saveConfig(config);
    deps.budget.broadcastStatus(deps.now());
    return c.json(response);
  });

  app.post('/api/v1/admin/budget/test', async (c) => {
    authorizeBudgetAdmin(c);
    const raw = await readJsonBody(c, { maxBytes: MAX_BODY_BYTES, malformedStatus: 422, malformedCode: 'validation_error' });
    let request;
    try {
      request = parseBudgetTestRequest(raw);
    } catch (err) {
      if (err instanceof ZodError) {
        throw new ApiError(422, 'validation_error', 'Invalid budget webhook test request', zodIssueDetails(err));
      }
      throw err;
    }
    const webhook =
      request.webhook ?? findWebhookById(deps.budget.getConfig().config, request.webhook_id ?? '');
    const result = await deps.budget.testWebhook(webhook);
    return c.json(result);
  });

  app.get('/api/v1/admin/tokens', (c) => {
    authorize(c, authDeps, 'admin');
    const response: TokenListResponse = { tokens: listApiTokens(authDeps).map(toApiTokenInfo) };
    return c.json(response);
  });

  app.post('/api/v1/admin/tokens', async (c) => {
    authorize(c, authDeps, 'admin');
    const raw = await readJsonBody(c, { maxBytes: MAX_BODY_BYTES, malformedStatus: 422, malformedCode: 'validation_error' });
    let request;
    try {
      request = parseCreateTokenRequest(raw);
    } catch (err) {
      if (err instanceof ZodError) {
        throw new ApiError(422, 'validation_error', 'Invalid token creation request', zodIssueDetails(err));
      }
      throw err;
    }
    const created = createApiToken(authDeps, request);
    return c.json(created, 201);
  });

  app.delete('/api/v1/admin/tokens/:id', (c) => {
    authorize(c, authDeps, 'admin');
    const id = c.req.param('id');
    const row = revokeApiToken(authDeps, id);
    return c.json({ revoked: true, id: row.tokenId });
  });

  // Destructive maintenance endpoint: removes the stored usage events of one device so the collector
  // can re-ingest them with corrected vendor attribution or pricing. Devices, tokens, the catalog and
  // the ingest audit log are kept. The collector's local state must be reset separately to rescan.
  app.delete('/api/v1/admin/devices/:deviceId/events', (c) => {
    authorize(c, authDeps, 'admin');
    const deviceId = c.req.param('deviceId');
    if (!HEX64_RE.test(deviceId)) {
      throw new ApiError(422, 'validation_error', 'device_id must be a 64-character lowercase sha256 hex digest');
    }
    const result = deps.sqlite.prepare('DELETE FROM usage_events WHERE device_id = ?').run(deviceId);
    return c.json({ ok: true, device_id: deviceId, deleted_events: Number(result.changes ?? 0) });
  });

  app.get('/api/v1/stream/live', (c) => {
    authorizeSse(c, authDeps);
    const tz = parseTzOffset(c.req.query('tz_offset_minutes'));
    const catalog = loadCatalog(deps.sqlite);
    const response = streamSSE(c, async (stream) => {
      await stream.write('retry: 5000\n\n');
      const conn = deps.hub.add({
        tzOffsetMinutes: tz,
        write: async (event, data) => {
          await stream.writeSSE({ event, data: JSON.stringify(data) });
        },
        close: () => {
          void stream.close();
        },
      });
      const cleanup = () => {
        deps.hub.remove(conn.id);
      };
      stream.onAbort(cleanup);
      const onRequestAbort = () => {
        cleanup();
        try {
          stream.abort();
        } catch {
          // ignore
        }
      };
      if (c.req.raw.signal.aborted) onRequestAbort();
      else c.req.raw.signal.addEventListener('abort', onRequestAbort, { once: true });
      deps.hub.enqueue(conn, 'hello', {
        type: 'hello',
        at: deps.now().toISOString(),
        catalog_version: catalog.version,
      });
      try {
        while (!stream.aborted && !stream.closed) {
          await stream.sleep(500);
        }
      } finally {
        cleanup();
      }
    });
    response.headers.set('Content-Type', 'text/event-stream; charset=utf-8');
    response.headers.set('Cache-Control', 'no-cache, no-transform');
    response.headers.set('X-Accel-Buffering', 'no');
    return response;
  });

  app.notFound((c) => {
    const methods = knownMethodsForPath(c.req.path);
    if (methods.length > 0 && !methods.includes(c.req.method)) {
      c.header('Allow', methods.join(', '));
      return c.json(errorResponseBody('method_not_allowed', 'Method not allowed'), 405);
    }
    const webRoot = deps.config.webRoot ?? null;
    const method = c.req.method;
    if (
      webRoot &&
      (method === 'GET' || method === 'HEAD') &&
      !c.req.path.startsWith('/api/') &&
      c.req.path !== '/health'
    ) {
      const asset = readStaticAsset(webRoot, c.req.path);
      if (asset) {
        const headers = new Headers({
          'Content-Type': asset.contentType,
          'Cache-Control': asset.cacheControl,
          'X-Content-Type-Options': 'nosniff',
        });
        return new Response(method === 'HEAD' ? null : new Uint8Array(asset.body), { status: 200, headers });
      }
    }
    return c.json(errorResponseBody('not_found', 'Not found'), 404);
  });

  app.onError((err, c) => handleError(err, c));
}
