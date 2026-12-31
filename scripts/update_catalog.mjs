import fs from 'node:fs';

const file = 'packages/shared/src/catalog.ts';
const src = fs.readFileSync(file, 'utf8');
const normStart = src.indexOf('export const DEFAULT_NORMALIZATION');
const normObjStart = src.indexOf('{', normStart);
const normObjEnd = src.indexOf('\n};', normObjStart);
const norm = JSON.parse(src.slice(normObjStart, normObjEnd + 2));
const priceStart = src.indexOf('export const DEFAULT_PRICING');
const priceObjStart = src.indexOf('{', priceStart);
const priceObjEnd = src.indexOf('\n};', priceObjStart);
const pricing = JSON.parse(src.slice(priceObjStart, priceObjEnd + 2));

// ---------- Normalization rules ----------
function upsertRule(id, priority, pattern, canonical, family) {
  const existing = norm.rules.find((r) => r.id === id);
  const rule = { id, priority, pattern, canonical_model: canonical, model_family: family };
  if (existing) Object.assign(existing, rule);
  else norm.rules.push(rule);
}
// DeepSeek current generation
upsertRule('deepseek-v4.1-flash', 40, '^(?:deepseek-v4[.-]1-flash|deepseek-v4-flash(?:-vision-exp)?|deepseek-flash)$', 'deepseek-flash', 'deepseek-v4');
upsertRule('deepseek-v4-pro', 39, '^deepseek-v4-pro$', 'deepseek-v4-pro', 'deepseek-v4');
// Claude 5.x
upsertRule('claude-opus-5.6', 5, '^claude-opus-5[.-]6$', 'claude-opus-5.6', 'claude-5');
upsertRule('claude-opus-5.5', 6, '^claude-opus-5[.-]5$', 'claude-opus-5.5', 'claude-5');
upsertRule('claude-opus-5', 7, '^claude-opus-5$', 'claude-opus-5', 'claude-5');
upsertRule('claude-sonnet-5.6', 5, '^claude-sonnet-5[.-]6$', 'claude-sonnet-5.6', 'claude-5');
upsertRule('claude-sonnet-5.5', 6, '^claude-sonnet-5[.-]5$', 'claude-sonnet-5.5', 'claude-5');
upsertRule('claude-sonnet-5', 7, '^claude-sonnet-5$', 'claude-sonnet-5', 'claude-5');
upsertRule('claude-haiku-5.5', 8, '^claude-haiku-5[.-]5$', 'claude-haiku-5.5', 'claude-5');
upsertRule('claude-fable-5.2', 9, '^claude-fable-5[.-]2$', 'claude-fable-5.2', 'claude-5');
upsertRule('claude-fable-5.1', 10, '^claude-fable-5[.-]1$', 'claude-fable-5.1', 'claude-5');
upsertRule('claude-fable-5', 11, '^claude-fable-5$', 'claude-fable-5', 'claude-5');
// Gemini 4 / helium
upsertRule('gemini-4-neon', 35, '^gemini-4-neon$', 'gemini-4-neon', 'gemini-4');
upsertRule('gemini-4-hydrogen', 36, '^gemini-4-hydrogen$', 'gemini-4-hydrogen', 'gemini-4');
upsertRule('gemini-4-carbon', 37, '^gemini-4-carbon$', 'gemini-4-carbon', 'gemini-4');
upsertRule('gemini-helium', 38, '^gemini-helium$', 'gemini-helium', 'gemini-4');
// Kimi
upsertRule('kimi-k3.1-pro-highspeed', 49, '^kimi-k3[.-]1-pro-highspeed$', 'kimi-k3.1-pro-highspeed', 'kimi-k3');
upsertRule('kimi-k3.1-pro', 50, '^kimi-k3[.-]1-pro$', 'kimi-k3.1-pro', 'kimi-k3');
upsertRule('kimi-k3.2-flash', 51, '^kimi-k3[.-]2-flash$', 'kimi-k3.2-flash', 'kimi-k3');
upsertRule('kimi-k3', 52, '^kimi-k3$', 'kimi-k3', 'kimi-k3');
upsertRule('kimi-k2.7-code-highspeed', 53, '^kimi-k2[.-]7-code-highspeed$', 'kimi-k2.7-code-highspeed', 'kimi-k2');
upsertRule('kimi-k2.7-code', 54, '^kimi-k2[.-]7-code$', 'kimi-k2.7-code', 'kimi-k2');
upsertRule('kimi-k2.6', 55, '^kimi-k2[.-]6$', 'kimi-k2.6', 'kimi-k2');
upsertRule('kimi-k2-thinking', 56, '^kimi-k2(?:-\\d{4})?-thinking$', 'kimi-k2-thinking', 'kimi-k2');
upsertRule('kimi-k2', 57, '^kimi-k2(?:-\\d{4})?(?:-preview)?$', 'kimi-k2', 'kimi-k2');
// Qwen
upsertRule('qwen4-max', 58, '^qwen4[_-]max$', 'qwen4-max', 'qwen4');
upsertRule('qwen3.8-max', 59, '^qwen3[.-]8-max$', 'qwen3.8-max', 'qwen3');
upsertRule('qwen3.7-max', 59, '^qwen3[.-]7-max$', 'qwen3.7-max', 'qwen3');
upsertRule('qwen3-coder-flash', 59, '^qwen3-coder-flash$', 'qwen3-coder-flash', 'qwen3');
upsertRule('qwen3-coder', 60, '^qwen3-coder(?:-.*)?$', 'qwen3-coder', 'qwen3');
upsertRule('qwen3-max', 61, '^qwen3-max(?:-.*)?$', 'qwen3-max', 'qwen3');
// Zhipu
upsertRule('glm-5.4', 68, '^glm-5[.-]4$', 'glm-5.4', 'glm-5');
upsertRule('glm-5.3-flash', 69, '^glm-5[.-]3-flash$', 'glm-5.3-flash', 'glm-5');
upsertRule('glm-4.6', 70, '^glm-4[.-]6$', 'glm-4.6', 'glm-4');
upsertRule('glm-4.5', 71, '^glm-4[.-]5$', 'glm-4.5', 'glm-4');
// MiniMax
upsertRule('minimax-m4', 78, '^minimax-m4$', 'minimax-m4', 'minimax-m4');
upsertRule('minimax-m3.1-flash', 79, '^minimax-m3[.-]1-flash$', 'minimax-m3.1-flash', 'minimax-m3');
upsertRule('minimax-m2', 80, '^minimax-m2$', 'minimax-m2', 'minimax-m2');
// OpenAI GPT-6 / GPT-5.6 / GPT-5.4 / GPT-5.2 (official IDs, 2026-12-31)
upsertRule('gpt-6.3-astra', 12, '^gpt-6[.-]3-astra$', 'gpt-6.3-astra', 'gpt-6.3');
upsertRule('gpt-6.2-astra', 12, '^gpt-6[.-]2-astra$', 'gpt-6.2-astra', 'gpt-6.2');
upsertRule('gpt-6.2-sol', 13, '^gpt-6[.-]2-sol$', 'gpt-6.2-sol', 'gpt-6.2');
upsertRule('gpt-6.2-cyber', 13, '^gpt-6[.-]2-cyber$', 'gpt-6.2-cyber', 'gpt-6.2');
upsertRule('gpt-6.1-sol', 14, '^gpt-6[.-]1-sol$', 'gpt-6.1-sol', 'gpt-6.1');
upsertRule('gpt-6.1-terra', 14, '^gpt-6[.-]1-terra$', 'gpt-6.1-terra', 'gpt-6.1');
upsertRule('gpt-6-luna', 15, '^gpt-6-luna$', 'gpt-6-luna', 'gpt-6');
upsertRule('gpt-6-sol', 15, '^gpt-6-sol$', 'gpt-6-sol', 'gpt-6');
upsertRule('gpt-6-astra', 16, '^gpt-6-astra$', 'gpt-6-astra', 'gpt-6');
upsertRule('gpt-6-cyber', 16, '^gpt-6-cyber$', 'gpt-6-cyber', 'gpt-6');
upsertRule('gpt-5.6-sol', 17, '^gpt-5[.-]6-sol$', 'gpt-5.6-sol', 'gpt-5');
upsertRule('gpt-5.6-terra', 17, '^gpt-5[.-]6-terra$', 'gpt-5.6-terra', 'gpt-5');
upsertRule('gpt-5.6-luna', 17, '^gpt-5[.-]6-luna$', 'gpt-5.6-luna', 'gpt-5');
upsertRule('gpt-5.6-cyber', 17, '^gpt-5[.-]6-cyber$', 'gpt-5.6-cyber', 'gpt-5');
upsertRule('gpt-5.5', 18, '^gpt-5[.-]5$', 'gpt-5.5', 'gpt-5');
upsertRule('gpt-5.4-mini', 18, '^gpt-5[.-]4-mini$', 'gpt-5.4-mini', 'gpt-5');
upsertRule('gpt-5.4', 19, '^gpt-5[.-]4$', 'gpt-5.4', 'gpt-5');
upsertRule('gpt-5.2', 19, '^gpt-5[.-]2$', 'gpt-5.2', 'gpt-5');
// xAI Grok 4.x (official IDs, 2026-12-31)
upsertRule('grok-4.7', 10, '^grok-4[.-]7$', 'grok-4.7', 'grok-4');
upsertRule('grok-4.6', 10, '^grok-4[.-]6$', 'grok-4.6', 'grok-4');
upsertRule('grok-4.5', 10, '^grok-4[.-]5$', 'grok-4.5', 'grok-4');
upsertRule('grok-4.3', 10, '^grok-4[.-]3$', 'grok-4.3', 'grok-4');
// cleanModelName strips a trailing 4-digit suffix, so the canonical key drops the -0309 tag.
upsertRule('grok-4.20-multi-agent', 10, '^grok-4[.-]20-multi-agent(?:-0309)?$', 'grok-4.20-multi-agent', 'grok-4');
upsertRule('grok-4.20-0309-reasoning', 11, '^grok-4[.-]20-0309-reasoning$', 'grok-4.20-0309-reasoning', 'grok-4');
upsertRule('grok-4.20-0309-non-reasoning', 11, '^grok-4[.-]20-0309-non-reasoning$', 'grok-4.20-0309-non-reasoning', 'grok-4');
// Tencent Hunyuan official models (TokenHub, CNY converted)
upsertRule('hy4-flash', 85, '^hy4-flash$', 'hy4-flash', 'hy4');
upsertRule('hy4', 86, '^hy4$', 'hy4', 'hy4');

