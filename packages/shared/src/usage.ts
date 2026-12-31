import type { TokenTotals } from './types.js';

/** Raw token counters of one metered request/record, before canonical normalization. */
export interface TokenCountInput {
  /** Non-cached prompt input tokens as reported by the harness (or total when `inputIncludesCached`). */
  input?: number;
  /** Generated tokens as reported by the harness. */
  output?: number;
  cacheRead?: number;
  cacheWrite?: number;
  /** Reasoning / thinking tokens reported by the harness. */
  reasoning?: number;
  /** True when the harness's `input` already INCLUDES cacheRead and cacheWrite (e.g. Codex). */
  inputIncludesCached?: boolean;
  /** False when the harness reports reasoning SEPARATELY from output (e.g. OpenCode); default true. */
  reasoningIncludedInOutput?: boolean;
  /** True when the harness omitted the breakdown and only a grand total is trustworthy. */
  unclassified?: boolean;
  /** Harness-reported grand total (kept as-is when `unclassified` is true). */
  reportedTotal?: number;
}

function nonNegInt(value: number | undefined): number {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) return 0;
  return Math.min(Math.floor(value), 1_000_000_000_000);
}

/**
 * Normalize raw harness counters into the canonical TokenPulse invariants:
 * - input_tokens excludes cache_read and cache_write;
 * - output_tokens includes reasoning tokens (reasoning_tokens is an informational subset);
 * - total_tokens = input + output + cache_read + cache_write;
 * - unclassified events preserve the reported grand total (>= sum of partial components).
 */
export function normalizeTokenCounts(raw: TokenCountInput): TokenTotals {
  const cacheRead = nonNegInt(raw.cacheRead);
  const cacheWrite = nonNegInt(raw.cacheWrite);
  let input = nonNegInt(raw.input);
  if (raw.inputIncludesCached) input = Math.max(0, input - cacheRead - cacheWrite);
  const reasoning = nonNegInt(raw.reasoning);
  let output = nonNegInt(raw.output);
  if (raw.reasoningIncludedInOutput === false) {
    output += reasoning;
  } else {
    output = Math.max(output, reasoning);
  }
  const componentsSum = input + output + cacheRead + cacheWrite;
  const unclassified = raw.unclassified === true;
  const reportedTotal = nonNegInt(raw.reportedTotal);
  const total = unclassified ? Math.max(reportedTotal, componentsSum) : componentsSum;
  return {
    input_tokens: input,
    output_tokens: output,
    cache_read_tokens: cacheRead,
    cache_write_tokens: cacheWrite,
    reasoning_tokens: Math.min(reasoning, output),
    total_tokens: total,
    is_unclassified_breakdown: unclassified,
  };
}
