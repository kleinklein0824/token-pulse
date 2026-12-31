import { serve } from '@hono/node-server';
import { createServerContext } from './app.js';
import { loadConfig } from './config.js';

function main(): void {
  const config = loadConfig(process.env);
  const ctx = createServerContext(config);
  const server = serve(
    { fetch: ctx.app.fetch, port: config.port, hostname: config.host },
    (info) => {
      console.log(
        '[token-pulse] listening on http://' + info.address + ':' + String(info.port) + ' (db: ' + config.databasePath + ')',
      );
    },
  );
  let shuttingDown = false;
  const shutdown = (signal: string): void => {
    if (shuttingDown) return;
    shuttingDown = true;
    console.log('[token-pulse] received ' + signal + ', shutting down');
    ctx.hub.closeAll();
    const force = setTimeout(() => {
      ctx.close();
      process.exit(0);
    }, 3000);
    force.unref();
    server.close(() => {
      clearTimeout(force);
      ctx.close();
      process.exit(0);
    });
  };
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));
  server.on('error', (err: Error) => {
    console.error('[token-pulse] server error: ' + err.message);
    ctx.close();
    process.exit(1);
  });
}

main();
