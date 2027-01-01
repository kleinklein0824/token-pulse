# TokenPulse

跨端 AI Token 计量与多维分析系统：**本地计量插件（Collector） + 自托管云端聚合服务（Server） + Flutter iOS 客户端 + WidgetKit 小组件**。

三条核心原则：

1. **以 Harness 为准（Harness-First）**：只从各 AI 编程 Harness 的本地会话日志 / SQLite / Hook 采集计量，不抓厂商账单、不调用厂商 Billing API；每条事件强绑定 `harness_id`，保留 input / output / cache read / cache write / reasoning 及未分类总值。
2. **同一模型 × 多厂商矩阵**：内置可热更新的归一化规则把不同厂商命名映射到同一个 `canonical_model`，并按 Endpoint 归因 `provider_vendor` / `provider_type`（不涉及任何密钥），横向对比 Token 占比、Cache 命中率与等效成本。
3. **Zero-OAuth 与零隐私泄露**：不读系统钥匙串，不采集 API Key / OAuth Token / Cookie / 邮箱 / Prompt / 回复 / 代码片段 / 项目路径；会话、项目、设备标识均在本地用**每设备独立 Salt** 做 SHA-256 单向哈希后入库与上报；Collector 只与用户自己的云端服务器通信。

完整架构、数据契约、归一化规则、定价表与安全清单见 [`docs/DESIGN.md`](docs/DESIGN.md)。

**日常运行、令牌保存（每个客户端只填一次）、电脑/iPhone 启动方式与排障**见 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

## 界面预览

> 以下截图统一使用内置主题 **霓虹黑曜（Obsidian Neon）** + 琉璃光效 **流光溢彩**：黑曜石底 + 荧光粉强调色，卡片边缘是无框柔光。主题与光效可在 App 设置页随时切换。

<table>
  <tr>
    <td width="50%"><img src="docs/images/overview.png" alt="霓虹黑曜主题概览页：粉色荧光强调色、用量灵动岛、四指标与热力图" width="100%" /></td>
    <td width="50%"><img src="docs/images/usage-overlay.png" alt="霓虹黑曜主题下的用量日卡顶层蒙版与粉色流光溢彩柔光" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>概览页（霓虹黑曜）：荧光粉主色、用量灵动岛、四指标与热力图年份切换</sub></td>
    <td align="center"><sub>日/月卡顶层蒙版：流光溢彩琉璃光效（跟随主色呈霓虹粉柔光）+ 卡片复制 / 下载</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/liuli-settings.png" alt="设置页外观与主题：当前霓虹黑曜，琉璃光效当前流光溢彩，五款光效卡片可选" width="100%" /></td>
    <td width="50%"><img src="docs/images/usage-card-export.png" alt="霓虹黑曜主题下导出的粉色用量卡片 PNG" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>设置页：外观与主题（当前 霓虹黑曜）；5 款琉璃光效 + 关闭，当前 流光溢彩，选择即自动预览并持久化</sub></td>
    <td align="center"><sub>一键导出的透明圆角卡片 PNG（3×，干净回执版不含操作按钮，粉色柔光来自流光溢彩）</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/mobile-overview.png" alt="手机宽度视口下的霓虹黑曜概览页" width="55%" /></td>
    <td width="50%"><img src="docs/images/mobile-usage-overlay.png" alt="手机宽度视口下的霓虹黑曜用量蒙版" width="55%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>手机宽度视口（霓虹黑曜）：灵动岛、指标卡与底栏无溢出、无重叠</sub></td>
    <td align="center"><sub>手机宽度视口（霓虹黑曜）：用量蒙版置顶卡片 + 霓虹粉柔光扩散</sub></td>
  </tr>
</table>

## Token 数据来源：来自 Harness，不来自厂商 API

这是本项目最容易被误解的一点：**TokenPulse 的 token 数字来自本机 Harness 自己写下的计量记录，不会为了拿 token 数据去访问任何模型厂商**。模型厂商在整条链路里只是记录上的一个归因标签（`provider_vendor`），不是数据源。

```text
厂商 API 响应的 usage ──▶ Harness 写入本地会话日志 / SQLite / Hook
                                  │
                                  ▼
             Collector 只读这些本地文件（增量游标）
                                  │  只连用户自己的服务器
                                  ▼
        自有云端 Server（聚合 / 定价 / SSE）──▶ App / Widget
```

### 1. 各家 Harness 的本地数据源

| Harness | 本地数据源 | 读取的计量字段 |
| --- | --- | --- |
| DeepSeek Harness | `~/.dsh/sessions/**/session.v*.jsonl(.zstd)` | `assistant/message` 行的 `data.usage`（`inputTokens` / `outputTokens` / `cacheReadTokens` / `cacheWriteTokens` / `reasoningTokens`），模型取 `data.message.source.model` |
| Claude Code | `~/.claude/projects/**/*.jsonl` | 消息行中的 usage |
| Codex | `~/.codex/sessions`、`~/.codex/archived_sessions` 下的 `.jsonl` | rollout 内的 token 记录 |
| OpenCode | `opencode.db`（SQLite） | message 表的 tokens 字段 |
| Kimi Code | `~/.kimi-code/sessions/**/wire.jsonl`（回退 `~/.kimi/sessions`） | `usage.record` 行的 `inputOther` / `output` / `inputCacheRead` / `inputCacheCreation` |
| MiniMax | `~/.minimax/v2/sqlite/runtime-state.sqlite` 的 `local_runtime_token_usage` 表 | input / output / reasoning / cache read / cache write |
| Antigravity | `~/.gemini/...`、`~/.t3/<channel>/providers/antigravity` 的 conversations | 读取 `gen_metadata` 中真实的 `StepUsage`（input / output / cache read / cache write / reasoning）与生成模型；忽略限额配置与 metadata 字段名，解析不到真实模型时跳过该条 |
| 任意支持 command hook 的 Harness | `token-pulse ingest-hook --harness <id>` 的 stdin（单轮 JSON） | hook 负载中的 usage |

- 最原始的数字确实源自厂商 API 响应里的 usage，但**是 Harness 把它记录到本地**；TokenPulse 只读取 Harness 写下的内容，从不向厂商拉账单或补数据。
- Harness 只给总量、不给细分时，保留总额并标 `is_unclassified_breakdown=true`，不编造细分。
- 适配器实现在 `packages/collector/src/adapters/`，各 Harness 的字段口径见 `docs/DESIGN.md` §10；`ingest-hook` 与自定义 Harness 见上文快速开始第 4 节。

### 2. 模型厂商是怎么来的（本地推断，不网络查询）

厂商归因只使用日志里的非敏感信息，在采集端本地推断，不会根据 Harness 里配置的模型厂商去厂商侧取数据：

1. **日志里的 provider 字段**：如 DeepSeek Harness 读取 `data.message.source.provider`（或 `request/context.data.provider`），读不到时默认 `deepseek`。
2. **本地配置里的 base URL**：如 Claude Code 读 `~/.claude/settings.json` 的 `ANTHROPIC_BASE_URL`，Codex 读 `~/.codex/config.toml` 的 `[model_providers.*].base_url`——**只解析域名做匹配，不发请求**。
3. **模型路由前缀**：如 `bailian-token-plan/...`、`d1/...`、`workbuddy-ai/...`；`magpie` 本地网关下优先用前缀分辨真实上游。

再匹配内置的 28 项厂商表（`packages/shared/src/vendors.ts`，含 `provider_type`：official / aggregator / cloud_platform / relay / local）与用户自定义映射（`token-pulse vendor-map add`）。优先级：`vendor_map`（host → prefix → hint）> `magpie` 网关特殊处理（路由前缀优先，再回落 `magpie / local`）> 其他 provider hint 别名 > 非环回 endpoint host > 模型路由前缀 > 环回本地规则 > `relay-custom` > `unknown`（详见 `docs/DESIGN.md` §6.4）。


### 3. 双视角统计：按模型统一 / 按厂商拆分

- `Models × Vendors` Tab 默认「按模型统一统计」（`GET /api/v1/matrix/model-overview`）：每个归一化模型一行总 Token/成本，并在卡片内精确列出**该模型实际用过的每家厂商**的 Token 与占该模型比例；切换「按厂商统计」（`GET /api/v1/matrix/vendor-overview`）：每家厂商一行总 Token/成本/占比，并精确拆出该厂商下各模型的 Token 与占该厂商比例，点模型可进入跨厂商对比矩阵。
- 两接口均支持 `range`、`tz_offset_minutes` 与 `harness/model/vendor/device` 过滤，分组 Token 与成本合计恒等于同条件 `/summary`；同一个「模型 × 厂商」组合在 overview、`/matrix/model-vendors` 与 `/summary` 之间口径一致。
- 口径示例：`claude-sonnet-4` 经 Claude Code（anthropic）用 50K、经 Codex（openrouter）用 24K，按模型统一统计为 74K / 2 家厂商；按厂商统计则 anthropic 75000 中包含该模型的 50K，openrouter 24000 包含该模型的 24K。不会把同一 Harness 下其他模型的厂商算到该模型头上。

### 4. 看板新增面板与跨时区口径

- **现有样式不改，仅追加面板**：概览页新增「用量四指标」（总输入 / 总输出 / Cache 读取 / Cache 写入，带 ⓘ 口径说明与四项合计对账）、每小时/每日 Cache 命中率柱状图（点选查看读取/提示侧）、模型用量排行 Top 5；Harnesses 页新增「Harness 用量构成」；Models × Vendors 两视角分别新增「模型用量构成」/「厂商用量构成」。
- **指标口径**：`input_tokens` 不含缓存；`output_tokens` 含 reasoning；`total_tokens = input + output + cache_read + cache_write`（未分类事件按 Harness 总量保留，单列 `unclassified_tokens`）；提示侧（含缓存读写）= `input + cache_read + cache_write`；Cache 命中率 = `cache_read / (input + cache_read + cache_write)`。
- **跨时区 / VPN 切换**：所有事件按绝对 `timestamp_utc` 存储与聚合，查看端自然日边界按当前 `tz_offset_minutes` 动态换算（服务端 `/summary`、`/matrix/*` 与 `/heatmap` 均支持，不再按采集端 `local_date` 过滤）。App 恢复前台或收到 SSE 事件时检查时区偏移，变化则自动失效缓存并按新偏移重拉；所有记录保留，总量按 UTC 不变，仅自然日分桶变化。

### 5. 用量灵动岛、琉璃光效、热力图年份切换与品牌 Logo

