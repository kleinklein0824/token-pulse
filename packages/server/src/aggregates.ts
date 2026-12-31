import type Database from 'better-sqlite3';
import {
  cacheHitRate,
  effectiveCostPerMillion,
  inputOutputRatio,
  resolveRatesForTier,
  type Aggregates,
  type CatalogConfig,
  type HarnessModelUsage,
  type HarnessOverviewItem,
  type HarnessVendorUsage,
  type ModelVendorCell,
  type TrendPoint,
} from '@token-pulse/shared';

export function round6(value: number): number {
  return Math.round((value + Number.EPSILON) * 1_000_000) / 1_000_000;
}

/** Raw grouped row returned by the aggregation SQL. */
export interface GroupRow {
  canonical_model: string;
  provider_vendor: string;
  provider_type: string | null;
  model_family: string | null;
  harness_id?: string | null;
  bucket?: string | null;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  total_tokens: number;
  unclassified_tokens: number;
  pricing_tier?: string | null;
  c_input: number;
  c_output: number;
  c_cache_read: number;
  c_cache_write: number;
  event_count: number;
}

export const GROUP_BASE_SELECT = `
  canonical_model AS canonical_model,
  provider_vendor AS provider_vendor,
  MAX(provider_type) AS provider_type,
  MAX(model_family) AS model_family,
  SUM(input_tokens) AS input_tokens,
  SUM(output_tokens) AS output_tokens,
  SUM(cache_read_tokens) AS cache_read_tokens,
  SUM(cache_write_tokens) AS cache_write_tokens,
  SUM(reasoning_tokens) AS reasoning_tokens,
  SUM(total_tokens) AS total_tokens,
  SUM(CASE WHEN is_unclassified_breakdown = 1 THEN total_tokens ELSE 0 END) AS unclassified_tokens,
  SUM(CASE WHEN is_unclassified_breakdown = 1 THEN 0 ELSE input_tokens END) AS c_input,
  SUM(CASE WHEN is_unclassified_breakdown = 1 THEN 0 ELSE output_tokens END) AS c_output,
  SUM(CASE WHEN is_unclassified_breakdown = 1 THEN 0 ELSE cache_read_tokens END) AS c_cache_read,
  SUM(CASE WHEN is_unclassified_breakdown = 1 THEN 0 ELSE cache_write_tokens END) AS c_cache_write,
  pricing_tier AS pricing_tier,
  COUNT(*) AS event_count
`;

export interface GroupQuery {
  selectExtra?: string;
  selectParams?: unknown[];
  whereClause: string;
  whereParams: unknown[];
  groupBy: string;
  orderBy?: string;
}

export function queryGroups(sqlite: Database.Database, query: GroupQuery): GroupRow[] {
  const extra = query.selectExtra ? `, ${query.selectExtra}` : '';
  const order = query.orderBy ? ` ORDER BY ${query.orderBy}` : '';
  const sql = `SELECT ${GROUP_BASE_SELECT}${extra} FROM usage_events WHERE ${query.whereClause} GROUP BY ${query.groupBy}${order}`;
  const stmt = sqlite.prepare(sql);
  return stmt.all(...(query.selectParams ?? []), ...query.whereParams) as GroupRow[];
}

/** Cost (unrounded) and pricing match flag for one (model, vendor, time tier) group under the current catalog. */
export function groupCost(catalog: CatalogConfig, row: Pick<GroupRow, 'canonical_model' | 'provider_vendor' | 'c_input' | 'c_output' | 'c_cache_read' | 'c_cache_write' | 'unclassified_tokens' | 'pricing_tier'>): {
  cost: number;
  priced: boolean;
} {
  const resolved = resolveRatesForTier(catalog, row.canonical_model, row.provider_vendor, row.pricing_tier ?? 'default');
  if (!resolved) return { cost: 0, priced: false };
  const r = resolved.rates;
  const usd =
    (row.c_input * r.input_per_mtok +
      row.c_output * r.output_per_mtok +
      row.c_cache_read * r.cache_read_per_mtok +
      row.c_cache_write * r.cache_write_per_mtok +
      row.unclassified_tokens * r.input_per_mtok) /
    1_000_000;
  return { cost: Math.max(0, usd), priced: true };
}

export function emptyAggregates(): Aggregates {
  return {
    total_tokens: 0,
    input_tokens: 0,
    output_tokens: 0,
    cache_read_tokens: 0,
    cache_write_tokens: 0,
    reasoning_tokens: 0,
    unclassified_tokens: 0,
    event_count: 0,
    estimated_cost_usd: 0,
    priced_event_count: 0,
    cache_hit_rate: null,
    input_output_ratio: null,
  };
}

interface Sums {
  total_tokens: number;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  reasoning_tokens: number;
  unclassified_tokens: number;
  event_count: number;
  costRaw: number;
  priced_event_count: number;
}

