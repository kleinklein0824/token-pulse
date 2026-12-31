import Database from 'better-sqlite3';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CATALOG } from '@token-pulse/shared';
import { ensureDefaultCatalog, loadCatalog } from '../src/catalog.js';

function dbWithRow(catalog: unknown, version: number, updatedAt: string): Database.Database {
  const db = new Database(':memory:');
  db.exec(
    'CREATE TABLE catalog_config (id INTEGER PRIMARY KEY, version INTEGER NOT NULL, catalog_json TEXT NOT NULL, updated_at TEXT NOT NULL)',
  );
  db.prepare('INSERT INTO catalog_config (id, version, catalog_json, updated_at) VALUES (1, ?, ?, ?)').run(
    version,
    JSON.stringify(catalog),
    updatedAt,
  );
  return db;
}

describe('bundled catalog migration', () => {
  it('inserts the current default catalog when the table is empty', () => {
    const db = new Database(':memory:');
    db.exec('CREATE TABLE catalog_config (id INTEGER PRIMARY KEY, version INTEGER NOT NULL, catalog_json TEXT NOT NULL, updated_at TEXT NOT NULL)');
    ensureDefaultCatalog(db);
    const loaded = loadCatalog(db);
    expect(loaded).toEqual(DEFAULT_CATALOG);
    db.close();
  });

  it('upgrades an untouched legacy default row to the 2026-12-31 official catalog', () => {
    const legacy = { ...structuredClone(DEFAULT_CATALOG), updated_at: '2026-01-01T00:00:00.000Z' };
    delete (legacy.pricing as Record<string, unknown>)['gpt-6.3-astra'];
    const db = dbWithRow(legacy, 1, '2026-01-01T00:00:00.000Z');
    const loaded = loadCatalog(db);
    expect(loaded.updated_at).toBe(DEFAULT_CATALOG.updated_at);
    expect(loaded.pricing['gpt-6.3-astra']).toEqual(DEFAULT_CATALOG.pricing['gpt-6.3-astra']);
    expect(loaded.version).toBe(1);
    const row = db.prepare('SELECT version, updated_at FROM catalog_config WHERE id = 1').get() as { version: number; updated_at: string };
    expect(row).toEqual({ version: 1, updated_at: DEFAULT_CATALOG.updated_at });
    db.close();
  });

  it('never overwrites a catalog edited through the API', () => {
    const custom = structuredClone(DEFAULT_CATALOG);
    custom.version = 7;
    custom.updated_at = '2026-06-01T08:00:00.000Z';
    custom.pricing = { 'my-model': { default: { input_per_mtok: 1, output_per_mtok: 2, cache_read_per_mtok: 0, cache_write_per_mtok: 0 } } };
    const db = dbWithRow(custom, 7, custom.updated_at);
    const loaded = loadCatalog(db);
    expect(loaded).toEqual(custom);
    expect(loaded.version).toBe(7);
    db.close();
  });
});