- **用量灵动岛（日卡 / 月卡）**：配置就绪后，每个主 Tab 顶部显示紧凑胶囊「用量灵动岛」（`apps/ios_flutter/lib/features/usage_island/usage_island.dart`，纯 Flutter 原创实现：金属流光边框 + 斜向扫光 + 深色玻璃底，交互理念参考开源项目 Sharkode 的 Live Activity，未复制其代码或素材）。点击胶囊会以**顶层全屏蒙版弹窗**打开（覆盖页面与底部导航，背景高斯模糊），卡片在顶部竖直排版，小屏可滚动；内部可切换**日卡**（今日实时累计）与**月卡**（当月 1 日至今日），显示 Token 总量、估算花费、调用次数、缓存命中与输出 Token；点击遮罩、关闭按钮或切换 Tab 可收起，右上角可刷新；未配置或键盘弹出时不显示。卡片右上角提供**导出图片**：一键复制卡片 PNG 到剪贴板或下载 PNG（`apps/ios_flutter/lib/services/card_exporter.dart`，3× 分辨率、透明圆角卡片、不含背景蒙版；导出时会自动切换为**干净回执版**，去掉复制/下载/刷新/收起按钮与日/月切换按钮，保留标题、`TOKEN PULSE` 标识、核心数字与日期范围；Web 使用 Clipboard API + Blob 下载，Windows/macOS/Linux 桌面走原生剪贴板与 `Downloads` 目录，导出期间按钮禁用并在底部提示结果）。
- **琉璃光效（5 款可选）**：设置页「琉璃光效」卡片（`apps/ios_flutter/lib/core/theme/liuli_style.dart`、`apps/ios_flutter/lib/providers/liuli_provider.dart`）提供 流光溢彩（随主题主色流动的液光）、极光幻彩、星云星尘、暖阳金辉、霓虹脉冲 与 关闭光效 六档，选择后持久化到 `SharedPreferences`（`tp_ui_liuli`）并立即自动预览，也可点击「预览光效」重播。打开日卡 / 月卡蒙版时，`CenterRimWave`（`apps/ios_flutter/lib/widgets/rim_wave.dart`）从卡片后方以无框柔光云雾 + 色散光团 + 边缘光池与星点的方式向外扩散 2.8 秒后消散；所有款式共用同一套径向渐变柔光机制，仅调整色相与流速/光池/闪烁参数，保持一致的丝滑质感与无硬边效果；不再绘制整页外圈边框，卡片自身保留金属描边 + 斜向扫光。系统开启「减少动效」时自动跳过光效。
- **热力图年份切换**：概览页热力图支持按年份查看历史 Token 用量记录。年份列表来自服务端 `GET /api/v1/heatmap/years?tz_offset_minutes=`（按请求时区偏移分桶的 `usage_events` 年份 ∪ 当前年，升序）；切换年份会按该年重新拉取 `/heatmap?year=`（保留当前设备/厂商/模型过滤与缓存）；接口不可用（旧版服务端 404）时回退到最近 6 年，当前年数据保持可用。
- **品牌 Logo**：Harness 与模型厂商在概览状态胶囊、Harnesses 排行与详情、Models × Vendors 视角卡片、矩阵图例中统一显示 `BrandLogo`（`apps/ios_flutter/lib/widgets/brand_logo.dart`，支持 SVG/PNG，加载失败或未知 id 自动回退到首字母 monogram）。资产位于 `apps/ios_flutter/assets/brands/`，覆盖 `HARNESS_CATALOG` 的 36 个 Harness 与 `BUILTIN_VENDORS` 的 28 个厂商（57 SVG + 7 PNG）：22 个来自官方仓库/官网、35 个取自 Simple Icons / LobeHub Icons 社区图标索引、7 个为无可用图标时自绘的 monogram 回退（**非官方 Logo**）。来源、许可与归一化说明见 [`apps/ios_flutter/assets/brands/SOURCES.md`](apps/ios_flutter/assets/brands/SOURCES.md) 与同目录 `manifest.json`；所有商标归各自所有者，仅用于识别性展示，不代表背书或合作，公开/商业再分发前请自行核对各品牌规范。

### 6. 网络出口与成本口径
- **网络出口唯一**：Collector 唯一的 HTTP 目标是 `config.server_url`（用户自己的云端），不访问任何厂商域名，不调用 Billing API，不读密钥，无 OAuth；`docs/DESIGN.md` 的安全验收项明确要求这一点，测试用 mock fetch 断言全部请求都以 `server_url` 为前缀。
- **成本是估算**：看板上的 `estimated_cost_usd` 是按内置/可热更新的定价表算出的等效成本，不是厂商账单金额；无费率记 0。`seed-mock` 生成的是 4 Harness × 3 canonical 模型 × 4 厂商 × 30 天的仿真数据，仅用于 UI 联调，不代表真实用量。

### 7. 由此带来的两个限制

- 私人中转若日志里没有暴露上游（无 provider hint、非环回 host、无可识别前缀），会归到 `relay-custom`；用 `token-pulse vendor-map add --alias <路由前缀> --vendor <名称> --provider-type relay` 补映射即可修正。
- Harness 没记录到的用量（例如它没有写 usage 的请求），TokenPulse 看不到，也不会去厂商补数据。

## 架构总览

```text
Dev machine (Windows / macOS / Linux)                     Self-hosted cloud (Docker, SQLite WAL)
┌──────────────────────────────────────────────┐       ┌────────────────────────────────────────────┐
│ Harness local logs / SQLite / generic hook   │       │  Hono REST + SSE  :8787                     │
│        │ incremental scan (offsets/inode)     │       │   POST /api/v1/ingest/batch  (idempotent)   │
│        ▼                                     │ gzip  │   GET  /api/v1/summary / matrix/* / heatmap │
│ token-pulse collector                        │──────▶│   GET/PUT /api/v1/config/catalog            │
│  adapters + salted SHA-256 + vendor mapping   │ HTTPS │   GET  /api/v1/devices + heartbeat          │
│  collector-state.sqlite: cursors + outbox     │       │   GET  /api/v1/stream/live (SSE)            │
└──────────────────────────────────────────────┘       │   SQLite WAL volume /data/tokenpulse.sqlite │
                                                       └───────────────────┬────────────────────────┘
                                                                           │ REST + SSE (Read Token)
                                                                           ▼
                                                       ┌────────────────────────────────────────────┐
                                                       │ Flutter iOS app (Riverpod / GoRouter / Dio) │
                                                       │ Overview · Harnesses · Models×Vendors ·     │
                                                       │ Settings & Devices · WidgetKit Small/Medium │
                                                       └────────────────────────────────────────────┘
```

## 仓库结构

```text
token-pulse/
├── docs/DESIGN.md                # 架构、协议、采集器调研、安全清单（Phase 0 契约基线）
├── packages/
│   ├── shared/                   # 共享 TS 类型、Zod Schema、归一化/定价引擎与默认表
│   ├── collector/                # 本地计量插件：适配器、游标、离线队列、CLI/daemon、SKILL.md
│   └── server/                   # 云端服务：Hono + Drizzle + SQLite WAL、REST/SSE、seed-mock、Dockerfile
├── apps/
│   └── ios_flutter/              # Flutter iOS 应用（4 Tab + 详情/矩阵页 + home_widget + WidgetKit 模板）
├── deploy/baota/                 # 阿里云 + 宝塔面板一键部署包源文件（deploy.sh / create-token.sh / 指南 / Nginx 片段）
├── scripts/                      # 运维脚本（如 build_baota_bundle.py 生成宝塔部署 zip）
├── .github/workflows/ios-ipa.yml # GitHub Actions：macOS runner 免费打无签名 IPA
├── docker-compose.yml            # 一键部署（SQLite WAL 命名卷 + healthcheck）
├── .env.example                  # 环境变量样例（无任何真实密钥）
├── package.json / pnpm-workspace.yaml / tsconfig.base.json
└── README.md
```

## 环境要求

- Node.js **>= 22.15**（开发使用 Node 26，`node:sqlite` 在 Collector 中用于本地状态库；Server 使用 better-sqlite3）
- pnpm **>= 10**（开发使用 pnpm 11）
- Flutter **3.x**（开发使用 3.44+ / Dart 3.12+）与 Xcode（仅 iOS 真机/模拟器构建需要，macOS）
- Docker / Docker Compose（仅云端部署需要）

## 快速开始：本地一键联调

以下命令在仓库根目录执行（Windows PowerShell 与 bash 均可）。

### 1. 安装依赖并构建共享包

```bash
pnpm install
pnpm --filter @token-pulse/shared build
```

### 2. 启动云端服务器（本地）

生成一个仅用于本地开发的 Admin Key 并启动服务（默认 `http://127.0.0.1:8787`，数据库 `packages/server/data/tokenpulse.sqlite`）：

```bash
# bash / zsh
export TOKEN_PULSE_ADMIN_KEY=$(node -e "console.log(require('crypto').randomBytes(32).toString('hex'))")
pnpm --filter @token-pulse/server dev
```

```powershell
# PowerShell
$env:TOKEN_PULSE_ADMIN_KEY = (node -e "console.log(require('crypto').randomBytes(32).toString('hex'))")
pnpm --filter @token-pulse/server dev
```

验证：`curl http://127.0.0.1:8787/health` 返回 `{"ok":true,...}`。也可用 `pnpm --filter @token-pulse/server build` 后执行 `pnpm --filter @token-pulse/server start`。

### 3. 注入 30 天仿真数据（seed-mock）

另开一个终端（确保 `TOKEN_PULSE_ADMIN_KEY` 仍在环境中）：

```bash
pnpm --filter @token-pulse/server seed-mock -- --server http://127.0.0.1:8787 --days 30 --seed 42
```

脚本通过真实 HTTP API 生成 **4 Harness × 3 canonical 模型 × 4 厂商 × 30 天 = 1440** 条事件（约 5% 为未分类 Token），包含 2 台设备（Workstation-Win / MacBook-Pro）、心跳、gzip 批量上报，并打印新签发的 device token 与 read token（只显示一次，请妥善保存）。

### 4. 运行本地 Collector 采集本机真实用量

```bash
pnpm --filter @token-pulse/collector build
# 1) 初始化：云端地址、设备 Token、设备别名（生成本机独立 salt 与 device_id，写入 ~/.token-pulse/config.json）
node packages/collector/dist/cli.js init --server-url http://127.0.0.1:8787 --device-token <DEVICE_TOKEN> --device-name <DEVICE_NAME>
# 2) 探测本机已安装的 Harness、日志路径权限与厂商映射
node packages/collector/dist/cli.js doctor
# 3) 单次增量扫描并同步（--dry-run 只预览，不上报）
node packages/collector/dist/cli.js scan --once
# 3b) 云端历史重置后：清空本机增量/outbox 状态、从所有日志全量重扫上传并重启 daemon
node packages/collector/dist/cli.js rescan --json
# 4) 后台守护（默认每 30 秒增量扫描，断网自动暂存、恢复补传）
node packages/collector/dist/cli.js daemon start
node packages/collector/dist/cli.js status
node packages/collector/dist/cli.js daemon stop
```