function emptySums(): Sums {
  return {
    total_tokens: 0,
    input_tokens: 0,
    output_tokens: 0,
    cache_read_tokens: 0,
    cache_write_tokens: 0,
    reasoning_tokens: 0,
    unclassified_tokens: 0,
    event_count: 0,
    costRaw: 0,
    priced_event_count: 0,
  };
}

function addRowToSums(catalog: CatalogConfig, sums: Sums, row: GroupRow): void {
  sums.total_tokens += row.total_tokens;
  sums.input_tokens += row.input_tokens;
  sums.output_tokens += row.output_tokens;
  sums.cache_read_tokens += row.cache_read_tokens;
  sums.cache_write_tokens += row.cache_write_tokens;
  sums.reasoning_tokens += row.reasoning_tokens;
  sums.unclassified_tokens += row.unclassified_tokens;
  sums.event_count += row.event_count;
  const { cost, priced } = groupCost(catalog, row);
  sums.costRaw += cost;
  if (priced) sums.priced_event_count += row.event_count;
}

function sumsToAggregates(sums: Sums): Aggregates {
  const hit = cacheHitRate(sums.input_tokens, sums.cache_read_tokens, sums.cache_write_tokens);
  const ratio = inputOutputRatio(sums.input_tokens, sums.output_tokens);
  return {
    total_tokens: sums.total_tokens,
    input_tokens: sums.input_tokens,
    output_tokens: sums.output_tokens,
    cache_read_tokens: sums.cache_read_tokens,
    cache_write_tokens: sums.cache_write_tokens,
    reasoning_tokens: sums.reasoning_tokens,
    unclassified_tokens: sums.unclassified_tokens,
    event_count: sums.event_count,
    estimated_cost_usd: round6(sums.costRaw),
    priced_event_count: sums.priced_event_count,
    cache_hit_rate: hit === null ? null : round6(hit),
    input_output_ratio: ratio === null ? null : round6(ratio),
  };
}

/** Aggregate a list of grouped rows (all under the current catalog) into Aggregates. */
export function aggregatesFromGroups(groups: GroupRow[], catalog: CatalogConfig): Aggregates {
  const sums = emptySums();
  for (const row of groups) addRowToSums(catalog, sums, row);
  return sumsToAggregates(sums);
}

export function aggregateForWhere(
  sqlite: Database.Database,
  catalog: CatalogConfig,
  whereClause: string,
  whereParams: unknown[],
): Aggregates {
  const rows = queryGroups(sqlite, {
    whereClause,
    whereParams,
    groupBy: 'canonical_model, provider_vendor, pricing_tier',
  });
  return aggregatesFromGroups(rows, catalog);
}

/** Build TrendPoints for the given buckets, computing cost per (bucket, model, vendor) group. */
export function trendsFromGroups(
  groups: GroupRow[],
  catalog: CatalogConfig,
  buckets: string[],
): TrendPoint[] {
  const byBucket = new Map<string, Sums>();
  for (const bucket of buckets) byBucket.set(bucket, emptySums());
  for (const row of groups) {
    const key = row.bucket ?? '';
    const sums = byBucket.get(key);
    if (!sums) continue;
    addRowToSums(catalog, sums, row);
  }
  const points: TrendPoint[] = [];
  for (const key of buckets) {
    const sums = byBucket.get(key) ?? emptySums();
    points.push({
      key,
      total_tokens: sums.total_tokens,
      input_tokens: sums.input_tokens,
      output_tokens: sums.output_tokens,
      cache_read_tokens: sums.cache_read_tokens,
      cache_write_tokens: sums.cache_write_tokens,
      reasoning_tokens: sums.reasoning_tokens,
      estimated_cost_usd: round6(sums.costRaw),
      event_count: sums.event_count,
    });
  }
  return points;
}

export interface HarnessOverviewComputation {
  overall: Aggregates;
  harnesses: HarnessOverviewItem[];
}

/**
 * Harness-first aggregation. Expects rows grouped by (harness_id, canonical_model, provider_vendor),
 * so cost can be recomputed per model/vendor group and rolled up consistently.
 */
