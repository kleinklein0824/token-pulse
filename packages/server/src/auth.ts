import { randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';
import type { Context } from 'hono';
import { eq } from 'drizzle-orm';
import {
  sha256Hex,
  type ApiTokenInfo,
  type CreateTokenRequest,
  type CreateTokenResponse,
  type TokenKind,
} from '@token-pulse/shared';
import { apiTokens } from './db/schema.js';
import type { AppDb } from './db/client.js';
import { ApiError } from './errors.js';

export interface AuthDeps {
  db: AppDb;
  adminKey: string;
  now: () => Date;
}

export type ApiTokenRow = typeof apiTokens.$inferSelect;

export type Principal =
  | { type: 'admin' }
  | { type: 'read'; token: ApiTokenRow }
  | { type: 'device'; token: ApiTokenRow };

export type AuthKind = 'read' | 'device' | 'admin';

export function verifyAdminKey(provided: string | null | undefined, adminKey: string): boolean {
  if (!provided) return false;
  const a = Buffer.from(sha256Hex(provided), 'hex');
  const b = Buffer.from(sha256Hex(adminKey), 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}

export function parseBearerToken(c: Context): string | null {
  const header = c.req.header('authorization');
  if (!header) return null;
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match?.[1]?.trim() || null;
}

export function generateTokenValue(kind: TokenKind): string {
  return (kind === 'device' ? 'tp_dev_' : 'tp_rd_') + randomBytes(32).toString('base64url');
}

export function toApiTokenInfo(row: ApiTokenRow): ApiTokenInfo {
  return {
    id: row.tokenId,
    kind: row.kind as TokenKind,
    label: row.label ?? null,
    device_id: row.deviceId ?? null,
    created_at: row.createdAt,
    revoked_at: row.revokedAt ?? null,
    last_used_at: row.lastUsedAt ?? null,
  };
}

export function lookupActiveToken(deps: AuthDeps, rawToken: string): ApiTokenRow | null {
  const hash = sha256Hex(rawToken);
  const row = deps.db.select().from(apiTokens).where(eq(apiTokens.tokenHash, hash)).get();
  if (!row || row.revokedAt) return null;
  return row;
}

function touchLastUsed(deps: AuthDeps, row: ApiTokenRow): void {
  const now = deps.now();
  if (!row.lastUsedAt || now.getTime() - Date.parse(row.lastUsedAt) > 60_000) {
    const iso = now.toISOString();
    deps.db.update(apiTokens).set({ lastUsedAt: iso }).where(eq(apiTokens.tokenId, row.tokenId)).run();
    row.lastUsedAt = iso;
  }
}

function principalFromToken(deps: AuthDeps, row: ApiTokenRow, expected: 'read' | 'device'): Principal {
  if (row.kind !== expected) {
    throw new ApiError(403, 'forbidden', `This token kind (${row.kind}) is not allowed for this endpoint`);
  }
  touchLastUsed(deps, row);
  return expected === 'read' ? { type: 'read', token: row } : { type: 'device', token: row };
}

/** Authorize a REST request against the auth matrix in DESIGN.md §9.1. */
export function authorize(
  c: Context,
  deps: AuthDeps,
  expected: AuthKind,
  opts: { allowDevice?: boolean } = {},
): Principal {
  const adminHeader = c.req.header('x-admin-key');
  if (expected === 'admin') {
    if (adminHeader === undefined || !verifyAdminKey(adminHeader.trim(), deps.adminKey)) {
      throw new ApiError(401, 'unauthorized', 'A valid X-Admin-Key header is required');
    }
    return { type: 'admin' };
  }
  if (adminHeader !== undefined) {
    if (!verifyAdminKey(adminHeader.trim(), deps.adminKey)) {
      throw new ApiError(401, 'unauthorized', 'Invalid X-Admin-Key');
    }
    return { type: 'admin' };
  }
  const bearer = parseBearerToken(c);
  if (!bearer) {
    throw new ApiError(401, 'unauthorized', 'Missing Authorization: Bearer token');
  }
  const row = lookupActiveToken(deps, bearer);
  if (!row) {
    throw new ApiError(401, 'unauthorized', 'Invalid or revoked token');
  }
  // Device tokens may read a few shared, non-sensitive GET endpoints (for example the
  // normalization/pricing catalog that collectors cache) when explicitly allowed.
  if (expected === 'read' && opts.allowDevice === true && row.kind === 'device') {
    touchLastUsed(deps, row);
    return { type: 'device', token: row };
  }
  return principalFromToken(deps, row, expected);
}

/**
 * Authorize the SSE endpoint: Authorization Bearer token, ?token= query
 * parameter (EventSource compatibility) or X-Admin-Key.
 */
export function authorizeSse(c: Context, deps: AuthDeps): Principal {
  const adminHeader = c.req.header('x-admin-key');
  if (adminHeader !== undefined) {
    if (!verifyAdminKey(adminHeader.trim(), deps.adminKey)) {
      throw new ApiError(401, 'unauthorized', 'Invalid X-Admin-Key');
    }
    return { type: 'admin' };
  }
  const raw = parseBearerToken(c) ?? c.req.query('token') ?? null;
  if (!raw) {
    throw new ApiError(401, 'unauthorized', 'Missing read token');
  }
  const row = lookupActiveToken(deps, raw);
  if (!row) {
    throw new ApiError(401, 'unauthorized', 'Invalid or revoked token');
  }
  return principalFromToken(deps, row, 'read');
}

export function listApiTokens(deps: AuthDeps): ApiTokenRow[] {
  return deps.db.select().from(apiTokens).all();
}

export function createApiToken(deps: AuthDeps, request: CreateTokenRequest): CreateTokenResponse {
  const nowIso = deps.now().toISOString();
  const tokenId = randomUUID();
  const token = generateTokenValue(request.kind);
  // Device tokens are never pre-bound to a server-invented device id: the device id is
  // derived from the collector's per-device salt and binds this token on first
  // heartbeat/ingest through X-Device-Id. device_name is kept only as a display-name hint.
  const row: ApiTokenRow = {
    tokenId,
    kind: request.kind,
    tokenHash: sha256Hex(token),
    label: request.label ?? null,
    deviceId: null,
    deviceNameHint: request.kind === 'device' ? request.device_name ?? null : null,
    createdAt: nowIso,
    revokedAt: null,
    lastUsedAt: null,
  };
  deps.db.insert(apiTokens).values(row).run();
  return { token, token_info: toApiTokenInfo(row) };
}

export function revokeApiToken(deps: AuthDeps, tokenId: string): ApiTokenRow {
  const row = deps.db.select().from(apiTokens).where(eq(apiTokens.tokenId, tokenId)).get();
  if (!row) throw new ApiError(404, 'not_found', 'Token not found');
  if (!row.revokedAt) {
    const iso = deps.now().toISOString();
    deps.db.update(apiTokens).set({ revokedAt: iso }).where(eq(apiTokens.tokenId, tokenId)).run();
    row.revokedAt = iso;
  }
  return row;
}

/** Bind an unbound device token to its device id on first use. */
export function bindDeviceToken(deps: AuthDeps, row: ApiTokenRow, deviceId: string): void {
  if (row.deviceId && row.deviceId !== deviceId) {
    throw new ApiError(403, 'forbidden', 'Device token is bound to a different device');
  }
  if (!row.deviceId) {
    row.deviceId = deviceId;
    deps.db.update(apiTokens).set({ deviceId }).where(eq(apiTokens.tokenId, row.tokenId)).run();
  }
}