> 也可以 `cd packages/collector && npm link` 把 `token-pulse` 命令链接到全局，后续直接用 `token-pulse <command>`。
> 自定义 Harness：`token-pulse harness add <id> --adapter <builtin|generic-hook> [--path <glob>]... [--name "显示名"]`；任意支持 command hook 的 Harness：`token-pulse ingest-hook --harness <id>`（stdin 传入单轮 JSON）。
> 自定义中转厂商：`token-pulse vendor-map add --host api.my-relay.example --vendor relay-a --provider-type relay [--multiplier 1.0]`（只记录域名/别名，不涉及密钥）。
> 内置渠道归因（2026-12-31）：`d1` / `d1-gpt` → 第三方中转 `d1`（relay）；`bailian-token-plan` → 阿里云百炼 Token Plan（cloud_platform）；`workbuddy` / `workbuddy-ai` → 腾讯 WorkBuddy（cloud_platform）；`opendesign-go` → OpenDesign Router（aggregator）；`op` → OpenRouter（aggregator）；`magpie` 为本地网关，真实上游由模型路由前缀（如 `bailian-token-plan/...`、`d1/...`、`workbuddy-ai/...`）解析，无法解析时才记为 `magpie`（local）。
> Agent Skill 封装位于 `packages/collector/skill/`（`SKILL.md` 与安装脚本），详见 [`packages/collector/README.md`](packages/collector/README.md)。

### 5. 运行 Flutter 应用（iOS / Web / Windows）

```bash
cd apps/ios_flutter
flutter pub get
flutter devices            # 查看可用设备：chrome / edge / windows / iPhone 模拟器 …
flutter run -d chrome      # 仅临时预览（随机端口 + 临时浏览器配置）；日常请用下方 VS Code 配置
flutter run -d windows     # Windows 桌面本地预览（无需 macOS）
flutter run -d <iphone-id> # iOS 模拟器 / 真机（需 macOS + Xcode）
```

**在 VSCode 中规范启动（推荐）**：仓库根目录与 `apps/ios_flutter/` 各自带有 [`.vscode/launch.json`](.vscode/launch.json)。用 VSCode 打开仓库根目录（或 `apps/ios_flutter`），在左侧 **运行和调试** 面板顶部的下拉菜单选择具名配置再按 F5：

| 配置 | 行为 |
| --- | --- |
| `TokenPulse · Chrome (Web)` | 固定端口 5273 启动 Chrome，并把浏览器配置持久化到 `.dart_tool/tp-chrome-profile`（令牌只填一次） |
| `TokenPulse · Edge (Web)` | 固定端口 5273 启动 Edge，配置持久化到 `.dart_tool/tp-edge-profile` |
| `TokenPulse · Windows 桌面` | 启动 Windows 桌面本地预览 |
| `TokenPulse · 设备选择器（iPhone 模拟器 / 其他浏览器）` | 不锁定设备，使用状态栏当前选中的设备（先在底栏点选 iPhone 模拟器 / Chrome / Edge） |

直接按 F5 而不选配置会沿用上次设备；请使用上表的具名配置。Chrome/Edge 配置用 `--web-browser-flag=--user-data-dir=${workspaceFolder}/...` 把浏览器配置持久化到 `.dart_tool/`（必须是绝对路径，相对路径会导致 Chrome 启动失败）；直接运行 `flutter run -d chrome` 则使用随机端口 + 临时浏览器配置，既会因来源不在 `CORS_ORIGIN` 而报「无法连接服务器」，也会在关闭窗口后丢失令牌。若看不到配置，请确认已安装 VSCode 的 **Flutter**（Dart-Code）扩展并重新加载窗口。Web 生产构建：`flutter build web --release`（输出 `build/web`，可托管到任意 HTTPS 静态站点）。

**Web 联调需要服务端允许跨域**：iOS / Windows 原生客户端不走浏览器 CORS，默认 `CORS_ORIGIN` 留空即可；浏览器访问时必须在服务端环境（本地 `.env` 或 Docker Compose 环境）设置 `CORS_ORIGIN`（多个来源用逗号分隔）并重启服务端。除了精确来源，还支持 `http://localhost:*` 形式的端口通配（匹配同一 scheme + host 的任意 1–65535 端口，便于本地 `flutter run` 使用随机端口）：

```bash
# 本地开发（仅本机使用可放宽为 *；生产请写明确的 Web 来源）
CORS_ORIGIN=http://localhost:5273,http://localhost:*
# 通过 HTTPS 域名托管 Web 站点时：
# CORS_ORIGIN=https://pulse.example.com
```

Web 端 SSE 使用浏览器 `EventSource`，只读 Token 以 `?token=` 查询参数附加在 `/api/v1/stream/live`（与 API 契约一致）；请通过 HTTPS 部署 Web 站点，并为 Web 单独签发可随时吊销的 Read Token。Web 界面与 iOS / Windows 共用同一套数据与主题（默认深色黑曜质感，可切换浅色）。

在应用 **Settings & Devices** 页填入云端 URL 与 **Read Token**（使用 `flutter_secure_storage` 保存）。模拟器中访问宿主机服务可用 `http://127.0.0.1:8787`（iOS 模拟器与宿主机共享网络）；Android 模拟器或真机请使用局域网/公网 HTTPS 地址。更多说明见 [`apps/ios_flutter/README.md`](apps/ios_flutter/README.md) 与 [`apps/ios_flutter/ios/WIDGET_SETUP.md`](apps/ios_flutter/ios/WIDGET_SETUP.md)。

> **Flutter 应用只是只读看板，本身不扫描本机 Harness 日志。** `flutter run` 只是启动界面，必须连接一个 Server（本地或云端）才能看到数据；本地电脑的 Token 采集由 Collector 完成。**不买云服务器也能本地预览**：按上面步骤 2–4 在本机启动 Server 与 Collector，再用 `flutter run -d chrome` / `-d windows`，在 Settings 填 `http://127.0.0.1:8787` 与本地签发的 Read Token 即可看到本机实时用量。手机在外网查看时才需要部署云端（见下方「阿里云 + 宝塔面板部署」）。

## 零部署本机模式（token-pulse local）

同一套 Collector 与 Server 内核，增加一种「本机模式」运行形态：**一条命令同时启动本机 Server、SQLite 与 Collector 扫描循环**，无需云服务器、无需手写 `init`、无需手动创建 Token，打开看板即可看到本机真实用量。已部署的云端包与纯云端用法完全不受影响。

```bash
# 仓库根目录；在此之前已执行 pnpm install 与 pnpm build
node packages/collector/dist/cli.js local          # 或 pnpm local
# 常用参数：
#   --port 8799          指定本机端口（默认 8787，0 为自动分配）
#   --interval 30        采集间隔秒数（默认 30）
#   --web-dir <dir>      指定 Flutter Web 构建产物目录
#   --no-open            不自动打开浏览器
#   --no-web             只提供 API，不托管 Web 看板
#   --once --json        只扫描并同步一轮后退出（脚本/排障用）
#   --cloud-url <url> --cloud-token <tp_dev_...>
#                        启用混合同步：本机仍是主库，事件/心跳/目录变更异步镜像到云端
#   --no-cloud-sync      本次启动强制纯本机，不向任何远端发送数据
```

启动后：

- **只监听 `127.0.0.1`**，不对外网开放；数据、Token、SQLite 全部放在 `~/.token-pulse/local/`（可用 `TOKEN_PULSE_HOME` 或 `--config <目录>` 隔离到其它目录，与云端模式的 `~/.token-pulse/` 互不影响）。
- 首次启动**自动生成并保存**设备标识与本机只读/设备 Token 到 `local.json`（文件权限 0600；终端只显示脱敏 Token），重启复用已有身份与 Token，无需 `init` 与 `create-token.sh`。
- 自动托管 Flutter Web 看板的构建产物（默认探测 `apps/ios_flutter/build/web`；在 `apps/ios_flutter` 执行 `flutter build web --release` 生成），打开 `http://127.0.0.1:8787` 即为看板，SPA 深链（如 `/settings`）会回退到 `index.html`；找不到构建产物时只提供 API 并给出提示，可用 `--web-dir` 指定。
- 启动后默认调用系统浏览器打开看板；`Ctrl+C` 优雅关闭本机服务与扫描循环。
- **本机配对接口** `GET /api/v1/local/pair`：仅当请求来源地址是环回地址且 `Origin` 缺失或为本地页面（`http(s)://localhost|127.0.0.1|::1`）时才返回本机地址与只读 Token，其它来源一律 `403`；响应 `Cache-Control: no-store`。该接口只在本机模式下存在。
- 扫描顺序、增量游标、去重、脱敏、厂商本地推断与定价口径与云端模式完全一致；仍然**不调用任何厂商接口**，不采集订阅额度或余额。

### 混合同步（本机为主库，云端可选）

默认不配置同步目标时就是纯本机模式，终端启动行显示 `cloud sync: off`，事件不会离开这台电脑。满足以下任一条件时自动进入混合同步（终端显示 `hybrid mode`）：

- **显式指定**：`--cloud-url <云端地址> --cloud-token <设备 Token>`（两者必须同时给；设备 Token 用云端 `init` / `create-token.sh` 或管理接口创建），目标会写入 `local.json` 供下次复用。
- **环境变量**：`TOKEN_PULSE_CLOUD_SYNC_URL` 与 `TOKEN_PULSE_CLOUD_SYNC_TOKEN`（可选 `TOKEN_PULSE_CLOUD_SYNC_DEVICE_ID`、`TOKEN_PULSE_CLOUD_SYNC_DEVICE_NAME`）。
- **已保存目标**：`local.json` 中记录过 `cloud_sync`。
- **已有云端配置**：基础数据目录存在云端模式生成的 `config.json`（默认 `~/.token-pulse/config.json`），自动复用其中的 `server_url`、`device_token`、`device_id`、`device_name`（与 `TOKEN_PULSE_HOME` / `--config` 隔离目录配合即可指向另一份配置）。

探测优先级为：命令行参数 > 环境变量 > `local.json` 已保存目标 > 云端 `config.json` > 无。`--no-cloud-sync` 只在本次启动关闭同步（不修改 `local.json`，下次不带该参数时仍会按上述规则探测）。

- **本机数据库始终是主存储**：采集先写入本机 `server.sqlite`，看板只读本机 Server；云端不可达、断网或返回 5xx 时，本机采集与看板不受影响。
- **幂等补传与离线重试**：本机 `local_cloud_sync` 状态表记录每个 `event_id` 的同步状态，按 `event_id` 幂等 POST 到云端 `/api/v1/ingest/batch`；网络失败保留为待传并在下一轮重试（复用 keep-alive 连接被重置时自动重试一次），已同步事件不会重复上传。`--once --json` 的 `cloud_sync` 字段会给出本轮 `inserted / deduplicated / rejected / pending / retries` 等计数。
- **心跳与 Catalog 回写**：同步器同时向云端上报设备心跳，并比较本机与云端 `config/catalog` 版本；云端版本更高时回写本机 `catalog_config`，下一轮采集与计价直接生效。
- **无需改动云端**：仍然使用原有 Server 与设备 Token，不新增云端表结构，也不调用任何 AI 厂商接口。