norm.rules.sort((a, b) => (a.priority ?? 0) - (b.priority ?? 0));

// ---------- Pricing ----------
const cacheWriteLegacy = 0;
// Remove unverified placeholder rows and obsolete keys replaced by current official IDs.
for (const ruleId of ['grok-4.20-multi-agent-0309']) {
  const idx = norm.rules.findIndex((r) => r.id === ruleId);
  if (idx >= 0) norm.rules.splice(idx, 1);
}
for (const key of ['deepseek-v4.1-flash', 'qwen3-coder', 'qwen3-max', 'minimax-m2', 'kimi-k2', 'kimi-k2-thinking', 'glm-4.5', 'grok-4.20-multi-agent-0309']) {
  delete pricing[key];
}
function rates(input, output, cacheRead, cacheWrite) {
  return { input_per_mtok: input, output_per_mtok: output, cache_read_per_mtok: cacheRead, cache_write_per_mtok: cacheWrite };
}
function setDefault(model, input, output, cacheRead, cacheWrite) {
  pricing[model] = { default: rates(input, output, cacheRead, cacheWrite) };
}

// Anthropic official USD per MTok (standard; 5m cache write; batch/fast not included)
setDefault('claude-opus-5', 5, 25, 0.5, 6.25);
setDefault('claude-opus-5.5', 4, 20, 0.2, 5);
setDefault('claude-opus-5.6', 4, 20, 0.2, 5);
setDefault('claude-sonnet-5', 2, 10, 0.2, 2.5);
setDefault('claude-sonnet-5.5', 2, 10, 0.1, 2.5);
setDefault('claude-sonnet-5.6', 2, 10, 0.1, 2.5);
setDefault('claude-haiku-5.5', 0.1, 0.5, 0.01, 0.125);
setDefault('claude-fable-5', 10, 50, 1, 12.5);
setDefault('claude-fable-5.1', 10, 50, 0.25, 12.5);
setDefault('claude-fable-5.2', 8, 40, 0.2, 10);
// glm-4.6 current Z.AI international official USD
setDefault('glm-4.6', 0.6, 2.2, 0.11, 0);
// Gemini 4
setDefault('gemini-4-neon', 3, 15, 0.15, 0);
setDefault('gemini-4-hydrogen', 1.5, 7.5, 0.075, 0);
setDefault('gemini-helium', 1.5, 7.5, 0.075, 0);
setDefault('gemini-4-carbon', 4, 20, 0.2, 0);

