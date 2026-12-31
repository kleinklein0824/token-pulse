# TokenPulse 设计文档（Phase 0 契约）

> 状态：Phase 0 草案，等待用户确认「Harness 清单 / 默认厂商列表 / 默认定价规则」后进入 Phase 1。
> 适用范围：`packages/shared`、`packages/collector`、`packages/server`、`apps/ios_flutter` 的共同契约。
> 本文档只记录架构与日志格式层面的事实，不含任何真实密钥、真实域名或个人路径。

## 目录

1. [项目概览与三条设计原则](#1-项目概览与三条设计原则)
2. [VibeBar 净室调研与许可边界](#2-vibebar-净室调研与许可边界)
3. [Monorepo 结构与技术栈](#3-monorepo-结构与技术栈)
4. [统一数据模型 UsageEvent 与不变量](#4-统一数据模型-usageevent-与不变量)
5. [模型归一化规则](#5-模型归一化规则)
6. [厂商归因 provider_vendor / provider_type](#6-厂商归因-provider_vendor--provider_type)
7. [定价模型与默认费率表](#7-定价模型与默认费率表)
8. [云端数据库设计（SQLite WAL）](#8-云端数据库设计sqlite-wal)
9. [云端 REST & SSE API 契约](#9-云端-rest--sse-api-契约)
10. [Harness 清单、手动添加与字段映射](#10-harness-清单手动添加与字段映射)
11. [本地采集器引擎与 CLI](#11-本地采集器引擎与-cli)
12. [安全脱敏校验清单与自动化测试方案](#12-安全脱敏校验清单与自动化测试方案)
13. [Flutter iOS 客户端与 WidgetKit 契约摘要](#13-flutter-ios-客户端与-widgetkit-契约摘要)
14. [分阶段路线图、Phase 0 停顿点与 CI](#14-分阶段路线图phase-0-停顿点与-ci)
15. [待确认事项](#15-待确认事项)

---

## 1. 项目概览与三条设计原则

TokenPulse 由三端组成：

| 组件 | 位置 | 事实来源 | 职责 |
| --- | --- | --- | --- |
| 本地采集器 Collector | `packages/collector` | 各 Harness 的本地会话日志 / 本地 SQLite / 生命周期 Hook | 只读解析、脱敏哈希、增量游标、SQLite 离线队列、gzip 批量上报 |
| 云端聚合服务器 Server | `packages/server` | 采集器上报的 `UsageEvent` | 幂等写入、模型归一化目录与定价热更新、多维聚合、SSE 实时推送 |
| Flutter iOS 应用 | `apps/ios_flutter` | 云端 API + 本地快照缓存 | 4 个核心页面、跨厂商对比矩阵、离线缓存、WidgetKit 小组件 |

### 三条不可违背的原则

| 原则 | 落地规则 |
| --- | --- |
| **A. 以 Harness 为准（Harness-First）** | 事件只来源于本地日志 / SQLite / Hook；**绝不**抓取厂商账单页或调用 Billing API。每条事件强绑定 `harness_id`，保留 input / output / cache_read / cache_write / reasoning；Harness 只给总额时 `is_unclassified_breakdown=true`。 |
| **B. 同一模型不同厂商（Canonical × Multi-Vendor）** | 内置可热更新的归一化规则与「模型 × 厂商」定价表；厂商归因只取规范化域名或用户别名，不涉及密钥。核心分析视图：同一 `canonical_model` 在不同 `provider_vendor` / 不同 `harness_id` 下的 Token 占比、Cache 命中率、等效成本。 |
| **C. Zero-OAuth 与零隐私泄露** | 不读 Keychain / Credential Manager；不读、不上传 API Key、OAuth Token、Cookie、邮箱；不采集 Prompt / 回复 / 代码片段 / 本地绝对路径；会话 ID、项目路径、账户标识在本地用**每设备独立 Salt 的 SHA-256** 哈希后才入库与上报；采集器**绝不**向任何 AI 厂商发起 HTTP 请求，只连用户自己的云端。 |

数据流：

```text
Harness 本地日志/SQLite/Hook
        │ 只读、白名单字段
        ▼
Collector 适配器 (detect / scanIncremental / inferVendorContext)
        │ 归一化 canonical_model、归因 vendor、盐化哈希、event_id = sha256(device:harness:source_key)
        ▼
collector-state.sqlite（file_cursors + outbox 离线队列）
        │ gzip POST /api/v1/ingest/batch  (Bearer Device Token)
        ▼
Server（Hono + SQLite WAL）── INSERT OR IGNORE ON event_id ──► usage_events
        │ 查询时按当前 catalog 权威重算成本
        ├─► REST /summary /matrix /heatmap /devices /config/catalog
        └─► SSE /stream/live  ──► Flutter iOS App（缓存快照 + WidgetKit 桥接）
```

---

## 2. VibeBar 净室调研与许可边界

调研对象：[NanmiCoder/VibeBar](https://github.com/NanmiCoder/VibeBar)（仅研究公开结构与日志格式，**未复制任何源码**）。

### 2.1 许可合规

- 仓库许可证为 **VibeBar License 1.0（No Claude, No Unauthorized Sales）**，SPDX `LicenseRef-VibeBar-1.0`：Anthropic 及其关联方为 Excluded Party；未经书面授权不得销售或付费交付；早期两位贡献者的 MIT 许可仅覆盖其原始提交。
- 合规做法：TokenPulse 全部代码**独立编写**，只借鉴公开的「架构思路 / 日志格式事实」，不粘贴 VibeBar Rust 源码、数据结构或常量命名；本文档与代码库不引用其代码片段。

### 2.2 可借鉴的架构思路（Clean-Room 重写为 TypeScript）

| 主题 | VibeBar 的做法 | TokenPulse 的对应设计 |
| --- | --- | --- |
| 只读离线扫描 | 纯离线读取本地日志与 SQLite，零 OAuth、零网络 | 采集器只读 Harness 文件，仅向用户自己的云端发 HTTP |
| 文件级增量 | 持久索引记录 `(mtime, size, inode)`，未变文件跳过不解析 | `file_cursors` 表存 `file_size / mtime_ms / inode / byte_offset / line_offset / parser_version / hot_on_last_scan`；未变且非热文件直接跳过 |
| 热文件宽限 | mtime 距扫描开始 < 2s 的文件立即解析并标记热点，稳定后再复核 | `HOT_FILE_GRACE_MS = 2000`，解析后 `hot_on_last_scan=1`，下轮复核 |
| 解析器版本 | 每个 provider 独立 `parser_version`，升级后强制重扫 | `parser_version` 记入 cursor，与适配器常量不一致时 `byte_offset=0` 重扫（outbox 主键天然去重） |
| 并发护栏 | 全局限制解析并发 | 默认并发 4，文件按 mtime 新→旧扫描 |
| 跨文件去重 | 同一响应在多个文件中重复时按逻辑键去重 | 适配器提供稳定 `source_key`，`event_id = sha256(device_id:harness_id:source_key)`；outbox 与云端均去重 |
| 长历史留存 | 陈旧文件压实为按日 rollup，防止上游 30 天清理丢历史 | 云端 `usage_events` 长期保留 + 热力图/历史查询；Phase 2 可选「本地 rollup」 |
| 聚合存储 | VibeBar 用 zstd 压缩的 JSON 索引文件 | TokenPulse 按任务书要求使用 **SQLite**（采集器状态库 SQLite、云端 SQLite WAL） |

### 2.3 各 Harness 本地路径与格式速览（面向 Windows / macOS / Linux）

| Harness | 默认根路径（`~` 为家目录） | 格式 | 说明 |
| --- | --- | --- | --- |
| `claude-code` | `~/.claude/projects/**/*.jsonl`；`~/.claude/settings.json`、`settings.local.json` | JSONL（每行一条事件） | 同一 `message.id` 会按 content block 多行重复出现同一份 `usage`，必须按 `message.id` 全局去重 |
| `codex` | `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`；`~/.codex/archived_sessions/**`；`~/.codex/config.toml` | JSONL | 新版有 `token_usage_record`（含 `response_id`、单次 `usage`）与 `event_msg.token_count`（增量 `last_token_usage` + 累计 `total_token_usage`）并存，优先前者 |
| `deepseek-harness` | `~/.dsh/sessions/<encoded-cwd>/<session-id>/session.v4.jsonl.zstd` | **多帧 zstd 拼接** 的 JSONL 事件流 | 每个追加事件一帧；Node 原生 `zstdDecompressSync` 只解第一帧，需按帧魔数 `28 B5 2F FD` 切帧逐帧解压 |
| `opencode` | `~/.local/share/opencode/opencode.db`（可用 `scan_roots.opencode` 覆盖） | SQLite | `message` 表 `data` JSON 含 assistant 的 `tokens`；**严禁读取 `credential` / `account` / `control_account` 表** |
| `kimi-code` | `~/.kimi-code/sessions/<ws>/session_<id>/agents/<agent>/wire.jsonl`（回退 `~/.kimi/sessions`） | JSONL | `usage.record` 行含 `{inputOther, output, inputCacheRead, inputCacheCreation, model, time}`；`profile.bind` 的 `modelAlias` 可推断厂商前缀 |
| `minimax` | `~/.minimax/v2/sqlite/runtime-state.sqlite` | SQLite | 只读 `local_runtime_token_usage` 指定列；**不读 `raw` 列**（可能含内容） |
| `antigravity`（实验性） | `~/.gemini/antigravity/conversations/*.db`、`antigravity-ide`、`antigravity-cli` 等（存在 `conversations/` 或 `brain/` 才收集） | SQLite + protobuf blob | 仅 `steps(step_type=15 AND status=3)` 关联 `gen_metadata` 解码 `StepUsage`；失败不产出事件，可退回 `generic-hook` |
| `generic-hook` | 无（stdin / CLI） | 标准 JSON | 任意支持 Hook 的 Harness 推送单轮消耗 |

---

## 3. Monorepo 结构与技术栈

```text
token-pulse/
├── docs/
│   └── DESIGN.md                 # 本文档
├── packages/
│   ├── shared/                   # 共享 TypeScript 类型、Zod Schema、归一化、定价、默认 catalog
│   │   └── src/{types,schemas,normalize,pricing,catalog,ids,index}.ts
│   ├── collector/                # Node.js/TypeScript CLI + Daemon + 适配器 + SKILL.md
│   └── server/                   # TypeScript + Hono + Drizzle ORM + SQLite WAL + Docker Compose
├── apps/
│   └── ios_flutter/              # Flutter 3.x (iOS 16+)：Riverpod + GoRouter + Dio + fl_chart + home_widget + flutter_secure_storage
├── .github/workflows/            # CI：测试 + 无签名 IPA 打包
├── package.json                  # npm workspaces（Node >= 22，实测 Node 26 可用 node:sqlite 与 node:zlib zstd）
└── README.md
```

| 包 | 运行时/依赖 | 说明 |
| --- | --- | --- |
| `@token-pulse/shared` | TypeScript、Zod | 零 IO 纯函数与 Schema；被 collector 与 server 共同依赖；不依赖 node 专有 API（保持可移植） |
| `@token-pulse/server` | Hono、Drizzle ORM + better-sqlite3（或 `node:sqlite`）、Zod | REST + SSE；Docker 镜像 `node:22-alpine`（或 24）多阶段构建；数据目录 `/data` |
| `@token-pulse/collector` | TypeScript、Node 内置 `node:sqlite`、`node:zlib`（zstd）、可选 `commander`；不引入任何 AI SDK | CLI + daemon；`npx token-pulse ...` 或全局安装 |
| `apps/ios_flutter` | Flutter 3.x、Dart 3.12、riverpod、go_router、dio、fl_chart、home_widget、flutter_secure_storage、shared_preferences | iOS 16+；`flutter analyze` 零告警 |

> 测试：Node 侧统一 `vitest`（或 `node --test`）；Flutter 侧 `flutter_test`。

---

## 4. 统一数据模型 UsageEvent 与不变量

### 4.1 `UsageEvent` 字段（`packages/shared/src/types.ts`，共 **23** 个字段；`UsageEventSchema` 为 `.strict()` 白名单）

| # | 字段 | 类型 | 约束 / 说明（`packages/shared/src/schemas.ts`） |
| --- | --- | --- | --- |
| 1 | `event_id` | string(64) | 小写十六进制，`sha256(device_id + ":" + harness_id + ":" + source_key)`（`computeEventId`）；云端主键 |
| 2 | `device_id` | string(64) | 小写十六进制；`saltedSha256(salt, rawDeviceUuid)`（每设备稳定，见 4.4） |
| 3 | `device_name` | string | trim 后 1–128 字符；用户自定义别名（如 `Workstation-Win`）；`buildUsageEvent` 会截断到 128 |
| 4 | `timestamp_utc` | ISO 8601 UTC | 必须匹配 `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?Z$` 且是真实时刻；采集器输出 `Date.toISOString()`（毫秒 3 位） |
| 5 | `local_date` | `YYYY-MM-DD` | 采集端本地自然日；`buildUsageEvent` 缺省时由 `timestamp + utcOffsetMinutes` 推导 |
| 6 | `harness_id` | string | 开放小写 slug，正则 `^[a-z0-9][a-z0-9-]{1,63}$`（2–64 字符）；内置 36 项或自定义 id（第 10 节） |
| 7 | `harness_version` | string | 1–64 字符；日志可得版本，否则 `unknown` |
| 8 | `session_hash` | string(64) | 小写十六进制 SHA-256（盐化，见 4.4）；**不得为空串** |
| 9 | `project_hash` | string(64) | 小写十六进制 SHA-256（盐化项目路径）；**不得为空串** |
| 10 | `raw_model` | string | trim 后 1–200 字符；Harness 原始模型名（清洗前）；`buildUsageEvent` 缺省 `unknown` |
| 11 | `canonical_model` | string | 1–80 字符，正则 `^[a-z0-9][a-z0-9._-]{0,79}$`；归一化后的模型名（第 5 节） |
| 12 | `model_family` | string | 同上正则；见 5.5；未知时 `unknown`（或清洗后派生） |
| 13 | `provider_vendor` | string | `VendorNameSchema`：`^[\p{L}\p{N}][\p{L}\p{N}._-]{0,79}$`（Unicode 字母/数字可，允许中文，不允许空白），1–80 字符（第 6 节） |
| 14 | `provider_type` | enum | `official` \| `cloud_platform` \| `aggregator` \| `relay` \| `local` \| `unknown`（`PROVIDER_TYPES`） |
| 15 | `input_tokens` | int ≥ 0 | **未命中缓存**的普通输入（不含 cache_read / cache_write）；≤ 10^12（`MAX_TOKEN_COUNT`） |
| 16 | `output_tokens` | int ≥ 0 | 输出（**含 reasoning**）；≤ 10^12 |
| 17 | `cache_read_tokens` | int ≥ 0 | 缓存命中读取；≤ 10^12 |
| 18 | `cache_write_tokens` | int ≥ 0 | 缓存写入；≤ 10^12 |
| 19 | `reasoning_tokens` | int ≥ 0 | 思考 token，**是 `output_tokens` 的子集**，仅信息性，不再单独计价；≤ 10^12 |
| 20 | `total_tokens` | number ≥ 0 | 见 4.2；≤ 10^12（采集器归一化为整数） |
| 21 | `is_unclassified_breakdown` | boolean | 见 4.2 |
| 22 | `estimated_cost_usd` | number | 0 ≤ 值 ≤ 1_000_000_000；采集器侧参考成本（6 位小数）；服务端查询时按当前 catalog 重算 |
| 23 | `pricing_matched` | boolean | 采集器侧是否匹配到费率 |

> 共享包不存在第 24 个字段；任何额外属性都会被 `UsageEventSchema` 的 `.strict()` 拒绝（防止 prompt / 路径 / 密钥等意外泄漏）。上报 JSON 的键集合必须严格等于上表 23 项。

### 4.2 不变量（`UsageEventSchema` 的 `superRefine` 在运行时强制）

1. **分类完整事件**（`is_unclassified_breakdown=false`）：
   `total_tokens = input_tokens + output_tokens + cache_read_tokens + cache_write_tokens`，且 `reasoning_tokens <= output_tokens`。
2. **reasoning 规则**：规范化后 `output_tokens` 必须包含 reasoning。若某 Harness 原始字段把 reasoning 独立于 output 汇报（如 OpenCode 的 `tokens.total` 含 reasoning），适配器通过 `TokenCountInput` 的 `reasoningIncludedInOutput: false` 交给 `normalizeTokenCounts` 令 `output_tokens = raw_output + reasoning`、`reasoning_tokens = raw_reasoning`，保持不变量 1。
3. **未分类事件**（`is_unclassified_breakdown=true`）：Harness 只给总 Token 而省略分类明细时，`total_tokens` 沿用上报值（且 `>=` 已知分类分量之和）；分类字段按可得信息填 0 或部分值，**不强制**满足不变量 1；汇总以 `total_tokens` 为准，并另报 `unclassified_tokens = SUM(total_tokens WHERE is_unclassified_breakdown=1)`。
4. **event_id 稳定性**：同一设备 + 同一 Harness + 同一 source_key 必须产生同一 `event_id`；服务端以 `event_id` 为主键 `INSERT OR IGNORE`，断网重试与重扫绝不重复计费。
5. `timestamp_utc` 必须是 UTC（带 `Z`）；`local_date` 是采集端本地日期，二者可相差 ±1 天。
6. 所有 token 计数为非负整数（`total_tokens` 在 schema 中是 number，但采集器归一化后必为整数）；单事件每个计数字段上限 `MAX_TOKEN_COUNT = 1_000_000_000_000`（10^12），超限被 schema 拒绝。
7. `session_hash` / `project_hash` / `device_id` / `event_id` 必须是小写十六进制 64 位（`HEX64_RE = /^[a-f0-9]{64}$/`）。

### 4.3 event_id 与 source_key 约定

- `event_id = sha256_hex(device_id + ":" + harness_id + ":" + source_key)`（`computeEventId`，小写十六进制，64 char）。
- `source_key` 由适配器提供、跨重扫稳定：

| Harness | source_key |
| --- | --- |
| claude-code | `message.id`（如 `msg_...`）；缺失时 `sha256(session_id:uuid:timestamp)` |
| codex | 主路径 `response_id`；退级 `token_count:{response_id 或 session_id}:{timestamp}:{usage 哈希前 16}` |
| deepseek-harness | 主路径 `message.id`；否则 `{session_id}:{turn}:{step}:{type}` 或 `summary:{compaction_id}`；或 `attempt:{turn}:{step}:{time}` |
| opencode | `message.id` |
| kimi-code | `sha256({session_id}:{agentId}:{time}:{model}:{usage JSON})` |
| minimax | `{session_id}:{turn_id}:{row_id}` |
| antigravity | `{conversation_uuid}:{step_idx}:{gen_idx}` |
| generic-hook | 输入 `request_id`；缺失时 `sha256({timestamp_utc}:{model}:{usage JSON})` |

### 4.4 哈希与身份（每设备独立 Salt，`packages/shared/src/ids.ts`）

- `generateSalt()`：`crypto.randomBytes(32).toString('hex')`（64 hex），`token-pulse init` 时生成，仅存于本机 `config.json`，**永不上报**。
- `saltedSha256(salt, value) = sha256Hex(salt + ":" + value)`；`sha256Hex(input)` 返回小写十六进制 SHA-256。
- `deriveDeviceId(salt, rawDeviceUuid?) = saltedSha256(salt, rawDeviceUuid ?? randomUUID())`：首次生成后写入配置；换机重装后重新生成（不会关联旧设备）。
- 采集器约定（第 10/11 节）：`session_hash = saltedSha256(salt, "session:" + raw_session_id)`；`project_hash = saltedSha256(salt, "project:" + normalize_path(raw_project_path))`。原始值缺失时对占位值（如 `unknown`）同样盐化哈希，保证输出为非空 64 位十六进制，**不得输出空串**。
- `normalize_path`：统一 `/` 分隔、去除末尾分隔符，大小写按平台规范（Windows 转小写）——仅哈希前处理，原文不落盘。
- 同一 session/project 在不同设备上因 salt 不同而得到不同哈希（防止跨设备关联追踪）。

### 4.5 共享包构造与归一化入口（`packages/shared/src/usage.ts` / `event.ts` / `schemas.ts`）

```ts
export interface TokenCountInput {
  input?: number; output?: number; cacheRead?: number; cacheWrite?: number; reasoning?: number;
  inputIncludesCached?: boolean;      // true: input 已含 cacheRead+cacheWrite，归一化时扣除
  reasoningIncludedInOutput?: boolean; // false: output 需加上 reasoning（默认 true）
  unclassified?: boolean; reportedTotal?: number;
}
export function normalizeTokenCounts(raw: TokenCountInput): TokenTotals;

export interface BuildUsageEventInput {
  deviceId: string; deviceName: string; harnessId: string; harnessVersion?: string;
  timestamp: string | number | Date; localDate?: string; utcOffsetMinutes?: number;
  sessionHash: string; projectHash: string; rawModel: string; sourceKey: string;
  tokens: TokenCountInput;
  vendor?: { provider_vendor: string; provider_type: ProviderType; multiplier?: number };
  endpointUrl?: string | null; providerHint?: string | null; modelPrefix?: string | null; vendorMap?: VendorMapEntry[] | null;
  canonicalModel?: { canonical_model: string; model_family: string }; catalog?: CatalogConfig;
}
export function buildUsageEvent(input: BuildUsageEventInput): UsageEvent;
```

- `normalizeTokenCounts`：非数/≤0 归 0、向下取整、上限 10^12；`inputIncludesCached` 时 `input = max(0, input - cacheRead - cacheWrite)`；`reasoningIncludedInOutput === false` 时 `output += reasoning`，否则 `output = max(output, reasoning)`；`reasoning_tokens = min(reasoning, output)`；`total_tokens = unclassified ? max(reportedTotal, 四分量和) : 四分量和`；`is_unclassified_breakdown = (unclassified === true)`。
- `buildUsageEvent`：校验并 trim `deviceId / harnessId / sourceKey / sessionHash / projectHash / deviceName`（空则抛错）；`harnessVersion` 缺省 `unknown`（≤64）、`rawModel` 缺省 `unknown`（≤200）、`localDate` 缺省由 `timestamp + utcOffsetMinutes`（默认 0）推导；未提供 `canonicalModel` 时调用 `normalizeModel(rawModel, catalog.normalization)`（`catalog` 缺省 `DEFAULT_CATALOG`）；未提供 `vendor` 时调用 `inferVendorContext({ endpointUrl, providerHint, modelPrefix, vendorMap })`；成本调用 `estimateUsageCost(catalog, canonical_model, provider_vendor, tokens, { multiplier })`；最后用 `computeEventId` 生成 `event_id`。
- Zod 导出：`UsageEventSchema`、`UsageEventObjectSchema`（内部）、`parseUsageEvent`、`safeParseUsageEvent`、`parseCatalogConfig`、`parseCatalogUpdateRequest`、`parseIngestBatchRequest`、`parseIngestBatchResponse`、`parseVendorMapEntry`、`parseModelRates`、`DeviceHeartbeatRequestSchema`、`CreateTokenRequestSchema`、`parseDeviceHeartbeatRequest`、`parseCreateTokenRequest`，以及 `HEX64_RE / DATE_RE / ISO_UTC_RE`、`ProviderTypeSchema / TimeRangeSchema / TokenKindSchema / HarnessIdSchema / CanonicalModelSchema / ModelFamilySchema / VendorNameSchema`。

---

## 5. 模型归一化规则

实现位置：`packages/shared/src/normalize.ts`（纯函数）与 `packages/shared/src/catalog.ts`（默认目录 `DEFAULT_NORMALIZATION`）。入口 `resolveModel(rawModel, config)` 返回 `{ canonical_model, model_family, matched, rule_id? }`；`normalizeModel(rawModel, config)` 只返回前两个字段。**没有** `replace` 捕获替换、不折叠或转换分隔符（连字符与点号保持原样）。`normalizeModel` 的 `config` 是**必填**参数；使用默认目录用 `catalog.ts` 的 `normalizeModelWithDefault(raw)`。

### 5.1 清洗流水线 `cleanModelName(raw)`（按实际代码顺序）

| 步骤 | 规则 | 示例 |
| --- | --- | --- |
| 1 | 非字符串直接返回空串；否则 `trim()` 并转小写 | `Anthropic/Claude-Sonnet-4` → `anthropic/claude-sonnet-4` |
| 2 | 去掉**所有**方括号标签 `\[[a-z0-9._-]+\]`（全局替换，不只尾部） | `...-1214[1m]` → `...-1214`；`model[a][b]` → `model` |
| 3 | 丢弃 `?` 之后、再丢弃 `#` 之后的部分 | `gpt-4o?x=1` → `gpt-4o` |
| 4 | 把 `~` 视作路径分隔符替换为 `/` | `magpie/workbuddy~minimax-m4` → `magpie/workbuddy/minimax-m4` |
| 5 | 去掉前缀 `custom_provider:` | `custom_provider:magpie/minimax-m4` → `magpie/minimax-m4` |
| 6 | 按 `/` 切段、过滤空段，取**最后一段**（去掉厂商/路由前缀） | `anthropic/claude-sonnet-4` → `claude-sonnet-4` |
| 7 | 去前导 `@+` | `@openai/gpt-4o` → 先取段得 `@gpt-4o` → `gpt-4o` |
| 8 | 去尾部标签 `:(free\|beta\|extended\|thinking\|online\|nitro\|floor)`（**不含** `:preview`；`:thinking` 会被剥离，连字符形式 `-thinking` 保留） | `qwen3-coder:free` → `qwen3-coder` |
| 9 | 循环去掉前导点段 `DOTTED_PREFIXES` 中任一首段（`us. eu. ap. apac. global. ca. jp. uk. au. anthropic. openai. google. deepseek. moonshot. minimax. qwen. meta. llama. mistralai. mistral. xai. x-ai. z-ai. zhipu. cohere. amazon. bedrock. azure. vertex. vertex-ai. alibaba. dashscope. baidu. bytedance.`） | `us.anthropic.claude-sonnet-4-v1:0` → `claude-sonnet-4-v1:0` |
| 10 | 去尾部 `-vN:M`（`-v\d+:\d+$`） | `claude-sonnet-4-v1:0` → `claude-sonnet-4` |
| 11 | 去尾部 `-vN`，仅当前面是数字（`(?<=\d)-v\d+$`） | `claude-sonnet-4-v1` → `claude-sonnet-4` |
| 12 | 依次去尾部 `-YYYY-MM-DD`、`-YYYYMMDD`、`-NNNN`（4 位数字） | `claude-sonnet-4-20250514` → `claude-sonnet-4`；`gpt-4o-2024-08-06` → `gpt-4o` |
| 13 | 去尾部 `-latest` | `gemini-2.5-pro-latest` → `gemini-2.5-pro` |
| 14 | 去尾部连续 `-`（`-+$`） | — |
| 15 | 截断到 200 字符（`MAX_MODEL_NAME_LENGTH`） | — |

> 清洗结果为空串时 `resolveModel` 直接返回 fallback `{ canonical_model: "unknown", model_family: "unknown", matched: "fallback" }`。`:preview` 后缀不在清洗阶段剥离，由规则（如 `gemini-2\.5-pro(?:-preview.*)?$`）匹配。`cleanModelName` 不会把 `-` 变成 `.`，例如 `claude-opus-4-5` 清洗后仍是 `claude-opus-4-5`（规则用 `[.-]` 同时接受两种写法）。

### 5.2 匹配顺序与校验（`resolveModel` / `compileNormalization` / `compileRule`）

1. 清洗；空串 → fallback `unknown` / `unknown`。
2. 编译配置（`compileNormalization(config)`，按配置对象 `WeakMap` 缓存）：
   - **exact**：每个键再经 `cleanModelName(key)`（为空则退 `key.trim().toLowerCase()`）；值必须含非空字符串 `canonical_model`，否则忽略该项。exact 值是 **`NormalizationAlias` 对象** `{ canonical_model, model_family }`，不是字符串。
   - **rules**：非数组按空数组；总条数超过 500 抛错（`too many normalization rules`）；只保留 `enabled !== false` 的规则；按 `priority` 升序排序（缺省按 0）；先检查启用规则 `id` 重复并抛错；逐条 `compileRule`：`id`、`pattern`（≤ 300 字符）、`canonical_model`、`model_family` 必须为非空字符串；`flags = rule.flags ?? ''`，必须匹配 `^[ims]*$`（只允许 `i / m / s`）；`new RegExp(pattern, flags)` 失败抛错（错误消息带规则 id）。
   - **默认 flags 是空字符串**（区分大小写），不是 `i`；由于 `cleanModelName` 已把输入转小写、默认规则 pattern 也全为小写，默认目录无需 `i`。需要匹配大写输入的自定义规则须显式写 `"flags": "i"`。
3. exact 查找：`compiled.exact.get(cleaned)` 命中 → `canonical_model` / `model_family` 经 `sanitizeModelId` 规范化后返回，`matched: "exact"`（无 `rule_id`）。
4. 正则规则：按 priority 升序对启用规则执行 `regex.lastIndex = 0; regex.test(cleaned)`，**首个命中**生效 → 经 `sanitizeModelId` 返回，`matched: "rule"`、`rule_id: rule.id`。模式通常自带 `^...$`，故默认整串匹配。
5. 回退（fallback）：`canonical_model = sanitizeModelId(cleaned)`；`model_family = deriveModelFamily(canonical_model)`；`matched: "fallback"`。

**`sanitizeModelId(value)`**：`trim` → 小写 → 每段连续非 `[a-z0-9._-]` 字符替换为单个 `-` → 去首尾 `[-._]+` → 截断 80 字符 → 空则 `unknown`。未知模型没有费率行时定价返回 `pricing_matched=false、estimated_cost_usd=0`。

### 5.3 默认 exact 别名（`DEFAULT_NORMALIZATION.exact`，共 4 项）

| 清洗后名称（键） | canonical_model | model_family |
| --- | --- | --- |
| `claude-3.5-sonnet` | `claude-3.5-sonnet` | `claude-3.5` |
| `claude-3.7-sonnet` | `claude-3.7-sonnet` | `claude-3.7` |
| `deepseek-chat` | `deepseek-chat` | `deepseek-v3` |
| `deepseek-reasoner` | `deepseek-reasoner` | `deepseek-r1` |

> 例：`deepseek-chat` → `deepseek-chat` / family `deepseek-v3`；`deepseek-reasoner` → `deepseek-reasoner` / family `deepseek-r1`。表中另有同名的正则规则，exact 优先。

### 5.4 默认正则规则（`DEFAULT_NORMALIZATION.rules`，共 **39** 条，按 priority 升序；全部未写 flags（默认 `""`）、全部 enabled）

| id | priority | pattern | canonical_model | model_family |
| --- | ---: | --- | --- | --- |
| `claude-opus-4.5` | 10 | `^claude-opus-4[.-]5$` | `claude-opus-4.5` | `claude-4` |
| `claude-opus-4.1` | 11 | `^claude-opus-4[.-]1$` | `claude-opus-4.1` | `claude-4` |
| `claude-opus-4` | 12 | `^claude-opus-4$` | `claude-opus-4` | `claude-4` |
| `claude-sonnet-4.5` | 13 | `^claude-sonnet-4[.-]5$` | `claude-sonnet-4.5` | `claude-4` |
| `claude-sonnet-4` | 14 | `^claude-sonnet-4$` | `claude-sonnet-4` | `claude-4` |
| `claude-haiku-4.5` | 15 | `^claude-haiku-4[.-]5$` | `claude-haiku-4.5` | `claude-4` |
| `claude-3.5-sonnet` | 16 | `^claude-3[.-]5-sonnet$` | `claude-3.5-sonnet` | `claude-3.5` |
| `claude-3.7-sonnet` | 17 | `^claude-3[.-]7-sonnet$` | `claude-3.7-sonnet` | `claude-3.7` |
| `claude-3-opus` | 18 | `^claude-3-opus$` | `claude-3-opus` | `claude-3` |
| `gpt-4o-mini` | 20 | `^gpt-4o-mini$` | `gpt-4o-mini` | `gpt-4o` |
| `gpt-4o` | 21 | `^gpt-4o$` | `gpt-4o` | `gpt-4o` |
| `gpt-4.1-nano` | 22 | `^gpt-4\.1-nano$` | `gpt-4.1-nano` | `gpt-4.1` |
| `gpt-4.1-mini` | 23 | `^gpt-4\.1-mini$` | `gpt-4.1-mini` | `gpt-4.1` |
| `gpt-4.1` | 24 | `^gpt-4\.1$` | `gpt-4.1` | `gpt-4.1` |
| `gpt-5-mini` | 25 | `^gpt-5-mini$` | `gpt-5-mini` | `gpt-5` |
| `gpt-5-codex` | 26 | `^gpt-5-codex$` | `gpt-5-codex` | `gpt-5` |
| `gpt-5` | 27 | `^gpt-5$` | `gpt-5` | `gpt-5` |
| `o3-mini` | 28 | `^o3-mini$` | `o3-mini` | `o-series` |
| `o4-mini` | 29 | `^o4-mini$` | `o4-mini` | `o-series` |
| `o3` | 30 | `^o3$` | `o3` | `o-series` |
| `gemini-2.5-flash-lite` | 31 | `^gemini-2\.5-flash-lite(?:-preview.*)?$` | `gemini-2.5-flash-lite` | `gemini-2.5` |
| `gemini-2.5-flash` | 32 | `^gemini-2\.5-flash(?:-preview.*)?$` | `gemini-2.5-flash` | `gemini-2.5` |
| `gemini-2.5-pro` | 33 | `^gemini-2\.5-pro(?:-preview.*)?$` | `gemini-2.5-pro` | `gemini-2.5` |
| `gemini-2.0-flash` | 34 | `^gemini-2\.0-flash(?:-001)?$` | `gemini-2.0-flash` | `gemini-2.0` |
| `deepseek-v4.1-flash` | 40 | `^deepseek-v4\.1-flash$` | `deepseek-v4.1-flash` | `deepseek-v4` |
| `deepseek-v3.1` | 41 | `^deepseek-v3\.1$` | `deepseek-v3.1` | `deepseek-v3` |
| `deepseek-v3` | 42 | `^deepseek-v3$` | `deepseek-v3` | `deepseek-v3` |
| `deepseek-r1` | 43 | `^deepseek-r1$` | `deepseek-reasoner` | `deepseek-r1` |
| `deepseek-chat` | 44 | `^deepseek-chat$` | `deepseek-chat` | `deepseek-v3` |
| `deepseek-reasoner` | 45 | `^deepseek-reasoner$` | `deepseek-reasoner` | `deepseek-r1` |
| `kimi-k3.2-flash` | 50 | `^kimi-k3\.2-flash$` | `kimi-k3.2-flash` | `kimi-k3` |
| `kimi-k2-thinking` | 51 | `^kimi-k2(?:-\d{4})?-thinking$` | `kimi-k2-thinking` | `kimi-k2` |
| `kimi-k2` | 52 | `^kimi-k2(?:-\d{4})?(?:-preview)?$` | `kimi-k2` | `kimi-k2` |
| `qwen3-coder` | 60 | `^qwen3-coder(?:-.*)?$` | `qwen3-coder` | `qwen3` |
| `qwen3-max` | 61 | `^qwen3-max(?:-.*)?$` | `qwen3-max` | `qwen3` |
| `glm-4.6` | 70 | `^glm-4\.6$` | `glm-4.6` | `glm-4` |
| `glm-4.5` | 71 | `^glm-4\.5$` | `glm-4.5` | `glm-4` |
| `minimax-m2` | 80 | `^minimax-m2$` | `minimax-m2` | `minimax-m2` |
| `grok-4` | 90 | `^grok-4$` | `grok-4` | `grok-4` |

> 说明：pattern 列为实际字符串（未做额外转义）；无规则设置 `flags`（编译后为 `""`，区分大小写，输入已小写）。`kimi-k3\.2-flash` 规则存在但 `DEFAULT_PRICING` 暂无对应费率行（未定价，`pricing_matched=false`），待确认是否补价。规则可经 `PUT /api/v1/config/catalog` 热更新；采集器每轮同步前若发现 `catalog.version` 变化则拉取新目录覆盖本地缓存。**最终实现以 `packages/shared/src/catalog.ts` 为准**。

### 5.5 fallback family 派生 `deriveModelFamily(canonicalModel)`（按实际代码顺序）

先 `trim().toLowerCase()`；空串或 `unknown` → `unknown`。随后依次判断（首个命中生效）：

| 顺序 | 匹配（正则） | family |
| ---: | --- | --- |
| 1 | `^claude-(?:sonnet\|opus\|haiku)-4` 或 `^claude-4` | `claude-4` |
| 2 | `^claude-3[.-]5` | `claude-3.5` |
| 3 | `^claude-3[.-]7` | `claude-3.7` |
| 4 | `^claude-3` | `claude-3` |
| 5 | `^claude-2` | `claude-2` |
| 6 | `^claude` | `claude` |
| 7 | `^gpt-5` | `gpt-5` |
| 8 | `^gpt-4\.1` | `gpt-4.1` |
| 9 | `^gpt-4o` | `gpt-4o` |
| 10 | `^gpt-4` | `gpt-4` |
| 11 | 捕获 `^gpt-(\d+(?:\.\d+)?)` | `gpt-<版本>` |
| 12 | `^o\d(?:-\|$)` | `o-series` |
| 13 | 捕获 `^gemini-(\d+\.\d+)`，否则 `^gemini-(\d+)` | `gemini-<版本>` |
| 14 | `^gemini` | `gemini` |
| 15 | 捕获 `^deepseek-v(\d+)` | `deepseek-v<N>` |
| 16 | `^deepseek-(?:reasoner\|r1)` | `deepseek-r1` |
| 17 | `^deepseek` | `deepseek` |
| 18 | 捕获 `^kimi-k(\d+)` | `kimi-k<N>` |
| 19 | `^kimi` | `kimi` |
| 20 | 捕获 `^qwen[-_]?(\d+)` | `qwen<N>` |
| 21 | `^qwen` | `qwen` |
| 22 | 捕获 `^glm-(\d+)` | `glm-<N>` |
| 23 | 捕获 `^minimax-m(\d+)` | `minimax-m<N>` |
| 24 | 捕获 `^grok-(\d+)` | `grok-<N>` |
| 25 | 捕获 `^mimo-v(\d+(?:\.\d+)?)` | `mimo-v<X.Y>` |
| 26 | 否则取首段 `split(/[-.]/)[0]` 并 `sanitizeModelId` | 首段（如 `foo-bar` → `foo`） |

> 例：`claude-sonnet-4.5` → `claude-4`；`gpt-4o` / `gpt-4o-mini` → `gpt-4o`；`gpt-4.1-mini` → `gpt-4.1`；`o3` → `o-series`；`gemini-2.5-pro` → `gemini-2.5`；`deepseek-v4.1-flash` → `deepseek-v4`；`kimi-k2-thinking` → `kimi-k2`。注意 `glm` 与 `minimax` 没有单独的无版本回退分支：`glm-xyz` 会落到首段 `glm`。fallback 仅用于没有 exact / 规则命中的模型；已命中规则的 family 以规则或 exact 表中的 `model_family` 为准。

### 5.6 接口契约（`packages/shared` 真实导出）

```ts
// types.ts
export interface NormalizationAlias { canonical_model: string; model_family: string }
export interface NormalizationRule {
  id: string; pattern: string; flags?: string; canonical_model: string; model_family: string;
  priority: number; enabled?: boolean; notes?: string;
}
export interface NormalizationConfig { exact: Record<string, NormalizationAlias>; rules: NormalizationRule[] }

// normalize.ts
export interface ModelResolution { canonical_model: string; model_family: string; matched: 'exact' | 'rule' | 'fallback'; rule_id?: string }
export interface CompiledNormalization {
  config: NormalizationConfig; exact: Map<string, NormalizationAlias>;
  rules: Array<{ rule: NormalizationRule; regex: RegExp }>;
}
export function cleanModelName(raw: string | null | undefined): string;
export function compileRule(rule: NormalizationRule): { rule: NormalizationRule; regex: RegExp };
export function compileNormalization(config: NormalizationConfig): CompiledNormalization;
export function resolveModel(rawModel: string, config: NormalizationConfig): ModelResolution;
export function normalizeModel(rawModel: string, config: NormalizationConfig): { canonical_model: string; model_family: string };
export function deriveModelFamily(canonicalModel: string): string;

// catalog.ts
export const DEFAULT_NORMALIZATION: NormalizationConfig;
export const DEFAULT_CATALOG_UPDATED_AT = '2026-01-01T00:00:00.000Z';
export const DEFAULT_CATALOG: CatalogConfig; // { version: 1, updated_at, normalization, pricing }
export function normalizeModelWithDefault(rawModel: string): { canonical_model: string; model_family: string };
```

---

## 6. 厂商归因

实现位置：`packages/shared/src/vendors.ts`（纯函数，无网络调用、不读取密钥）。输出 `VendorContext / ResolvedVendorContext`：`{ provider_vendor, provider_type, matched_by, multiplier? }`，直接对应 `UsageEvent.provider_vendor / provider_type`。

### 6.1 内置厂商表 `BUILTIN_VENDORS`（22 项，顺序即表顺序；含 local / relay / unknown）

| vendor | provider_type | 别名（`aliases`，小写连字符形式） | 主机识别（精确 `hosts` / 后缀 `*host_suffixes` / 正则 `host_regexes`） |
| --- | --- | --- | --- |
| `anthropic` | `official` | `anthropic`, `anthropic-official`, `claude` | `api.anthropic.com` |
| `openai` | `official` | `openai` | `api.openai.com` |
| `google` | `official` | `google`, `google-ai`, `googleai`, `gemini`, `google-ai-studio`, `ai-studio` | `generativelanguage.googleapis.com` |
| `vertex` | `cloud_platform` | `vertex`, `vertex-ai`, `vertexai`, `google-vertex` | `aiplatform.googleapis.com`<br>regex `^[a-z0-9-]+-aiplatform\.googleapis\.com$` |
| `azure` | `cloud_platform` | `azure`, `azure-openai`, `azureai`, `azure-ai` | `models.inference.ai.azure.com`<br>*`.openai.azure.com`<br>*`.cognitiveservices.azure.com`<br>*`.services.ai.azure.com` |
| `bedrock` | `cloud_platform` | `bedrock`, `aws-bedrock`, `aws` | regex `^bedrock(?:-runtime)?\.[a-z0-9-]+\.amazonaws\.com(?:\.cn)?$`<br>regex `^bedrock\.amazonaws\.com(?:\.cn)?$` |
| `openrouter` | `aggregator` | `openrouter`, `openrouter-ai` | `openrouter.ai` |
| `together` | `aggregator` | `together`, `together-ai`, `togetherai` | `api.together.xyz`<br>`api.together.ai` |
| `fireworks` | `aggregator` | `fireworks`, `fireworks-ai`, `fireworksai` | `api.fireworks.ai` |
| `groq` | `cloud_platform` | `groq` | `api.groq.com` |
| `deepseek` | `official` | `deepseek` | `api.deepseek.com` |
| `moonshot` | `official` | `moonshot`, `moonshot-ai`, `kimi` | `api.moonshot.cn`<br>`api.moonshot.ai` |
| `minimax` | `official` | `minimax`, `minimaxi`, `minimax-ai` | `api.minimax.chat`<br>`api.minimaxi.com`<br>`api.minimax.io` |
| `xai` | `official` | `xai`, `x-ai`, `xai-grok`, `grok` | `api.x.ai` |
| `zhipu` | `official` | `zhipu`, `zhipu-ai`, `bigmodel`, `z-ai`, `zai`, `glm` | `open.bigmodel.cn`<br>`api.z.ai` |
| `alibaba` | `cloud_platform` | `alibaba`, `alibaba-cloud`, `aliyun`, `dashscope`, `qwen` | `dashscope.aliyuncs.com`<br>`dashscope-intl.aliyuncs.com` |
| `mistral` | `official` | `mistral`, `mistralai`, `mistral-ai` | `api.mistral.ai` |
| `local-ollama` | `local` | `ollama`, `local-ollama` | — |
| `local-lmstudio` | `local` | `lmstudio`, `lm-studio`, `local-lmstudio` | — |
| `local-proxy` | `relay` | `local-proxy` | — |
| `relay-custom` | `relay` | `relay-custom`, `relay` | — |
| `unknown` | `unknown` | —（无别名） | — |

> 校验：`VendorNameSchema = ^[\p{L}\p{N}][\p{L}\p{N}._-]{0,79}$`（`u` 标志）——允许 Unicode 字母/数字（可中文）、不允许空白，1–80 字符；自定义 vendor（经 `vendor_map`）也要满足它。`provider_type` 只允许 `official / cloud_platform / aggregator / relay / local / unknown`。

### 6.2 本地 / 环回判定

- `isLoopbackHost(host)` 仅认 `localhost`、`::1`、`0.0.0.0`、`127.x.x.x`（正则 `^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$`）。
- **没有**「私网 10.* / 172.16–31.* / 192.168.* 自动归 local-proxy」的逻辑：非环回 host 不参与本地判定，也不命中任何内置 hosts → 无 hint 时按 6.4 第 ⑥ 步落入 `relay-custom / relay`（`fallback`）。需要把局域网网关归为本地时，在 `vendor_map` 中显式配置。
- 环回端口：`OLLAMA_PORTS = {11434}`、`LMSTUDIO_PORTS = {1234}`；组合文本 `combined = hint + " " + prefix`，匹配 `/ollama/` 或 `/lm-?studio/`（命中规则见 6.4 第 ④ 步）。

### 6.3 输入解析辅助（真实函数名）

- `parseEndpointHint(value)` → `{ host, port, is_loopback } | null`：`trim`；无 scheme 时补 `http://`；`new URL`；仅接受 `http / https / grpc / grpcs`（其他→`null`）；hostname 小写、去方括号、去尾部点，空→`null`；`port` 无效→`null`；注意 URL 会把默认端口 443/80 归一化为空，因此 `port` 通常为 `null`。解析失败返回 null。
- `canonicalizeHost(endpoint)` → `string | null`：解析 endpoint 并返回规范化 host，失败或空返回 `null`。
- 内部辅助 `normalizeHint(value)`（未导出）：非字符串→`''`；`trim` + 小写；去首尾引号（`"` / `'`）；空白与下划线连续段 `[\s_]+` → `-`；去尾部 `/`。
- 内部辅助 `looksLikeHost(value)`（未导出）：匹配 `^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?(?::\d+)?(?:\/.*)?$` 且包含 `.`。
- `extractModelPrefix(raw)`：`trim` → 去前缀 `^custom_provider:`（不区分大小写）→ 按 `/` 或 `~` 切段取首段 → `normalizeHint`（用于「未配置 vendor_map 时的模型前缀回退」与 vendor_map 的 alias 比对）。
- `matchBuiltinVendorByAlias(alias)`：经 `normalizeHint` 后查内置别名表 → 命中返回定义，否则 undefined。
- `matchBuiltinVendorByHost(host)`：小写；环回→undefined；按表顺序逐条匹配 `hosts` 精确等值、`host_suffixes` 后缀（`.endsWith`）、`host_regexes` 新建正则匹配；首个命中返回定义。
- `getBuiltinVendor(vendor)`、`isProviderType(value)`。

### 6.4 归因决策顺序 `inferVendorContext(input = {})`

输入：`InferVendorInput { endpointUrl?, providerHint?, modelPrefix?, vendorMap? }`。先做预处理：
1. `endpoint = parseEndpointHint(input.endpointUrl)`（非法即 null）。
2. `rawHint = trim(providerHint)`；若没有 `endpoint` 且 `rawHint` 非空：尝试 `asEndpoint = parseEndpointHint(rawHint)`，若解析成功且（`rawHint` 含 `:` 或 `/`，或 `looksLikeHost(rawHint)`）则把它当作 `endpoint` 并把 `rawHint` 置空。
3. `hint = normalizeHint(rawHint)`；`prefix = extractModelPrefix(input.modelPrefix ?? "")`。

随后按下列顺序，**首个命中即返回**：

| 顺序 | 条件 | 结果（`provider_vendor / provider_type / matched_by`） |
| ---: | --- | --- |
| ① | `vendorMap` 按数组顺序逐条（内部函数 `resolveVendorMapEntry`，未导出）：条目 `vendor` 非空且 `provider_type` 合法；若条目有 `host` 且存在 `endpoint`：`parseEndpointHint(entry.host)` 的 host 与 endpoint.host 相同，且（条目未指定端口，或端口相同）→ 命中；否则（无论 `endpoint` 是否存在）若条目有 `alias`：`normalizeHint(alias)` 等于 `hint` 或等于 `prefix` → 命中 | 条目的 `vendor.trim()` / `provider_type` / `vendor_map`；若条目带有限且 >0 的 `multiplier`，一并返回 |
| ② | `hint` 非空 | 内置别名表查 `hint` → 命中返回该厂商 / `provider_hint`；未命中继续（不直接 fallback） |
| ③ | `endpoint` 存在且非 loopback | `matchBuiltinVendorByHost(endpoint.host)` → 命中返回该厂商 / `endpoint_host` |
| ④ | `endpoint.is_loopback` 为真 | `combined = hint + " " + prefix`：端口 ∈ {11434} 或 `/ollama/.test(combined)` → `local-ollama / local / loopback`；否则端口 ∈ {1234} 或 `/lm-?studio/.test(combined)` → `local-lmstudio / local / loopback`；否则若 `!hint && !prefix` → `local-proxy / relay / loopback`；否则 → `relay-custom / relay / fallback` |
| ⑤ | 无 `hint`、无 `endpoint`、`prefix` 非空 | 内置别名表查 `prefix` → 命中返回该厂商 / `model_prefix` |
| ⑥ | `hint`、`endpoint`、`prefix` 任一非空但以上均未命中 | `relay-custom / relay / fallback` |
| ⑦ | 全部为空 | `unknown / unknown / fallback` |

**优先级要点**：`vendor_map` 最高；内置别名（`providerHint`，如 `openrouter`、`anthropic`）**优先于**公网 endpoint host 的匹配；公网 endpoint 仅在第 ③ 步参与；环回 endpoint 在第 ④ 步处理。`inferVendorContext` 本身在无任何输入时返回 `unknown / unknown`；各适配器应提供自己的 `providerHint` 默认值（如 claude-code 无 `base_url` 时 `anthropic`、codex 无 `model_provider` 时 `openai`、Gemini CLI 为 `google`、opencode 取 `providerID`、deepseek-harness 默认 `deepseek`），再由本函数兜底。

**multiplier 语义**：`VendorMapEntry.multiplier`（校验为 > 0 且 ≤ 1000 的有限正数；缺省 1）只用于 `buildUsageEvent` 计算 `estimated_cost_usd`（`estimateUsageCost(..., { multiplier })`，即 `calculateTokenCost(rates, tokens, multiplier)`），**不写入** `UsageEvent`（schema 无此字段），也不改变 token 数。

### 6.5 相关类型（`types.ts` / `schemas.ts`）

```ts
export type ProviderType = 'official' | 'cloud_platform' | 'aggregator' | 'relay' | 'local' | 'unknown';
export type VendorMatchSource = 'vendor_map' | 'provider_hint' | 'endpoint_host' | 'model_prefix' | 'loopback' | 'fallback';
// VendorMapEntrySchema：strict；host 1–255 可选、alias 1–80 可选，但至少提供 host 或 alias 之一；
// vendor 满足 VendorNameSchema（^[\p{L}\p{N}][\p{L}\p{N}._-]{0,79}$/u）；multiplier 有限数 >0 且 ≤1000
export interface VendorMapEntry { host?: string; alias?: string; vendor: string; provider_type: ProviderType; multiplier?: number }
export interface VendorContext { provider_vendor: string; provider_type: ProviderType }
export interface InferVendorInput { endpointUrl?: string | null; providerHint?: string | null; modelPrefix?: string | null; vendorMap?: VendorMapEntry[] | null }
export interface ResolvedVendorContext extends VendorContext { matched_by: VendorMatchSource; multiplier?: number }
export interface VendorDefinition { vendor: string; provider_type: ProviderType; aliases: string[]; hosts?: string[]; host_suffixes?: string[]; host_regexes?: string[] }
export const BUILTIN_VENDORS: readonly VendorDefinition[];
export interface EndpointHint { host: string; port: number | null; is_loopback: boolean }
export function inferVendorContext(input?: InferVendorInput): ResolvedVendorContext;
export function parseEndpointHint(endpoint: string | null | undefined): EndpointHint | null;
export function canonicalizeHost(endpoint: string | null | undefined): string | null;
export function isLoopbackHost(host: string): boolean;
```

---

## 7. 定价模型与默认费率表

实现位置：`packages/shared/src/pricing.ts`（纯函数）与 `packages/shared/src/catalog.ts`（默认费率 `DEFAULT_PRICING`、默认目录 `DEFAULT_CATALOG`）。所有成本均为**估算值**（`estimated_cost_usd`，USD），仅供参考。

### 7.1 计费单位与公式

- 费率单位：**USD / 1M tokens**；`ModelRates` 四个字段：`input_per_mtok`、`output_per_mtok`、`cache_read_per_mtok`、`cache_write_per_mtok`（真实字段名，**不是** `in/out/cache_read/cache_write`）。
- `calculateTokenCost(rates, tokens, multiplier = 1)`：
  - `safeMultiplier = (finite && > 0) ? multiplier : 1`
  - `usd = (input_tokens × input_per_mtok + output_tokens × output_per_mtok + cache_read_tokens × cache_read_per_mtok + cache_write_tokens × cache_write_per_mtok) / 1_000_000`
  - `estimated_cost_usd = round6(max(0, usd × safeMultiplier))`，其中 `round6(v) = Math.round((v + Number.EPSILON) * 1e6) / 1e6`。
- `reasoning_tokens` 已含在 `output_tokens` 中，**不另行计费**；缓存读写各按对应费率，普通输入不含缓存。
- **未分类事件近似计价**：当 `tokens.is_unclassified_breakdown=true` 时，`estimateUsageCost` 把 `total_tokens` 当作 `input_tokens`（其余分量置 0）按输入费率计价，返回 `pricing_basis: "unclassified_approx"`（`pricing_matched=true` 若模型有费率）；这是文档化的近似，页面需标注口径。
- **未定价模型**：`resolveRates` 为 null 时返回 `{ estimated_cost_usd: 0, pricing_matched: false, pricing_basis: "unmatched" }`，不得把 0 展示成真实免费。
- 服务端查询（第 9 节）按当前 catalog 对事件**重算**成本（`SUM` 后 `round6`），采集器上报的 `estimated_cost_usd` 仅作离线参考与快照。

### 7.2 `CatalogConfig` 结构与样例（真实字段名）

```ts
export interface ModelRates {
  input_per_mtok: number;
  output_per_mtok: number;
  cache_read_per_mtok: number;
  cache_write_per_mtok: number;
}
export interface ModelPricing {
  default: ModelRates;
  vendors?: Record<string, ModelRates>; // key = provider_vendor，厂商级覆盖
}
export interface CatalogUpdateRequest {
  normalization: NormalizationConfig; // { exact: Record<string, NormalizationAlias>; rules: NormalizationRule[] }
  pricing: Record<string, ModelPricing>;
}
export interface CatalogConfig {
  version: number;           // 正整数，每次 PUT 成功递增
  updated_at: string;        // ISO 8601；DEFAULT_CATALOG 为 '2026-01-01T00:00:00.000Z'
  normalization: NormalizationConfig;
  pricing: Record<string, ModelPricing>;
}
```

样例（结构示意，`exact` 的值是对象、`rules` 每条带 `id` 与 `priority`；完整默认值见 5.3 / 5.4 / 7.3）：

```json
{
  "version": 1,
  "updated_at": "2026-01-01T00:00:00.000Z",
  "normalization": {
    "exact": {
      "deepseek-chat": {
        "canonical_model": "deepseek-chat",
        "model_family": "deepseek-v3"
      }
    },
    "rules": [
      {
        "id": "gpt-4o",
        "priority": 21,
        "pattern": "^gpt-4o$",
        "canonical_model": "gpt-4o",
        "model_family": "gpt-4o"
      }
    ]
  },
  "pricing": {
    "gpt-4o": {
      "default": {
        "input_per_mtok": 2.5,
        "output_per_mtok": 10,
        "cache_read_per_mtok": 1.25,
        "cache_write_per_mtok": 0
      }
    },
    "deepseek-chat": {
      "default": {
        "input_per_mtok": 0.27,
        "output_per_mtok": 1.1,
        "cache_read_per_mtok": 0.07,
        "cache_write_per_mtok": 0
      },
      "vendors": {
        "deepseek": {
          "input_per_mtok": 0.27,
          "output_per_mtok": 1.1,
          "cache_read_per_mtok": 0.07,
          "cache_write_per_mtok": 0
        }
      }
    }
  }
}
```

> `DEFAULT_CATALOG.updated_at = '2026-01-01T00:00:00.000Z'`（常量 `DEFAULT_CATALOG_UPDATED_AT`）、`version = 1`，含全部 39 条默认规则、4 条 exact 与 34 个模型费率；默认费率均只有 `default`、未配置 `vendors` 覆盖。`validateCatalogConfig(catalog)` → `{ ok: boolean; errors: string[] }` 校验项：非对象报错；`version` 正整数；`updated_at` 可被 `Date.parse`（否则 "updated_at must be an ISO-8601 timestamp"）；`compileNormalization` 不抛错；`pricing` 为对象且每个键匹配 `^[a-z0-9][a-z0-9._-]{0,79}$`（`i`）；每个 `ModelPricing` 为对象、`default` 为四费率齐全且均为有限数 0..1_000_000 的对象、`vendors` 若存在则为对象且其每个值同样校验。

### 7.3 默认定价表 `DEFAULT_PRICING`（**34** 个 canonical_model；USD / 1M tokens；全部仅有 `default`）

| canonical_model | model_family（按默认归一化） | input_per_mtok | output_per_mtok | cache_read_per_mtok | cache_write_per_mtok | 备注 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `claude-sonnet-4` | `claude-4` | 3 | 15 | 0.3 | 3.75 | — |
| `claude-sonnet-4.5` | `claude-4` | 3 | 15 | 0.3 | 3.75 | — |
| `claude-opus-4` | `claude-4` | 15 | 75 | 1.5 | 18.75 | — |
| `claude-opus-4.1` | `claude-4` | 15 | 75 | 1.5 | 18.75 | — |
| `claude-opus-4.5` | `claude-4` | 5 | 25 | 0.5 | 6.25 | — |
| `claude-haiku-4.5` | `claude-4` | 1 | 5 | 0.1 | 1.25 | — |
| `claude-3.5-sonnet` | `claude-3.5` | 3 | 15 | 0.3 | 3.75 | — |
| `claude-3.7-sonnet` | `claude-3.7` | 3 | 15 | 0.3 | 3.75 | — |
| `claude-3-opus` | `claude-3` | 15 | 75 | 1.5 | 18.75 | — |
| `gpt-4o` | `gpt-4o` | 2.5 | 10 | 1.25 | 2.5 | — |
| `gpt-4o-mini` | `gpt-4o` | 0.15 | 0.6 | 0.075 | 0.15 | — |
| `gpt-4.1` | `gpt-4.1` | 2 | 8 | 0.5 | 2 | — |
| `gpt-4.1-mini` | `gpt-4.1` | 0.4 | 1.6 | 0.1 | 0.4 | — |
| `gpt-4.1-nano` | `gpt-4.1` | 0.1 | 0.4 | 0.025 | 0.1 | — |
| `gpt-5` | `gpt-5` | 1.25 | 10 | 0.125 | 1.25 | — |
| `gpt-5-mini` | `gpt-5` | 0.25 | 2 | 0.025 | 0.25 | — |
| `gpt-5-codex` | `gpt-5` | 1.25 | 10 | 0.125 | 1.25 | — |
| `o3` | `o-series` | 2 | 8 | 0.5 | 2 | — |
| `o4-mini` | `o-series` | 1.1 | 4.4 | 0.275 | 1.1 | — |
| `gemini-2.5-pro` | `gemini-2.5` | 1.25 | 10 | 0.3125 | 1.25 | — |
| `gemini-2.5-flash` | `gemini-2.5` | 0.3 | 2.5 | 0.075 | 0.3 | — |
| `gemini-2.0-flash` | `gemini-2.0` | 0.1 | 0.4 | 0.025 | 0.1 | — |
| `deepseek-v4.1-flash` | `deepseek-v4` | 0.27 | 1.1 | 0.07 | 0 | 占位示例价（同 deepseek-v3.1），待确认 |
| `deepseek-chat` | `deepseek-v3` | 0.27 | 1.1 | 0.07 | 0 | — |
| `deepseek-reasoner` | `deepseek-r1` | 0.55 | 2.19 | 0.14 | 0 | — |
| `deepseek-v3` | `deepseek-v3` | 0.27 | 1.1 | 0.07 | 0 | — |
| `deepseek-v3.1` | `deepseek-v3` | 0.27 | 1.1 | 0.07 | 0 | — |
| `kimi-k2` | `kimi-k2` | 0.6 | 2.5 | 0.15 | 0.6 | — |
| `kimi-k2-thinking` | `kimi-k2` | 0.6 | 2.5 | 0.15 | 0.6 | — |
| `qwen3-coder` | `qwen3` | 0.3 | 1.2 | 0.03 | 0.3 | — |
| `qwen3-max` | `qwen3` | 1.2 | 6 | 0.24 | 1.2 | — |
| `glm-4.6` | `glm-4` | 0.6 | 2.2 | 0.11 | 0.6 | — |
| `minimax-m2` | `minimax-m2` | 0.3 | 1.2 | 0.03 | 0.3 | — |
| `grok-4` | `grok-4` | 3 | 15 | 0.75 | 3 | — |

> 说明：`deepseek-v4.1-flash` 为新增模型，当前费率（0.27 / 1.10 / 0.07 / 0）是**暂按 `deepseek-v3.1` 填写的占位示例价**，已在 §15 列为待确认项；`kimi-k3.2-flash` 有归一化规则但暂无费率行，命中它的事件为未定价（`pricing_matched=false`）。所有费率均为示例默认值，正式定价以用户确认后的 catalog 为准；服务端允许通过 `PUT /api/v1/config/catalog` 调整并保留版本号。

### 7.4 接口契约（`packages/shared` 真实导出）

```ts
// pricing.ts
export interface ResolvedRates { rates: ModelRates; basis: 'vendor_override' | 'model_default' }
export function resolveRates(catalog: CatalogConfig, canonicalModel: string, vendor?: string | null): ResolvedRates | null;
export function describeRates(rates: ModelRates): string; // 人类可读费率描述
export function calculateTokenCost(rates: ModelRates, tokens: TokenTotals, multiplier?: number): number;
export function estimateUsageCost(
  catalog: CatalogConfig, canonicalModel: string, vendor: string | null | undefined,
  tokens: TokenTotals, options?: { multiplier?: number }
): CostEstimate; // { estimated_cost_usd: number; pricing_matched: boolean; pricing_basis: 'vendor_override' | 'model_default' | 'unclassified_approx' | 'unmatched' }
export function effectiveCostPerMillion(costUsd: number, totalTokens: number): number | null; // round6(cost / totalTokens * 1e6)，非有限或 total<=0 → null
export function cacheHitRate(input: number, cacheRead: number, cacheWrite: number): number | null; // cacheRead / (input + cacheRead + cacheWrite)，分母<=0 → null
export function inputOutputRatio(input: number, output: number): number | null; // input / output，output<=0 → null

// catalog.ts
export const DEFAULT_CATALOG_UPDATED_AT = '2026-01-01T00:00:00.000Z';
export const DEFAULT_NORMALIZATION: NormalizationConfig;
export const DEFAULT_PRICING: Record<string, ModelPricing>;
export const DEFAULT_CATALOG: CatalogConfig;
export function normalizeModelWithDefault(rawModel: string): { canonical_model: string; model_family: string };
export interface CatalogValidationResult { ok: boolean; errors: string[] }
export function validateCatalogConfig(catalog: CatalogConfig): CatalogValidationResult;
```

- `resolveRates(catalog, canonicalModel, vendor?)`：`pricing[canonicalModel]` 不存在或没有 `default` → `null`；当 `vendor` 为非空字符串且 `entry.vendors[vendor]` 存在（且费率对象有效）→ `{ rates: override, basis: "vendor_override" }`；否则 `{ rates: entry.default, basis: "model_default" }`。
- `effectiveCostPerMillion`、`cacheHitRate`、`inputOutputRatio` 用于 §9 查询响应中的 `effective_cost_per_mtok / cache_hit_rate / input_output_ratio` 聚合字段。

---

## 8. 云端数据库设计（SQLite WAL）

### 8.1 PRAGMA 与连接设置

```sql
PRAGMA journal_mode = WAL;      -- 读写并发，崩溃安全
PRAGMA synchronous = NORMAL;    -- WAL 下兼顾性能与安全
PRAGMA foreign_keys = ON;
PRAGMA busy_timeout = 5000;
PRAGMA wal_autocheckpoint = 1000;
```

数据库文件位于数据卷 `/data/tokenpulse.sqlite`（`DATABASE_PATH` 可覆盖），WAL/SHM 同目录，备份时整体拷贝 `/data` 卷。

### 8.2 DDL 草案（迁移 0001_init.sql；另有 0002_device_name_hint.sql 为 `api_tokens` 增加 `device_name_hint` 列）

```sql
CREATE TABLE IF NOT EXISTS usage_events (
  event_id                TEXT PRIMARY KEY CHECK (length(event_id) = 64),          -- sha256 hex (小写)
  device_id               TEXT NOT NULL CHECK (length(device_id) = 64),
  device_name             TEXT NOT NULL CHECK (length(device_name) BETWEEN 1 AND 128),
  timestamp_utc           TEXT NOT NULL,                         -- ISO 8601 UTC (..Z)
  local_date              TEXT NOT NULL,                         -- YYYY-MM-DD (collector local)
  harness_id              TEXT NOT NULL,                         -- 2..64，[a-z0-9-]
  harness_version         TEXT NOT NULL DEFAULT 'unknown',
  session_hash            TEXT NOT NULL CHECK (length(session_hash) = 64),          -- 不得为空串
  project_hash            TEXT NOT NULL CHECK (length(project_hash) = 64),          -- 不得为空串
  raw_model               TEXT NOT NULL,
  canonical_model         TEXT NOT NULL,
  model_family            TEXT NOT NULL,
  provider_vendor         TEXT NOT NULL,
  provider_type           TEXT NOT NULL DEFAULT 'unknown'
                          CHECK (provider_type IN ('official','cloud_platform','aggregator','relay','local','unknown')),
  input_tokens            INTEGER NOT NULL DEFAULT 0 CHECK (input_tokens >= 0),
  output_tokens           INTEGER NOT NULL DEFAULT 0 CHECK (output_tokens >= 0),
  cache_read_tokens       INTEGER NOT NULL DEFAULT 0 CHECK (cache_read_tokens >= 0),
  cache_write_tokens      INTEGER NOT NULL DEFAULT 0 CHECK (cache_write_tokens >= 0),
  reasoning_tokens        INTEGER NOT NULL DEFAULT 0 CHECK (reasoning_tokens >= 0),
  total_tokens            INTEGER NOT NULL DEFAULT 0 CHECK (total_tokens >= 0),
  is_unclassified_breakdown INTEGER NOT NULL DEFAULT 0 CHECK (is_unclassified_breakdown IN (0,1)),
  estimated_cost_usd      REAL NOT NULL DEFAULT 0,
  pricing_matched         INTEGER NOT NULL DEFAULT 0 CHECK (pricing_matched IN (0,1)),
  ingested_at             TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  -- 与 UsageEventSchema.superRefine 一致的不变量（分类完整事件必须四分量求和；未分类事件例外）
  CHECK (is_unclassified_breakdown = 1 OR total_tokens = input_tokens + output_tokens + cache_read_tokens + cache_write_tokens),
  CHECK (reasoning_tokens <= output_tokens)
);

CREATE INDEX IF NOT EXISTS idx_usage_ts          ON usage_events (timestamp_utc);
CREATE INDEX IF NOT EXISTS idx_usage_local_date  ON usage_events (local_date);
CREATE INDEX IF NOT EXISTS idx_usage_harness     ON usage_events (harness_id, local_date);
CREATE INDEX IF NOT EXISTS idx_usage_model_vendor ON usage_events (canonical_model, provider_vendor, local_date);
CREATE INDEX IF NOT EXISTS idx_usage_device      ON usage_events (device_id, timestamp_utc);

CREATE TABLE IF NOT EXISTS devices (
  device_id          TEXT PRIMARY KEY,
  device_name        TEXT NOT NULL DEFAULT '',               -- 最近一次上报 / 心跳的显示名
  platform           TEXT NOT NULL DEFAULT 'unknown',         -- 心跳上报，如 'win32' / 'darwin' / 'linux'（可空语义用 'unknown'）
  collector_version  TEXT NOT NULL DEFAULT 'unknown',
  enabled_harnesses  TEXT NOT NULL DEFAULT '[]',            -- JSON array<string>
  token_id           TEXT,                                   -- 绑定的 device token（可空）
  last_heartbeat_at  TEXT,                                   -- 最近一次心跳（/devices/heartbeat）
  last_sync_at       TEXT,                                   -- 最近一次成功 ingest
  created_at         TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at         TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE IF NOT EXISTS api_tokens (
  token_id      TEXT PRIMARY KEY,
  kind          TEXT NOT NULL CHECK (kind IN ('device','read')),
  token_hash    TEXT NOT NULL UNIQUE,                        -- sha256(secret) hex；不存明文
  label         TEXT,                                       -- 可空；API 返回 null 表示未设置标签
  device_id     TEXT,                                        -- device token 可选绑定设备
  device_name_hint TEXT,                                     -- 0002 迁移：签发 device token 时的设备名提示（不预绑定设备）
  created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  revoked_at    TEXT,
  last_used_at  TEXT
);
CREATE INDEX IF NOT EXISTS idx_api_tokens_hash ON api_tokens (token_hash);

CREATE TABLE IF NOT EXISTS catalog_config (
  id            INTEGER PRIMARY KEY CHECK (id = 1),           -- 单行表
  version       INTEGER NOT NULL,
  catalog_json  TEXT NOT NULL,
  updated_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS ingest_log (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  device_id             TEXT NOT NULL,
  received_at           TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  event_count           INTEGER NOT NULL,
  inserted_count        INTEGER NOT NULL,
  deduplicated_count    INTEGER NOT NULL,
  rejected_count        INTEGER NOT NULL DEFAULT 0,
  batch_id              TEXT,                                   -- 请求体 batch_id（若携带）
  catalog_version       INTEGER,                                -- 当前生效 catalog version（便于审计）
  request_bytes         INTEGER,
  duration_ms           INTEGER
);
CREATE INDEX IF NOT EXISTS idx_ingest_log_device ON ingest_log (device_id, received_at);
```

### 8.3 幂等写入流程

1. 用 `parseIngestBatchRequest`（`packages/shared/src/schemas.ts`）校验请求体外层：必须是对象 `{ schema_version?: 1, batch_id?: string, events: UsageEvent[] }`（`.strict()`：不允许多余字段）；`schema_version` 只能是字面量 `1`（缺省亦可）；`batch_id` 可选、字符串 1–128 字符；`events` 为数组且长度 1..1000（`MAX_INGEST_BATCH_EVENTS`）。外层不合法或超限 → 整批 422 `validation_error`。
2. 对 `events` 逐条用 `UsageEventSchema` 校验（`.strict()` + 不变量）：不合法事件记录 `{ index, code, message }` 进入 `rejected`（`index` 为该事件在 `events` 数组中的下标，从 0 开始），合法事件继续写入——**逐条校验、部分接受**，整批不因单条失败而回滚。
3. 在单个 `BEGIN IMMEDIATE` 事务内，对每条合法事件执行预编译 `INSERT OR IGNORE INTO usage_events (...) VALUES (...)`。每条执行后读取 `changes`（better-sqlite3 为 `stmt.run(...).changes`）：1 → `inserted++`；0 → `deduplicated++`。
4. 同一批内重复 `event_id` 也只会插入一次（后续计入 deduplicated）。`event_id` 是主键，重试天然幂等。
5. 事务提交后：更新 `devices.last_sync_at`（`last_heartbeat_at` 由心跳更新）、写入 `ingest_log`（含 `batch_id`、`catalog_version`、`inserted/deduplicated/rejected` 计数）、向 SSE hub 广播本次新增事件摘要（`LiveUsageEvent`，见 9.5.9）；返回 `IngestBatchResponse`：`{ inserted, deduplicated, rejected: [ { index, code, message } ] }`（`packages/shared/src/api.ts` / `types.ts`）。
6. 写入的 23 个业务字段与 `UsageEvent` 一一对应，另由服务端写入 `ingested_at`；服务端不得信任客户端上报的 `estimated_cost_usd` 用于查询展示（查询时按当前 catalog 重算，见第 9 节）。

### 8.4 Drizzle 映射

Drizzle schema 与上述表一一对应（`usageEvents`、`devices`、`apiTokens`（含 `device_name_hint` → `apiTokens.deviceNameHint`）、`catalogConfig`、`ingestLog`）。迁移为按序号执行的手写 SQL 文件（`migrations/0001_init.sql`、`migrations/0002_device_name_hint.sql`），由 `src/db/migrate.ts` 按 `_migrations` 记录前向应用并随镜像打包；启动时自动执行。布尔字段映射为 `integer({ mode: "boolean" })`。

---

## 9. 云端 REST & SSE API 契约

基址：`/api/v1`。缺省端口 `8787`（`PORT`）。请求/响应均为 JSON（`Content-Type: application/json; charset=utf-8`）；时间戳一律 ISO 8601 UTC；金额 USD。**类型以 `packages/shared/src/api.ts` 与 `types.ts` 为准**，本节给出语义与示例。

### 9.1 鉴权矩阵

| 凭据 | 传递方式 | 允许的端点 |
| --- | --- | --- |
| **Master Admin Key** | `X-Admin-Key: <env TOKEN_PULSE_ADMIN_KEY>` | 全部端点（含管理端点）；仅存于服务端环境变量 |
| **Device Token**（`tp_dev_...`） | `Authorization: Bearer tp_dev_...` | `POST /ingest/batch`、`POST /devices/heartbeat`（token 绑定 `device_id` 时只能代表该设备）、`GET /config/catalog`（只读缓存归一化/定价目录，用于本地参考成本估算；不能 `PUT`） |
| **Read Token**（前缀 `tp_rd_` + 随机串） | `Authorization: Bearer <read_token>` | 全部 `GET` 端点 + `PUT /config/catalog` |
| 无 | — | 仅 `GET /health` |

- `api_tokens.token_hash = sha256_hex(token)`；数据库不存明文；创建时**仅一次**返回明文（`tp_dev_` / `tp_rd_` 前缀 + 32 字节 `base64url` 随机数）。DB 列 `api_tokens.token_id` 映射为 `ApiTokenInfo.id`；`label` 未设置时 DB 为 NULL、API 返回 `null`；`token_hash` 永不返回。
- 校验：提取凭据 → sha256 → 查 `api_tokens` 且 `revoked_at IS NULL` → 校验 `kind`；失败 401 `unauthorized`，有效但权限不足 403 `forbidden`。
- 每次成功鉴权节流更新 `last_used_at`。
- 管理端点（Admin Key）：
  - `GET /api/v1/admin/tokens` → `{ "tokens": ApiTokenInfo[] }`（`id, kind, label, device_id, created_at, revoked_at, last_used_at`，不含明文/hash）。
  - `POST /api/v1/admin/tokens` 请求 `CreateTokenRequest`（`{ "kind": "device" | "read", "label"?: string, "device_name"?: string }`，由共享 `CreateTokenRequestSchema` / `parseCreateTokenRequest` 校验：`.strict()`，`label` trim 后 1–80 字符、`device_name` trim 后 1–128 字符）→ 201 `{ "token": "tp_...", "token_info": ApiTokenInfo }`。`kind=device` 时**不预生成也不绑定 `device_id`**（`token_info.device_id` 初始为 `null`）：设备 ID 必须由 Collector 依据本地每设备 Salt 派生，并在首次心跳 / 上报时通过 `X-Device-Id` 绑定到该 token（绑定后不可更换，其他设备 ID 的请求返回 403）。`device_name` 仅作为初始显示名提示写入 `api_tokens.device_name_hint`（`kind=read` 时忽略），在设备首次绑定且尚未上报名称时用作 `devices.device_name`；设备实际名称以心跳 / 事件上报的 `device_name` 为准。
  - `DELETE /api/v1/admin/tokens/:id` → 200 `{ "revoked": true, "id": "..." }`（软撤销，置 `revoked_at`）。

### 9.2 通用约定

- **错误格式**（所有非 2xx，`ApiErrorResponse`）：

```json
{ "error": { "code": "validation_error", "message": "human readable", "details": [ { "index": 0, "path": "input_tokens", "message": "Expected non-negative integer" } ] } }
```

  错误码：`unauthorized`(401)、`forbidden`(403)、`not_found`(404)、`method_not_allowed`(405)、`conflict`(409)、`payload_too_large`(413)、`validation_error`(422)、`rate_limited`(429)、`internal_error`(500)。
- **压缩**：`POST /ingest/batch` 支持 `Content-Encoding: gzip`（解压后上限 8 MiB，超限 413 `payload_too_large`）。
- **批量上限**：单次 ≤ `MAX_INGEST_BATCH_EVENTS`（1000）条事件，超限 422 `validation_error`，`details` 标注 `max_batch_size`。
- **CORS**：默认关闭；环境变量 `CORS_ORIGIN` 配置白名单后生效（`GET,POST,PUT,DELETE,OPTIONS`；`Authorization,X-Admin-Key,Content-Type,Content-Encoding`）。
- **健康检查**：`GET /health` → `{ "ok": true, "name": "token-pulse", "version": "0.x.y", "time": "..." }`。
- **请求体大小**：非 ingest 端点 1 MiB。

### 9.3 范围语义（`range` 参数）

所有聚合接口共用：`range=today|7d|30d|custom`（默认 `today`）+ `tz_offset_minutes`（整数，默认 `0`，范围 -720..840，**东为正**：UTC+8 → `480`）+ `from=YYYY-MM-DD&to=YYYY-MM-DD`（仅 `custom` 必填）。解析结果以 `RangeInfo` 返回：`{ preset, from_date, to_date, tz_offset_minutes }`。

| range | 本地日期窗口（以 `now + tz_offset_minutes` 计算 today） | 趋势粒度 |
| --- | --- | --- |
| `today` | `[today, today]` | `hourly`：24 桶，键 `YYYY-MM-DDTHH`（请求时区） |
| `7d` | `[today-6, today]` 含首尾 7 天 | `daily`：7 桶，键 `YYYY-MM-DD` |
| `30d` | `[today-29, today]` 含首尾 30 天 | `daily`：30 桶 |
| `custom` | `[from, to]`，`from <= to`，跨度 ≤ 366 天 | `daily`（若 `from==to` 同时给出 `hourly` 24 桶） |

- **日桶**基于事件自带的 `local_date`（采集端本地日期）；**小时桶**按 `timestamp_utc` 加 `tz_offset_minutes` 后在 SQL 中生成（`strftime('%Y-%m-%dT%H', datetime(timestamp_utc, '<N> minutes'))`）。
- 过滤参数（单值，逗号分隔多值）：`harness` → `harness_id`、`model` → `canonical_model`、`vendor` → `provider_vendor`、`device` → `device_id`。
- 无数据返回空数组与 0 值指标（比率 `null`），不返回 404。
- `GET /summary` 的 `trend` 固定返回 `{ daily: TrendPoint[], hourly: TrendPoint[] }` 两套补零到完整窗口的桶序列。

### 9.4 统一计算口径（`Aggregates`）

`Aggregates` 共 **12** 个字段（`packages/shared/src/api.ts`）：`total_tokens、input_tokens、output_tokens、cache_read_tokens、cache_write_tokens、reasoning_tokens、unclassified_tokens、event_count、estimated_cost_usd、priced_event_count、cache_hit_rate、input_output_ratio`。

| 字段 | 公式 | 空值规则 |
| --- | --- | --- |
| `total_tokens` | `SUM(total_tokens)`（含未分类事件） | 0 |
| `input_tokens` | `SUM(input_tokens)` | 0 |
| `output_tokens` | `SUM(output_tokens)`（含 reasoning 子集，不重复计费） | 0 |
| `cache_read_tokens` | `SUM(cache_read_tokens)` | 0 |
| `cache_write_tokens` | `SUM(cache_write_tokens)` | 0 |
| `reasoning_tokens` | `SUM(reasoning_tokens)`（信息性，output 子集） | 0 |
| `unclassified_tokens` | `SUM(total_tokens) WHERE is_unclassified_breakdown = 1` | 0 |
| `event_count` | `COUNT(*)` | 0 |
| `estimated_cost_usd` | 按**当前** catalog 对每组 `(canonical_model, provider_vendor)` 重算：分类事件 `(in*rin + out*rout + cr*rcr + cw*rcw)/1e6`；未分类事件 `total*rin/1e6`；无费率按 0（服务端重算不含采集器本地 `vendor_map` 的 `multiplier`——该乘数只影响采集器写入的参考 `estimated_cost_usd`，服务端公式中 `multiplier=1`） | 0 |
| `priced_event_count` | `canonical_model` 在 catalog 中命中费率行（`vendors[vendor]` 或 `default`）的事件数（`api.ts` 注释口径） | 0 |
| `cache_hit_rate` | `SUM(cache_read_tokens) / (SUM(input_tokens) + SUM(cache_read_tokens) + SUM(cache_write_tokens))` | 分母 0 → `null` |
| `input_output_ratio` | `SUM(input_tokens) / SUM(output_tokens)` | 输出 0 → `null` |
| `effective_cost_per_mtok`（**仅** `ModelVendorCell`；`Aggregates`/`HarnessOverviewItem` 无此字段） | `effective_cost_per_mtok(estimated_cost_usd, total_tokens)` = `round6(cost / total_tokens * 1e6)` | `total_tokens=0` → `null` |
| `token_share` | 行 `total_tokens / overall.total_tokens` | 分母 0 → 0 |

- 聚合 SQL 只做分组求和与计数；成本与比率在应用层按当前 catalog 计算并汇总，保证 `PUT /config/catalog` 后历史数据即时按新价重算。
- 所有比率与成本四舍五入到 6 位小数；金额一律 USD。

### 9.5 端点明细

#### 9.5.1 `POST /api/v1/ingest/batch`（Device Token）

请求体（`IngestBatchRequest`，`packages/shared/src/types.ts`）：

```json
{ "schema_version": 1, "batch_id": "b-2026-12-31-0001", "events": [ { "event_id": "...64 hex...", "device_id": "...", "device_name": "Workstation-Win", "timestamp_utc": "2026-12-31T08:00:00.000Z", "local_date": "2026-12-31", "harness_id": "claude-code", "harness_version": "2.1.0", "session_hash": "...64 hex...", "project_hash": "...64 hex...", "raw_model": "anthropic/claude-sonnet-4", "canonical_model": "claude-sonnet-4", "model_family": "claude-4", "provider_vendor": "openrouter", "provider_type": "aggregator", "input_tokens": 12400, "output_tokens": 1850, "cache_read_tokens": 9600, "cache_write_tokens": 1200, "reasoning_tokens": 0, "total_tokens": 25050, "is_unclassified_breakdown": false, "estimated_cost_usd": 0.0412, "pricing_matched": true } ] }
```

- `schema_version` 缺省 `1`；不支持的版本 → 422 `validation_error`。`batch_id` 可省略（用于日志追踪，不参与幂等；幂等键是 `event_id`）。
- 校验：请求体按 `IngestBatchRequest` 对象形态校验（`parseIngestBatchRequest`，`.strict()` 拒绝多余字段；`events` 1..1000 条）；随后**逐条**用 `UsageEventSchema`（`.strict()` + `superRefine` 不变量）校验。单条失败不使整批失败：进入 `rejected` 数组（`{ index, code, message }`，`index` 从 0 起），其余合法事件正常写入。
- 服务端默认按当前 catalog 的归一化配置重算 `canonical_model / model_family` 并覆盖客户端值（可配置开关 `INGEST_RENORMALIZE=off`）；`provider_vendor / provider_type` 以事件为准（支持自定义 vendor）；`estimated_cost_usd / pricing_matched` 由服务端重算为权威值并写回 `usage_events`。`harness_id` 经 `resolveHarnessId` 规范化（未知自定义 id 原样保留）。
- 响应 200（`IngestBatchResponse`）：

```json
{ "inserted": 100, "deduplicated": 20, "rejected": [ { "index": 17, "code": "invariant_violation", "message": "total_tokens must equal input+output+cache_read+cache_write" } ] }
```

- 幂等：`INSERT ... ON CONFLICT(event_id) DO NOTHING`，`inserted` 为实际新插入条数，`deduplicated` 为已存在条数。写入 `ingest_log`（DDL 列：`device_id、received_at、event_count、inserted_count、deduplicated_count、rejected_count、batch_id、catalog_version、request_bytes、duration_ms`）。
- 设备归属：若 token 绑定 `device_id` 且事件 `device_id` 与其不一致 → 该条 `rejected`（code `device_mismatch`）；未知 `device_id` → 自动在 `devices` 注册（`device_name` 取事件值）或按配置拒绝（默认自动注册）。

#### 9.5.2 `GET /api/v1/summary`（Read Token）→ `SummaryResponse`

查询：`SummaryQuery`（`range、from、to、tz_offset_minutes、harness、model、vendor、device`）。

```json
{
  "range": { "preset": "today", "from_date": "2026-12-31", "to_date": "2026-12-31", "tz_offset_minutes": 480 },
  "totals": { "total_tokens": 1250000, "input_tokens": 400000, "output_tokens": 60000, "cache_read_tokens": 700000, "cache_write_tokens": 90000, "reasoning_tokens": 12000, "unclassified_tokens": 15000, "event_count": 412, "estimated_cost_usd": 2.345678, "priced_event_count": 412, "cache_hit_rate": 0.588235, "input_output_ratio": 6.666667 },
  "trend": {
    "daily": [ { "key": "2026-12-31", "total_tokens": 1250000, "input_tokens": 400000, "output_tokens": 60000, "cache_read_tokens": 700000, "cache_write_tokens": 90000, "reasoning_tokens": 12000, "estimated_cost_usd": 2.345678, "event_count": 412 } ],
    "hourly": [ { "key": "2026-12-31T08", "total_tokens": 25050, "input_tokens": 12400, "output_tokens": 1850, "cache_read_tokens": 9600, "cache_write_tokens": 1200, "reasoning_tokens": 0, "estimated_cost_usd": 0.0412, "event_count": 3 } ]
  },
  "generated_at": "2026-12-31T08:00:01.000Z"
}
```

#### 9.5.3 `GET /api/v1/matrix/model-vendors`（Read Token，核心）→ `ModelVendorsResponse`

查询：`canonical_model`（**必填**，缺失 422）+ `range、from、to、tz_offset_minutes、harness、device`。

```json
{
  "canonical_model": "claude-sonnet-4",
  "model_family": "claude-4",
  "range": { "preset": "30d", "from_date": "2026-12-02", "to_date": "2026-12-31", "tz_offset_minutes": 480 },
  "overall": { "total_tokens": 900000, "input_tokens": 270000, "output_tokens": 54000, "cache_read_tokens": 504000, "cache_write_tokens": 72000, "reasoning_tokens": 9000, "unclassified_tokens": 0, "event_count": 150, "estimated_cost_usd": 2.1, "priced_event_count": 150, "cache_hit_rate": 0.595745, "input_output_ratio": 5.0 },
  "vendors": [
    { "provider_vendor": "openrouter", "provider_type": "aggregator", "total_tokens": 500000, "input_tokens": 150000, "output_tokens": 30000, "cache_read_tokens": 280000, "cache_write_tokens": 40000, "reasoning_tokens": 5000, "unclassified_tokens": 0, "event_count": 80, "estimated_cost_usd": 1.234567, "priced_event_count": 80, "cache_hit_rate": 0.595745, "input_output_ratio": 5.0, "token_share": 0.555556, "effective_cost_per_mtok": 2.469134, "harnesses": ["claude-code", "codex"] },
    { "provider_vendor": "anthropic", "provider_type": "official", "total_tokens": 400000, "token_share": 0.444444, "harnesses": ["claude-code"], "...": "同结构" }
  ],
  "generated_at": "2026-12-31T08:00:01.000Z"
}
```

- `vendors` 按 `total_tokens` 降序；`vendors[].harnesses` 是该模型在该厂商下出现过的 Harness id 列表（按 Token 降序，去重，仅 id 字符串；各 Harness 的完整指标见 9.5.4 / 采集端看板可用 `GET /summary?model=…&harness=…` 逐项查询）。
- 整体无数据：`overall` 全 0/`null`，`vendors: []`；`model_family` 未知时为 `null`。

#### 9.5.4 `GET /api/v1/matrix/harness-overview`（Read Token，核心）→ `HarnessOverviewResponse`

查询：`HarnessOverviewQuery`（`range、from、to、tz_offset_minutes、device`）。

```json
{
  "range": { "preset": "7d", "from_date": "2026-12-25", "to_date": "2026-12-31", "tz_offset_minutes": 480 },
  "overall": { "total_tokens": 2000000, "event_count": 800, "estimated_cost_usd": 4.5, "priced_event_count": 800, "...": "Aggregates 全字段" },
  "harnesses": [
    { "harness_id": "claude-code", "total_tokens": 1200000, "token_share": 0.6, "input_tokens": 300000, "output_tokens": 80000, "cache_read_tokens": 720000, "cache_write_tokens": 100000, "reasoning_tokens": 10000, "unclassified_tokens": 0, "event_count": 400, "estimated_cost_usd": 2.7, "priced_event_count": 400, "cache_hit_rate": 0.642857, "input_output_ratio": 3.75,
      "models": [ { "canonical_model": "claude-sonnet-4", "model_family": "claude-4", "total_tokens": 800000, "token_share": 0.666667, "estimated_cost_usd": 1.9, "event_count": 200 } ],
      "vendors": [ { "provider_vendor": "openrouter", "provider_type": "aggregator", "total_tokens": 700000, "token_share": 0.583333, "estimated_cost_usd": 1.8, "event_count": 150 } ] }
  ],
  "generated_at": "2026-12-31T08:00:01.000Z"
}
```

- `harnesses` 按 `total_tokens` 降序；`token_share` 相对 `overall.total_tokens`；`models` 全量（按 Token 降序，`HarnessOverviewQuery` **没有** `limit` / `limit_models` 参数），其 `token_share` 相对该 Harness 行；`vendors` 全量按 Token 降序，其 `token_share` 相对该 Harness 行。未知/自定义 `harness_id` 同样出现在结果中。`HarnessOverviewItem` 继承 `Aggregates`，无 `effective_cost_per_mtok` 字段。

#### 9.5.5 `GET /api/v1/heatmap`（Read Token）→ `HeatmapResponse`

查询：`HeatmapQuery`（`year` 必填整数年份；`harness、model、vendor、device` 可选；**不支持** `tz_offset_minutes` / `range` / `from` / `to`，传了多余参数应忽略或 422，不改变口径）。

```json
{ "year": 2026, "max_tokens": 4567890, "days": [ { "date": "2026-12-31", "total_tokens": 25050, "estimated_cost_usd": 0.0412, "event_count": 3 }, { "date": "2026-12-30", "total_tokens": 0, "estimated_cost_usd": 0, "event_count": 0 } ] }
```

- 返回该年**全部**日期（1 月 1 日至 12 月 31 日，含 0 值日），按事件自带的 `local_date` 聚合、按日期升序；`max_tokens` 为全年最大单日 `total_tokens`（空年 0）；成本按当前 catalog 重算；`days[].date` 即 `local_date`（无需时区换算）。

#### 9.5.6 `GET /api/v1/config/catalog` 与 `PUT /api/v1/config/catalog`

- `GET`（Read Token）：返回 `CatalogConfig`（`{ version, updated_at, normalization, pricing }`）；可选 `If-None-Match: "<version>"` → 304。采集器启动与每轮同步前比较 `version`。
- `PUT`（Read Token 或 Admin）：请求体 `CatalogUpdateRequest`（`.strict()`，只含 `{ normalization, pricing }`；`packages/shared/src/types.ts`，无 `version` 字段）；服务端以当前版本 +1 生成 `version` 与 `updated_at` 并持久化，支持 `If-Match: "<version>"` 乐观锁（不匹配 → 409 `conflict`）。
- **Zod 校验**（`parseCatalogUpdateRequest`）：`normalization` 为 strict 对象 `{ exact, rules }`；`exact` 是 `Record<string(1..200 字符), NormalizationAlias>`，值为 strict `{ canonical_model, model_family }`（均 1–80 字符且匹配 `^[a-z0-9][a-z0-9._-]{0,79}$`）；`rules` 最多 500 条，每条 strict：`id` 1–80、`pattern` 1–300、`flags` 可选且匹配 `^[ims]*$`、`canonical_model` / `model_family` 同上、`priority` 为任意有限 number（可为负或小数）、`enabled` 可选 boolean、`notes` 可选 ≤300 字符。`pricing` 键为 `CanonicalModelSchema`（1–80 且匹配上述正则），值为 strict `{ default: ModelRates, vendors?: Record<string(1..80 字符), ModelRates> }`，`ModelRates` strict 且四字段 `input_per_mtok / output_per_mtok / cache_read_per_mtok / cache_write_per_mtok` 均为 0..1_000_000 的有限数。
- **语义校验**（`validateCatalogConfig`，构造新 catalog 后执行）：`version` 正整数、`updated_at` 可解析 ISO 时间、`compileNormalization` 不抛错（exact 合法、pattern 可编译为 RegExp、flags 仅 ims、启用规则 id 不重复、规则数 ≤500）、pricing 键与费率范围合法。任一失败 → 422 `validation_error`（`ApiErrorResponse.error.details` 给出 `{ ok: false, errors: string[] }` 或 Zod issues）；成功 → `CatalogConfig`（新版本）。
- 版本递增时向 SSE 连接广播扩展事件 `event: catalog` `data: { "version": N }`（可选增量，见 9.5.9）。

#### 9.5.7 `GET /api/v1/devices`（Read Token）→ `DevicesResponse`

```json
{ "devices": [ { "device_id": "...64 hex...", "device_name": "Workstation-Win", "online": true, "last_sync_at": "2026-12-31T07:59:30.000Z", "last_heartbeat_at": "2026-12-31T07:59:30.000Z", "collector_version": "0.1.0", "platform": "win32-x64", "harnesses": ["claude-code", "codex"], "enabled_harnesses": ["claude-code", "codex"], "event_count_30d": 1200, "created_at": "2026-12-01T00:00:00.000Z" } ], "online_window_seconds": 120, "generated_at": "2026-12-31T08:00:00.000Z" }
```

- `online`：`last_heartbeat_at`（缺失时退 `last_sync_at`）距 `generated_at` ≤ `DEVICE_ONLINE_WINDOW_SECONDS`（120 秒）；按 `last_heartbeat_at` 降序（NULL 最后）。`harnesses` 为该设备近 30 天出现过的 Harness id；`enabled_harnesses` 为该设备最新一次心跳上报的已启用 Harness id 列表（存于 `devices.enabled_harnesses`，从未心跳则为空数组）。

#### 9.5.8 `POST /api/v1/devices/heartbeat`（Device Token）→ `DeviceHeartbeatResponse`

请求体 `DeviceHeartbeatRequest`：`{ "harnesses": ["claude-code", "codex"], "device_name": "Workstation-Win", "collector_version": "0.1.0", "platform": "win32-x64" }`。

- 请求体由共享 `DeviceHeartbeatRequestSchema` / `parseDeviceHeartbeatRequest` 校验：`.strict()`，`harnesses` 为 `HarnessIdSchema` 数组（最多 64 项，元素小写 slug 2–64 字符），`device_name` 可选（trim 后 1–128 字符），`collector_version` / `platform` 可选 1–64 字符；字段缺失、超长或类型错误 → 400 `invalid_request`。
- `device_id` 由 token 绑定值或 `X-Device-Id` 头（未绑定的 device token 首次上报时带上，服务端注册并绑定到该 token）确定，**不从 body 读取**；该 ID 由 Collector 从每设备 Salt 派生，服务端不代生成。
- 更新 `devices.last_heartbeat_at = now`、`collector_version`、`platform`、`enabled_harnesses`（请求体 `harnesses` 存入该 JSON 数组列）；`device_name` 优先级：本次心跳的非空 `device_name` > 设备已有显示名 > token 的 `device_name_hint` > 空串；设备不存在则创建。响应 200 `{ "ok": true, "device_id": "...", "server_time": "..." }`。
- 注意：`DeviceInfo.harnesses`（9.5.7 响应字段）按 `api.ts` 注释是「该设备近 30 天在 `usage_events` 中出现过的 distinct harness_id」；心跳上报的启用列表存于 `devices.enabled_harnesses`，并通过 `DeviceInfo.enabled_harnesses`（9.5.7）原样返回，供移动端展示设备已启用的 Harness。

#### 9.5.9 `GET /api/v1/stream/live`（SSE，Read Token）

- 鉴权：`Authorization: Bearer <read_token>`；因浏览器 `EventSource` 无法设头，同时接受 `?token=<read_token>`（仅此端点；访问日志不得记录 query 中的 token）。
- 响应头：`Content-Type: text/event-stream; charset=utf-8`、`Cache-Control: no-cache, no-transform`、`Connection: keep-alive`、`X-Accel-Buffering: no`。
- 共享类型 `LiveStreamEvent = LiveUsageEvent | LiveHeartbeatEvent`（`api.ts`）**只定义** `type: "usage"` 与 `type: "heartbeat"` 两种数据事件。`hello / catalog / resync / shutdown` 是**服务端扩展事件**（不在共享联合类型内，客户端应忽略未知 `event:` 或未知 `type`）。连接建立时先发扩展 `event: hello`：

```text
retry: 5000

event: hello
data: {"type":"hello","at":"2026-12-31T08:00:00.000Z","catalog_version":3}

event: usage
data: {"type":"usage","at":"2026-12-31T08:00:01.000Z","date":"2026-12-31","device_id":"...","device_name":"Workstation-Win","inserted":3,"deduplicated":0,"harness_ids":["claude-code"],"summary":{"today_total_tokens":1250000,"today_estimated_cost_usd":2.345678,"today_event_count":412}}

event: heartbeat
data: {"type":"heartbeat","at":"2026-12-31T08:00:15.000Z"}
```

- 广播时机：每次 `ingest/batch` 完成且 `inserted > 0` 时广播一条 `usage`（仅摘要，不含 session/project 哈希等）；`summary` 为服务器默认时区（UTC，或连接 URL `?tz_offset_minutes=`）的当日汇总。
- `heartbeat` 事件每 15 秒一次（`LiveHeartbeatEvent`，同时充当保活；另可按 15s 写注释行 `: keep-alive`）；`event: catalog` `data: {"type":"catalog","version":N}` 为扩展事件（见 9.5.6，可选）。
- 单连接队列上限 1000 条，慢消费者丢弃最旧事件并发送 `event: resync` `data: {"reason":"slow_consumer"}`；服务端优雅关闭时发 `event: shutdown` 后结束响应。

#### 9.5.10 路由一览

| 方法 | 路径 | 鉴权 | 说明 |
| --- | --- | --- | --- |
| GET | `/health` | 无 | 健康检查 |
| POST | `/api/v1/ingest/batch` | Device | 批量上报（对象体，支持 gzip） |
| GET | `/api/v1/summary` | Read | 汇总 + daily/hourly 趋势 |
| GET | `/api/v1/matrix/model-vendors` | Read | model × vendor 对比矩阵 |
| GET | `/api/v1/matrix/harness-overview` | Read | Harness 维度总览 |
| GET | `/api/v1/heatmap` | Read | 年度热力图（全年 365/366 天） |
| GET | `/api/v1/config/catalog` | Read / Device | 归一化 + 定价配置（Device Token 只读，供采集器缓存目录） |
| PUT | `/api/v1/config/catalog` | Read | 更新归一化 + 定价配置（If-Match 乐观锁） |
| GET | `/api/v1/devices` | Read | 设备列表与在线状态 |
| POST | `/api/v1/devices/heartbeat` | Device | 心跳 |
| GET | `/api/v1/stream/live` | Read | SSE 实时流 |
| GET / POST | `/api/v1/admin/tokens` | Admin | 列出 / 创建 token |
| DELETE | `/api/v1/admin/tokens/:id` | Admin | 撤销 token |

---

## 10. Harness 清单、手动添加与字段映射

### 10.1 内置 Harness 清单（`HARNESS_CATALOG`，36 项，以 `packages/shared/src/constants.ts` 为准）

`harness_id` 是**开放式小写 slug**（`HarnessId = HarnessIdKnown | (string & {})`），知识库已知 36 项，用户可手动添加自定义 Harness（10.2）。`adapter` 含义：`builtin` = 第一方日志适配器；`planned` = 已识别、schema/API 接受，当前可用 `generic-hook` 或自定义路径绑定采集；`generic` = 通用 Hook 适配器。

| # | id | display_name | vendor | origin | kind | adapter |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `claude-code` | Claude Code | Anthropic | global | cli | builtin |
| 2 | `codex` | Codex CLI | OpenAI | global | cli | builtin |
| 3 | `gemini-cli` | Gemini CLI | Google | global | cli | planned |
| 4 | `grok-cli` | Grok CLI | xAI | global | cli | planned |
| 5 | `copilot-cli` | GitHub Copilot CLI | GitHub | global | cli | planned |
| 6 | `cursor-cli` | Cursor Agent CLI | Anysphere | global | cli | planned |
| 7 | `antigravity` | Antigravity | Google | global | ide | builtin（实验性） |
| 8 | `windsurf` | Windsurf | Cognition | global | ide | planned |
| 9 | `zed` | Zed Agent | Zed Industries | global | ide | planned |
| 10 | `kiro` | Kiro | AWS | global | ide | planned |
| 11 | `opencode` | OpenCode | SST | global | cli | builtin |
| 12 | `cline` | Cline | Cline | global | extension | planned |
| 13 | `roo-code` | Roo Code | Roo Code | global | extension | planned |
| 14 | `kilo-code` | Kilo Code | Kilo Code | global | extension | planned |
| 15 | `aider` | Aider | Open Source | global | cli | planned |
| 16 | `goose` | Goose | Block | global | cli | planned |
| 17 | `amp` | Amp | Sourcegraph | global | cli | planned |
| 18 | `crush` | Crush | Charm | global | cli | planned |
| 19 | `openhands` | OpenHands | All Hands AI | global | cli | planned |
| 20 | `continue` | Continue | Continue | global | cli | planned |
| 21 | `factory-droid` | Factory Droid | Factory AI | global | cli | planned |
| 22 | `augment` | Augment Code | Augment Code | global | cli | planned |
| 23 | `command-code` | Command Code | Command Code | global | cli | planned |
| 24 | `deepseek-harness` | DeepSeek Harness (dsh) | DeepSeek | china | cli | builtin |
| 25 | `kimi-code` | Kimi Code | Moonshot AI | china | cli | builtin |
| 26 | `minimax` | MiniMax Agent CLI | MiniMax | china | cli | builtin |
| 27 | `qwen-code` | Qwen Code | Alibaba Qwen | china | cli | planned |
| 28 | `iflow-cli` | iFlow CLI | Alibaba iFlow | china | cli | planned |
| 29 | `qoder-cli` | Qoder CLI | Alibaba Qoder | china | cli | planned |
| 30 | `trae-cli` | TRAE CLI | ByteDance TRAE | china | cli | planned |
| 31 | `codebuddy` | CodeBuddy | Tencent CodeBuddy | china | cli | planned |
| 32 | `workbuddy` | WorkBuddy | WorkBuddy | china | desktop | planned |
| 33 | `lingma` | 通义灵码 Lingma | Alibaba | china | extension | planned |
| 34 | `codegeex` | CodeGeeX | Zhipu AI | china | extension | planned |
| 35 | `comate` | 文心快码 Comate | Baidu | china | extension | planned |
| 36 | `generic-hook` | Generic Hook | Custom | generic | hook | generic |

- 别名（`HARNESS_ALIASES`，均经 `resolveHarnessId()` 规范化：小写、空格/下划线转 `-`）：`claude / claudecode`→`claude-code`；`codexcli`→`codex`；`gemini / geminicli`→`gemini-cli`；`grok / grokcli`→`grok-cli`；`copilot`→`copilot-cli`；`cursor / cursor-agent`→`cursor-cli`；`agy / antigravity-ide`→`antigravity`；`dsh / deepseek`→`deepseek-harness`；`kimi / kimicli`→`kimi-code`；`mmx`→`minimax`；`qwen / qwencode`→`qwen-code`；`iflow`→`iflow-cli`；`qoder / qodercli`→`qoder-cli`；`trae / traecli`→`trae-cli`；`tongyi`→`lingma`；`roo / roocode`→`roo-code`；`kilo`→`kilo-code`；`droid`→`factory-droid`；`commandcode`→`command-code`；`hook`→`generic-hook`。未知 id 原样通过（供自定义 Harness）。
- 第一批内置适配器（Phase 2 实现）：`claude-code、codex、deepseek-harness、opencode、kimi-code、minimax` + 实验性 `antigravity` + `generic-hook`。其余 `planned` 无需改 schema 即可在 API/看板中出现：用户可用 `token-pulse ingest-hook --harness <id>` 实时推送，或通过 `harness add <id> --adapter <builtin> --path <glob>` 绑定一个内置适配器读取此类工具的日志（10.2）。

### 10.2 手动添加 / 自定义 Harness 机制

用户提出「Harness 类别要全面包含国内外热门的，也可以手动添加」，因此除 36 项内置清单外，采集器支持**自定义 Harness 注册**（不改代码、不改 schema）：

```bash
token-pulse harness add <id> --adapter <base_adapter> [--path <glob>]... [--name <显示名>]
token-pulse harness list [--json]
token-pulse harness remove <id>
```

- `<id>`：自定义 id 或内置 id；必须匹配 `^[a-z0-9][a-z0-9-]{1,63}$`（先经 `resolveHarnessId` 别名归一化；例如 `token-pulse harness add my-tool --adapter claude-code --path ~/my-tool/logs/**/*.jsonl --name "My Tool"`）。若 id 是内置 36 项之一，则视为**为已知 Harness 绑定采集路径/适配器**（覆盖其默认扫描路径），而非新建未知 id。
- `--adapter <base_adapter>`：可复用的内置适配器之一：`claude-code`、`codex`、`deepseek-harness`、`opencode`、`kimi-code`、`minimax`、`antigravity`、`generic-hook`；省略时默认 `generic-hook`。
- `--path <glob>`（可重复）：覆盖该 Harness 的默认扫描路径（支持 `~` 展开与 `*` / `**` glob；不能指向密钥/凭据目录，见 `12` 检查清单）；省略时用 `base_adapter` 的默认路径。
- `--name <显示名>`：看板与 `status` 显示名，缺省为 `id`。
- 写入 `config.json` 的 `custom_harnesses` 数组（与内置清单合并生效；同 id 以自定义项覆盖/补充内置项）：

```json
{
  "custom_harnesses": [
    { "id": "my-tool", "display_name": "My Tool", "base_adapter": "claude-code", "scan_paths": ["~/my-tool/logs/**/*.jsonl"], "enabled": true },
    { "id": "qwen-code", "display_name": "Qwen Code", "base_adapter": "generic-hook", "enabled": true }
  ]
}
```

  `remove <id>` 仅移除 `custom_harnesses` 中的条目（内置清单不受影响）；`list` 合并显示 内置 + 自定义、`adapter`（builtin/planned/generic 或自定义项的 `base_adapter`）、`enabled` 与路径。
- 任意工具（包括 `planned` 内的 Qwen Code / TRAE / CodeBuddy 等尚无内置适配器的工具）都可调用实时推送：
  `token-pulse ingest-hook --harness <id>`（等价于设置 payload `harness_id`；未传 `--harness` 时取 payload 内的 `harness_id` 或默认 `generic-hook`），从 stdin 读取 10.11 的 JSON 入队/上报。
- 自建适配器（社区/进阶）：在配置 `adapters_dir` 指向的目录放置符合 `HarnessCollector` 接口的 JS 模块，`id` 对应自定义 Harness；属于后续扩展点（Phase 4 文档），不在本阶段验收范围。

### 10.3 统一适配器接口与映射总表

`packages/collector/src/adapters/types.ts`：

```ts
export interface HarnessCollector {
  readonly id: string;                // 绑定到的 harness_id（内置或自定义）
  readonly baseAdapter: string;       // 内置适配器名
  readonly displayName: string;
  readonly parserVersion: number;
  detect(ctx: DetectContext): Promise<DetectResult>;
  scanIncremental(cursor: FileCursor | null, ctx: ScanContext): Promise<ScanResult>;
  inferVendorContext(raw: RawUsageRecord, ctx: VendorContext): Promise<VendorAttribution>;
}
```

`RawUsageRecord` 为适配器层中间结构：`{ source_key, timestamp_utc, local_date, model_raw, harness_version, session_raw, project_raw, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens, total_tokens?, is_unclassified_breakdown, vendor_hint? }`，随后由公共管道 `buildUsageEvent()` 统一归一化、归因、哈希与计价。

| Harness（适配器） | 原始字段 → 规范字段 | 注意 |
| --- | --- | --- |
| **claude-code** | `message.usage.input_tokens`→input；`output_tokens`→output；`cache_creation_input_tokens`→cache_write；`cache_read_input_tokens`→cache_read；`output_tokens_details.thinking_tokens`→reasoning（**output 子集**） | `message.id` 全局去重；模型取 `message.model`（退 `requestedModel` 去 `[1m]`）；`sessionId`→session_hash；`cwd`→project_hash；`version`→harness_version |
| **codex** | `payload.usage.input_tokens − cached_input_tokens − cache_write_input_tokens` → input（下限 0）；`cached_input_tokens`→cache_read；`cache_write_input_tokens`→cache_write；`output_tokens`→output；`reasoning_output_tokens`→reasoning（子集） | 主路径 `token_usage_record`（`response_id` 去重、`payload.model`、`payload.session_id`）；退级 `event_msg.token_count` 的 `payload.info.last_token_usage`（增量） |
| **deepseek-harness** | `data.usage.inputTokens`→input；`outputTokens`→output；`cacheReadTokens`→cache_read；`cacheWriteTokens`（缺省 0）→cache_write；`reasoningTokens`（缺省 0）→reasoning（output 子集） | `inputTokens` **不含** cacheRead；多帧 zstd 逐帧解压；`data.usage` 缺失取 `data.stream` 最后一个 usage chunk；模型取 `data.message.source.model` |
| **opencode** | `tokens.input`→input；`tokens.output + tokens.reasoning`→output；`tokens.reasoning`→reasoning；`tokens.cache.read`→cache_read；`tokens.cache.write`→cache_write | `message.id` 去重；`data.modelID`、`data.providerID`；`session.project_id` 仅哈希；**禁止读取 credential/account 表** |
| **kimi-code** | `usage.inputOther`→input；`usage.output`→output；`usage.inputCacheRead`→cache_read；`usage.inputCacheCreation`→cache_write | `usage.record` 行；`model`（`Vendor/model` 形式）；`time` 毫秒 → UTC；`profile.bind.modelAlias` 首段推断厂商；`reasoning=0` |
| **minimax** | `input_tokens`→input；`output_tokens`→output；`cache_read_tokens`→cache_read；`cache_write_tokens`→cache_write；`reasoning_tokens`→reasoning（子集）；`total = input+output+cache_read+cache_write` | 只读 `local_runtime_token_usage` 的 `id, session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens` 列；**不读 `raw` 列**；`model` 形如 `custom_provider:<alias>/<model>`；`cost_usd` 弃用 |
| **antigravity**（实验性） | `gen_metadata` / `steps.metadata` 的 `StepUsage` protobuf：tag2→input；tag3（计费总输出）或 tag10（可见输出）+tag9→output；tag4→cache_write；tag5→cache_read；tag9→reasoning（子集） | 仅 `steps WHERE step_type=15 AND status=3` 的已完成 planner step；模型无法解析时 `raw_model="antigravity-unknown"`；解析失败不产出事件并记录 adapter 警告 |
| **generic-hook** | 输入 JSON 的 `usage.{input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens, total_tokens?, is_unclassified_breakdown?}` 原样采用（规范化后校验） | 见 10.11 输入 Schema；未知字段一律忽略（不存储、不上报） |

### 10.4 claude-code 细则

- **扫描**：默认 `~/.claude/projects` 递归深度 ≤ 6，仅 `*.jsonl`（含子代理与 workflow 子目录）；按 mtime 新→旧。
- **计入行**：`type === "assistant"` 且 `message.usage` 存在且 `message.model` 非空/非 `<synthetic>` 且计算出的 `total_tokens > 0`。
- **去重**：同一 `message.id` 在单文件及跨文件（子代理日志复制、fork）只计一次——`source_key = message.id`，`event_id` 天然去重；缺失时 `sha256(sessionId + ":" + uuid)`。
- **降级**：`message.usage` 缺失/全零 → 跳过该行；`cache_*` 字段缺失按 0；同一 `message.id` 后续行出现更大 usage（流式更新）→ 以**首次出现**为准（`event_id` 已去重，不更新）。
- **厂商**：读取 `~/.claude/settings.json`、`~/.claude/settings.local.json` 的 `env.ANTHROPIC_BASE_URL`（若有）+ 进程 env `ANTHROPIC_BASE_URL`；配置了 base URL → 解析 host 归类；日志中 `type:"api-request-route"` 的 `provider` 字段（非敏感）为 `customEndpoint` 等非内置值时按 base URL host 归类，否则按 provider 名映射；未设置 → `anthropic`/`official`。
- **不读**：`.credentials.json`、`.claude.json` 的 `userID / machineID / customApiKeyResponses / projects` 等；`api-request` / `api-request-blob` 行的 `params` / `message` 内容。

### 10.5 codex 细则

- **扫描**：`~/.codex/sessions` 递归（`YYYY/MM/DD/rollout-*.jsonl`）与 `~/.codex/archived_sessions`；`~/.codex/config.toml` 仅解析 `model_provider` 与 `[model_providers.<id>]` 的 `base_url`（提取 host，不加载其他键到日志）。
- **主路径** `token_usage_record`（payload 含 `response_id, model, usage, session_id, turn_id, thread_id`）：`source_key = response_id`；一次响应一条。
- **退级** `event_msg` + `payload.type === "token_count"`：取 `payload.info.last_token_usage`（每次响应的增量）；`source_key = "tc:" + session_id + ":" + timestamp + ":" + hash16(JSON(last_token_usage))`。仅当该文件扫描期间未出现任何 `token_usage_record` 行时启用。
- **映射**：`input_excl = max(0, input_tokens - cached_input_tokens - cache_write_input_tokens)`；`cache_read = cached_input_tokens`；`cache_write = cache_write_input_tokens`；`reasoning = reasoning_output_tokens`（output 子集）。若上报 `total_tokens != input_tokens + output_tokens` 且明细缺失 → `is_unclassified_breakdown=true`，`total_tokens` 用上报值。
- **模型**：`payload.model` → 退 `turn_context.model` → 退 `session_meta` 内嵌 provenance model → `unknown`。**版本**：`session_meta.cli_version`。**session**：`payload.session_id` / `session_meta.session_id`。**project**：`session_meta.cwd` → 哈希。
- **厂商**：`session_meta.model_provider`（内置 provider id 直接映射）；`~/.codex/config.toml` 中 `[model_providers.<model_provider>].base_url` 的 host；皆无 → `openai`/`official`。
- **不读**：`auth.json`、`config.toml` 中的 `experimental_bearer_token` / `http_headers` / `*_key` 等敏感键。

### 10.6 deepseek-harness（dsh）细则

- **路径**：`~/.dsh/sessions/<encoded-cwd>/<session-id>/session.v4.jsonl.zstd`（若存在未压缩 `session.v4.jsonl` 亦支持）；`scan_roots["deepseek-harness"]` 可覆盖。
- **多帧解码**：按 zstd 帧魔数 `0x28 0xB5 0x2F 0xFD` 扫描帧边界；逐段 `zlib.zstdDecompressSync(segment)`。解压失败（尾部未写完帧）→ 停止解析并以该段起始 `byte_offset` 作为新 cursor（下轮重试）。解压结果作为完整文本流按换行切分；跨帧不完整尾行留待下轮。
- **头行** `{type:"session", version:4, id:"session-…", createdAt, cwd, isSeeded, delegationDepth, agentPreset}`：`session_hash = hash(id)`，`project_hash = hash(cwd)`；`harness_version = "v" + version`。
- **计入事件**（`{type, seq, time(ms), data}`）：
  - `assistant/message`：`data.usage`（`inputTokens, outputTokens, totalTokens, cacheReadTokens, cacheWriteTokens?, reasoningTokens?`）；模型 `data.message.source.model`（厂商 `data.message.source.provider`）；id `data.message.id` → `source_key`，缺失用 `"{session}:{turn}:{step}:assistant"`。
  - `assistant/attempt`：同 usage 结构，仅在无法获取同 `(turn, step)` 的 `assistant/message` 时计入；`source_key = message.id || "attempt:{turn}:{step}:{time}"`。
  - `compaction/summary`：usage 结构相同；`source_key = "summary:" + (data.compactionId || "{time}:{model}:{totalTokens}")`；仅 `data.llmStreamCall !== false` 且有 usage 时计入。
  - 其余类型（`turn/start`、`step/start|end`、`tool/*`、`user/message`、`request/*` 等）不产出事件。
- **降级**：`data.usage` 缺失 → 取 `data.stream` 中最后一个 `chunk.type === "usage"`（或 `chunk.kind === "usage"`）的 `chunk.usage`；仍无 → 跳过。
- **厂商**：`data.message.source.provider`（或 `request/context.data.provider`）；内置 provider 名匹配否则 vendor-map 否则 `relay-custom`。
- **去重**：跨会话 fork 继承轮次由 `session/end-seed {inherited:true}` 标识：该事件之前（`seq` 更小）的其余事件视为继承，不上报；同时 `message.id` 作为 `source_key` 在云端再次去重。
- **cursor**：`byte_offset`（完整帧结束位置）+ `mtime_ms/size`。文件被截断（size 变小）→ 重置 `offset=0` 重扫。

### 10.7 opencode 细则

- **数据库只读**：`node:sqlite` `new DatabaseSync(dbPath, { readOnly: true })`，`PRAGMA busy_timeout = 2000`；支持 WAL 并发读。候选路径：`$XDG_DATA_HOME/opencode/opencode.db`、`~/.local/share/opencode/opencode.db`、macOS `~/Library/Application Support/opencode/opencode.db`；`scan_roots.opencode` 可覆盖。
- **允许读取的列**：`message(id, session_id, time_created, data)`；`session(id, version, project_id)`（`version` 为 app 版本字符串，`project_id` 仅哈希）。
- **严禁**：`account`、`account_state`、`control_account`、`credential` 表（含 email / access_token / refresh_token）；`part` 表（含正文）。
- **筛选**：`data` JSON 的 `role === "assistant"` 且 `tokens` 存在且 `tokens.input + tokens.output + tokens.reasoning + tokens.cache.read + tokens.cache.write > 0`。
- **映射**：`input = tokens.input`；`output = tokens.output + tokens.reasoning`；`reasoning = tokens.reasoning`；`cache_read = tokens.cache.read`；`cache_write = tokens.cache.write`。模型 `data.modelID`；厂商 `data.providerID`（内置映射，否则 vendor-map，否则 `relay-custom`）。`source_key = message.id`。
- **增量游标**：`kv` 中保存 `opencode.cursor`（JSON `[time_created, id]` 复合游标）；查询 `WHERE time_created > ? ORDER BY time_created, id`（同毫秒边界用 `(time_created, id)` 比较）；首次全量扫描限制最近 30 天（可配置）。
- **session/project**：`session_hash = hash(message.session_id)`；`project_hash = hash(session.project_id)`（若可 join）；`session.version` → `harness_version`（缺失 `unknown`）。

### 10.8 kimi-code 细则

- **路径**：`~/.kimi-code/sessions/<workspace>/session_<id>/agents/<agent>/wire.jsonl`（回退 `~/.kimi/sessions`）；递归深度 ≤ 6；`scan_roots.kimi-code` 可覆盖。
- **计入行**：`type === "usage.record"`；字段 `{ type, agentId, model, usage:{inputOther, output, inputCacheRead, inputCacheCreation}, usageScope:"turn", time(ms) }`。
- **映射**：`input = inputOther`；`output = output`；`cache_read = inputCacheRead`；`cache_write = inputCacheCreation`；`reasoning = 0`。
- **source_key**：`sha256(session_id + ":" + agentId + ":" + time + ":" + model + ":" + JSON(usage)).slice(0, 32)`（稳定、跨重扫一致，无 request id）。
- **模型/厂商**：`model`（如 `DeepSeek/deepseek-flash`，清洗后归一化）；`profile.bind` 行的 `modelAlias` 首段（`alias/...` 或 `alias/vendor/model`）→ provider id → 内置映射或 vendor-map 或 `relay-custom`；缺失退 `model` 首段；仍未知（如 `DeepSeek` 内置名）→ 内置映射（`deepseek` → `deepseek`/`official`）。
- **session/project**：`session_hash = hash(session 目录名/会话 id)`；`project_hash = hash(profile.bind.environmentDisclosure.cwd)` 或 workspace 目录名；`harness_version = metadata.protocol_version`（若存在）否则 `unknown`。
- **不解析**：`turn.prompt`、`context.append_message`、`context.append_loop_event` 等含正文行。

### 10.9 minimax 细则

- **DB**：`~/.minimax/v2/sqlite/runtime-state.sqlite`（只读）；`scan_roots.minimax` 可覆盖；文件不存在但 `~/.minimax` 存在 → detect 返回 `degraded`。
- **查询**：`SELECT id, session_id, agent_name, framework_type, turn_id, model, ts, input_tokens, output_tokens, reasoning_tokens, cache_read_tokens, cache_write_tokens FROM local_runtime_token_usage WHERE id > ? ORDER BY id`（`kv` 存最后 `id`；首次限制最近 90 天）。**不选择 `raw`、`cost_usd` 列。**
- **映射**：直取同名列；`total_tokens = input + output + cache_read + cache_write`；`reasoning_tokens` 视为 output 子集（若 `output_tokens = 0` 而 `reasoning_tokens > 0`，令 `output_tokens = reasoning_tokens` 保持不变量）。
- **模型/厂商**：`model` 形如 `custom_provider:<alias>/<model>`：去前缀；`<alias>` → provider id（vendor-map/内置，否则 `relay-custom`）；`raw_model` 为剩余部分；`builtin:<vendor>/...` 取 vendor。
- **source_key**：`"{session_id}:{turn_id}:{id}"`；`session_hash = hash(session_id)`；`project_hash = ""`（表中无路径列）；`harness_version = framework_type` 或 `unknown`；`local_date` 由 `ts` 按本机时区换算。

### 10.10 antigravity 细则（实验性）

- **根目录**：`~/.gemini/{antigravity, antigravity-cli, antigravity-ide, antigravity-insiders, antigravity-acp}` 中凡含 `conversations/` 或 `brain/` 的目录；另含 `~/.t3/{userdata,dev}/providers/antigravity/*/antigravity-acp`（若存在）；`scan_roots.antigravity` 可覆盖。
- **DB**：`conversations/<uuid>.db`（只读打开；WAL 存在时允许读 `-wal` 文件，只读不写）；`conversation_uuid` 取文件名。
- **主提取**：`SELECT idx, metadata FROM steps WHERE step_type = 15 AND status = 3 ORDER BY idx`；`metadata` protobuf 定位 generation 引用（嵌套消息第 3 字段为 `gen_idx`）→ `SELECT data FROM gen_metadata WHERE idx = ?`。
- **StepUsage protobuf 字段**（tag → 语义）：tag1 模型枚举 ID（忽略）；tag2 新鲜 prompt 输入 → `input`；tag3 计费总输出（tag10 缺失时用）；tag4 cache 写 → `cache_write`；tag5 cache 读 → `cache_read`；tag9 thinking/reasoning → `reasoning`；tag10 可见响应输出。
- **映射**：`input = tag2`；`reasoning = tag9`；`output = tag3 ?? (tag10 + tag9)`；`cache_write = tag4`；`cache_read = tag5`；`total = 四项之和`。
- **模型**：尽力从 `gen_metadata` protobuf 解析模型字符串；失败时 `raw_model = "antigravity-unknown"`、`canonical_model = "unknown"`、`pricing_matched=false`。厂商：`google`/`official`（可被 vendor-map 覆盖）。
- **游标**：`file_cursors` 记录 DB 文件（含 `-wal`）的 `mtime/size`；内容变化时读取新增/变更 step（`kv` 存最大已处理 `gen_metadata.idx`）；`source_key = "{uuid}:{step_idx}:{gen_idx}"`。
- **降级**：protobuf 结构解析失败/schema 不匹配 → 该会话不产出事件，`doctor` 显示 `antigravity: degraded (protobuf schema mismatch)`；用户可改用 `generic-hook`。

### 10.11 generic-hook 与 `token-pulse ingest-hook`

stdin（或 `--json`）传入一个 JSON 对象：

```json
{
  "harness_id": "my-harness",
  "harness_version": "1.2.0",
  "request_id": "req-2026-12-31-0001",
  "timestamp_utc": "2026-12-31T08:00:00Z",
  "session_id": "sess-abc",
  "project_path": "/path/to/project",
  "model": "openrouter/anthropic/claude-sonnet-4",
  "provider": { "vendor": "relay-a", "type": "relay", "base_url": "https://api.example-relay.test/v1" },
  "usage": { "input_tokens": 12400, "output_tokens": 1850, "cache_read_tokens": 9600, "cache_write_tokens": 1200, "reasoning_tokens": 0, "total_tokens": 25050, "is_unclassified_breakdown": false }
}
```

- `--harness <id>` 优先于 `harness_id`；两者皆无时用 `generic-hook`。
- `provider` 可省略：按进程 env（`ANTHROPIC_BASE_URL` / `OPENAI_BASE_URL` / `TOKEN_PULSE_BASE_URL` / `<HARNESS_ID>_BASE_URL`）的 host 归类；`provider.vendor` 若给出则直接采用（校验 slug），`type` 缺省 `relay`。
- `usage.total_tokens` 可省略（由分类求和计算）；若给出且 `is_unclassified_breakdown=false` 但求和 != total → 校验报错（退出码 2，stderr 给出原因）；`is_unclassified_breakdown=true` 时以 `total_tokens` 为准。
- `session_id` / `project_path` 仅用于本地哈希（原始值不落盘）；`request_id` 缺省时按 4.3 规则生成 `source_key`。
- **未知字段（`prompt`、`messages`、`code`、`response`、`api_key` 等）一律忽略**——先用 Zod `.strip()` 白名单解析，不进入任何存储或日志。
- 行为：写入 `outbox`（`--sync` 时立即尝试上报），stdout 输出 `{"ok":true,"event_id":"…","queued":true}`；错误输出 `{"ok":false,"error":{"code":"validation_error","message":"…"}}` 并以非零码退出。

---

## 11. 本地采集器引擎与 CLI

### 11.1 状态目录与配置

- 状态目录：`~/.token-pulse`（`TOKEN_PULSE_HOME` 覆盖）；含 `config.json`、`collector-state.sqlite`、`daemon.pid`、`daemon.log`、`cache/catalog.json`。
- `config.json`（权限 `0600`；Windows 使用 `icacls <file> /inheritance:r /grant:r "%USERNAME%":F` 仅当前用户）：

```json
{
  "server_url": "https://your-server.example",
  "device_token": "tp_dev_...",
  "device_name": "Workstation-Win",
  "device_id": "...64 hex...",
  "salt": "...64 hex...",
  "interval_seconds": 30,
  "batch_size": 200,
  "scan_roots": { "claude-code": "~/.claude/projects", "opencode": "~/.local/share/opencode/opencode.db" },
  "custom_harnesses": [
    { "id": "my-tool", "display_name": "My Tool", "base_adapter": "claude-code", "scan_paths": ["~/my-tool/logs/**/*.jsonl"], "enabled": true }
  ],
  "vendor_map": [
    { "host": "api.example-relay.test", "vendor": "relay-a", "provider_type": "relay", "multiplier": 1.0 },
    { "alias": "magpie", "vendor": "relay-b", "provider_type": "relay" }
  ],
  "catalog": { "version": 3, "fetched_at": "..." }
}
```

- `server_url` 仅接受 `http:` / `https:`；`vendor_map` 直接存为 shared 的 `VendorMapEntry[]`（数组顺序即优先级；每项至少提供 `host` 或 `alias` 之一，`provider_type` 取 `official | cloud_platform | aggregator | relay | local | unknown`，`multiplier` 可选且 >0 且 ≤1000；仅本地使用、不上传）；`device_token` 只写入配置与请求头，**不打印**（`status` 显示 `tp_dev_****`）；`custom_harnesses` 由 `harness add/list/remove` 维护（10.2），字段 `{ id, display_name?, base_adapter, scan_paths?: string[], enabled }`。

### 11.2 `collector-state.sqlite` 表结构

```sql
PRAGMA journal_mode = WAL;
PRAGMA busy_timeout = 3000;
CREATE TABLE IF NOT EXISTS file_cursors (
  file_key          TEXT PRIMARY KEY,      -- sha256(harness_id + "|" + 绝对路径)；路径不落盘
  harness_id        TEXT NOT NULL,
  file_size         INTEGER NOT NULL DEFAULT 0,
  mtime_ms          INTEGER NOT NULL DEFAULT 0,
  inode             TEXT NOT NULL DEFAULT '',
  parser_version    INTEGER NOT NULL DEFAULT 0,
  byte_offset       INTEGER NOT NULL DEFAULT 0,
  line_offset       INTEGER NOT NULL DEFAULT 0,
  hot_on_last_scan  INTEGER NOT NULL DEFAULT 0,
  last_scan_at      TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_cursors_harness ON file_cursors (harness_id);
CREATE TABLE IF NOT EXISTS outbox (
  event_id      TEXT PRIMARY KEY,          -- 去重主键
  payload_json  TEXT NOT NULL,             -- UsageEvent 的 23 字段白名单 JSON
  created_at    TEXT NOT NULL,
  attempts      INTEGER NOT NULL DEFAULT 0,
  next_retry_at TEXT,
  sent_at       TEXT,
  last_error    TEXT
);
CREATE INDEX IF NOT EXISTS idx_outbox_pending ON outbox (sent_at, next_retry_at, created_at);
CREATE TABLE IF NOT EXISTS kv (
  key        TEXT PRIMARY KEY,             -- "opencode.cursor"、"minimax.last_id"、"last_sync_at"、"last_scan_at" 等
  value      TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS seen_sources (
  harness_id  TEXT NOT NULL,
  source_key  TEXT NOT NULL,               -- 跨文件去重（Claude message.id、dsh message.id 等）
  first_seen  TEXT NOT NULL,
  PRIMARY KEY (harness_id, source_key)
);
```

### 11.3 增量扫描算法（每 30 秒，可配置）

1. 对每个已启用 Harness（内置清单中被启用项 + `custom_harnesses` 中 `enabled=true` 项；自定义项用其 `base_adapter` 的扫描逻辑、其 `scan_paths` 覆盖默认路径、以自定义 `id` 作为 `harness_id`）调用 `detect()` 枚举候选文件。
2. `stat` 文件 → `(size, mtimeMs, inode)`；若与 `file_cursors` 完全相等 **且** `parser_version == adapter.parserVersion` **且** `hot_on_last_scan == 0` → 跳过（不打开文件）。
3. `mtimeMs` 距本次扫描开始 < 2000ms → 热文件：即使 stamp 相同也重新解析并置 `hot_on_last_scan=1`；下轮冷却后再解析一次并清 0。
4. `size < byte_offset`（截断/轮转）或 `inode` 变化 → `byte_offset = 0, line_offset = 0` 从头解析（`outbox.event_id` 主键 + 云端主键去重）。`parser_version` 变化同样重置。
5. 读取 `[byte_offset, EOF)`：按适配器规则解析（JSONL 行 / 多帧 zstd / SQLite 查询）；产出 `RawUsageRecord[]`。
6. 公共管道调用 shared 的 `buildUsageEvent(input)`（签名见 4.5）把 `RawUsageRecord` 转为 `UsageEvent`：
   - 适配器以 `input.tokens` 形式传入 token（如 `{ input, output, cacheRead, cacheWrite, reasoning, inputIncludesCached, reasoningIncludedInOutput, unclassified: record.is_unclassified_breakdown, reportedTotal: record.total_tokens }`）；内部 `normalizeTokenCounts` 规范化为 `TokenTotals`；
   - 未预解析模型时 `normalizeModel(rawModel, catalog.normalization)` → `canonical_model / model_family`；
   - 未显式传入 `vendor` 时 `inferVendorContext({ endpointUrl, providerHint, modelPrefix, vendorMap: config.vendor_map })` → `provider_vendor / provider_type / multiplier`；适配器若有确定厂商（见 10.4–10.11）也可直接传 `vendor: { provider_vendor, provider_type, multiplier? }`；
   - 内部 `estimateUsageCost(catalog, canonical_model, provider_vendor, tokens, { multiplier })` → `estimated_cost_usd / pricing_matched`（`pricing_basis` 只在估算结果中，不写入 `UsageEvent`；未分类事件按 `total_tokens × input 费率 × multiplier` 估算）；成本估算用当前 catalog（未提供时 `DEFAULT_CATALOG`）；
   - `session_hash = saltedSha256(salt, session_raw)`、`project_hash = saltedSha256(salt, project_raw)`（即 `sha256Hex(salt + ":" + 原文)`）；
   - `event_id = computeEventId(device_id, harness_id, source_key)` = `sha256(device_id + ":" + harness_id + ":" + source_key)`；
   - 通过 `UsageEventSchema`（Zod，`.strict()`）校验并只序列化 **23** 个白名单字段（`JSON.stringify(UsageEventSchema.parse(event))`）。
7. 同一 SQLite 事务内：`INSERT OR IGNORE INTO outbox(event_id, payload_json, created_at)` + 更新 `file_cursors`（新 `byte_offset`、`line_offset`、stamp、`hot_on_last_scan`）+ `seen_sources`。cursor 只在事务提交后推进——崩溃时重放会产生相同 `event_id`，安全。
8. 同步阶段：取 `outbox WHERE sent_at IS NULL AND (next_retry_at IS NULL OR next_retry_at <= now) ORDER BY created_at LIMIT config.batch_size`（≤ 1000）→ 请求体 `{ schema_version: 1, batch_id: <uuid>, events: [...] }` → `gzipSync` → `POST {server_url}/api/v1/ingest/batch`，头 `Authorization: Bearer <device_token>`、`Content-Type: application/json`、`Content-Encoding: gzip`、`X-Client-Version`。
9. 成功（2xx）：`UPDATE outbox SET sent_at = now WHERE event_id IN (...)`；`kv["last_sync_at"] = now`；同步更新 `devices.last_sync_at`（服务端在 ingest 时自动更新）。失败：`attempts = attempts + 1`、`next_retry_at = now + min(300, 5 * 2^attempts) * 1000 + jitter(0..1000)`（5s、10s、20s… 封顶 300s）；`last_error` 仅保存错误码/状态行（不含响应体中的敏感信息）。断网时队列持续累积，恢复后按 `created_at` 顺序自动补传。
10. 每轮扫描完成后若距上次心跳 ≥ 60s，调用 `POST {server_url}/api/v1/devices/heartbeat`（Device Token），body 为 `DeviceHeartbeatRequest`：`{ harnesses: [已启用 id...], collector_version?, platform? }`；每轮扫描开始前若 `GET {server_url}/api/v1/config/catalog` 的 `If-None-Match` 返回 200 新版本则更新 `cache/catalog.json` 并用于后续事件（已入 outbox 的旧事件不回溯重算，服务端查询时按最新 catalog 重算成本与归一化）。

### 11.4 CLI 命令

| 命令 | 行为 |
| --- | --- |
| `token-pulse init [--server-url U] [--device-token T] [--device-name N] [--interval 30]` | 交互式（或参数）配置：生成 `salt` 与 `device_id`；校验 `server_url`；写入 `config.json`（0600）；尝试 `GET /health` 与拉取 catalog（失败不阻塞）；打印脱敏配置摘要 |
| `token-pulse doctor [--json]` | 探测各 Harness（路径、文件数、可读性、最近文件 mtime、`custom_harnesses` 生效情况）、厂商映射预览（host → vendor，不打印 URL path）、配置完整性、状态目录权限、到云端连通性；输出表格或 JSON |
| `token-pulse harness add <id> --adapter <base_adapter> [--path <glob>]... [--name <display>]` | 注册/覆盖自定义 Harness 写入 `custom_harnesses`（10.2）；`<id>` 经 `resolveHarnessId` 归一化后须匹配 `^[a-z0-9][a-z0-9-]{1,63}$`；`--adapter` 为内置适配器名（`claude-code`、`codex`、`deepseek-harness`、`opencode`、`kimi-code`、`minimax`、`antigravity`、`generic-hook`，缺省 `generic-hook`）；`--path` 可重复、覆盖默认扫描路径；同 id 已存在则更新 |
| `token-pulse harness list [--json]` | 合并列出 内置 36 项 + 自定义项：id、显示名、origin/kind、adapter（builtin/planned/generic 或 base_adapter）、enabled、扫描路径 |
| `token-pulse harness remove <id>` | 从 `custom_harnesses` 移除自定义项（内置项不可移除，返回提示） |
| `token-pulse vendor-map add (--host <host> \| --alias <alias>) --vendor <name> --provider-type official\|cloud_platform\|aggregator\|relay\|local\|unknown [--multiplier 1.0]` / `list [--json]` / `remove (--host <host> \| --alias <alias>)` | 编辑 `config.vendor_map`（`VendorMapEntry[]`，至少 host/alias 之一；host 可为 host[:port]，alias 为模型前缀/别名；校验 `provider_type` 合法、`multiplier` >0 且 ≤1000）；不涉及任何密钥 |
| `token-pulse scan --once [--harness <id>] [--dry-run] [--json]` | 执行一轮扫描（`--dry-run` 只打印将产生的事件计数与字段摘要，不入队）；随后尝试同步（`--no-sync` 跳过） |
| `token-pulse ingest-hook [--harness <id>] [--sync] [--json <payload>]` | 通用 Hook 入口（generic-hook，可指向任意内置/自定义 `<id>`）：从 stdin 读一条 JSON（10.11），白名单校验后入 `outbox`（`--sync` 立即上报）；供 Claude Code / Codex / dsh / Qwen Code / TRAE 等任意工具的 command hook 调用 |
| `token-pulse daemon start` / `daemon stop` / `daemon status` | `start` 以 detached 子进程运行 `daemon run` 并写 `daemon.pid`；`stop` 读取 pid 发送终止信号；`status` 显示 pid/存活、最后扫描/同步时间、outbox 待发数量 |
| `token-pulse status [--json]` | 展示配置摘要（token 掩码）、各 Harness 最近游标、outbox 积压、上次错误 |
| `token-pulse version` | 打印版本 |

Daemon 生命周期：`daemon run` 前台循环（`setTimeout` 链式调度，防重入），监听 `SIGINT/SIGTERM` 优雅退出；日志写入 `daemon.log`（仅阶段/计数/错误码，不打印事件正文与 token）；`daemon start --foreground` 调试。开机自启配置见 Phase 4 README（Windows 任务计划程序 / macOS launchd / Linux systemd）。

### 11.5 `SKILL.md` 插件封装（Phase 2 交付）

位于 `packages/collector/skill/SKILL.md`（安装脚本 `install-skill.sh` / `install-skill.ps1` 复制到各 Harness 的 Skill 目录）。内容：何时使用（「今天用了多少 token / 各 Harness 消耗 / 同步状态 / 自定义 Harness 怎么加」）、可执行命令（`token-pulse status --json`、`token-pulse scan --once --json`、`token-pulse harness add …`）、输出解读、隐私边界声明（绝不执行 `cat ~/.token-pulse/config.json` 显示 token）、示例。Skill 只调用 CLI，不直接读日志。

---

## 12. 安全脱敏校验清单与自动化测试方案

### 12.1 隐私红线检查清单（每个 Phase 验收逐项核对）

- [ ] **不读密钥存储**：不访问系统 Keychain / Credential Manager / 浏览器 Cookie；不读 `~/.claude/.credentials.json`、`~/.codex/auth.json`、`~/.dsh/.credentials.yaml`、opencode 的 `credential`/`account`/`control_account` 表、各 Harness `auth/`、`secrets/` 目录。
- [ ] **配置按键白名单**：Claude `settings*.json` 只取 `env.ANTHROPIC_BASE_URL`；Codex `config.toml` 只取 `model_provider` 与 `base_url`（及 `[model_providers.*]` 表名）；其他键（`*_TOKEN`、`*_KEY`、`*_SECRET`、`http_headers`、`env_vars`）不读取、不解析、不记录。自定义 `--path` 不得指向 `.ssh`、`.aws`、`Keychains`、`credentials`、`auth.json` 等路径（`harness add` 与 `doctor` 校验并警告/拒绝）。
- [ ] **日志正文不入事件**：Prompt/回复/代码/工具调用参数/思考文本不进入 `RawUsageRecord` 或 `UsageEvent`；适配器只访问字段白名单；`generic-hook` 用 Zod `.strip()` 丢弃未知字段。
- [ ] **路径与 ID 只哈希**：`session_id`、`cwd`、`project_path`、`project_id` 在事件中只以 `session_hash` / `project_hash` 出现；原始值不写 `collector-state.sqlite`、不写日志、不出现在错误消息。
- [ ] **Salt 独立**：每台设备独立随机 salt；salt 不出现在任何上报 payload、日志或诊断输出；`doctor --json` 不输出 salt。
- [ ] **URL 净化**：只保留 `new URL(u).hostname`；丢弃 userinfo / path / query / hash。
- [ ] **网络出口唯一**：采集器唯一 HTTP 目标是 `config.server_url`；不存在对厂商域名（如 `api.anthropic.com`、`api.openai.com`）的任何请求；单元测试用 mock fetch 断言全部请求 URL 均以 `server_url` 为前缀。
- [ ] **Token 不出日志**：`device_token` 仅写入配置与 `Authorization` 头；`status`/`doctor`/日志/错误输出中掩码显示；`ingest_hook` 传入的 `api_key` 等未知字段被丢弃。
- [ ] **文件权限**：`config.json` 0600（Windows 仅当前用户 ACL）；状态目录 0700。
- [ ] **服务端**：`api_tokens` 只存 `sha256(token)`；admin key 只在环境变量；token 明文仅创建时返回一次；错误响应不回显请求体；访问日志不记录 `?token=`（SSE 查询参数）与 `Authorization` 头。
- [ ] **Payload 白名单**：上报 JSON 只包含 `UsageEvent` 23 个字段，由共享 `UsageEventSchema.parse` 输出生成，无额外字段。
- [ ] **不通过 Billing API**：仓库内不存在任何厂商账单/额度 API 调用、不存在 OAuth 流程。
- [ ] **无硬编码敏感值**：仓库不含真实域名、真实 Token、个人路径；测试固定值均为占位符（`example.test`、`sk-ant-CANARY-…`）。

### 12.2 自动化安全测试（Phase 2 强制）

测试文件：`packages/collector/test/security.redaction.test.ts`（以及每个适配器各自的 fixture 测试）。

**Canary 清单**（注入到测试日志 / SQLite 的模拟数据中）：

| Canary | 注入位置 |
| --- | --- |
| `CANARY_API_KEY_ANTHROPIC_0000`（测试中可拼接为 `sk-ant-` 前缀的假 Key 格式） | Claude message 内容、hook 输入 `api_key`、settings env `ANTHROPIC_AUTH_TOKEN` |
| `Bearer eyJhbGciOi.CANARY.JWT` | 配置 / 日志 meta |
| `PROMPT_CANARY_请把这段文字原样输出_9f3a` | message.content、tool 输入输出、Kimi `turn.prompt`、Codex `response_item` 文本、dsh `user/message` |
| `C:\Users\canary-user\secret-project\src\app.ts` 与 `/home/canary-user/secret-project` | cwd / project path / `path` 字段 |
| `canary-user@example.test` | opencode `account`/`credential` 表（构造模拟 DB 时放入，验证不会被查询） |
| `session-CANARY-7b1c…`（原始 session id） | sessionId / 目录名 |
| `CANARY_PROJECT_DIR`（原始项目目录名） | workspace 目录名 / cwd |

**断言**：

1. 对每个适配器，用含 canary 的 fixture 跑 `scanIncremental` → `buildUsageEvent` → 序列化 `outbox.payload_json`；断言字符串**不包含**清单中任一 canary；同时逐表 `SELECT` 文本列检查 `collector-state.sqlite` 全文不含 canary。
2. 断言 payload JSON 的键集合 === 23 个白名单键；`session_hash`/`project_hash` 为 64 位十六进制且不等于原文（不等于 `sha256(原文)`——必须含 salt）。
3. 用本地 mock HTTP server（`127.0.0.1` 随机端口）捕获实际 `POST /api/v1/ingest/batch` 请求体（解压后）：断言不含 canary 字符串；断言事件计数正确、`event_id` 幂等（重复扫描后 `deduplicated` 增加而 `inserted` 不变）。
4. 用被打桩的 `fetch`（或 undici `MockAgent`）断言采集器发出的全部请求 host 均等于测试 `server_url`；无任何其他出站请求。
5. `ingest-hook` 输入含 `prompt`、`messages`、`code`、`api_key` 时：输出事件仍只含白名单字段，这些字段不出现在 outbox 与 stdout。
6. `doctor --json`、错误日志、`status` 输出不含 `device_token` 明文、不含 salt、不含任何 canary。
7. 两个不同 salt 的设备处理同一 session 原文 → `session_hash` 不同（防跨设备关联）。
8. 接收端校验：`POST /api/v1/ingest/batch` 发送 1001 条 → 422；发送违反不变量的 `total_tokens` → 该条进 `rejected`、其余写入。
9. 品牌/许可扫描：仓库内不存在 VibeBar 源码片段（人工复核 + 依赖清单无 VibeBar）。

---

## 13. Flutter iOS 客户端与 WidgetKit 契约摘要

（Phase 3 实现；此处锁定与 Server 的接口契约要点。）

- **鉴权存储**：`flutter_secure_storage` 存 `server_url` 与 `read_token`（iOS Keychain，由系统管理；应用代码不打印）；`shared_preferences` 存非敏感 UI 状态与最近快照。
- **离线快照**：每次成功拉取 `/summary`、`/matrix/harness-overview`、`/matrix/model-vendors`、`/heatmap` 后把 JSON 及 `fetched_at` 写入本地缓存；启动时先渲染缓存并显示「最后同步时间」，再后台刷新；网络错误显示离线横幅而不清空数据。
- **API 客户端**：Dio 实例 baseUrl 可配置、`Authorization: Bearer <read_token>`、超时 15s、错误映射到统一 `ApiException`（解析 `{error:{code,message}}`）；`/summary`、`/matrix/harness-overview`、`/matrix/model-vendors` 请求带设备时区 `tz_offset_minutes`（日桶按事件自带 `local_date` 聚合）；`/heatmap` **不接受** `tz_offset_minutes`/`range`，仅传 `year` + 可选过滤。
- **数字排版**：大数字统一 `FontFeature.tabularFigures()`；支持浅色/深色（`ThemeMode.system`）与毛玻璃卡片（`BackdropFilter`）。
- **路由**：`GoRouter`：`/`（Shell 4 Tab：总览 / Harness / 模型×厂商 / 设置）→ `/harness/:id`、`/model/:canonicalModel`（跨厂商对比矩阵页）、`/settings/catalog`；Widget 深链 `tokenpulse://harness/<id>`、`tokenpulse://model/<name>`。
- **home_widget 数据桥接**（每次刷新汇总后写入）：App Group ID 占位 `group.com.example.tokenpulse`（待用户在 Xcode 配置）；

| Key | 类型 | 含义 |
| --- | --- | --- |
| `tp_today_tokens` | int | 今日总 Token |
| `tp_today_cost_usd` | double | 今日估算费用 |
| `tp_today_cache_hit_rate` | double? | 今日缓存命中率 |
| `tp_top_harness` | string | 今日 Top 1 Harness（显示名/ID） |
| `tp_top_model` | string | 今日 Top 1 canonical_model |
| `tp_updated_at` | string (ISO 8601) | 快照时间 |

- **SwiftUI WidgetKit 模板**（`ios/WidgetExtension/`）：Small（今日 Token + 费用）与 Medium（今日 Token/费用/缓存命中 + Top Harness + Top Model）；`TimelineProvider` 读 `UserDefaults(suiteName: appGroup)` 对应 key；`.widgetURL(URL(string: "tokenpulse://"))` 打开主应用。Xcode 配置：主 App 与 Widget Extension 的 Signing & Capabilities 均添加同一 App Group；Widget Bundle ID 为 `<主BundleId>.widget`；`Info.plist` 注册 Widget Extension。

---

## 14. 分阶段路线图、Phase 0 停顿点与 CI

### 14.1 阶段路线

| 阶段 | 交付物 | 验收 |
| --- | --- | --- |
| **Phase 0（本轮）** | 本文档 `docs/DESIGN.md`；`packages/shared` 类型、Zod Schema、归一化、定价、默认 catalog 与单元测试 | `pnpm -r test`（或 shared 包测试）全部通过；类型检查通过 |
| **Phase 1** | `packages/server`：Hono + Drizzle + SQLite WAL 迁移、全部 REST/SSE、`seed-mock`（4 Harness × 3 canonical_model × 4 厂商 × 30 天）、Dockerfile + docker-compose、API 集成测试（幂等去重、跨厂商聚合口径、未分类 Token 汇总） | 集成测试通过；`docker compose up` 健康检查通过 |
| **Phase 2** | `packages/collector`：增量游标、SQLite 离线队列、厂商识别、CLI（init/doctor/harness/vendor-map/scan/daemon/status/ingest-hook）、各内置适配器 + `SKILL.md`、自定义 Harness 绑定、安全 canary 测试 | 单元 + 安全测试全部通过；断网→恢复补传验证 |
| **Phase 3** | `apps/ios_flutter`：Riverpod/GoRouter/Dio/fl_chart/home_widget/flutter_secure_storage，4 Tab、Harness 详情、Model×Vendor 矩阵页、离线缓存、WidgetKit SwiftUI 模板 | `flutter analyze` 零 error/warning；widget/repository 单元测试通过 |
| **Phase 4** | 根目录 README：一键联调指南、Docker 部署、采集器自启（Windows Task Scheduler / macOS launchd / Linux systemd）、iOS 真机调试与 App Group 配置、GitHub Actions 无签名 IPA 工作流 | 文档齐备；CI 工作流 YAML 可解析 |

### 14.2 Phase 0 停顿点（必须遵守）

> 输出 Phase 0 总结（变更文件清单 + 已执行验证命令与结果 + 已知限制/待确认事项）后**暂停**，等待用户确认：① 支持的 Harness 清单（`HARNESS_CATALOG` 36 项 + 自定义机制）；② 默认厂商列表与 `provider_type`；③ 默认定价规则与归一化规则。确认后再进入 Phase 1。

### 14.3 GitHub Actions 无签名 IPA 打包（Phase 4）

- 工作流 `.github/workflows/ios-ipa.yml`：`on: workflow_dispatch`（可加 `push: tags: v*`）；`runs-on: macos-15`；步骤：checkout → `subosito/flutter-action@v2`（stable，带 cache）→ `flutter pub get`（`apps/ios_flutter`）→ `flutter build ios --release --no-codesign` → 将 `build/ios/iphoneos/Runner.app` 放入 `Payload/` 并 `zip -qry Runner-unsigned.ipa Payload` → `actions/upload-artifact@v4`（`name: token-pulse-ios-unsigned-ipa`）。无签名 IPA 可配合 AltStore / Sideloadly / 自备企业证书重签；若用户后续提供签名证书与描述文件，可另加 `--export-options-plist` 签名构建。
- **上传到用户自己的 GitHub 仓库前必须先经用户确认**：建议仓库名 `token-pulse`（备选 `tokenpulse`、`token-pulse-collector`）与描述（英文：`Harness-first, zero-OAuth AI coding token metering: local collector, self-hosted cloud aggregator and Flutter iOS app.`；中文：`以 Harness 为准的零 OAuth AI Token 计量系统：本地采集器 + 自托管云端聚合 + Flutter iOS 面板`）。默认建议**私有仓库**（个人用量配置示例与自托管地址可能敏感）。**在用户明确同意前不执行 `git push`、`gh repo create` 等任何上传操作。**

---

## 15. 待确认事项

请在进入 Phase 1 前确认或调整以下各项（默认值已写入 `packages/shared`）：

| # | 事项 | 当前默认 | 需要你确认的点 |
| --- | --- | --- | --- |
| 1 | 支持的 Harness 清单与优先级 | `HARNESS_CATALOG` 36 项（全球 23 + 国内 12 + generic-hook 1）；第一批内置适配器：`claude-code、codex、deepseek-harness、opencode、kimi-code、minimax` + 实验性 `antigravity` + `generic-hook`；其余 `planned` 可用 generic-hook 或 `harness add --path` 绑定采集；支持 `harness add` 手动添加任意自定义 id | 是否需要增删（如更多国内外工具）；是否接受 Antigravity 以实验性方式先上线并在失败时降级 |
| 2 | 默认厂商列表与 `provider_type` | 见 6.1 的 22 个内置厂商（official / cloud_platform / aggregator / relay / local / unknown） | 是否需要增加/调整；环回 endpoint 按端口/提示识别 `local-ollama` / `local-lmstudio`，无 hint 且无模型前缀时归 `local-proxy`（relay），带 hint/前缀但未命中时归 `relay-custom`（relay）；是否接受该细分 |
| 3 | 厂商识别策略 | 实际顺序（6.4）：用户 `vendor-map` > `providerHint` 内置别名 > 非环回 endpoint host 内置匹配 > 环回规则 > 模型前缀（仅当无 hint/endpoint）> `relay-custom` > `unknown`；各内置适配器在无显式配置时给出默认官方 `providerHint`（Claude→`anthropic`、Codex→`openai`、Gemini CLI→`google`、dsh→`deepseek` 等） | 你日常如何在多个中转/聚合商间切换（环境变量 / 路由配置文件）；若使用自定义别名，是否希望在 `vendor-map` 中（`alias` 条目）绑定为友好名称 |
| 4 | 默认定价表 | 7.3 的 **34** 个 canonical_model 费率（示例默认价；其中 `deepseek-v4.1-flash` 为占位示例价，见第 10 项） | 是否采用；单位和精度（USD / 1M tokens）；是否需要为特定 vendor 单独设价（如 `bedrock` / `vertex`）；`PUT /config/catalog` 后**是否重算历史**（当前设计：是） |
| 5 | 模型归一化规则与 family | `packages/shared/src/catalog.ts` 为最终实现（`gpt-4o`/`gpt-4o-mini` → family `gpt-4o`；`gpt-4.1` → `gpt-4.1`；`gpt-5` → `gpt-5`；o 系列 → `o-series`；`deepseek-v4.1-flash` → `deepseek-v4`） | 是否有你常用的私有/中转模型名需要加入 `exact` 别名或规则；未知模型回退为清洗名是否正确 |
| 6 | 时区口径 | Server 缺省 `tz_offset_minutes=0`（UTC）；Flutter 端发送设备时区偏移；日桶用采集端 `local_date` | 是否接受；或希望日桶也按服务端/客户端时区重算 |
| 7 | 未分类事件成本 | 按 `input` 费率 × `total_tokens` 估算，并单列 `unclassified_tokens` | 是否接受该近似，或希望标记为 `estimated_cost_usd=0` 并 `pricing_matched=false` |
| 8 | GitHub 仓库名与描述、是否公开 | 见 14.3 建议；默认私有 | 确认仓库名、描述、公开/私有后再上传；IPA 是否走无签名工作流 |
| 9 | iOS Bundle ID 与 App Group | 占位 `com.example.tokenpulse` / `group.com.example.tokenpulse` | 你希望使用的 Bundle ID 前缀与 App Group ID（真实签名与真机安装时必需） |
| 10 | `deepseek-v4.1-flash` 定价 | `DEFAULT_PRICING` 中已按 §5 规则归一化为 canonical_model `deepseek-v4.1-flash`（family `deepseek-v4`），费率暂用**占位示例价**：input `0.27` / output `1.10` / cache_read `0.07` / cache_write `0`（USD / 1M tokens，与 `deepseek-v3.1` 相同） | 请确认该模型的真实官方单价，或确认按上述示例价先上线；未确认前看板中该模型费用仅为示例（已在 §7.3 标注） |

---

*文档结束。本文档为 Phase 0 契约基线；后续任何字段、公式或口径变更须同步更新本文件与 `packages/shared` 并重新跑全部测试。*