### Flutter 看板的本机 / 云端配置档

Settings 页「数据来源」可在 **本机模式 / 云端模式** 间切换，两套配置同时保存、互不覆盖：

- **本机模式**：电脑上已运行 `token-pulse local` 时，点击「自动发现本机服务」即可自动获取地址与只读 Token 并校验，不需要手动填 URL 和 Token（Web 页面走同源 `/api/v1/local/pair`，Windows 桌面端访问 `http://127.0.0.1:8787/api/v1/local/pair`）。
- **云端模式**：与原行为一致，填写云端地址与 Read Token。
- **一键拉起本机服务（桌面端与 Web 开发模式）**：`flutter run -d windows` 或打包后的桌面应用启动时，会自动识别并绑定启动依赖（Node.js 按 `TOKEN_PULSE_NODE` → PATH → 常见安装目录自动查找），探测并拉起本机后端进程（优先使用仓库中的 `packages/collector/dist/cli.js local --no-open --port 8787`，也可通过环境变量 `TOKEN_PULSE_LOCAL_CLI` 指定 CLI 路径，或把 `cli.js` 放在可执行文件旁 `local-backend/`、把 `token-pulse` 放在 PATH）；`token-pulse local` 在独立 worker 线程里扫描日志，不阻塞本机服务 HTTP 响应；设置页「本机模式」下的「一键拉起本机服务」按钮点击即可自动拉起/复用后端、发现配对并完成校验。应用退出时通过 `--parent-pid` 让后端感知父进程结束并自行退出（实测约 0.8 秒），之后每 10 秒守护一次，后端意外退出会自动重启；已在运行的后端则直接复用、退出时不误杀。本机后端已就绪时不会重复启动。
- **Web 开发模式（`http://localhost:5273`）的一键拉起**：浏览器不能直接启动进程，因此新增本机启动助手 `scripts/local-launcher.mjs`（`pnpm run local:helper`，监听 `127.0.0.1:8790`，仅接受 loopback Origin）。VS Code 的 Chrome/Edge 运行配置会在启动前自动执行该任务（`.vscode/tasks.json` 的 `TokenPulse: 启动本机启动助手`），也可以手动运行；页面上的「一键拉起本机服务」会调用助手的 `POST /launch`，由助手按需 `pnpm install` / `pnpm build`、拉起本机后端并等待就绪。`pnpm run dev:web` 等价于「先确保助手运行，再执行 `flutter run -d chrome --web-port 5273`」。本机后端 `local` 的 CORS 默认放行 `http://localhost:*` 与 `http://127.0.0.1:*`，开发端口无需额外配置 `CORS_ORIGIN`。
- **云端采集器自动守护**：启动助手在 `--ensure` 与 `POST /launch` 时还会检查 `~/.token-pulse/config.json`：若已配置云端地址与设备 Token 且本机 `daemon` 未运行（例如开机后没自启、或手动停止过），会自动执行 `daemon start`；若 `local` 已配置混合同步到同一云端则跳过，避免重复采集。`GET http://127.0.0.1:8790/health` 的 `cloud_daemon` 字段会返回 `running / started / skipped / error`。这就是云端配置下「今天用量显示为 0」的根因修复：看板只读，采集守护进程必须在运行。

> **边界**：纯本机模式下数据仅在当前电脑可看；iPhone 无法直接读取电脑日志。需要手机远程查看时，把本机数据同步到已部署的云端（上面的混合同步，Flutter 设置里切到云端配置档即可查看），或把 `token-pulse local` 的后端通过局域网反向代理暴露给手机（默认只监听 `127.0.0.1`）。

## 云端联动部署：Server ↔ Collector ↔ 看板 全链路

> 目标：在一台云服务器上部署自托管 Server，让多台电脑上的 Collector 自动上报用量，iPhone / Windows / Web 看板随时查看。下面按「云端 Server → HTTPS/SSE → Collector → 看板 → 验收 → 升级 → 排障」的顺序给出完整联动步骤。本机零部署与混合同步见上文「零部署本机模式」；宝塔面板逐步细节见 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)，日常启动与令牌保存位置见 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

### 1. 链路总览与角色分工

```text
每台电脑                                     云服务器                              看板
┌───────────────────────────┐   HTTPS    ┌──────────────────────────────┐  HTTPS   ┌────────────────────────┐
│ AI 编程 Harness 本地日志    │  上报      │ 安全组：仅放行 80 / 443       │  查询/SSE │ iOS App / Windows 桌面  │
│   ↓ 只读扫描（不调厂商 API）│ ─────────▶ │ 宝塔 Nginx：HTTPS + SSE 反代  │ ◀──────── │ 浏览器 Web 看板         │
│ Collector daemon（30s 一轮）│            │   ↓ proxy_pass 127.0.0.1:8787 │          │ 设置 → 数据来源 → 云端  │
│ ~/.token-pulse/            │            │ Docker: token-pulse-server    │          │ 填云端地址 + Read Token │
│  config.json + outbox      │            │ SQLite 卷 token-pulse-data    │          │ 只读展示，不扫描日志     │
└───────────────────────────┘            └──────────────────────────────┘          └────────────────────────┘
```

| 角色 | 运行位置 | 凭据 | 职责 |
| --- | --- | --- | --- |
| **Server**（`token-pulse-server` 容器） | 云服务器，容器内 8787 仅映射到宿主机 `127.0.0.1` | `.env` 中的 `TOKEN_PULSE_ADMIN_KEY`（由 `deploy.sh` 自动生成，不出服务器） | 接收心跳与用量批次、权威重算成本、提供查询 API 与 SSE 实时流 |
| **Collector** | 每台产生 AI 用量的电脑 | 每台一个 **device Token**（`tp_dev_…`） | 只读扫描本地 Harness 日志/SQLite/Hook，增量上报；断网写入 outbox 后补传 |
| **看板**（iOS App / Windows 桌面 / Web） | 手机、电脑或浏览器 | 每客户端一个 **read Token**（`tp_rd_…`） | 只读查询汇总、设备、模型×厂商矩阵、热力图，并订阅 SSE |

三者的配置互相独立：Server 只认数据库里签发过的 Token 哈希；Collector 的配置在每台电脑的 `~/.token-pulse/config.json`；看板的地址与 Read Token 存在各自客户端的安全存储里。

### 2. 准备清单

1. **云服务器**：安装宝塔面板，并在软件商店安装 **Docker 管理器** 与 **Compose 插件**，确认 `docker compose version` 可用（首次构建会拉取 `node:22-bookworm-slim` 并编译 `better-sqlite3` 原生模块，约 3–10 分钟）。
2. **域名与 HTTPS**：准备一个域名（示例 `pulse.example.com`）并添加 A 记录指向服务器公网 IP；iOS 的 ATS 与浏览器 SSE 都要求 HTTPS。
3. **安全组 / 防火墙**：只放行 `80`、`443`；**不要**放行 `8787`（容器端口默认只绑定 `127.0.0.1`，由 Nginx 本机反代访问）。
4. **部署包**：本地执行 `python scripts/build_baota_bundle.py` 生成 `dist/tokenpulse-server-baota-v0.3.0.zip`（与 `dist/tokenpulse-server-baota.zip` 内容一致），或从 GitHub Release 下载 `tokenpulse-server-baota-v0.3.0.zip`。压缩包解压后是 `token-pulse-server/` 目录。
5. **各台电脑**：安装 Node.js 22 与 pnpm，在仓库根目录执行过 `pnpm install` 与 `pnpm build`（至少 `pnpm --filter @token-pulse/collector build`）。
6. **看板端**：安装 iOS 无签名 IPA（自行重签）或 Windows 桌面版；Web 端可用 `flutter run -d chrome --web-port 5273` 调试，或 `flutter build web --release` 托管。

### 3. 第一步：在宝塔面板部署云端 Server

把 `tokenpulse-server-baota-v0.3.0.zip` 上传到 `/www/wwwroot/` 并解压（宝塔「文件」里直接上传解压，或 SSH）：

```bash
cd /www/wwwroot
unzip tokenpulse-server-baota-v0.3.0.zip      # 得到 /www/wwwroot/token-pulse-server/
cd token-pulse-server
ls                                            # deploy.sh / create-token.sh / docker-compose.yml / .env.example / repair-history.sh / nginx-baota-snippet.conf ...
bash deploy.sh                                # 首次会生成 .env、构建镜像并启动容器
```

`deploy.sh` 做了这些事：

- 检查 `docker compose`（或旧版 `docker-compose`）是否可用；
- 若目录下没有 `.env`，用 `openssl rand -hex 32` 生成 64 位十六进制 `TOKEN_PULSE_ADMIN_KEY` 写入 `.env` 并 `chmod 600`（**不会打印到终端**）；已存在 `.env` 时原样保留，所以升级不会更换 Admin Key；
- 执行 `docker compose up -d --build`（容器名 `token-pulse-server`，`restart: unless-stopped`，数据在命名卷 `token-pulse-data` 的 `/data/tokenpulse.sqlite`）；
- 在容器内轮询 `http://127.0.0.1:8787/health` 最多 60 次 × 2 秒（120 秒），失败时打印最近 80 行日志。

`.env` 主要变量（模板见 `.env.example`）：

| 变量 | 默认 / 示例 | 说明 |
| --- | --- | --- |
| `TOKEN_PULSE_ADMIN_KEY` | `deploy.sh` 自动生成 64 位 hex | 管理密钥，只在服务器上使用，用于签发/查看/吊销 Token 与修改 Catalog |
| `TOKEN_PULSE_BIND` | `127.0.0.1` | 宿主机监听地址；保持 `127.0.0.1`，公网只经 Nginx 进入 |
| `TOKEN_PULSE_PORT` | `8787` | 宿主机端口；修改后要同步修改 Nginx 两处 `proxy_pass` |
| `CORS_ORIGIN` | 空（原生 App 不需要） | 仅浏览器跨域访问时需要：逗号分隔的来源，如 `https://dashboard.example.com`、`http://localhost:5273`；支持 `http://localhost:*` 端口通配与 `*`。**只填浏览器页面的来源，不带路径与末尾斜杠**，不是 API 自身域名 |
| `INGEST_RENORMALIZE` | `on` | 入库时按服务端归一化规则重算模型名/厂商归因 |
| `APT_MIRROR` / `NPM_REGISTRY` | 默认 `mirrors.aliyun.com` / `https://registry.npmmirror.com` | 国内构建加速；npm 镜像缺包时可改为 `https://registry.npmjs.org` |

验证容器与健康检查：

```bash
cd /www/wwwroot/token-pulse-server
docker compose ps
curl -s http://127.0.0.1:8787/health
# 期望：{"ok":true,"name":"token-pulse","version":"0.3.0","time":"..."}
docker compose logs --tail=80 token-pulse-server
```