// China national holidays (off days, including weekends inside holiday blocks) 2026-2027.
function dateRange(start, end) {
  const out = [];
  const cur = new Date(start + 'T00:00:00Z');
  const last = new Date(end + 'T00:00:00Z');
  while (cur <= last) {
    out.push(cur.toISOString().slice(0, 10));
    cur.setUTCDate(cur.getUTCDate() + 1);
  }
  return out;
}
const holidayDates = [
  ...dateRange('2026-01-01', '2026-01-03'),
  ...dateRange('2026-02-15', '2026-02-23'),
  ...dateRange('2026-04-04', '2026-04-06'),
  ...dateRange('2026-05-01', '2026-05-05'),
  ...dateRange('2026-06-19', '2026-06-21'),
  ...dateRange('2026-09-25', '2026-09-27'),
  ...dateRange('2026-10-01', '2026-10-07'),
  ...dateRange('2027-01-01', '2027-01-03'),
  ...dateRange('2027-02-05', '2027-02-13'),
  ...dateRange('2027-04-03', '2027-04-05'),
  ...dateRange('2027-05-01', '2027-05-05'),
  ...dateRange('2027-06-09', '2027-06-09'),
  ...dateRange('2027-09-15', '2027-09-15'),
  ...dateRange('2027-10-01', '2027-10-07'),
];
const deepseekWindows = [
  { days: [1, 2, 3, 4, 5], start_utc: '01:00', end_utc: '04:00' },
  { days: [1, 2, 3, 4, 5], start_utc: '06:00', end_utc: '10:00' },
];
// DeepSeek: official USD, off-peak is default; peak UTC Mon-Fri 01:00-04:00 & 06:00-10:00 excluding China public holidays.
pricing['deepseek-flash'] = {
  default: rates(0.15, 0.6, 0.003, 0),
  time_tiers: [{ id: 'peak', windows: deepseekWindows, excluded_dates: holidayDates, rates: rates(0.3, 1.2, 0.006, 0) }],
};
pricing['deepseek-v4-pro'] = {
  default: rates(0.66, 1.98, 0.022, 0),
  time_tiers: [{ id: 'peak', windows: deepseekWindows, excluded_dates: holidayDates, rates: rates(1.32, 3.96, 0.044, 0) }],
};
// Moonshot Kimi (official USD international site; 5m cache write column)
setDefault('kimi-k3.2-flash', 0.3, 1.2, 0.006, 0.3);
setDefault('kimi-k3.1-pro', 2, 10, 0.2, 2);
setDefault('kimi-k3.1-pro-highspeed', 4, 20, 0.2, 4);
setDefault('kimi-k3', 3, 15, 0.3, 3);
setDefault('kimi-k2.7-code', 0.95, 4, 0.19, 0);
setDefault('kimi-k2.7-code-highspeed', 1.9, 8, 0.38, 0);
setDefault('kimi-k2.6', 0.95, 4, 0.16, 0);

