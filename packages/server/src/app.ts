import type { Database } from 'better-sqlite3';
import { Hono } from 'hono';
import { BudgetService } from './budget.js';
import { ensureDefaultCatalog } from './catalog.js';
import type { ServerConfig } from './config.js';
import type { AppDb } from './db/client.js';
import { createDb } from './db/client.js';
import { registerRoutes } from './routes.js';
import type { LocalLanController, LocalPairProvider, RouteDeps } from './routes.js';
import { SseHub } from './sse.js';

export interface ServerContextOptions {
  now?: () => Date;
  /** Start the 15-second SSE heartbeat timer (disable in tests when not needed). */
  startHeartbeat?: boolean;
  migrationsDir?: string;
  /** Supplies the read token for the loopback-only local pairing endpoint. */
  localPair?: LocalPairProvider;
  /** Switches the local server's LAN binding from the loopback-only settings API. */
  localLan?: LocalLanController;
  /** Injectable fetch used for budget webhook delivery (tests). */
  webhookFetch?: typeof fetch;
}

export interface ServerContext {
  app: Hono;
  deps: RouteDeps;
  hub: SseHub;
  close: () => void;
}

export function createApp(deps: RouteDeps): Hono {
  const app = new Hono();
  registerRoutes(app, deps);
  return app;
}

export function createServerContext(config: ServerConfig, options: ServerContextOptions = {}): ServerContext {
  const handle = createDb(config.databasePath, { migrationsDir: options.migrationsDir });
  ensureDefaultCatalog(handle.sqlite);
  const hub = new SseHub();
  if (options.startHeartbeat !== false) hub.startHeartbeat();
  const now = options.now ?? (() => new Date());
  const budget = new BudgetService({
    sqlite: handle.sqlite,
    config,
    hub,
    now,
    ...(options.webhookFetch ? { fetchImpl: options.webhookFetch } : {}),
  });
  const deps: RouteDeps = {
    db: handle.db,
    sqlite: handle.sqlite,
    config,
    hub,
    budget,
    now,
    ...(options.localPair ? { localPair: options.localPair } : {}),
    ...(options.localLan ? { localLan: options.localLan } : {}),
  };
  const app = createApp(deps);
  let closed = false;
  const close = (): void => {
    if (closed) return;
    closed = true;
    hub.stopHeartbeat();
    hub.closeAll();
    handle.close();
  };
  return { app, deps, hub, close };
}

export type { AppDb, Database };