### 4. 第二步：签发 device / read 两类 Token

容器运行后，在 `/www/wwwroot/token-pulse-server/` 目录执行（Admin Key 由脚本在容器内部读取，不出现在命令行与 shell 历史里）：

```bash
# 每台电脑一个 device Token（第三个参数是设备初始显示名）
bash create-token.sh device "Workstation-Win" "Workstation-Win"
# 每个看板客户端 / Web 建议单独签发 read Token，便于分别吊销
bash create-token.sh read "iOS 看板"
bash create-token.sh read "Web 看板"
```

脚本输出 JSON，其中 `token` 明文**只显示一次**（服务端只保存 SHA-256 哈希），请立即复制到对应客户端或密码管理器。两种 Token 的区别：

- **device Token（`tp_dev_…`）**：给 Collector 的 `init --device-token`。Collector 首次心跳/上报时通过 `X-Device-Id` 绑定到该 Token 派生的 `device_id`，**绑定后不能换到另一台设备**（其他 `X-Device-Id` 会得到 403）。每台电脑各签发一个，显示名（`device_name`）之后可在看板/接口中识别。
- **read Token（`tp_rd_…`）**：给 App / Web 的「Read Token」输入框。只能只读查询与订阅 SSE，不能上报、不能管理 Token。把 device Token 当 read Token 填会得到 403。
- Token 不会自动过期；只在手动吊销或删除时失效。轮换步骤：先签发新 Token → 在客户端填入并保存校验 → 再吊销旧 Token（历史事件不受影响）。

查看已有 Token（不显示明文）与吊销：

```bash
# 列表
docker compose exec -T token-pulse-server node --input-type=module -e 'const r = await fetch("http://127.0.0.1:8787/api/v1/admin/tokens", { headers: { "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY } }); console.log(JSON.stringify(await r.json(), null, 2));'
# 吊销：DELETE /api/v1/admin/tokens/<token-id>，请求头 X-Admin-Key
```

### 5. 第三步：域名、HTTPS 反代与 SSE（宝塔建站）

1. 宝塔「网站 → 添加站点」：域名填 `pulse.example.com`，PHP 版本选「纯静态」，不创建数据库。
2. 站点设置 → **SSL**：申请 Let's Encrypt 证书，开启「强制 HTTPS」。
3. 站点设置 → **配置文件**：把部署包里的 `nginx-baota-snippet.conf` 两段 `location` 粘贴进该站点的 `server { ... }` 中（一个专用于 SSE 的 `/api/v1/stream/live`，一个通用 `location /` 反代到 `http://127.0.0.1:8787`）。**不要**再在宝塔「反向代理」界面重复添加 `location /`，否则 Nginx 报重复 location。
   - SSE 段的关键项：`proxy_http_version 1.1`、`Connection ""`、`proxy_buffering off`、`proxy_request_buffering off`、`proxy_cache off`、`gzip off`、`chunked_transfer_encoding on`、`proxy_read_timeout 3600s`、`proxy_send_timeout 3600s`、`access_log off`（避免只读 Token 的 `?token=` 查询串写入访问日志）；
   - 通用段包含 `Host`、`X-Real-IP`、`X-Forwarded-For`、`X-Forwarded-Proto`、`client_max_body_size 8m`、`proxy_read_timeout 120s`；
   - 若改了 `TOKEN_PULSE_PORT`，两处 `proxy_pass` 的端口都要同步改，然后 `nginx -t && nginx -s reload`。
4. 验证 HTTPS 与 SSE（把 `<READ_TOKEN>` 换成第 4 步的 `tp_rd_…`）：

```bash
curl -s https://pulse.example.com/health
curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"
# 期望先输出 retry: 5000 与 event: hello，然后连接保持不断开（Ctrl+C 退出）
```

5. **CORS（仅浏览器 Web 看板跨域时需要）**：原生 iOS / Windows 不走浏览器 CORS。浏览器里打开 Web 看板的来源与 API 域名不同时，在 `.env` 增加 `CORS_ORIGIN=https://dashboard.example.com,http://localhost:5273`（或 `http://localhost:*` 方便本地固定 5273 调试），保存后 `docker compose up -d`（无需 `--build`）或重新 `bash deploy.sh` 生效。CORS 填的是**浏览器页面地址的来源**，例如 Web 页面在 `https://dashboard.example.com`、API 在 `https://pulse.example.com`，就填 `https://dashboard.example.com`；填错时浏览器控制台会报 CORS，而 `curl` 却能正常返回。

### 6. 第四步：让每台电脑的 Collector 上报

在每台需要采集的电脑上（Windows / macOS / Linux 通用；下文的 `token-pulse` 也可以写成 `node packages/collector/dist/cli.js`，在仓库根目录执行）：

```bash
# 1) 构建（仓库根目录，只需一次；升级后重新执行）
pnpm install
pnpm build

# 2) 绑定云端：填自己的域名 + 该电脑专属 device Token + 设备显示名
token-pulse init \
  --server-url https://pulse.example.com \
  --device-token tp_dev_xxxxxxxxxxxxxxxx \
  --device-name Workstation-Win

# 3) 自检：配置、连通性、已启用适配器
token-pulse doctor

# 4) 先干跑预览，确认能扫到事件但不写入/不上传
token-pulse scan --once --dry-run --json

# 5) 正式扫描一轮并上传
token-pulse scan --once

# 6) 启动后台守护：默认每 30 秒增量扫描并上传，断网写入本地 outbox 自动补传
token-pulse daemon start
token-pulse status
```

`init` 写入 `~/.token-pulse/config.json`（Windows 为 `%USERPROFILE%\.token-pulse\config.json`，权限 0600），包含 `server_url`、`device_token`、`device_id`、`device_name` 与每设备独立 salt；守护日志在 `~/.token-pulse/daemon.log`，增量状态库在 `~/.token-pulse/collector-state.sqlite`。可用 `--config <目录>` 或环境变量 `TOKEN_PULSE_HOME` 把整套目录隔离到别处（不影响看板的 `local` 模式目录 `~/.token-pulse/local/`）。

云端侧验证这台设备已经联上（用 read Token）：

```bash
curl -s -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices
# 返回 JSON 的 devices 数组中应出现该设备：online: true、last_heartbeat_at / last_sync_at 为最近时间、event_count_30d > 0、collector_version 与 platform 已填充
```

`online: true` 的含义是最近 120 秒内收到过该设备的心跳或上报。若 Collector 刚启动，等 30 秒或执行 `token-pulse scan --once` 后再看。**Collector 的 daemon 默认不会随系统自启**，长期无人值守请按下文「Collector 开机自启」配置 Windows 任务计划程序 / macOS launchd / Linux systemd（统一交给系统运行前台 `token-pulse daemon run`）。

### 7. 第五步：看板接入云端

#### 7.1 iOS App / Windows 桌面 / Web 看板通用步骤

1. 打开 App，进入 **设置**（标题「设置与设备」）；
2. 在「数据来源」选择 **云端模式**；
3. 在「云端连接」卡片填写：
   - **云端服务地址**：`https://pulse.example.com`（只填到域名，不要带页面路径、末尾斜杠或 `/api/v1`；客户端会自动补全 `/api/v1`）；
   - **Read Token**：粘贴 `tp_rd_…` 本体，不要带 `Bearer ` 前缀、引号或空格；
4. 点击保存并校验。成功时提示「连接校验成功，配置已保存」，卡片状态变为「连接正常 · 已校验云端服务与 Read Token」；
5. 回到概览页，前台运行时通过 SSE 实时刷新；App 进入后台或网络断开后，下拉刷新与定时拉取会补齐数据。

令牌保存位置（每个客户端各存一份）：

| 客户端 | 保存位置 | 说明 |
| --- | --- | --- |
| Windows 桌面 | 系统安全存储（DPAPI，本机凭据文件） | 同一台电脑同一用户可复用 |
| iOS | Keychain（`first_unlock_this_device`） | 重装/换设备需重新填写 |
| 浏览器本地 Web | 按页面来源的 WebCrypto 本地存储 | 固定 `http://localhost:5273` 才可复用；换端口/主机/清站点数据/`flutter clean` 删除 `.dart_tool` 后需重填 |
| 浏览器访问已部署 Web 域名 | 按该 HTTPS 域名的本地存储 | 用持久化浏览器 profile 即可长期保留 |

看板本地缓存快照只保存查询结果（按端点与查询条件做键），不包含 Read Token 或服务地址。

#### 7.2 把 Web 看板托管到云端（可选）

Web 端有两种用法：

- **本地开发**：`cd apps/ios_flutter && flutter run -d chrome --web-port 5273 "--web-browser-flag=--user-data-dir=$env:USERPROFILE/.token-pulse/chrome-dev-profile"`，页面来源固定为 `http://localhost:5273`（注意是 `localhost` 而非 `127.0.0.1`，两者是不同来源，已保存的 Token 不互通）。云端 Server 的 `.env` 中 `CORS_ORIGIN` 需包含 `http://localhost:5273` 或 `http://localhost:*`。
- **生产部署**：在 `apps/ios_flutter` 执行 `flutter build web --release`，把生成的 `build/web/` 上传到任意 HTTPS 静态站点（如 `dashboard.example.com`）。若站点与 API 不同域名，把该站点的来源加入云端 `.env` 的 `CORS_ORIGIN` 并 `docker compose up -d`；然后打开该站点，在「设置 → 数据来源 → 云端模式」中填 API 域名与 Read Token 即可。

#### 7.3 混合同步（可选：本机为主库，同时镜像到云端）

若想在这台电脑上用 `token-pulse local` 看本机实时数据，又希望手机在外网也能看到：在电脑上执行 `token-pulse local --cloud-url https://pulse.example.com --cloud-token <该电脑的 device Token>`（或设置 `TOKEN_PULSE_CLOUD_SYNC_URL` / `TOKEN_PULSE_CLOUD_SYNC_TOKEN`），或直接复用已有 `~/.token-pulse/config.json`。本机数据库始终是主存储，云端不可达不影响本机看板；同步器按 `event_id` 幂等补传、上报心跳并回写云端更高版本的 Catalog。详见上文「混合同步（本机为主库，云端可选）」。

### 8. 全链路验收清单

按顺序逐项确认，任何一步失败都可以用下一节的定位表处理：