export function buildHarnessOverview(rows: GroupRow[], catalog: CatalogConfig): HarnessOverviewComputation {
  const overall = aggregatesFromGroups(rows, catalog);
  const byHarness = new Map<string, GroupRow[]>();
  for (const row of rows) {
    const id = row.harness_id ?? 'unknown';
    const list = byHarness.get(id);
    if (list) list.push(row);
    else byHarness.set(id, [row]);
  }
  const harnesses: HarnessOverviewItem[] = [];
  for (const [harnessId, hRows] of byHarness) {
    const agg = aggregatesFromGroups(hRows, catalog);
    const tokenShare = overall.total_tokens > 0 ? round6(agg.total_tokens / overall.total_tokens) : 0;

    const modelMap = new Map<string, { rows: GroupRow[]; family: string; total: number; cost: number; events: number }>();
    for (const row of hRows) {
      let entry = modelMap.get(row.canonical_model);
      if (!entry) {
        entry = {
          rows: [],
          family: row.model_family ?? '',
          total: 0,
          cost: 0,
          events: 0,
        };
        modelMap.set(row.canonical_model, entry);
      }
      entry.rows.push(row);
      entry.total += row.total_tokens;
      entry.events += row.event_count;
      entry.cost += groupCost(catalog, row).cost;
    }
    const models: HarnessModelUsage[] = Array.from(modelMap.entries())
      .map(([canonicalModel, entry]) => ({
        canonical_model: canonicalModel,
        model_family: entry.family,
        total_tokens: entry.total,
        token_share: agg.total_tokens > 0 ? round6(entry.total / agg.total_tokens) : 0,
        estimated_cost_usd: round6(entry.cost),
        event_count: entry.events,
      }))
      .sort((a, b) => b.total_tokens - a.total_tokens || a.canonical_model.localeCompare(b.canonical_model));

    const vendorMap = new Map<
      string,
      { providerType: string; total: number; cost: number; events: number }
    >();
    for (const row of hRows) {
      let entry = vendorMap.get(row.provider_vendor);
      if (!entry) {
        entry = { providerType: row.provider_type ?? 'unknown', total: 0, cost: 0, events: 0 };
        vendorMap.set(row.provider_vendor, entry);
      }
      entry.total += row.total_tokens;
      entry.events += row.event_count;
      entry.cost += groupCost(catalog, row).cost;
    }
    const vendors: HarnessVendorUsage[] = Array.from(vendorMap.entries())
      .map(([vendor, entry]) => ({
        provider_vendor: vendor,
        provider_type: entry.providerType as HarnessVendorUsage['provider_type'],
        total_tokens: entry.total,
        token_share: agg.total_tokens > 0 ? round6(entry.total / agg.total_tokens) : 0,
        estimated_cost_usd: round6(entry.cost),
        event_count: entry.events,
      }))
      .sort((a, b) => b.total_tokens - a.total_tokens || a.provider_vendor.localeCompare(b.provider_vendor));

    harnesses.push({
      harness_id: harnessId,
      ...agg,
      token_share: tokenShare,
      models,
      vendors,
    });
  }
  harnesses.sort((a, b) => b.total_tokens - a.total_tokens || a.harness_id.localeCompare(b.harness_id));
  return { overall, harnesses };
}

export interface ModelVendorsComputation {
  overall: Aggregates;
  vendors: ModelVendorCell[];
  model_family: string | null;
}

/** Model × vendor matrix from rows grouped by (provider_vendor, canonical_model). */
export function buildModelVendors(
  rows: GroupRow[],
  catalog: CatalogConfig,
  harnessRows: Array<{ provider_vendor: string; harness_id: string; total_tokens: number }>,
): ModelVendorsComputation {
  const overall = aggregatesFromGroups(rows, catalog);
  const harnessesByVendor = new Map<string, Array<{ harness_id: string; tokens: number }>>();
  for (const hr of harnessRows) {
    const list = harnessesByVendor.get(hr.provider_vendor) ?? [];
    list.push({ harness_id: hr.harness_id, tokens: hr.total_tokens });
    harnessesByVendor.set(hr.provider_vendor, list);
  }
  const byVendor = new Map<string, GroupRow[]>();
  for (const row of rows) {
    const list = byVendor.get(row.provider_vendor);
    if (list) list.push(row);
    else byVendor.set(row.provider_vendor, [row]);
  }
  const vendors: ModelVendorCell[] = Array.from(byVendor.entries())
    .map(([providerVendor, vendorRows]) => {
      const first = vendorRows[0] as GroupRow;
      const agg = aggregatesFromGroups(vendorRows, catalog);
      const costRaw = vendorRows.reduce((sum, row) => sum + groupCost(catalog, row).cost, 0);
      const tokenShare = overall.total_tokens > 0 ? round6(agg.total_tokens / overall.total_tokens) : 0;
      const harnessList = (harnessesByVendor.get(providerVendor) ?? [])
        .slice()
        .sort((a, b) => b.tokens - a.tokens || a.harness_id.localeCompare(b.harness_id))
        .map((h) => h.harness_id);
      const cell: ModelVendorCell = {
        provider_vendor: providerVendor,
        provider_type: (first.provider_type ?? 'unknown') as ModelVendorCell['provider_type'],
        ...agg,
        token_share: tokenShare,
        effective_cost_per_mtok: effectiveCostPerMillion(costRaw, agg.total_tokens),
        harnesses: Array.from(new Set(harnessList)),
      };
      return cell;
    })
    .sort((a, b) => b.total_tokens - a.total_tokens || a.provider_vendor.localeCompare(b.provider_vendor));
  const firstFamily = rows.find((r) => r.model_family)?.model_family ?? null;
  return { overall, vendors, model_family: firstFamily };
}
