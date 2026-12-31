import { mkdirSync } from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { drizzle, type BetterSQLite3Database } from 'drizzle-orm/better-sqlite3';
import { resolveMigrationsDir } from '../config.js';
import { runMigrations } from './migrate.js';
import * as schema from './schema.js';

export type AppDb = BetterSQLite3Database<typeof schema>;

export interface DbHandle {
  db: AppDb;
  sqlite: Database.Database;
  close(): void;
}

export interface CreateDbOptions {
  migrationsDir?: string;
  /** When set, the DB file is opened with these PRAGMAs and migrations applied. */
  migrate?: boolean;
}

export function createDb(databasePath: string, options: CreateDbOptions = {}): DbHandle {
  if (databasePath !== ':memory:') {
    const dir = path.dirname(databasePath);
    if (dir && dir !== '.') mkdirSync(dir, { recursive: true });
  }
  const sqlite = new Database(databasePath);
  sqlite.pragma('journal_mode = WAL');
  sqlite.pragma('synchronous = NORMAL');
  sqlite.pragma('foreign_keys = ON');
  sqlite.pragma('busy_timeout = 5000');
  sqlite.pragma('wal_autocheckpoint = 1000');
  if (options.migrate !== false) {
    runMigrations(sqlite, options.migrationsDir ?? resolveMigrationsDir());
  }
  const db = drizzle(sqlite, { schema });
  return {
    db,
    sqlite,
    close() {
      try {
        sqlite.close();
      } catch {
        // already closed
      }
    },
  };
}