| # | 检查 | 命令 / 位置 | 通过标准 |
| --- | --- | --- | --- |
| 1 | 容器与健康检查 | 服务器 `docker compose ps`、`curl -s http://127.0.0.1:8787/health` | 容器 Up，返回 `{"ok":true,"version":"0.3.0",...}` |
| 2 | HTTPS 与反代 | 任意机器 `curl -s https://pulse.example.com/health` | 返回同上 JSON（不是 502/504） |
| 3 | Read Token 有效 | `curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices` | `200`（401 = Token 错/被吊销；403 = 误用了 device Token） |
| 4 | SSE 不断流 | `curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"` | 立即输出 `retry: 5000` 与 `event: hello` 并保持连接 |
| 5 | Collector 配置正常 | 电脑 `token-pulse doctor`、`token-pulse status` | 云端地址可达、无 `last_error`、daemon 运行中 |
| 6 | 设备已联上云端 | `curl -s -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices` | 设备出现在列表，`online: true`、`last_sync_at` 为最近时间、`event_count_30d > 0` |
| 7 | 看板连接正常 | App「设置 → 云端连接」 | 显示「连接正常 · 已校验云端服务与 Read Token」 |
| 8 | 数据可见与实时 | 看板概览页 / 热力图 / 设备页 | 出现该设备今日 Token 与费用；新产生用量在 30 秒内（一轮 daemon 扫描）出现在看板 |

### 9. 升级、备份与恢复（联动视角）

**升级顺序：先 Server，再 Collector，最后看板 App/Web。** 服务端向后兼容旧客户端；若版本说明要求「服务端 + App 同时更新」（例如时区口径修复），请两端一起升级。

1. **云端 Server**：上传新 zip 解压覆盖 `/www/wwwroot/token-pulse-server/`（**不要删除 `.env`**，`deploy.sh` 会保留已有 Admin Key 与配置）→ `cd /www/wwwroot/token-pulse-server && bash deploy.sh`。命名卷 `token-pulse-data` 中的数据不受影响，已签发的 device/read Token 继续有效，看板与 Collector 无需重填。
2. **每台电脑的 Collector**：拉取新代码后重新 `pnpm install && pnpm build`，再 `token-pulse daemon stop` → `token-pulse daemon start`（或 `rescan`，见下）。
3. **看板**：iOS 重装新 IPA（保持同一 Bundle ID 与签名即可保留 Keychain 中的 Token）；Windows 替换新版；Web 重新 `flutter build web --release` 并覆盖静态站点。
4. **仅当版本说明涉及归因/解析口径或官方定价目录升级**，才需要在服务器执行 `bash repair-history.sh` 删除历史用量事件（保留设备、Token、审计日志与目录，除非加 `--keep-catalog`），再在每台电脑执行 `token-pulse rescan --json` 全量重扫上传。`repair-history.sh` 必须先上传新包并 `deploy.sh` 之后再执行；可按 `--device <device_id>` 只重刷某台设备。详见下文「历史数据重刷」。
5. **备份与恢复**（在服务器 `/www/wwwroot/token-pulse-server`，备份 `tokenpulse.sqlite` 及其 `-wal` / `-shm`）：

```bash
# 备份到 ./backups/
docker compose stop token-pulse-server
mkdir -p backups
docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "cp /data/tokenpulse.sqlite* /backup/"
docker compose start token-pulse-server

# 恢复（会覆盖当前数据库）
docker compose stop token-pulse-server
docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "rm -f /data/tokenpulse.sqlite* && cp /backup/tokenpulse.sqlite* /data/ && chown 1000:1000 /data/tokenpulse.sqlite*"
docker compose start token-pulse-server
```

6. **修改配置**：编辑 `.env` 后执行 `docker compose up -d`（无需 `--build`）。修改 `TOKEN_PULSE_ADMIN_KEY` 不会影响已签发的 device/read Token；修改 `TOKEN_PULSE_PORT` 必须同步修改 Nginx 两处 `proxy_pass`；修改 `CORS_ORIGIN` 后执行 `docker compose up -d` 让容器按新环境变量重建。

### 10. 联动故障定位表

| 现象 | 最可能原因 | 处理 |
| --- | --- | --- |
| 浏览器访问域名返回 502 / 504 | 容器未启动、端口不一致或 `proxy_pass` 写错 | 服务器 `docker compose ps`、`docker compose logs --tail=100 token-pulse-server`、`curl http://127.0.0.1:8787/health`；改过端口则同步 Nginx 两处 `proxy_pass` 后 `nginx -t && nginx -s reload` |
| 看板 SSE 不实时刷新，或 `curl -N` 几秒后断开 | Nginx 未粘贴 SSE 专用 `location`，或缓冲未关闭 | 按第 5 步粘贴 `nginx-baota-snippet.conf` 的 `stream/live` 段并 reload；确认 `proxy_buffering off` 等项；检查浏览器 EventSource URL 是否带 `?token=<READ_TOKEN>` |
| 浏览器控制台报 CORS，但 `curl` 正常 | `.env` 的 `CORS_ORIGIN` 未包含浏览器页面来源 | 在 `.env` 中填页面来源（不带路径/末尾斜杠），`docker compose up -d`；本地开发固定 `http://localhost:5273` 或填 `http://localhost:*` |
| 看板提示 Read Token 无效或连接失败（401/403） | Token 粘贴错（带 `Bearer`、引号、空格）、用了 device Token、Token 被吊销，或填了 `http://` 明文 | 只粘贴 `tp_rd_…` 本体；用验收清单第 3 步 curl 确认 200；iOS 必须用 HTTPS 域名 |
| 看板「连接正常」但没有任何数据 | Collector 未运行/未绑定/扫描不到事件，或 30 秒窗口内还没有上报 | 电脑上 `token-pulse status` 看 daemon 与 `last_error`；`token-pulse scan --once --dry-run --json` 看适配器是否扫到事件；`/api/v1/devices` 看 `online: true` 与 `event_count_30d`；刚启动等一轮（≤30 秒）或下拉刷新 |
| 设备一直显示离线 | daemon 未启动、电脑重启后未自启、配置被清 | `token-pulse daemon start`；按「Collector 开机自启」注册系统任务；检查 `~/.token-pulse/daemon.log` |
| `rescan` 报 `EBUSY` 或数据库被占用 | `collector-state.sqlite` 仍被 daemon 或其他进程打开 | `token-pulse daemon stop`，等 2–3 秒后重试；关闭其它占用该文件的进程 |
| 更新后仍是旧行为/旧界面 | 镜像未重建、App 未更新、浏览器缓存 | `docker compose ps` 确认新容器；看板强刷或重启；按版本说明确认是否两端都要升级 |
| 构建卡在 `apt-get` 或 npm 拉包失败 | 国内镜像慢或镜像缺包 | 默认已配置阿里云 APT 与 npmmirror；可在 `.env` 显式设置 `APT_MIRROR` / `NPM_REGISTRY`（缺包时用 `https://registry.npmjs.org`），用 `docker compose build --progress=plain` 查看细节；Docker Hub 拉基础镜像慢请配置 Docker 镜像加速 |
| 令牌疑似泄漏 | device/read Token 被他人获取 | 按第 4 步签发新 Token → 在对应客户端替换并保存校验 → 吊销旧 Token 的 `token-id`；历史事件不受影响 |

更多宝塔问题（Q1–Q10）见 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)，日常排障（7.1–7.8）与令牌保存位置见 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

### 11. 安全边界提醒

- 安全组只开 `80/443`，不要把 `8787` 暴露到公网；`.env` 权限保持 `600`，Admin Key 不出现在聊天记录、命令行参数或仓库里。
- 生产环境全程 HTTPS：iOS ATS 会拦截明文 HTTP；SSE 的只读 Token 以 `?token=` 出现在 URL 中，Nginx 已对 `stream/live` 关闭 `access_log`，请保持该项并定期轮换为 Web 单独签发的 Read Token。
- 每台电脑一个 device Token、每个看板/Web 一个 read Token；Token 明文只在签发时显示一次，服务端只存哈希。
- Collector 只访问你配置的自有云端，不调用任何 AI 厂商接口；采集内容不含 API Key、Prompt、回复或代码片段。

## 云端部署（Docker Compose）

**阿里云 + 宝塔面板用户**可以直接下载/构建一键部署包，按 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md) 上传 zip 后执行 `bash deploy.sh`；下文是通用的手动 `docker compose` 步骤与完整说明。

```bash
# 生成可直接上传宝塔 /www/wwwroot/ 解压的部署包：dist/tokenpulse-server-baota.zip
python scripts/build_baota_bundle.py
# 若 `python` 不可用，可换成 `python3` 或任意 Python 3 解释器
```

```bash
cp .env.example .env
# 编辑 .env：必须设置 TOKEN_PULSE_ADMIN_KEY（建议 32 字节随机 hex）
#   生成：node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
docker compose up -d --build
docker compose ps
curl http://127.0.0.1:8787/health
```

- 默认只监听宿主机 `127.0.0.1:8787`（`TOKEN_PULSE_BIND` / `TOKEN_PULSE_PORT` 可调），请通过 Nginx/Caddy 反代并启用 HTTPS 对外暴露。
- 数据持久化在命名卷 `token-pulse-data` 的 `/data/tokenpulse.sqlite`（SQLite WAL 模式）。迁移脚本在容器启动时自动执行。
- 服务端启动后先创建 Token 再接入 Collector：

```bash
# 设备 Token（写入，给 Collector；device_name 仅作初始设备名提示，不预绑定 device_id）
curl -sS -X POST http://127.0.0.1:8787/api/v1/admin/tokens \
  -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY" -H "Content-Type: application/json" \
  -d '{"kind":"device","device_name":"Workstation-Win","label":"collector"}'

# 只读 Token（给 Flutter iOS App）
curl -sS -X POST http://127.0.0.1:8787/api/v1/admin/tokens \
  -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY" -H "Content-Type: application/json" \
  -d '{"kind":"read","label":"iPhone"}'

# 查看 / 吊销
curl -sS http://127.0.0.1:8787/api/v1/admin/tokens -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY"
curl -sS -X DELETE http://127.0.0.1:8787/api/v1/admin/tokens/<token-id> -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY"
```

Token 明文只在创建响应中出现一次（服务端仅保存 SHA-256 哈希）。`Authorization: Bearer <token>` 用于 REST；SSE 支持同一 Header 或 `?token=<read_token>`（仅 `/api/v1/stream/live`）。
> 设备归属：设备 Token 签发时 `token_info.device_id` 为 `null`；Collector 用本机 Salt 派生的 `device_id` 在首次心跳 / 上报时通过 `X-Device-Id` 自动绑定该 Token（绑定后不可更换，其他设备 ID 的请求返回 403）。`device_name` 优先级：心跳上报的 `device_name`（Collector 每次心跳都会带上）> 设备已有显示名 > 签发 Token 时的 `device_name` 提示。

### 数据备份

SQLite WAL 的 `-wal` / `-shm` 文件需与主库一起备份。最稳妥的方式是短暂停止写入后复制卷内容：

```bash
docker compose stop token-pulse-server
docker run --rm -v token-pulse-data:/data -v "$PWD:/backup" alpine sh -c "cp /data/tokenpulse.sqlite* /backup/"
docker compose start token-pulse-server
```

### 阿里云 + 宝塔面板部署（HTTPS 反代 + SSE）

