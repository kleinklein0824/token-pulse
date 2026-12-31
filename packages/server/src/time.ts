import { TIME_RANGES, type RangeInfo, type TimeRange } from '@token-pulse/shared';
import { ApiError } from './errors.js';

export const DAY_MS = 86_400_000;

export function formatDateUTC(date: Date): string {
  return date.toISOString().slice(0, 10);
}

export function parseDateUTC(value: string): Date {
  return new Date(`${value}T00:00:00.000Z`);
}

export function isValidDateString(value: unknown): value is string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const d = parseDateUTC(value);
  return !Number.isNaN(d.getTime()) && formatDateUTC(d) === value;
}

export function addDays(dateStr: string, days: number): string {
  return formatDateUTC(new Date(parseDateUTC(dateStr).getTime() + days * DAY_MS));
}

export function daysBetween(from: string, to: string): number {
  return Math.round((parseDateUTC(to).getTime() - parseDateUTC(from).getTime()) / DAY_MS);
}

export function listDates(from: string, to: string): string[] {
  const out: string[] = [];
  const span = daysBetween(from, to);
  for (let i = 0; i <= span; i += 1) out.push(addDays(from, i));
  return out;
}

export function parseTzOffset(raw: string | undefined): number {
  if (raw === undefined || raw === '') return 0;
  if (!/^-?\d+$/.test(raw)) {
    throw new ApiError(422, 'validation_error', 'tz_offset_minutes must be an integer', [
      { path: 'tz_offset_minutes', message: 'must be an integer' },
    ]);
  }
  const tz = Number(raw);
  if (!Number.isInteger(tz) || tz < -720 || tz > 840) {
    throw new ApiError(422, 'validation_error', 'tz_offset_minutes must be between -720 and 840', [
      { path: 'tz_offset_minutes', message: 'must be between -720 and 840' },
    ]);
  }
  return tz;
}

/** SQLite strftime modifier for shifting UTC timestamps into a fixed local offset. */
export function tzModifier(tzOffsetMinutes: number): string {
  return (tzOffsetMinutes >= 0 ? '+' : '') + String(tzOffsetMinutes) + ' minutes';
}

export interface UtcBounds {
  /** Inclusive lower bound as canonical ISO UTC text. */
  fromUtc: string;
  /** Exclusive upper bound as canonical ISO UTC text. */
  toUtcExclusive: string;
}

/**
 * Convert inclusive local calendar dates (at a fixed UTC offset) into the
 * half-open UTC instant window [fromUtc, toUtcExclusive). All aggregation
 * filters use absolute timestamps so changing the viewer's timezone re-buckets
 * history without ever dropping or double counting records.
 */
export function localDateBoundsUtc(from: string, to: string, tzOffsetMinutes = 0): UtcBounds {
  const offsetMs = tzOffsetMinutes * 60_000;
  const fromMs = parseDateUTC(from).getTime() - offsetMs;
  const toMs = parseDateUTC(to).getTime() + DAY_MS - offsetMs;
  return {
    fromUtc: new Date(fromMs).toISOString(),
    toUtcExclusive: new Date(toMs).toISOString(),
  };
}

export interface ParsedRange {
  range: RangeInfo;
  /** True when the window covers exactly one local date (hourly trend applies). */
  singleDay: boolean;
  /** All inclusive local dates of the window, ascending. */
  dates: string[];
}

export function parseRange(query: Record<string, string | undefined>, now: Date = new Date()): ParsedRange {
  const raw = query.range ?? 'today';
  if (!(TIME_RANGES as readonly string[]).includes(raw)) {
    throw new ApiError(422, 'validation_error', `range must be one of ${TIME_RANGES.join(', ')}`, [
      { path: 'range', message: 'invalid range' },
    ]);
  }
  const preset = raw as TimeRange;
  const tz = parseTzOffset(query.tz_offset_minutes);
  const shifted = new Date(now.getTime() + tz * 60_000);
  const today = formatDateUTC(shifted);
  let from: string;
  let to: string;
  if (preset === 'today') {
    from = today;
    to = today;
  } else if (preset === '7d') {
    from = addDays(today, -6);
    to = today;
  } else if (preset === '30d') {
    from = addDays(today, -29);
    to = today;
  } else {
    if (!isValidDateString(query.from) || !isValidDateString(query.to)) {
      throw new ApiError(422, 'validation_error', 'range=custom requires valid from and to (YYYY-MM-DD)', [
        { path: 'from', message: 'valid YYYY-MM-DD date required' },
        { path: 'to', message: 'valid YYYY-MM-DD date required' },
      ]);
    }
    from = query.from;
    to = query.to;
    if (from > to) {
      throw new ApiError(422, 'validation_error', 'from must be less than or equal to to', [
        { path: 'from', message: 'from must be <= to' },
      ]);
    }
    if (daysBetween(from, to) + 1 > 366) {
      throw new ApiError(422, 'validation_error', 'custom range must not exceed 366 days', [
        { path: 'to', message: 'range span must be <= 366 days' },
      ]);
    }
  }
  return {
    range: { preset, from_date: from, to_date: to, tz_offset_minutes: tz },
    singleDay: from === to,
    dates: listDates(from, to),
  };
}

export interface QueryFilters {
  harness?: string[];
  model?: string[];
  vendor?: string[];
  device?: string[];
}

function parseList(raw: string | undefined): string[] | undefined {
  if (raw === undefined) return undefined;
  const parts = Array.from(
    new Set(
      raw
        .split(',')
        .map((s) => s.trim())
        .filter((s) => s.length > 0),
    ),
  );
  return parts.length > 0 ? parts.slice(0, 100) : undefined;
}

export function parseFilters(query: Record<string, string | undefined>): QueryFilters {
  const filters: QueryFilters = {};
  const harness = parseList(query.harness);
  const model = parseList(query.model);
  const vendor = parseList(query.vendor);
  const device = parseList(query.device);
  if (harness) filters.harness = harness;
  if (model) filters.model = model;
  if (vendor) filters.vendor = vendor;
  if (device) filters.device = device;
  return filters;
}

export interface SqlFilter {
  clause: string;
  params: unknown[];
}

export function buildFilterSql(filters: QueryFilters, from: string, to: string, tzOffsetMinutes = 0): SqlFilter {
  const bounds = localDateBoundsUtc(from, to, tzOffsetMinutes);
  const parts: string[] = ['timestamp_utc >= ?', 'timestamp_utc < ?'];
  const params: unknown[] = [bounds.fromUtc, bounds.toUtcExclusive];
  const addIn = (column: string, values: string[] | undefined): void => {
    if (!values || values.length === 0) return;
    parts.push(`${column} IN (${values.map(() => '?').join(',')})`);
    params.push(...values);
  };
  addIn('harness_id', filters.harness);
  addIn('canonical_model', filters.model);
  addIn('provider_vendor', filters.vendor);
  addIn('device_id', filters.device);
  return { clause: parts.join(' AND '), params };
}
