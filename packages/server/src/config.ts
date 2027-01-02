import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const SERVER_NAME = 'token-pulse';
export const SERVER_VERSION = '0.3.8';

export interface ServerConfig {
  port: number;
  host: string;
  databasePath: string;
  adminKey: string;
  corsOrigin: string | null;
  ingestRenormalize: boolean;
  nodeEnv: string;
  /** Optional directory with a built dashboard (Flutter web) to serve on non-API paths. */
  webRoot?: string | null;
  /** Enables the loopback-only local pairing endpoint (used by `token-pulse local`). */
  localMode?: boolean;
}

function parsePort(raw: string | undefined): number {
  if (!raw) return 8787;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1 || n > 65535) {
    throw new Error(`Invalid PORT: ${raw}`);
  }
  return n;
}

export function loadConfig(env: Record<string, string | undefined> = process.env): ServerConfig {
  const adminKey = (env.TOKEN_PULSE_ADMIN_KEY ?? '').trim();
  if (!adminKey) {
    throw new Error('TOKEN_PULSE_ADMIN_KEY is required (set a long random secret in the environment).');
  }
  const databasePath = env.DATABASE_PATH?.trim() || path.resolve(process.cwd(), 'data', 'tokenpulse.sqlite');
  const cors = env.CORS_ORIGIN?.trim();
  const webRoot = (env.WEB_ROOT ?? env.TOKEN_PULSE_WEB_DIR ?? '').trim();
  return {
    port: parsePort(env.PORT),
    host: env.HOST?.trim() || '0.0.0.0',
    databasePath,
    adminKey,
    corsOrigin: cors ? cors : null,
    ingestRenormalize: (env.INGEST_RENORMALIZE ?? 'on').toLowerCase() !== 'off',
    nodeEnv: env.NODE_ENV ?? 'development',
    webRoot: webRoot ? path.resolve(webRoot) : null,
    localMode: env.TOKEN_PULSE_LOCAL_MODE === '1',
  };
}

/** Resolve the migrations directory for both src (tsx/vitest) and compiled dist layouts. */
export function resolveMigrationsDir(): string {
  const candidates = [
    path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'migrations'),
    path.resolve(process.cwd(), 'migrations'),
  ];
  for (const candidate of candidates) {
    if (existsSync(candidate)) return candidate;
  }
  return candidates[0] as string;
}