// Alibaba Bailian CNY list price converted with CFETS 2026-12-31 USD/CNY 6.6988 (USD reference).
const CNY_PER_USD = 6.6988;
const cny = (v) => Math.round((v / CNY_PER_USD) * 1e6) / 1e6;
// qwen4-max: 10/30 CNY; cache read 10% and 5m write 125% per Bailian explicit cache general rules (approximate for this model).
setDefault('qwen4-max', cny(10), cny(30), cny(1), cny(12.5));
// qwen3.8-max / qwen3.7-max: 12/36 CNY; cache read 10% & 5m write 125% estimated from general explicit cache rules.
setDefault('qwen3.8-max', cny(12), cny(36), cny(1.2), cny(15));
setDefault('qwen3.7-max', cny(12), cny(36), cny(1.2), cny(15));
// Zhipu (BigModel CNY converted; cache storage currently limited-time free)
setDefault('glm-5.4', cny(8), cny(28), cny(2), 0);
setDefault('glm-5.3-flash', cny(0.8), cny(2.8), cny(0.23), 0);
// MiniMax (official USD international site; no separate cache write fee)
setDefault('minimax-m4', 0.8, 3.1, 0.05, 0);
setDefault('minimax-m3.1-flash', 0.15, 0.6, 0.015, 0);

