import fs from 'node:fs';
import path from 'node:path';
import {
  BUILTIN_VENDORS, DEFAULT_PRICING, DEFAULT_NORMALIZATION, DEFAULT_CATALOG,
  deriveModelFamily,
} from '../packages/shared/dist/index.js';

const docPath = path.resolve('docs/DESIGN.md');
let doc = fs.readFileSync(docPath, 'utf8');
const before = doc;

const daysLabel = (days) => {
  const names = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return days.map((d) => names[d] ?? String(d)).join('');
};
const fmt = (n) => (Number.isInteger(n) ? String(n) : String(n));

function replaceSection(startPattern, endPattern, replacement) {
  const m = startPattern.exec(doc);
  if (!m) throw new Error('start not found: ' + startPattern);
  const rest = doc.slice(m.index + m[0].length);
  const e = endPattern.exec(rest);
  if (!e) throw new Error('end not found after: ' + startPattern);
  doc = doc.slice(0, m.index) + replacement + rest.slice(e.index);
}

// ---------- §5.4 rules ----------
{
  const rules = [...DEFAULT_NORMALIZATION.rules].sort((a, b) => a.priority - b.priority || a.id.localeCompare(b.id));
  const lines = [
    '### 5.4 默认正则规则（`DEFAULT_NORMALIZATION.rules`，共 **' + rules.length + '** 条，按 priority 升序；未显式写 flags 的规则区分大小写）',
    '',
    '| id | priority | pattern | flags | canonical_model | model_family |',
    '| --- | ---: | --- | --- | --- | --- |',
    ...rules.map((r) => '| `' + r.id + '` | ' + r.priority + ' | `' + r.pattern.replace(/\|/g, '\\|') + '` | `' + (r.flags ?? '') + '` | `' + r.canonical_model + '` | `' + r.model_family + '` |'),
    '',
    '> 规则表由 `node scripts/sync_design.mjs` 从编译产物 `packages/shared/dist/index.js` 生成，与 `DEFAULT_CATALOG.normalization` 同步；exact 表见 §5.3（' + Object.keys(DEFAULT_NORMALIZATION.exact).length + ' 项）。',
    '',
    '',
  ];
  replaceSection(/^### 5\.4 .*$/m, /^### 5\.5 /m, lines.join('\n'));
}

// ---------- §6.1 vendors ----------
{
  const lines = [
    '### 6.1 内置厂商表 `BUILTIN_VENDORS`（' + BUILTIN_VENDORS.length + ' 项，顺序即表顺序；含 local / relay / unknown）',
    '',
    '| vendor | provider_type | 别名（`aliases`，小写连字符形式） | 主机识别（精确 `hosts` / 后缀 `*host_suffixes` / 正则 `host_regexes`） |',
    '| --- | --- | --- | --- |',
  ];
  for (const v of BUILTIN_VENDORS) {
    const alias = v.aliases.length ? v.aliases.map((a) => '`' + a + '`').join(', ') : '—（无别名）';
    const parts = [];
    if (v.hosts?.length) parts.push(...v.hosts.map((h) => '`' + h + '`'));
    if (v.host_suffixes?.length) parts.push(...v.host_suffixes.map((h) => '*`' + h + '`'));
    if (v.host_regexes?.length) parts.push(...v.host_regexes.map((h) => 'regex `' + h + '`'));
    lines.push('| `' + v.vendor + '` | `' + v.provider_type + '` | ' + alias + ' | ' + (parts.length ? parts.join('<br>') : '—') + ' |');
  }
  lines.push('', '> 表由 `node scripts/sync_design.mjs` 从 `BUILTIN_VENDORS` 生成。2026-12-31 新增渠道归因项：`bailian-token-plan`（阿里百炼 Token Plan，`cloud_platform`）、`d1`（含 `d1-gpt` 等别名，`relay`）、`opendesign-go`（`aggregator`）、`workbuddy`（腾讯 WorkBuddy，`cloud_platform`）、`magpie`（本地网关，`local`）、`local-llamacpp`（`local`）；`openrouter` 增加别名 `op`；`deepseek` 增加官方渠道别名 `deepseek-official` / `deepseek-account` / `deepseek-platform`；`alibaba` 增加 `bailian` 等别名。', '', '');
  replaceSection(/^### 6\.1 .*$/m, /^### 6\.2 /m, lines.join('\n'));
}

// ---------- §7.3 pricing ----------
{
  const entries = Object.entries(DEFAULT_PRICING);
  const tiered = entries.filter(([, p]) => p.time_tiers?.length);
  const overridden = entries.filter(([, p]) => p.vendors && Object.keys(p.vendors).length);
  const lines = [
    '### 7.3 默认定价表 `DEFAULT_PRICING`（共 **' + entries.length + '** 个 canonical_model；USD / 1M tokens；`default` 为谷价/标准价，DeepSeek 另有 `time_tiers`）',
    '',
    '| canonical_model | model_family（按默认归一化） | input_per_mtok | output_per_mtok | cache_read_per_mtok | cache_write_per_mtok | 分时 / 厂商覆盖 |',
    '| --- | --- | ---: | ---: | ---: | ---: | --- |',
  ];
  for (const [model, p] of entries) {
    const d = p.default;
    const notes = [];
    if (p.time_tiers?.length) notes.push('分时档：' + p.time_tiers.map((t) => '`' + t.id + '`').join(' / '));
    if (p.vendors && Object.keys(p.vendors).length) notes.push('厂商覆盖 ' + Object.keys(p.vendors).length + ' 项');
    lines.push('| `' + model + '` | `' + deriveModelFamily(model) + '` | ' + fmt(d.input_per_mtok) + ' | ' + fmt(d.output_per_mtok) + ' | ' + fmt(d.cache_read_per_mtok) + ' | ' + fmt(d.cache_write_per_mtok) + ' | ' + (notes.length ? notes.join('；') : '—') + ' |');
  }
  lines.push('', '**分时档（`time_tiers`）**：', '');
  for (const [model, p] of tiered) {
    for (const t of p.time_tiers) {
      const win = t.windows.map((w) => daysLabel(w.days) + ' ' + w.start_utc + '–' + w.end_utc + ' UTC').join('、');
      const r = t.rates;
      lines.push('- `' + model + '` → `' + t.id + '`：input ' + fmt(r.input_per_mtok) + ' / output ' + fmt(r.output_per_mtok) + ' / cache_read ' + fmt(r.cache_read_per_mtok) + ' / cache_write ' + fmt(r.cache_write_per_mtok) + '；窗口：' + win + '（不含中国法定节假日，`excluded_dates` 共 ' + (t.excluded_dates?.length ?? 0) + ' 个日期，覆盖 2026–2027）；该档内 `default` 为谷价，档外按 `default` 计价。');
    }
  }
  if (overridden.length) {
    lines.push('', '**厂商覆盖（`vendors`）**：' + overridden.map(([m]) => '`' + m + '`').join('、') + '。');
  }
  lines.push('', '> 表由 `node scripts/sync_design.mjs` 从 `DEFAULT_PRICING` 生成。2026-12-31 同步的官方目录共 ' + entries.length + ' 个模型（CNY 原价按 CFETS 2026-12-31 中间价 6.6988 折算为 USD）；`deepseek-chat` / `deepseek-reasoner` / `deepseek-v3` / `deepseek-v3.1` 等为保留的历史费率（官方已停用或旧版，不应作为现行 DeepSeek 计费）；旧占位 `deepseek-v4.1-flash` 已删除，统一归一化为 `deepseek-flash`。分时档在入库时按事件 `timestamp_utc` 选择并写入 `usage_events.pricing_tier`，聚合时按 `pricing_tier` 分组重算权威成本。详细来源、折算与局限见 §16。', '', '');
  replaceSection(/^### 7\.3 .*$/m, /^### 7\.4 /m, lines.join('\n'));
}

// ---------- §16 append / replace ----------
const sec16 = fs.readFileSync('scripts/design_section16.md', 'utf8');
const sec16Header = /^## 16\. /m;
if (sec16Header.test(doc)) {
  doc = doc.slice(0, doc.search(sec16Header)) + sec16;
} else {
  doc = doc.replace(/\s*$/, '\n\n') + sec16;
}

if (doc !== before) {
  fs.writeFileSync(docPath, doc, 'utf8');
  console.log(JSON.stringify({ updated: true, bytes: Buffer.byteLength(doc), lines: doc.split('\n').length }));
} else {
  console.log(JSON.stringify({ updated: false }));
}