推荐使用一键部署包（详见 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)）：把 `dist/tokenpulse-server-baota.zip` 上传到宝塔 `/www/wwwroot/` 并解压，进入 `token-pulse-server/` 执行 `bash deploy.sh`（自动生成 `.env` 与 Admin Key、构建并启动、等待健康检查），再用 `bash create-token.sh device|read ...` 签发 Token。脚本只负责启动后端；建站、HTTPS 与 SSE 反代配置按以下步骤完成：

1. **安全组/防火墙**：只放行 `80` 与 `443`；`8787` 只绑定 `127.0.0.1`，不要对公网开放。
2. **安装 Docker**：宝塔面板安装 Docker 管理器（含 Compose 插件）；或按官方文档安装 Docker Engine + Compose 插件。
3. **部署代码**：一键脚本方式见上；手动方式是把仓库放到例如 `/www/wwwroot/token-pulse`，创建 `.env` 并填写 `TOKEN_PULSE_ADMIN_KEY`，在该目录执行 `docker compose up -d --build`。
   - 中国大陆服务器构建时会默认使用 `APT_MIRROR=mirrors.aliyun.com` 与 `NPM_REGISTRY=https://registry.npmmirror.com` 加速 Debian 软件包和 npm 依赖（见 `docker-compose.yml` 构建参数与 `.env.example`）；需要官方源或别的镜像时在 `.env` 覆盖这两个变量即可。
4. **建站与反代**：宝塔新建站点 `pulse.example.com`（换成你的域名），申请 Let's Encrypt 证书并开启强制 HTTPS；在站点设置的「配置文件」中加入下面的反代配置（或使用「反向代理」功能后按此修改 SSE 段）；不要在同一个站点同时使用「反向代理 /」规则和这段配置，避免重复 `location /`：

```nginx
location /api/v1/stream/live {
    proxy_pass http://127.0.0.1:8787;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header Connection "";
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_cache off;
    gzip off;
    chunked_transfer_encoding on;
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;
    access_log off;  # 避免把 ?token=... 写进访问日志
}
location / {
    proxy_pass http://127.0.0.1:8787;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    client_max_body_size 8m;
    proxy_read_timeout 120s;
}
```

5. **验证**：

```bash
curl https://pulse.example.com/health
curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"   # 应看到 retry 与 event: hello
```

6. **接入实时数据**：`token-pulse init --server-url https://pulse.example.com --device-token <DEVICE_TOKEN> --device-name <DEVICE_NAME>` 后启动 daemon。Collector 每 30 秒增量扫描并批量 gzip 上报；iOS App 前台通过 SSE 实时刷新，下拉/定时刷新兜底。`CORS_ORIGIN` 仅在浏览器跨域访问时需要，iOS 原生客户端不需要。

## Collector 开机自启

先完成 `token-pulse init` 与 `pnpm --filter @token-pulse/collector build`，并确保 `token-pulse daemon stop` 已停止手动启动的守护进程；下列配置直接以**前台 `daemon run`** 方式交给系统托管（PID 文件与日志仍写入数据目录）。请把 `<user>`、`<repo>`、Node 路径替换为实际值。

### Windows（任务计划程序）

以管理员 PowerShell 执行（登录时自动启动）：