// OpenAI official USD per MTok (standard, short context <=272K; 30m cache write).
// Long-context (>272K for gpt-6.3-astra: 16/60/0.8/20) and pro tiers with unpublished cache rates are not modelled here.
setDefault('gpt-6.3-astra', 8, 40, 0.4, 10);
setDefault('gpt-6.2-astra', 8, 40, 0.4, 10);
setDefault('gpt-6.2-sol', 2, 10, 0.1, 2.5);
setDefault('gpt-6.2-cyber', 40, 200, 2, 50);
setDefault('gpt-6.1-sol', 2, 10, 0.1, 2.5);
setDefault('gpt-6.1-terra', 1, 5, 0.05, 1.25);
setDefault('gpt-6-luna', 0.1, 0.5, 0.01, 0.125);
setDefault('gpt-6-sol', 2, 10, 0.2, 2.5);
setDefault('gpt-6-astra', 10, 50, 1, 12.5);
setDefault('gpt-6-cyber', 20, 100, 2, 25);
setDefault('gpt-5.6-sol', 5, 30, 0.5, 6.25);
setDefault('gpt-5.6-terra', 2, 12, 0.2, 2.5);
setDefault('gpt-5.6-luna', 0.2, 1.2, 0.02, 0.25);
setDefault('gpt-5.6-cyber', 12.5, 75, 1.25, 15.625);
setDefault('gpt-5.5', 5, 30, 0.5, 0);
setDefault('gpt-5.4', 2.5, 15, 0.25, 0);
setDefault('gpt-5.4-mini', 0.75, 4.5, 0.075, 0);
setDefault('gpt-5.2', 1.75, 14, 0.175, 0);

// xAI official USD (standard; cached input 0.5 for 4.7/4.6, 0.3 for 4.5, 0.2 for 4.3/4.20).
// Cache write is not separately published by xAI; 0 means no separate write line is added.
setDefault('grok-4.7', 2, 6, 0.5, 0);
setDefault('grok-4.6', 2, 6, 0.5, 0);
setDefault('grok-4.5', 2, 6, 0.3, 0);
setDefault('grok-4.3', 1.25, 2.5, 0.2, 0);
setDefault('grok-4.20-multi-agent', 1.25, 2.5, 0.2, 0);
setDefault('grok-4.20-0309-reasoning', 1.25, 2.5, 0.2, 0);
setDefault('grok-4.20-0309-non-reasoning', 1.25, 2.5, 0.2, 0);

// Tencent Hunyuan official CNY list prices converted (TokenHub; hy4 has a 50% promo through 2027-03-31 not modelled).
setDefault('hy4-flash', cny(0.5), cny(2), cny(0.02), 0);
setDefault('hy4', cny(6), cny(18), cny(0.3), 0);

// Keep legacy official rows (existing gpt-4o/gpt-5/... and claude-4/3.x, deepseek-chat/reasoner, gemini-2.x, grok-4).

// Sort pricing keys for stable output
const sortedPricing = {};
for (const key of Object.keys(pricing).sort()) sortedPricing[key] = pricing[key];

const replacement = [
  'export const DEFAULT_NORMALIZATION: NormalizationConfig = ' + JSON.stringify(norm, null, 2) + ';',
  '',
  '/** Default USD rate card per canonical model (per 1M tokens), synced 2026-12-31 from official pricing pages. */',
  'export const DEFAULT_PRICING: Record<string, ModelPricing> = ' + JSON.stringify(sortedPricing, null, 2) + ';',
  '',
  '/** Baseline catalog shipped with the shared package. */',
  "export const DEFAULT_CATALOG: CatalogConfig = {",
  '  version: 1,',
  '  updated_at: DEFAULT_CATALOG_UPDATED_AT,',
  '  normalization: DEFAULT_NORMALIZATION,',
  '  pricing: DEFAULT_PRICING,',
  '};',
  '',
  ''
].join('\n');

const out = src.slice(0, normStart) + replacement + src.slice(src.indexOf('/** Convenience wrapper: normalize a raw model'));
fs.writeFileSync(file, out);
console.log(JSON.stringify({ rules: norm.rules.length, pricing: Object.keys(sortedPricing).length, holidays: holidayDates.length, bytes: out.length }));