```powershell
$node = (Get-Command node).Source
$cli = "<repo>\packages\collector\dist\cli.js"
$cfg = "$env:USERPROFILE\.token-pulse\config.json"
$action = New-ScheduledTaskAction -Execute $node -Argument "`"$cli`" --config `"$cfg`" daemon run"
$trigger = New-ScheduledTaskTrigger -AtLogOn
$settings = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName "TokenPulse Collector" -Action $action -Trigger $trigger -Settings $settings -Description "TokenPulse local token collector daemon"
```

或图形界面：任务计划程序 → 创建任务 → 触发器「登录时」 → 操作「启动程序」：程序 `node.exe`，参数 `"<repo>\packages\collector\dist\cli.js" --config "C:\Users\<user>\.token-pulse\config.json" daemon run`，起始于 `<repo>`。

### macOS（launchd）

创建 `~/Library/LaunchAgents/com.tokenpulse.collector.plist`：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.tokenpulse.collector</string>
  <key>ProgramArguments</key>
  <array>
    <string>/opt/homebrew/bin/node</string>
    <string>/Users/<user>/<repo>/packages/collector/dist/cli.js</string>
    <string>--config</string>
    <string>/Users/<user>/.token-pulse/config.json</string>
    <string>daemon</string>
    <string>run</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/Users/<user>/.token-pulse/daemon.log</string>
  <key>StandardErrorPath</key><string>/Users/<user>/.token-pulse/daemon.log</string>
</dict>
</plist>
```

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.tokenpulse.collector.plist
launchctl print gui/$(id -u)/com.tokenpulse.collector | head
```

### Linux（systemd）

`/etc/systemd/system/token-pulse-collector.service`：

```ini
[Unit]
Description=TokenPulse Collector
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=<user>
Environment=HOME=/home/<user>
ExecStart=/usr/bin/node /home/<user>/<repo>/packages/collector/dist/cli.js --config /home/<user>/.token-pulse/config.json daemon run
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now token-pulse-collector
systemctl status token-pulse-collector
journalctl -u token-pulse-collector -f
```

## Flutter iOS 真机调试与 WidgetKit

- UI 设计：采用「精密脉冲仪表 × iOS 玻璃」方向，提供 5 种外观：跟随系统、Porcelain Frost（浅色）、Obsidian Glass（深色）、**Obsidian Neon（黑曜石质感黑 + 荧光粉，黑为主）** 与自定义调色盘。每个 Tab 页头、详情页头与设置页「外观与主题」卡片都有主题按钮，可实时预览、切换预设或在颜色选择器中调整主色/强调色/辅色/背景与深浅基底并保存；偏好持久化到本地 `tp_ui_theme`。包含自绘 `PulseTrace` 脉动趋势线、`GaugeRing` 仪表环、厂商占比丝带与分段控件等签名组件；动效尊重系统「减弱动态效果」，大数字统一等宽数字并支持动态字号。
- 本地预览：`apps/ios_flutter` 包含 `windows/` 桌面目标与 Web 目标；在 Windows 上可用 `flutter run -d windows`、`flutter run -d chrome` 或 VSCode 的具名启动配置验证界面与交互（Web 需配置服务端 CORS，见上）。正式目标仍为 iOS，详见 [`apps/ios_flutter/README.md`](apps/ios_flutter/README.md)。
- 真机调试：用 Xcode 打开 `apps/ios_flutter/ios/Runner.xcworkspace`，在 Runner target 的 Signing & Capabilities 选择自己的 Team 并修改唯一 Bundle ID（如 `com.example.tokenpulse`），连接 iPhone 后 `flutter run --release`。
- 桌面小组件：Flutter 层在每次刷新数据后通过 `home_widget` 写入 App Group 共享快照（今日总 Token、今日费用、Top 1 Harness、Top 1 Model）；`ios/TokenPulseWidget/` 提供 SwiftUI WidgetKit Small & Medium 模板。
- 主 App 与 Widget Extension 需使用**同一个 App Group ID**，在 Xcode 的 Signing & Capabilities 中为两个 target 添加 App Groups；详细步骤见 [`apps/ios_flutter/ios/WIDGET_SETUP.md`](apps/ios_flutter/ios/WIDGET_SETUP.md)。
- 云端为自签名/内网 HTTP（非 localhost）时，iOS ATS 默认会拦截明文 HTTP，请为生产环境配置 HTTPS；本地调试请参考应用 README 中的说明。

## GitHub Actions 免费打无签名 IPA

工作流：[`.github/workflows/ios-ipa.yml`](.github/workflows/ios-ipa.yml)

- 触发方式：推送到 `main` 且改动 `apps/ios_flutter/**`，或在 GitHub 仓库 **Actions → iOS unsigned IPA → Run workflow** 手动触发。
- 流程：安装与本地一致的 Flutter `3.44.8` → `flutter pub get` → `flutter analyze --no-fatal-infos` → `flutter test` → `flutter build ios --release --no-codesign` → 将 `Runner.app` 打成 `Payload/` 结构的 `TokenPulse-unsigned.ipa` → 作为 artifact `TokenPulse-unsigned-ipa` 上传（保留 30 天）。该工作流同时通过 `workflow_call` 被 `release.yml` 复用。
- 下载后在 Actions 运行页的 Artifacts 区域获取；这是**未签名** IPA，可用 AltStore / Sideloadly 以个人 Apple ID 重签安装（免费账号有效期 7 天，需重新签名），有 TrollStore 等环境的设备可直接安装；也可用你自己的开发者证书重签。
- 计费提示：公开仓库的 GitHub-hosted 标准 runner 免费；私有仓库使用 `macos-*` runner 按 10 倍分钟数计费（Free 账号每月 2000 分钟 ≈ 200 分钟 macOS 构建，足够本项目多次打包）。

## GitHub Releases 与版本发布

工作流：[`.github/workflows/release.yml`](.github/workflows/release.yml)，推送 `v*` 版本标签自动触发，也在 GitHub 仓库 **Releases** 页面展示。

- 触发方式：`git tag v0.3.0 && git push origin v0.3.0`（后续版本沿用 `vX.Y.Z` 标签）。
- 流程：`verify-node`（pnpm 安装、构建、类型检查、shared/server/collector 全部测试）→ `build-ipa`（复用 `ios-ipa.yml` 的 Flutter analyze/test/无签名 IPA 打包）→ `build-server-bundle`（Python 生成宝塔部署包并校验内容）→ `publish`（用内置 `gh` 发布 Release 并上传 `TokenPulse-unsigned-<tag>.ipa` 与 `tokenpulse-server-baota-<tag>.zip`）。
- Release 说明来自 `.github/release-notes/<tag>.md`；没有对应文件时自动生成占位说明。
- 当前发布：`v0.3.0`（标题 `TokenPulse v0.3.0`），包含用量卡片顶层蒙版与无框柔光琉璃光效（5 款可选 + 关闭）、干净回执版卡片 PNG 复制/下载、Web 端本机启动助手一键拉起与云端采集器自动守护、采集精度继续加固（WAL 指纹、事件时间戳时区、OpenCode `time_updated`、Codex `response_id` 去重等）；说明见 `.github/release-notes/v0.3.0.md`。
- 宝塔是否需要重新上传：**本版建议升级**。服务端包含精度相关修复与接口测试更新；若只使用客户端新界面（蒙版、琉璃光效、导出图片），可先只更新 IPA / 客户端；要让采集端精度修复在云端生效，需要更新服务器与各设备 collector，并执行一次 `token-pulse rescan --json`。升级方法：解压 `tokenpulse-server-baota-v0.3.0.zip` 后在 `token-pulse-server/` 执行 `bash deploy.sh`（保留 `.env` 与数据卷），无需删除数据。

## 安全与隐私边界

- 绝不读取系统 Keychain / Credential Manager；不采集或上传 API Key、OAuth Token、Cookie、邮箱。
- 不采集 Prompt、模型回复、代码片段、项目绝对路径；`session_hash` / `project_hash` / `device_id` 均由每设备独立 Salt（`~/.token-pulse/config.json`，永不上报）做 SHA-256 后使用。
- Collector 不向任何 AI 厂商发起 HTTP 请求，只访问用户配置的自有云端 `server_url`。
- 服务端仅保存 Token 的 SHA-256 哈希；Admin Key 只存在于环境变量；仓库不包含任何真实域名、密钥或个人路径。
- Web 端 `EventSource` 无法自定义请求头，只读 Token 会以 `?token=` 出现在 SSE URL 中；请通过 HTTPS 访问，为 Web 单独签发可吊销的 Read Token，并避免在反向代理访问日志中记录查询串。
- 自动化测试覆盖：向测试日志注入模拟 `sk-ant-...` Key、Prompt 文本与敏感路径，断言 Collector 产生的待上报 Payload 与本地状态中**绝不包含**上述敏感串（`packages/collector/test`）。

## 常用验证命令

```bash
pnpm --filter @token-pulse/shared test && pnpm --filter @token-pulse/shared typecheck
pnpm --filter @token-pulse/collector test && pnpm --filter @token-pulse/collector typecheck
pnpm --filter @token-pulse/server test && pnpm --filter @token-pulse/server typecheck
cd apps/ios_flutter && flutter analyze && flutter test
```

## 已知限制

- `vendor_map.multiplier` 只影响 Collector 本地参考成本估算；服务端按 catalog 定价表**权威重算**成本（multiplier 固定为 1）。需要体现某中转站倍率时，请在定价表 `pricing.<canonical_model>.vendors.<vendor>` 配置专属费率（或通过 `PUT /api/v1/config/catalog` 热更新）。
- 默认 catalog（`version: 1`，`updated_at: 2026-12-31T00:00:00.000Z`）含 95 条归一化规则、85 个 canonical 模型费率、28 个内置厂商。官方费率同步自各厂商 2026-12-31 公开定价页：DeepSeek / Anthropic / OpenAI / Google Gemini / Moonshot 国际站 / xAI 为官方 USD；阿里百炼、智谱、腾讯混元按 CFETS 2026-12-31 中间价 6.6988 折算 USD。**估算成本不是订阅账单**：Kimi/GLM/腾讯订阅、阿里百炼 Token Plan、腾讯 WorkBuddy 等按 Credits 计费的套餐没有公开单 token 价，只统计 token 量并按官方 API 目录价估算。
- 计费口径限制：DeepSeek 按事件 UTC 时间与 62 个中国法定节假日（2026–2027）自动区分峰谷（`time_tiers`）；OpenAI GPT-6.x 等 >272K 长上下文加价分档、OpenAI pro 系未公布缓存费率、xAI 部分模型未单列缓存写入费与 ≥200K prompt 长上下文分档、Claude Haiku 5.5 >100K 分档、腾讯 hy4 限时 5 折、Gemini 2027-01-12 后缓存写入开始计费、Batch/Flex/Priority 折扣或加价均未建模；超出这些边界时金额可能偏离官方账单。遇到新模型可随时通过 `PUT /api/v1/config/catalog` 或手机端 Catalog 编辑器补充。
- 厂商归因优先级：用户 `vendor_map`（host > 模型前缀 alias > provider hint）→ 内置 provider hint 别名（`magpie` 除外，先看模型路由前缀）→ 公网 endpoint host → 模型前缀 alias（仅非环回 endpoint）→ 环回端口/本地网关规则 → `relay-custom / relay` 或 `unknown`。`vendor_map` 能精准覆盖未知域名与私人中转；未配置时 `relay-custom` 仅表示「无法归类的第三方中转」，不会冒充官方。
- Token 量口径：`input` 不含 cache read/write；`output` 含 reasoning（`reasoning_tokens` 为其中已单列的子集）；`total = input + output + cache_read + cache_write`，缺明细时保留上报总值并标 `is_unclassified_breakdown`。Claude Code 同一 `message.id` 的多条 content-block 行按最大 usage 快照合并（服务端对同一 `event_id` 收到更大 total 时自动修正原事件并保留最早时间），避免中间行 `output_tokens=0` 少计；MiniMax `custom_provider:magpie/<upstream>~<model>` 会拆出上游渠道归因。
- 计量精度加固（本版本）：
  - Collector 对同一 `source_key` 的多次扫描/同次扫描内若出现更大的 usage 快照（如流式输出逐步补齐），会把该事件升级为最大快照并重新入 outbox（`seen_sources.max_total_tokens` 持久化，兼容旧状态库自动迁移），不再「只保留第一次看到的快照」。
  - 未分类总量计算不再把已含在 `output` 里的 `reasoning_tokens` 重复相加；Codex `token_usage_record` 跨 chunk 抑制 `token_count` 回退并按 `response_id` 去重；DeepSeek Harness 按 `turn:step` 在 chunk 间归一化关联同一 assistant/attempt 事件，避免同 turn/step 重复计数；OpenCode / MiniMax 的增量游标 kv 按 `fileKey + inode + parserVersion` 隔离，多数据库不再串游标漏计或重计。
  - 共享 Schema 的 `total_tokens` 收紧为整数校验（未分类浮点总额不再绕过校验）；服务端在默认目录升级或 `PUT /api/v1/config/catalog` 更新后，会按事件时间档**重算历史事件**的 `pricing_tier`、`estimated_cost_usd` 与 `pricing_matched`，无需为调价/补充费率而清库重扫（厂商归因变化仍需重扫）。
  - SQLite 数据源（OpenCode / MiniMax 等）的文件指纹纳入 `-wal` 大小与修改时间，避免 WAL 中新增行被跳过；OpenCode 按 `time_updated` 增量读取消息行，同一行 usage 增长后会升级快照并重新入 outbox；Codex 同一 chunk 中带 `response_id` 的 `token_count` 与更丰富的 `token_usage_record` 去重，同时保留没有 `response_id` 的真实用量；hook 时间戳兼容秒/毫秒/数字字符串并按事件自身时间计算时区；本机混合同步已上传事件被更大快照修正时清除 `local_cloud_sync` 标记后重新上传云端。
  - 以上修复只影响新采集/新重扫的事件：升级服务端与 Collector 后，建议按「历史数据重刷」一节在采集端执行一次 `token-pulse rescan --json` 以修正旧日志中少计/多计的历史事件。
- 非内置（`planned`）Harness 可通过 `harness add --adapter <builtin> --path <glob>` 复用内置解析器，或通过 `ingest-hook` 实时推送；若其日志格式与任何内置适配器都不兼容，需要新增适配器。
- 归一化规则的默认 patterns 区分大小写（`cleanModelName` 会先转小写）；自定义规则如匹配原始大小写文本请显式加 `flags: "i"`。
- **更新到本版本后需重刷一次历史**：Antigravity 解析器升级为 v2（修复旧布局误读限额参数与 metadata 字段名产生的伪模型），归一化也会剥离推理强度后缀（`-low/-medium/-high/-xhigh/-tiered-*`）。服务端升级后请执行 `bash repair-history.sh`（在部署包根目录），再在每台电脑执行 `token-pulse rescan --json`，旧事件才会按新口径重建；只升级服务端不重刷时，旧事件仍保留旧的模型名/伪模型。
- 本机未安装 Docker CLI，Docker Compose 镜像构建未在本机实跑；Node 侧构建与所有 API 集成测试、SSE 实测均已通过。
- 无签名 IPA 需自行重签安装；WidgetKit 真机运行需要在 Xcode 中配置你自己的 Team、Bundle ID 与 App Group。
- Web 端已通过 `flutter build web --release` 编译与跨平台代码路径的单测；浏览器运行时的 CORS / SSE 联调需先按第 5 节配置 `CORS_ORIGIN`。浏览器 `EventSource` 无法读取 401 响应体，Web 端 SSE 鉴权失败统一下发为连接错误并自动重连。Web 端安全存储由浏览器实现（WebCrypto / 本地存储）提供，不等同于 iOS Keychain。
- Obsidian Neon 与自定义调色盘会在保存时从主色/强调色/辅色/背景派生整套语义色（并按 WCAG 对比度自动选择前景色）；极端配色仍可保存预览，但文字可读性由派生算法尽力保证。

## 历史数据重刷（厂商归因 / 官方定价升级后）

服务端在启动时会自动把**未改动过的旧默认 catalog**（`version=1` 且 `updated_at=2026-01-01T00:00:00.000Z`）替换为当前内置默认目录，并按事件时间档重算历史事件的计价档位与金额；通过 API/App 编辑过的目录会保留，`PUT /api/v1/config/catalog` 更新后同样会重算历史金额。**厂商归因与事件解析结果**不会随服务端升级自动改变：需要清空服务器上该设备的用量事件，再让 Collector 从本地日志全量重扫（事件 `event_id` 不变，重新按新归因/新目录计价）。

**宝塔 / Docker 部署：**

```bash
# 在云服务器 /www/wwwroot/token-pulse-server 解压新部署包并 bash deploy.sh 重建启动后
bash repair-history.sh                 # 重置内置 catalog + 删除所有设备的 usage_events（保留设备、Token、审计日志）
# 只处理某台设备：bash repair-history.sh --device <device_id>
# 保留当前 catalog，只删事件重扫：bash repair-history.sh --keep-catalog
# 若在 git 仓库根目录执行，脚本路径为 deploy/baota/repair-history.sh
```

命令会输出每个设备删除的事件数；随后在**每台采集端**执行：

```bash
token-pulse rescan --json    # 自动停止 daemon → 删除 collector-state.sqlite* → 全量重扫并上传 → 重新启动 daemon
# 等价手动步骤：token-pulse daemon stop; 删除 ~/.token-pulse/collector-state.sqlite*; token-pulse scan --once; token-pulse daemon start
```

重扫完成前看板可能为空，属正常；Claude Code 等日志较多的设备首轮扫描+上传需要数秒到数十秒。

## GitHub 仓库与 Actions 工作流

- 仓库已上传至 `https://github.com/kleinklein0824/token-pulse`（`main` 分支）。
- **仓库名**：`token-pulse`；**描述**：`Cross-device AI token metering: local harness log collector, self-hosted aggregation server, and Flutter iOS/Web dashboard with widgets.`
- 工作流文件：`.github/workflows/ios-ipa.yml`（手动 / main 触发的无签名 IPA artifact）、`.github/workflows/release.yml`（`v*` 标签触发的校验 + IPA + 宝塔包 + GitHub Release）均已提交到远端 `main`。后续若推送凭据缺少 `workflow` scope，可在 GitHub 网页创建或编辑这两个文件，或使用带 `workflow` 权限的 PAT 推送。
- 版本号：根 `package.json` 与 `packages/{shared,server,collector}/package.json` 为 `0.3.0`，Flutter 应用 `pubspec.yaml` 为 `1.2.0+3`；发布标签使用 `v0.3.0`。
