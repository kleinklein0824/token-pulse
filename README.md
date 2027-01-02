<div align="center">
  <img src="docs/images/logo-icon.png" alt="TokenPulse Logo" width="128" height="128" />
  <h1>TokenPulse</h1>
  <p><strong>AI Token 用量脉搏 · 跨端计量与多维分析系统</strong></p>
  <p>本地采集器（Collector） · 自托管云端聚合服务（Server） · Flutter 看板（iOS / Web / Windows） · WidgetKit 小组件</p>
  <p>
    <a href="https://github.com/kleinklein0824/token-pulse/releases/tag/v0.4.0"><img src="https://img.shields.io/badge/release-v0.4.0-FF2E93?style=flat-square" alt="Release v0.4.0" /></a>
    <img src="https://img.shields.io/badge/adapters-12%20built--in-FF6EB8?style=flat-square&labelColor=1E0A1B" alt="12 Built-in Adapters" />
    <img src="https://img.shields.io/badge/theme-Obsidian%20Neon-0C0812?style=flat-square&labelColor=1E0A1B" alt="Obsidian Neon Theme" />
    <img src="https://img.shields.io/badge/platform-iOS%20%7C%20Windows%20%7C%20Web-6C4BD8?style=flat-square" alt="Platforms" />
    <img src="https://img.shields.io/badge/privacy-Zero--OAuth%20%7C%20Local--First-45E6B0?style=flat-square" alt="Zero-OAuth Privacy" />
  </p>
</div>

---

三条核心原则：

1. **以 Harness 为准（Harness-First）**：只从各 AI 编程 Harness 的本地会话日志 / SQLite / Hook 采集计量，不抓厂商账单、不调用厂商 Billing API；每条事件强绑定 `harness_id`，保留 input / output / cache read / cache write / reasoning 及未分类总值。
2. **同一模型 × 多厂商矩阵**：内置可热更新的归一化规则把不同厂商命名映射到同一个 `canonical_model`，并按 Endpoint 归因 `provider_vendor` / `provider_type`（不涉及任何密钥），横向对比 Token 占比、Cache 命中率与等效成本。
3. **Zero-OAuth 与零隐私泄露**：不读系统钥匙串，不采集 API Key / OAuth Token / Cookie / 邮箱 / Prompt / 回复 / 代码片段 / 项目路径；会话、项目、设备标识均在本地用**每设备独立 Salt** 做 SHA-256 单向哈希后入库与上报；Collector 只与用户自己的云端服务器通信。

- 完整架构、数据契约、归一化规则、定价表与安全清单：[`docs/DESIGN.md`](docs/DESIGN.md)
- 日常运行、令牌保存位置（每个客户端只填一次）、电脑 / iPhone 启动方式与排障：[`docs/RUNBOOK.md`](docs/RUNBOOK.md)
- 启动、打包与发布教程（Windows EXE / iOS / Android）：[`docs/BUILD_AND_PACKAGING.md`](docs/BUILD_AND_PACKAGING.md)
- 通用云服务器部署指南（Ubuntu/Debian + Docker Compose + Nginx + HTTPS）：[`deploy/DEPLOY_CLOUD.md`](deploy/DEPLOY_CLOUD.md)
- 宝塔面板逐步部署指南：[`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)
- 安全策略、漏洞报告与密钥自检：[`SECURITY.md`](SECURITY.md)；开源许可证：[`LICENSE`](LICENSE)（MIT）
- GitHub 仓库：[`kleinklein0824/token-pulse`](https://github.com/kleinklein0824/token-pulse)（`main` 分支）

## v0.4.0 更新亮点

- **回执海报工作室**：保留原有「干净回执版」为默认导出模板（日卡 / 月卡，新增周卡；右上角可选小尺寸 TokenPulse 琉璃棱镜 Logo），并新增「汇总海报」模板：同一张黑曜玻璃回执内整合品牌 Logo、周期总 Token 与估算费用、迷你 PulseTrace 趋势、Top 3 Harness 与 Top 3 Model 占比细条、Cache 命中率与省钱金额，支持周报（近 7 天）与月报（本月 1 日至今）。两种模板均可一键复制或下载 3× 透明圆角 PNG（桌面 / Web / iOS）。
- **iOS WidgetKit 新视觉**：Small / Medium 主屏幕与 StandBy 组件采用 **Obsidian Neon** 深黑曜渐变（`#050509` → `#0C0812`）、荧光粉关键指标（`#FF2E93` / `#FF6EB8`）、紫罗兰微光（`#6C4BD8`）、1px 玻璃边框与微弱脉冲装饰线；浅色自动切换 Porcelain Frost 配色，保持清晰可读。
- **锁屏与 StandBy 新形态**：新增 `accessoryCircular`（环形进度显示今日 Cache 命中率，命中率缺失时显示今日 Token 简写、不伪造进度）与 `accessoryRectangular`（两行：今日总 Token · 估算费用 / Top 1 模型）；关键数值使用 `.widgetAccentable()` 适配系统着色与单色渲染，组件只读 App Group 快照、零网络请求。
- **设计体系不变，服务端零业务变更**：Obsidian Neon（`#050509` / `#0C0812` / `#FF2E93` / `#FF6EB8` / `#6C4BD8`）、5 套内置 / 自定义主题与琉璃光效原样保留；新增 UI 沿用现有设计 Token 与组件（`context.palette`、`_IslandChrome` 玻璃质感、`TabularNumber`、`PulseTrace`、`ShareBar` 等），不使用脱离主题体系的独立纯色，在浅色 Porcelain Frost、深色 Obsidian Glass、Obsidian Neon 与自定义主题下均清晰可读。服务端仅同步版本号为 `0.4.0`，无接口、业务逻辑或数据库迁移变更。
- **工程校验**：Node 工作区 `build` / `typecheck` / `test` 全绿（shared 202 / server 70 / collector 107 = 379 项）；Flutter `analyze --no-fatal-infos` 0 error / 0 warning、`flutter test` 406 项全部通过（含海报模板渲染 / 导出与既有安全脱敏测试）；iOS Widget 为 Swift 模板，Swift 完成结构检查，真机编译需在 macOS Xcode 配置签名与 App Group。

> 完整发布说明（本版新增与优化、下载清单、宝塔云端是否需要升级及操作步骤、各端升级指南与验证结果）见 [v0.4.0 Release Notes](.github/release-notes/v0.4.0.md)。

## 品牌视觉与界面预览

> 以下图标与界面统一使用内置主题 **霓虹黑曜（Obsidian Neon）** + 琉璃光效 **流光溢彩**：黑曜石底 + 荧光粉强调色与无框柔光。主题与光效可在 App 设置页随时切换。
>
> 新增 **v0.4.0 回执海报工作室 × iOS WidgetKit 新视觉信息图**（示意数据，非真机截图）：展示默认干净回执、周报 / 月报汇总海报与 Small / Medium / 锁屏两种组件在 Obsidian Neon 下的效果。

<table>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/logo-showcase.png" alt="TokenPulse 全新 Obsidian Neon 品牌图标与多端适配展示" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>品牌图标体系：黑曜琉璃六棱 Token 晶匣 × 荧光粉脉冲波，覆盖 iOS AppIcon / Windows .ico / Web PWA / Favicon</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/v040-poster-widgets.png" alt="TokenPulse v0.4.0 回执海报工作室与 iOS WidgetKit 新视觉信息图：干净回执、周报/月报汇总海报、Small/Medium 桌面组件、锁屏 Circular/Rectangular 组件，Obsidian Neon 配色" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>v0.4.0 回执海报工作室 × iOS WidgetKit：默认干净回执保留（日 / 周 / 月），汇总海报整合趋势、Top 3 占比与 Cache 省钱；Widget 提供主屏幕 Small / Medium 与锁屏 Circular / Rectangular（示意数据，非真机截图）</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/v038-upgrade.png" alt="TokenPulse v0.3.8 宝塔云端一键在线升级信息图：版本探测、下载校验、停写备份、覆盖重建四个步骤，Obsidian Neon 配色" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>v0.3.8 宝塔云端一键在线升级：版本探测 → 下载校验 → 停写备份 → 覆盖重建；首次引导一次，之后在线升级（Obsidian Neon 配色）</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/v037-adapters.png" alt="TokenPulse v0.3.7 新增 4 个内置只读适配器信息图：Gemini CLI、Cline、Roo Code、Qwen Code 的本地数据源与计量口径，Obsidian Neon 配色" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>v0.3.7 新增 4 个内置只读适配器：Gemini CLI / Cline / Roo Code / Qwen Code —— 本地数据源、计量口径与 Zero-OAuth 隐私边界（Obsidian Neon 配色）</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/overview.png" alt="霓虹黑曜主题概览页" width="100%" /></td>
    <td width="50%"><img src="docs/images/usage-overlay.png" alt="霓虹黑曜主题用量日卡顶层蒙版与粉色柔光" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>概览页：用量灵动岛、四指标与热力图年份切换</sub></td>
    <td align="center"><sub>日/月卡顶层蒙版：流光溢彩柔光 + 卡片复制 / 下载</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/liuli-settings.png" alt="设置页：霓虹黑曜主题与五款琉璃光效" width="100%" /></td>
    <td width="50%"><img src="docs/images/usage-card-export.png" alt="导出的粉色用量卡片 PNG" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>设置页：外观与主题 + 5 款琉璃光效（流光溢彩已选中）</sub></td>
    <td align="center"><sub>一键导出的透明圆角卡片 PNG（3×，干净回执版）</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/mobile-overview.png" alt="手机宽度视口下的概览页" width="55%" /></td>
    <td width="50%"><img src="docs/images/mobile-usage-overlay.png" alt="手机宽度视口下的用量蒙版" width="55%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>手机宽度视口：灵动岛、指标卡与底栏自适应</sub></td>
    <td align="center"><sub>手机宽度视口：用量蒙版与柔光扩散</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/lan-mode.png" alt="本机模式设置页：局域网访问开关、示例局域网地址与手机手动连接" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>局域网模式（示意图，地址与 Token 均为示例）：电脑端开启访问并展示局域网地址，手机端手动填写同一 Wi‑Fi 下的地址与 Read Token</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/desktop-experience.png" alt="设置页：桌面常驻开关（关闭窗口最小化到托盘 / Windows 开机自动启动）与关于 TokenPulse 检查更新卡片" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>桌面常驻与关于 TokenPulse（Obsidian Neon）：关闭窗口最小化到托盘、Windows 开机自动启动、应用内检查更新</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/overview-budget.png" alt="概览页：Hero 卡片内预算守护细进度条（今日 87% 预警、本月 58%）与实时烧钱速率，灵动岛同步显示细进度条" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>概览页：Hero 卡片预算守护细进度条（今日 87% 预警 / 本月 58%）与实时烧钱速率，灵动岛同步显示</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/budget-editor.png" alt="预算与预警页：实时消耗与烧钱速率、日/月限额与告警阈值" width="100%" /></td>
    <td width="50%"><img src="docs/images/budget-webhooks.png" alt="预算与预警页：多渠道 Webhook 通知列表" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>预算与预警：实时消耗、近 15 分钟 / 1 小时烧钱速率、日/月限额与预警 / 严重阈值</sub></td>
    <td align="center"><sub>多渠道 Webhook：通用 / 飞书 / 钉钉 / Telegram / Bark，冷却去重与一键测试</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/whatif-simulator.png" alt="What-If 费率换算模拟：原等效费用对比模拟费用与 Top 3 替代方案" width="100%" /></td>
    <td width="50%"><img src="docs/images/project-ranking-top5.png" alt="Harnesses 页：高消耗项目 Top 5 匿名聚合卡片" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>What-If 费率模拟：本地重算等效费用，预计节省与 Top 3 替代方案</sub></td>
    <td align="center"><sub>Harnesses 页「高消耗项目 Top 5」：仅展示匿名短标签与本机备注</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/project-ranking.png" alt="项目效率排行页：匿名项目短标签、Token 占比、Cache 命中率与节省、调用次数、会话数与本机备注" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>项目效率排行：按加盐 project_hash 匿名聚合，点击铅笔可设置仅存本机的备注</sub></td>
  </tr>
</table>

## 下载安装（Windows 桌面版）

[GitHub Release](https://github.com/kleinklein0824/token-pulse/releases/tag/v0.4.0) 提供两种 Windows x64 安装包。包内已内置 Flutter 看板、Node 运行时、本机后端（Server + Collector + SQLite）与生产依赖，**无需安装 Node.js / pnpm / Flutter，也不依赖仓库源码**：

| 下载文件 | 适用场景 | 使用方式 |
| --- | --- | --- |
| `TokenPulse-v0.4.0-windows-x64-setup.exe`（推荐） | 日常使用 | 双击安装（无需管理员权限，默认装到 `%LOCALAPPDATA%\Programs\TokenPulse`），完成后自动启动 |
| `TokenPulse-v0.4.0-windows-x64-portable.zip` | 免安装 / 放 U 盘 | 解压后运行 `TokenPulse\token_pulse.exe`；不要只拷贝单个 exe，需保留同目录的 DLL、`data\` 与 `local-backend\` |

**安装后直接使用本机模式**：

1. 启动 `TokenPulse`：桌面端会自动拉起随包内置的本机后端（`token_pulse.exe` 的子进程 `local-backend\node.exe`，监听 `127.0.0.1:8787`），无需手动执行任何命令。关闭窗口时默认最小化到系统托盘，后端继续运行；需要彻底退出时右键托盘图标选择「退出 TokenPulse」（或先在设置中关闭「关闭窗口时最小化到托盘」再关闭窗口），后端随之退出，不残留 `node.exe` 进程。
2. 打开「设置 → 数据来源 → 本机模式」，点「自动发现本机服务」完成配对；若尚未连接，可点「一键拉起本机服务」。
3. 回到概览页即可看到本机真实用量；首次扫描日志需要数秒，之后默认每 30 秒增量刷新。

- **桌面常驻与开机自动启动**：在「设置 → 桌面常驻」可关闭「关闭窗口时最小化到托盘」（默认开启）、开启「Windows 开机自动启动」（写入当前用户 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`，无需管理员权限，以 `--minimized` 静默启动到托盘）。托盘右键菜单还可打开主看板、今日用量速览、用量灵动岛、切换局域网访问与退出应用。
- **应用内检查更新**：设置页底部「关于 TokenPulse」展示品牌 Logo 与当前版本，点击「检查更新」匿名读取 GitHub Releases（冷启动每日最多自动检查一次，超时 5 秒，断网或限流静默忽略）；发现新版本时显示更新徽章与 Release 页面入口，不会上传任何本地数据。
- **数据位置**：本机数据库与 Token 在 `%USERPROFILE%\.token-pulse\local\`（`server.sqlite`、`collector-state.sqlite`、`local.json`），界面偏好（主题、琉璃光效）在 `%APPDATA%\com.example\token_pulse`。安装目录内不含任何运行数据；升级或卸载不会删除 `%USERPROFILE%\.token-pulse\local\` 中的历史数据，卸载后如需彻底清除请手动删除该目录。
- **不携带开发者数据**：打包脚本会审计产物，拒绝 `.env`、`config.json`、`local.json`、SQLite、日志、密钥文件与机器特定引用；所有运行数据都在首次启动时由用户本机生成。
- **云端模式**：同样在「设置 → 数据来源 → 云端模式」填入自建服务器地址与 Read Token 即可，详见下文「云端联动部署」。
- **Windows SmartScreen**：当前安装包未做代码签名，首次运行若出现「Windows 已保护你的电脑」，点「更多信息 → 仍要运行」。
- **从源码自行打包**（需 Windows、Flutter 3.44+、Visual Studio 2022 C++ 桌面负载、Inno Setup 6）：执行 `pnpm install`、`pnpm run build`，在 `apps/ios_flutter` 执行 `flutter pub get`，回到仓库根目录执行 `python scripts/build_windows_bundle.py`（`--skip-installer` 只打免安装 ZIP；设置 `INNO_SETUP_DIR` 指向 Inno Setup 安装目录）。产物输出到 `dist/`；推送 `v*` 标签时 CI 也会自动构建并上传。

## Token 数据来源：来自 Harness，不来自厂商 API

**TokenPulse 的 token 数字来自本机 Harness 写下的计量记录，不会为了拿 token 数据去访问任何模型厂商**。模型厂商只是记录上的归因标签（`provider_vendor`），不是数据源。

```text
厂商 API 响应的 usage ──▶ Harness 写入本地会话日志 / SQLite / Hook
                                  │
                                  ▼
             Collector 只读这些本地文件（增量游标）
                                  │  只连用户自己的服务器
                                  ▼
        自有云端 Server（聚合 / 定价 / SSE）──▶ App / Web / Widget
```

| Harness | 本地数据源 | 读取的计量字段 |
| --- | --- | --- |
| DeepSeek Harness | `~/.dsh/sessions/**/session.v*.jsonl(.zstd)` | `assistant/message` 行的 `data.usage`（input / output / cacheRead / cacheWrite / reasoning），模型取 `data.message.source.model` |
| Claude Code | `~/.claude/projects/**/*.jsonl` | 消息行中的 usage |
| Codex | `~/.codex/sessions`、`~/.codex/archived_sessions` 下的 `.jsonl` | rollout 内的 token 记录 |
| OpenCode | `opencode.db`（SQLite） | message 表的 tokens 字段 |
| Kimi Code | `~/.kimi-code/sessions/**/wire.jsonl`（回退 `~/.kimi/sessions`） | `usage.record` 行的 `inputOther` / `output` / `inputCacheRead` / `inputCacheCreation` |
| MiniMax | `~/.minimax/v2/sqlite/runtime-state.sqlite` 的 `local_runtime_token_usage` 表 | input / output / reasoning / cache read / cache write |
| Antigravity | `~/.gemini/...`、`~/.t3/<channel>/providers/antigravity` 的 conversations | `gen_metadata` 中真实的 `StepUsage` 与生成模型 |
| Gemini CLI | `~/.gemini/tmp/**/chats/*.jsonl`（沙箱登录时回退 `~/.cache/.gemini/tmp`） | 消息行的 `tokens`：`input − cached`→input、`output + thoughts`→output；`cached`→cache_read、`thoughts`→reasoning（output 子集）；`tool`>0 时标 `is_unclassified_breakdown` |
| Cline | 编辑器（VS Code / Insiders / VSCodium / Cursor / Windsurf）`globalStorage/saoudrizwan.claude-dev/tasks/*/ui_messages.json` 与 `task_metadata.json` | `api_req_started` 的 `tokensIn` / `tokensOut` / `cacheReads` / `cacheWrites`（`tokensIn` 不含缓存）；模型与 provider 只取 `model_usage` 的 `model_id` / `model_provider_id` |
| Roo Code | 编辑器 `globalStorage/rooveterinaryinc.roo-cline/tasks/*/ui_messages.json` | `api_req_started` 的 `tokensIn` / `tokensOut` / `cacheReads` / `cacheWrites`（`tokensIn` 含缓存，input = tokensIn − cacheReads − cacheWrites）；不读 `api_conversation_history.json` |
| Qwen Code | `~/.qwen/projects/**/chats/*.jsonl`、`~/.qwen/tmp/**/chats/*.jsonl`（`QWEN_HOME` / `QWEN_RUNTIME_DIR` 可覆盖） | `usageMetadata` 的 `promptTokenCount` / `candidatesTokenCount` / `cachedContentTokenCount` / `thoughtsTokenCount` / `totalTokenCount`，按 `executionContext.authType` 区分 output 是否含 thoughts |
| Aider（`planned`） | 默认不落盘真实 token usage，无内置日志适配器 | 推荐 `token-pulse ingest-hook --harness aider --sync` 实时推送；若已有自定义统计日志，可用 `harness add aider --adapter generic-hook --path <glob>` 绑定 |
| 任意支持 command hook 的 Harness | `token-pulse ingest-hook --harness <id>` 的 stdin | hook 负载中的 usage |

- Harness 只给总量、不给细分时，保留总额并标 `is_unclassified_breakdown=true`，不编造细分。
- **厂商归因在本地推断，不网络查询**：来自日志里的 provider 字段、本地配置中的 base URL 域名（只解析域名，不发请求）与模型路由前缀，再匹配内置厂商表与 `token-pulse vendor-map add` 自定义映射。
- **指标口径**：`input_tokens` 不含缓存；`output_tokens` 含 reasoning；`total_tokens = input + output + cache_read + cache_write`；提示侧 = `input + cache_read + cache_write`；Cache 命中率 = `cache_read / 提示侧`。所有事件按绝对 `timestamp_utc` 存储，查看端自然日边界按当前 `tz_offset_minutes` 动态换算。
- **成本是估算**：看板上的 `estimated_cost_usd` 按内置/可热更新定价表计算，不是厂商账单；无费率记 0。`seed-mock` 仅用于 UI 联调，不代表真实用量。
- **边界**：Harness 没记录到的用量（例如没有写 usage 的请求）TokenPulse 看不到，也不会去厂商补数据；私人中转若未暴露上游会归到 `relay-custom`，可用 `vendor-map add` 补映射。适配器实现位于 `packages/collector/src/adapters/`，字段口径见 [`docs/DESIGN.md`](docs/DESIGN.md)。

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
                                                       │ Flutter 看板（iOS / Web / Windows 桌面）     │
                                                       │ Overview · Harnesses · Models×Vendors ·     │
                                                        │ Settings & Devices · WidgetKit 主屏/锁屏组件 │
                                                       └────────────────────────────────────────────┘
```

## 仓库结构

```text
token-pulse/
├── docs/DESIGN.md                # 架构、协议、采集器调研、安全清单
├── docs/RUNBOOK.md               # 日常运行、令牌保存位置、启动与排障
├── docs/BUILD_AND_PACKAGING.md   # Windows / iOS / Android 启动、打包与版本发布教程
├── packages/
│   ├── shared/                   # 共享 TS 类型、Zod Schema、归一化/定价引擎与默认表
│   ├── collector/                # 本地采集器：适配器、游标、离线队列、CLI/daemon、SKILL.md
│   └── server/                   # 云端服务：Hono + Drizzle + SQLite WAL、REST/SSE、seed-mock、Dockerfile
├── apps/
│   └── ios_flutter/              # Flutter 看板（iOS / Web / Windows 目标 + home_widget + WidgetKit 模板）
├── deploy/DEPLOY_CLOUD.md        # 通用云服务器部署（Ubuntu/Debian + Docker Compose + Nginx + Let's Encrypt）
├── deploy/baota/                 # 宝塔面板一键部署包源文件（deploy.sh / upgrade.sh / create-token.sh / 指南 / Nginx 片段）
├── scripts/                      # 运维脚本（build_baota_bundle.py、build_windows_bundle.py + windows/tokenpulse.iss、check_secrets.mjs 密钥自检）
├── .github/workflows/            # ios-ipa.yml（无签名 IPA）、release.yml（v* 标签发布）
├── docs/ci/secret-scan.yml       # 可选密钥扫描 CI 模板（复制到 .github/workflows/ 后启用）
├── docker-compose.yml            # 一键部署（SQLite WAL 命名卷 + healthcheck）
├── .env.example                  # 环境变量样例（无任何真实密钥）
├── SECURITY.md                   # 安全策略、漏洞报告与泄露处置
├── LICENSE                       # MIT 许可证
└── README.md
```

## 环境要求

> 只使用 Windows 安装包 / 免安装包时无需安装 Node.js、pnpm 或 Flutter（包内已内置运行时）；以下为源码开发、自行打包与云端部署的要求。

- Node.js **>= 22.15**（开发使用 Node 26，`node:sqlite` 用于 Collector 本地状态库；Server 使用 better-sqlite3）
- pnpm **>= 10**（开发使用 pnpm 11）
- Flutter **3.x**（开发使用 3.44+ / Dart 3.12+）与 Xcode（仅 iOS 真机/模拟器构建需要，macOS）
- Docker / Docker Compose（仅云端部署需要）

## 快速开始：本地一键联调

以下命令在仓库根目录执行（Windows PowerShell 与 bash 均可）。

### 1. 安装依赖并构建

```bash
pnpm install
pnpm build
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

### 3. 注入 30 天仿真数据（可选，UI 联调用）

另开一个终端（确保 `TOKEN_PULSE_ADMIN_KEY` 仍在环境中）：

```bash
pnpm --filter @token-pulse/server seed-mock -- --server http://127.0.0.1:8787 --days 30 --seed 42
```

脚本通过真实 HTTP API 生成 4 Harness × 3 canonical 模型 × 4 厂商 × 30 天 = 1440 条事件、2 台设备与心跳，并打印新签发的 device token 与 read token（只显示一次）。

### 4. 运行 Collector 采集本机真实用量

```bash
# 1) 初始化：云端地址、设备 Token、设备别名（生成独立 salt 与 device_id，写入 ~/.token-pulse/config.json）
node packages/collector/dist/cli.js init --server-url http://127.0.0.1:8787 --device-token <DEVICE_TOKEN> --device-name <DEVICE_NAME>
# 2) 探测本机已安装的 Harness、日志路径权限与厂商映射
node packages/collector/dist/cli.js doctor
# 3) 单次增量扫描并同步（--dry-run 只预览，不上报）
node packages/collector/dist/cli.js scan --once
# 4) 后台守护（默认每 30 秒增量扫描，断网自动暂存、恢复补传）
node packages/collector/dist/cli.js daemon start
node packages/collector/dist/cli.js status
```

> 可 `cd packages/collector && npm link` 把 `token-pulse` 链接到全局，后续直接用 `token-pulse <command>`。
> 自定义 Harness：`token-pulse harness add <id> --adapter <builtin|generic-hook> [--path <glob>]...`；任意 command hook：`token-pulse ingest-hook --harness <id>`。
> 自定义中转厂商：`token-pulse vendor-map add --host api.my-relay.example --vendor relay-a --provider-type relay [--multiplier 1.0]`。
> Agent Skill 封装位于 `packages/collector/skill/`，详见 [`packages/collector/README.md`](packages/collector/README.md)。

### 5. 运行 Flutter 看板（iOS / Web / Windows）

```bash
cd apps/ios_flutter
flutter pub get
flutter devices            # 查看可用设备：chrome / edge / windows / iPhone 模拟器 …
flutter run -d windows     # Windows 桌面本地预览
flutter run -d <iphone-id> # iOS 模拟器 / 真机（需 macOS + Xcode）
```

- **Web 开发预览**：建议使用 VSCode 具名配置（仓库根目录与 `apps/ios_flutter/` 各有 `.vscode/launch.json`），固定端口 5273 并持久化浏览器配置（令牌只填一次）；或执行 `flutter run -d chrome --web-port 5273 "--web-browser-flag=--user-data-dir=$env:USERPROFILE/.token-pulse/chrome-dev-profile"`。直接 `flutter run -d chrome` 使用随机端口 + 临时配置，来源变化会导致已保存的 Token 失效。
- **本机一键启动（Web）**：浏览器不能直接拉起本地进程，设置页「本机模式 → 一键拉起本机服务」依赖本机启动助手（`http://127.0.0.1:8790`）。推荐用 `pnpm run dev:web` 启动（会先自动确保助手在线），或先另开终端执行 `pnpm local:helper` 再 `flutter run -d chrome --web-port 5273`；直接 `flutter run` 而未启动助手时会提示「未检测到本机启动助手」。
- **Web 跨域**：iOS / Windows 原生客户端不走浏览器 CORS；浏览器访问时服务端需配置 `CORS_ORIGIN`（逗号分隔来源，支持 `http://localhost:*` 端口通配），例如 `CORS_ORIGIN=http://localhost:5273`，保存后重启服务端。
- 在应用「设置 → 数据来源 → 云端模式」填入云端地址与 Read Token。模拟器访问宿主机可用 `http://127.0.0.1:8787`；真机请用局域网 / 公网 HTTPS 地址。
- **Flutter 应用只是只读看板，本身不扫描本机 Harness 日志**，必须连接一个 Server（本地或云端）才能看到数据；本机采集由 Collector 完成。不想部署云端时可直接用下一节「零部署本机模式」。
- 更多说明见 [`apps/ios_flutter/README.md`](apps/ios_flutter/README.md) 与 [`apps/ios_flutter/ios/WIDGET_SETUP.md`](apps/ios_flutter/ios/WIDGET_SETUP.md)。

## 零部署本机模式（token-pulse local）

**一条命令同时启动本机 Server、SQLite 与 Collector 扫描循环**，无需云服务器、无需手写 `init` 与 Token，打开看板即可看到本机真实用量；已部署的云端包与纯云端用法不受影响。

```bash
# 仓库根目录；在此之前已执行 pnpm install 与 pnpm build
node packages/collector/dist/cli.js local          # 或 pnpm local
# 常用参数：
#   --port 8799          指定本机端口（默认 8787，0 为自动分配）
#   --interval 30        采集间隔秒数（默认 30）
#   --web-dir <dir>      指定 Flutter Web 构建产物目录
#   --no-open            不自动打开浏览器
#   --no-web             只提供 API，不托管 Web 看板
#   --lan                允许同一 Wi‑Fi 下的手机 IPA 直连（监听 0.0.0.0；默认仅 127.0.0.1）
#   --no-lan             本次启动强制仅本机可访问（覆盖 local.json 中已开启的局域网访问）
#   --once --json        只扫描并同步一轮后退出（脚本/排障用）
#   --cloud-url <url> --cloud-token <tp_dev_...>
#                        启用混合同步：本机仍是主库，事件/心跳/目录变更异步镜像到云端
#   --no-cloud-sync      本次启动强制纯本机，不向任何远端发送数据
```

- 默认只监听 `127.0.0.1`；数据、Token、SQLite 位于 `~/.token-pulse/local/`（可用 `TOKEN_PULSE_HOME` 或 `--config <目录>` 隔离，与云端模式 `~/.token-pulse/` 互不影响）。
- 首次启动自动生成并保存设备标识与本机只读/设备 Token 到 `local.json`（权限 0600），重启复用。
- 自动托管 Flutter Web 构建产物（默认探测 `apps/ios_flutter/build/web`，先执行 `flutter build web --release`），打开 `http://127.0.0.1:8787` 即为看板；找不到产物时只提供 API，可用 `--web-dir` 指定。
- 本机配对接口 `GET /api/v1/local/pair` 仅对环回来源且 `Origin` 缺失或为本机页面时返回地址与只读 Token，其它来源一律 403。
- 扫描、去重、脱敏、厂商推断与定价口径与云端模式一致，仍不调用任何厂商接口。
- **Windows 安装版 / 免安装版**：已内置 `local-backend`（Node 运行时 + 编译产物 + 依赖），启动 App 即自动拉起本机后端，无需安装 Node / pnpm 或执行 `pnpm local`；在设置页本机模式点「自动发现本机服务」即可使用，详见上文「下载安装（Windows 桌面版）」。

### 局域网模式（无云服务器，手机 IPA 直连电脑）

没有云服务器、只用电脑本机模式时，可以让手机 IPA 与电脑连接同一 Wi‑Fi，直接读取电脑上的本机服务：

- **电脑端开启**：在设置页「本机模式 → 局域网访问」打开开关（或在命令行启动时加 `--lan`）。开启后本机服务监听 `0.0.0.0`，设置页会列出电脑的局域网地址（优先显示以太网 / Wi‑Fi 等物理网卡，自动把 WSL、Hyper-V、VMware 等虚拟网卡排在后面），并可一键复制「服务器地址 + Read Token」。开关状态写入 `local.json`，下次启动保持；`--no-lan` 可临时关闭。
- **手机端连接**：打开 IPA → 设置 → 数据来源选「本机模式」→ 在「手动填写（手机连接电脑）」填入电脑设置页显示的服务器地址（例如 `http://192.168.1.20:8787`）与 Read Token，点击「保存并连接」。手机与电脑必须在同一 Wi‑Fi，且电脑防火墙允许 Node 接受入站连接（首次开启时 Windows/macOS 可能弹窗询问，请选择允许）。
- **安全边界**：默认关闭且只监听 `127.0.0.1`；局域网开启后只暴露 Read Token 只读接口，`/api/v1/local/pair` 与 `/api/v1/local/lan` 仍只接受电脑本机回环来源与本机页面 Origin，局域网内其他设备无法读取配对信息或切换开关。外出或跨网络查看请使用混合同步 / 云端模式。
- **排障**：若列表同时出现多个地址（虚拟网卡），优先尝试物理网卡地址（以太网 / WLAN / Wi‑Fi）；若手机打不开，检查两台设备是否在同一网段、路由器是否开启 AP 隔离、Windows 防火墙是否允许 Node。

### 混合同步（本机为主库，云端可选）

默认纯本机模式（启动行显示 `cloud sync: off`）。以下任一条件满足时进入混合同步（`hybrid mode`），优先级：命令行参数 > 环境变量 > `local.json` 已保存目标 > 云端 `config.json` > 无：

- `--cloud-url <云端地址> --cloud-token <设备 Token>`（两者必须同时给，目标写入 `local.json`）；
- 环境变量 `TOKEN_PULSE_CLOUD_SYNC_URL` / `TOKEN_PULSE_CLOUD_SYNC_TOKEN`（可选 `..._DEVICE_ID` / `..._DEVICE_NAME`）；
- 已有云端模式生成的 `~/.token-pulse/config.json`，自动复用其 `server_url` / `device_token` / `device_id` / `device_name`。

本机数据库始终是主存储，云端不可达不影响本机采集与看板；同步器按 `event_id` 幂等补传并重试，同时上报心跳、回写云端更高版本的 Catalog。详见上文快速开始与 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

### 看板的本机 / 云端配置档

设置页「数据来源」可在 **本机模式 / 云端模式** 间切换，两套配置同时保存、互不覆盖：

- **本机模式**：`token-pulse local` 运行时点击「自动发现本机服务」自动配对校验；Windows 安装版 / 免安装版启动时会自动拉起内置本机后端，只需在设置页点「自动发现本机服务」。桌面端与 Web 开发模式（`http://localhost:5273`，配合 `pnpm run local:helper` / `pnpm run dev:web`）还提供「一键拉起本机服务」按钮，自动拉起并守护本机后端，已配置云端设备 Token 时还会自动启动采集 daemon。
- **云端模式**：填写云端地址与 Read Token。
- 纯本机模式下，同一 Wi‑Fi 内的手机 IPA 可通过上文「局域网模式」直连电脑；外出或跨网络查看请使用混合同步到已部署的云端，或按下一节部署云端联动。

## 预算守护、烧钱速率与 Webhook 预警

在设置页「预算与预警」可配置日/月 Token 或美元限额、预警/严重阈值（默认 80% / 100%）、突增监测倍数（近 15 分钟速率对比过去 7 天同时段均值）以及最多 20 个通知渠道（通用 Webhook、飞书、钉钉、Telegram、Bark）。配置限额后，概览页 Hero 卡片与灵动岛会显示克制的今日/本月进度条与当前烧钱速率（近 15 分钟 tokens/min 与折算 USD/h）；未配置时界面不出现任何预算元素。

- **只读状态**：`GET /api/v1/budget/status?tz_offset_minutes=-420`（Read Token）返回当日/当月消耗、限额、百分比、级别、近 15 分钟与近 1 小时速率及预计当日总额；响应只含脱敏进度与速率，绝不包含 Webhook URL、签名密钥或 Chat ID。
- **管理接口**：`GET /api/v1/admin/budget`、`PUT /api/v1/admin/budget`、`POST /api/v1/admin/budget/test` 需要 `X-Admin-Key`（`ADMIN_KEY` 环境变量）；本机模式（`TOKEN_PULSE_LOCAL_MODE=1`）下来自环回地址且 Origin 合法的请求可直接管理，云端看板需在预算页输入 Admin Key 解锁编辑，否则仅可查看状态。
- **触发与冷却**：`POST /api/v1/ingest/batch` 入库后异步评估预算与突增阈值，达到预警/严重/突增条件且不在冷却期（每个 Webhook 的 `cooldown_minutes`，默认 60）时发送通知，并通过 SSE 广播 `budget` 事件让看板即时刷新；发送历史（成功/失败）保存在 SQLite 中，可在预算页「最近告警」查看。
- **负载脱敏**：Webhook 正文只含汇总 Token、估算花费、阈值比例、时间窗口与聚合 Top Harness / Model 名称，不包含文件路径、会话哈希、设备名称或任何密钥；飞书/钉钉使用 HMAC 签名，Telegram 使用 `chat_id`，Bark 使用标题/正文/分组。

## Cache 节省审计、What-If 费率模拟与匿名项目排行

- **Cache 节省审计**：聚合接口新增 `cache_savings_usd`（缓存读/写 Token 按对应档位费率与输入价差估算），模型、厂商、Harness 与项目聚合均会透传；概览页「每小时 Cache 命中率」卡片新增「缓存已节省」行，未配置缓存费率或节省为 0 时显示 `$0`。
- **What-If 模拟器**：Models × Vendors 页顶部新增「费率换算模拟（What-If）」入口，把当前周期的分项 Token（输入 / 输出 / 缓存读 / 缓存写 / 未分类按输入价）按其他模型默认费率或厂商覆盖费率重算，对比原等效费用并给出同族优先的 Top 3 替代方案。全部在本地计算，不上传数据，也不改动真实费用与 Catalog。
- **匿名项目排行**：`GET /api/v1/matrix/projects?range=today&limit=20`（Read Token，`limit` 1–100，超出返回 422）按加盐 `project_hash` 聚合，返回匿名短标签（如 `PRJ · a3f9c1`）、Token 占比、估算费用、Cache 命中率与节省、调用次数、会话数、平均 Token/次、平均 Token/会话以及主要 Harness / 模型 / 厂商。Harnesses 页底部展示「高消耗项目 Top 5」，点击「查看全部」进入项目效率排行；点击任意项目可设置本机备注（最多 40 字），备注仅保存在本机 SharedPreferences，不随任何请求、缓存快照或服务端存储，清除缓存也不会删除。

## 云端联动部署：Server ↔ Collector ↔ 看板 全链路

> 在一台云服务器上部署自托管 Server，让多台电脑上的 Collector 自动上报用量，iOS / Windows / Web 看板随时查看。下面按联动顺序给出完整步骤；不用宝塔面板的通用云服务器教程（Ubuntu/Debian + Docker Compose + Nginx + Let's Encrypt HTTPS）见 [`deploy/DEPLOY_CLOUD.md`](deploy/DEPLOY_CLOUD.md)，宝塔面板逐步细节见 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)，日常操作与排障见 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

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
| **Server**（`token-pulse-server` 容器） | 云服务器，容器 8787 仅映射到宿主机 `127.0.0.1` | `.env` 中的 `TOKEN_PULSE_ADMIN_KEY`（`deploy.sh` 自动生成，不出服务器） | 接收心跳与用量批次、权威重算成本、提供查询 API 与 SSE |
| **Collector** | 每台产生 AI 用量的电脑 | 每台一个 **device Token**（`tp_dev_…`） | 只读扫描本地日志/SQLite/Hook，增量上报；断网写入 outbox 后补传 |
| **看板** | 手机、电脑或浏览器 | 每客户端一个 **read Token**（`tp_rd_…`） | 只读查询汇总、设备、矩阵、热力图，并订阅 SSE |

### 2. 准备清单

1. **云服务器**：安装宝塔面板，并在软件商店安装 **Docker 管理器** 与 **Compose 插件**，确认 `docker compose version` 可用（首次构建拉取 `node:22-bookworm-slim` 并编译 `better-sqlite3`，约 3–10 分钟）。
2. **域名与 HTTPS**：域名（示例 `pulse.example.com`）添加 A 记录指向服务器公网 IP；iOS ATS 与浏览器 SSE 都要求 HTTPS。
3. **安全组 / 防火墙**：只放行 `80`、`443`；**不要**放行 `8787`。
4. **部署包**：本地执行 `python scripts/build_baota_bundle.py` 生成 `dist/tokenpulse-server-baota-v0.4.0.zip`（同时生成 `tokenpulse-server-baota.zip`），或从 GitHub Release 下载 `tokenpulse-server-baota-v0.4.0.zip`。解压后是 `token-pulse-server/` 目录。
5. **各台电脑**：安装 Node.js 22 与 pnpm，并已在仓库根目录执行 `pnpm install` 与 `pnpm build`。看板端安装 iOS 无签名 IPA（自行重签）或 Windows 桌面版；Web 端可本地调试或 `flutter build web --release` 托管。

### 3. 第一步：部署云端 Server（宝塔）

把 `tokenpulse-server-baota-v0.4.0.zip` 上传到 `/www/wwwroot/` 并解压（宝塔「文件」里上传解压，或 SSH）：

```bash
cd /www/wwwroot
unzip tokenpulse-server-baota-v0.4.0.zip      # 得到 /www/wwwroot/token-pulse-server/
cd token-pulse-server
bash deploy.sh                                # 首次生成 .env、构建镜像并启动容器
```

`deploy.sh` 的职责：没有 `.env` 时用 `openssl rand -hex 32` 生成 64 位十六进制 `TOKEN_PULSE_ADMIN_KEY` 写入 `.env` 并 `chmod 600`（不打印）；已有 `.env` 原样保留；执行 `docker compose up -d --build`（容器 `token-pulse-server`、`restart: unless-stopped`、数据卷 `token-pulse-data`）；在容器内轮询 `http://127.0.0.1:8787/health` 最多 60 次 × 2 秒，失败时打印最近 80 行日志。

> 不使用宝塔脚本时，也可在仓库根目录 `cp .env.example .env`、填好 `TOKEN_PULSE_ADMIN_KEY` 后执行 `docker compose up -d --build`；`nginx-baota-snippet.conf` 同样适用于任意 Nginx 反代。

`.env` 主要变量（模板见 `.env.example`）：

| 变量 | 默认 / 示例 | 说明 |
| --- | --- | --- |
| `TOKEN_PULSE_ADMIN_KEY` | `deploy.sh` 自动生成 64 位 hex | 管理密钥，只在服务器上使用，用于签发/查看/吊销 Token 与修改 Catalog |
| `TOKEN_PULSE_BIND` | `127.0.0.1` | 宿主机监听地址；保持 `127.0.0.1`，公网只经 Nginx 进入 |
| `TOKEN_PULSE_PORT` | `8787` | 宿主机端口；修改后同步修改 Nginx 两处 `proxy_pass` |
| `CORS_ORIGIN` | 空（原生 App 不需要） | 仅浏览器跨域访问时需要：逗号分隔的页面来源，如 `https://dashboard.example.com`、`http://localhost:5273`；支持 `http://localhost:*` 端口通配与 `*`。只填浏览器页面来源，不带路径与末尾斜杠 |
| `INGEST_RENORMALIZE` | `on` | 入库时按服务端归一化规则重算模型名/厂商归因 |
| `APT_MIRROR` / `NPM_REGISTRY` | 默认 `mirrors.aliyun.com` / `https://registry.npmmirror.com` | 国内构建加速；npm 镜像缺包时可改为 `https://registry.npmjs.org` |

验证容器与健康检查：

```bash
cd /www/wwwroot/token-pulse-server
docker compose ps
curl -s http://127.0.0.1:8787/health
# 期望：{"ok":true,"name":"token-pulse","version":"0.4.0","time":"..."}
docker compose logs --tail=80 token-pulse-server
```

### 4. 第二步：签发 device / read 两类 Token

容器运行后，在 `/www/wwwroot/token-pulse-server/` 执行（Admin Key 由脚本在容器内部读取，不出现在命令行与 shell 历史里）：

```bash
# 每台电脑一个 device Token（第三个参数是设备初始显示名）
bash create-token.sh device "Workstation-Win" "Workstation-Win"
# 每个看板客户端 / Web 建议单独签发 read Token，便于分别吊销
bash create-token.sh read "iOS 看板"
bash create-token.sh read "Web 看板"
```

脚本输出 JSON，其中 `token` 明文**只显示一次**（服务端只保存 SHA-256 哈希），请立即复制到对应客户端。两类 Token：

- **device Token（`tp_dev_…`）**：给 Collector 的 `init --device-token`。Collector 首次心跳/上报时通过 `X-Device-Id` 绑定到该 Token 派生的 `device_id`，**绑定后不能换到另一台设备**（其他 `X-Device-Id` 会得到 403）。
- **read Token（`tp_rd_…`）**：给 App / Web 的「Read Token」输入框，只能只读查询与订阅 SSE。把 device Token 当 read Token 填会得到 403。
- Token 不会自动过期；轮换步骤：签发新 Token → 客户端填入并保存校验 → 吊销旧 Token（历史事件不受影响）。

查看已有 Token（不显示明文）与吊销：

```bash
docker compose exec -T token-pulse-server node --input-type=module -e 'const r = await fetch("http://127.0.0.1:8787/api/v1/admin/tokens", { headers: { "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY } }); console.log(JSON.stringify(await r.json(), null, 2));'
# 吊销：DELETE /api/v1/admin/tokens/<token-id>，请求头 X-Admin-Key
```

### 5. 第三步：域名、HTTPS 反代与 SSE（宝塔建站）

1. 宝塔「网站 → 添加站点」：域名填 `pulse.example.com`，PHP 版本选「纯静态」，不创建数据库。
2. 站点设置 → **SSL**：申请 Let's Encrypt 证书并开启「强制 HTTPS」。
3. 站点设置 → **配置文件**：把部署包里的 `nginx-baota-snippet.conf` 两段 `location` 粘贴进该站点的 `server { ... }` 中（`/api/v1/stream/live` 专用于 SSE，`location /` 反代到 `http://127.0.0.1:8787`）。**不要**再在宝塔「反向代理」界面重复添加 `location /`。
   - SSE 段关键项：`proxy_http_version 1.1`、`Connection ""`、`proxy_buffering off`、`proxy_request_buffering off`、`proxy_cache off`、`gzip off`、`chunked_transfer_encoding on`、`proxy_read_timeout 3600s`、`proxy_send_timeout 3600s`、`access_log off`（避免只读 Token 的 `?token=` 写入访问日志）；
   - 通用段包含 `Host`、`X-Real-IP`、`X-Forwarded-For`、`X-Forwarded-Proto`、`client_max_body_size 8m`、`proxy_read_timeout 120s`；
   - 若改了 `TOKEN_PULSE_PORT`，两处 `proxy_pass` 端口都要同步改，然后 `nginx -t && nginx -s reload`。
4. 验证 HTTPS 与 SSE（把 `<READ_TOKEN>` 换成第 4 步的 `tp_rd_…`）：

```bash
curl -s https://pulse.example.com/health
curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"
# 期望先输出 retry: 5000 与 event: hello，然后连接保持不断开（Ctrl+C 退出）
```

5. **CORS（仅浏览器 Web 看板跨域时需要）**：Web 页面来源与 API 域名不同时，在 `.env` 增加 `CORS_ORIGIN=https://dashboard.example.com,http://localhost:5273`（或 `http://localhost:*`），保存后 `docker compose up -d` 或重新 `bash deploy.sh` 生效。填错时浏览器控制台报 CORS，而 `curl` 正常返回。

### 6. 第四步：让每台电脑的 Collector 上报

在每台需要采集的电脑上（Windows / macOS / Linux 通用；`token-pulse` 也可写成 `node packages/collector/dist/cli.js`，在仓库根目录执行）：

```bash
# 1) 构建（升级后重新执行）
pnpm install
pnpm build

# 2) 绑定云端：自己的域名 + 该电脑专属 device Token + 设备显示名
token-pulse init --server-url https://pulse.example.com --device-token tp_dev_xxxxxxxxxxxxxxxx --device-name Workstation-Win

# 3) 自检：配置、连通性、已启用适配器
token-pulse doctor

# 4) 干跑预览，确认能扫到事件但不写入/不上传
token-pulse scan --once --dry-run --json

# 5) 正式扫描一轮并上传
token-pulse scan --once

# 6) 启动后台守护：默认每 30 秒增量扫描并上传，断网写入本地 outbox 自动补传
token-pulse daemon start
token-pulse status
```

`init` 写入 `~/.token-pulse/config.json`（Windows 为 `%USERPROFILE%\.token-pulse\config.json`，权限 0600），包含 `server_url`、`device_token`、`device_id`、`device_name` 与每设备独立 salt；守护日志在 `~/.token-pulse/daemon.log`，增量状态库在 `~/.token-pulse/collector-state.sqlite`。可用 `--config <目录>` 或 `TOKEN_PULSE_HOME` 隔离整套目录。

云端侧验证这台设备已经联上（用 read Token）：

```bash
curl -s -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices
# devices 数组中应出现该设备：online: true、last_sync_at 为最近时间、event_count_30d > 0
```

`online: true` 表示最近 120 秒内收到过该设备的心跳或上报。**Collector 的 daemon 默认不会随系统自启**，长期无人值守请按下文「Collector 开机自启」配置系统任务。

### 7. 第五步：看板接入云端

1. 打开 App，进入 **设置**（标题「设置与设备」）；
2. 在「数据来源」选择 **云端模式**；
3. 在「云端连接」卡片填写 **云端服务地址** `https://pulse.example.com`（只填到域名，不要带页面路径、末尾斜杠或 `/api/v1`）与 **Read Token**（只粘贴 `tp_rd_…` 本体，不要带 `Bearer `、引号或空格）；
4. 点击保存并校验。成功时提示「连接校验成功，配置已保存」，状态显示「连接正常 · 已校验云端服务与 Read Token」；
5. 回到概览页，前台通过 SSE 实时刷新；后台或断线后由下拉刷新与定时拉取补齐。

令牌保存位置（每个客户端各存一份）：

| 客户端 | 保存位置 | 说明 |
| --- | --- | --- |
| Windows 桌面 | 系统安全存储（DPAPI，本机凭据文件） | 同一台电脑同一用户可复用 |
| iOS | Keychain（`first_unlock_this_device`） | 重装/换设备需重新填写 |
| 浏览器本地 Web | 按页面来源的 WebCrypto 本地存储 | 固定 `http://localhost:5273` 才可复用；换端口/主机、清站点数据、`flutter clean` 删除 `.dart_tool` 后需重填 |
| 浏览器访问已部署 Web 域名 | 按该 HTTPS 域名的本地存储 | 用持久化浏览器 profile 即可长期保留 |

看板本地缓存快照只保存查询结果（按端点与查询条件做键），不包含 Read Token 或服务地址。

**把 Web 看板托管到云端（可选）**：在 `apps/ios_flutter` 执行 `flutter build web --release`，把 `build/web/` 上传到任意 HTTPS 静态站点（如 `dashboard.example.com`）。若站点与 API 不同域名，把该站点来源加入云端 `.env` 的 `CORS_ORIGIN` 并 `docker compose up -d`；然后打开该站点，在「设置 → 数据来源 → 云端模式」中填 API 域名与 Read Token。

**混合同步（可选）**：在电脑上执行 `token-pulse local --cloud-url https://pulse.example.com --cloud-token <该电脑的 device Token>`（或复用已有 `~/.token-pulse/config.json`），本机数据库仍是主存储，同时镜像到云端供手机在外网查看。详见上文「混合同步」。

### 8. 全链路验收清单

| # | 检查 | 命令 / 位置 | 通过标准 |
| --- | --- | --- | --- |
| 1 | 容器与健康检查 | 服务器 `docker compose ps`、`curl -s http://127.0.0.1:8787/health` | 容器 Up，返回 `{"ok":true,"version":"0.4.0",...}`（v0.4.0 服务端与 v0.3.8 业务代码一致，仅版本号同步；运行中的旧容器仍返回旧版本号且功能正常，无需重建。预算与项目排行接口及迁移 `0005_budget.sql` 自 v0.3.6 引入） |
| 2 | HTTPS 与反代 | 任意机器 `curl -s https://pulse.example.com/health` | 返回同上 JSON（不是 502/504） |
| 3 | Read Token 有效 | `curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices` | `200`（401 = Token 错/被吊销；403 = 误用了 device Token） |
| 4 | SSE 不断流 | `curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"` | 立即输出 `retry: 5000` 与 `event: hello` 并保持连接 |
| 5 | Collector 正常 | 电脑 `token-pulse doctor`、`token-pulse status` | 云端地址可达、无 `last_error`、daemon 运行中 |
| 6 | 设备已联上云端 | `curl -s -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices` | 设备出现，`online: true`、`last_sync_at` 为最近时间、`event_count_30d > 0` |
| 7 | 看板连接正常 | App「设置 → 云端连接」 | 显示「连接正常 · 已校验云端服务与 Read Token」 |
| 8 | 数据可见与实时 | 看板概览页 / 热力图 / 设备页 | 出现该设备今日 Token 与费用；新用量在 30 秒内（一轮 daemon 扫描）出现 |

### 9. 升级、备份与恢复

**升级顺序：先 Server，再 Collector，最后看板 App/Web。** 若版本说明要求「服务端 + App 同时更新」，请两端一起升级。

> **v0.4.0 升级提示**：本版新增回执海报工作室与 iOS WidgetKit 新视觉，属于**看板端（Windows / iOS / Web）可选升级**；服务端仅同步版本号为 `0.4.0`，无接口、业务逻辑或迁移变更。云服务器若已运行 `v0.3.8` 或完成过一次 `upgrade.sh` 引导，直接执行 `bash upgrade.sh --dry-run` → `bash upgrade.sh` 即可在线升级，**无需重传 zip 或重新配置** Nginx、SSL、`.env`、数据卷与 Token。仍在 `v0.3.7` 及更早版本的部署目录尚无 `upgrade.sh`，如需版本一致请先手动上传一次 `tokenpulse-server-baota-v0.4.0.zip` 解压覆盖并执行 `bash deploy.sh`（不要删除或覆盖 `.env` 与 `backups/`），之后即可在线升级；暂不升级的旧容器继续正常工作，仅 `/health` 版本号不同。

1. **云端 Server（一键在线升级，推荐）**：
   - 部署包已包含 `upgrade.sh` 时（新装 v0.4.0，或已运行 v0.3.8 及完成过引导上传），在服务器执行：

     ```bash
     cd /www/wwwroot/token-pulse-server
     bash upgrade.sh --dry-run   # 先检查版本差异、下载 URL 与步骤（不改文件、不重启）
     bash upgrade.sh             # 升级到 GitHub Releases 最新版本
     # 指定版本：bash upgrade.sh v0.3.5
     # 国内加速：GITHUB_PROXY=https://gh-proxy.com/ bash upgrade.sh
     # 强制重拉构建：bash upgrade.sh --force
     ```

     脚本会读取 `.env` 的 `TOKEN_PULSE_PORT` 查询 `/health`（当前已是目标版本且未传 `--force` 时友好退出），下载并校验 `tokenpulse-server-baota-<tag>.zip`（结构 + 路径安全，拒绝目录穿越），停写并用只读数据卷将 SQLite 备份到 `backups/tokenpulse-<old_version>-YYYYMMDD-HHMMSS.tar.gz`（只保留最近 7 份），覆盖文件时**绝不覆盖 `.env` 与 `backups/`**，最后自动执行 `bash deploy.sh` 并等待 `/health` 返回目标版本；失败时打印恢复上一份备份的回滚命令。详见 [宝塔部署指南](deploy/baota/DEPLOY_BAOTA.md)。
   - **首次引导 / 备选：手动上传 zip**（`v0.3.7` 及更早部署目录还没有 `upgrade.sh`，首次升级到 `v0.3.8` 或更新版本需执行一次；或服务器无法访问 GitHub 时）：上传 `tokenpulse-server-baota-v0.4.0.zip` 解压覆盖 `/www/wwwroot/token-pulse-server/`（**不要删除或覆盖 `.env`**，也不要删除 `backups/`）→ `bash deploy.sh`。本版包内已带可执行 `upgrade.sh`，之后即可改用上面的在线升级命令。数据卷 `token-pulse-data` 不受影响，已签发的 Token 继续有效，看板与 Collector 无需重填，也不需要修改 Nginx / SSL 配置。
2. **每台电脑的 Collector**：拉取新代码后重新执行 `pnpm install` 与 `pnpm build`，再 `token-pulse daemon stop` → `token-pulse daemon start`。
3. **看板（v0.4.0 推荐，体验回执海报与 Widget 新视觉）**：iOS 重装新 IPA（保持同一 Bundle ID 与签名可保留 Keychain 中的 Token）；Widget 为 Swift 模板，需按 [`apps/ios_flutter/ios/WIDGET_SETUP.md`](apps/ios_flutter/ios/WIDGET_SETUP.md) 在 macOS Xcode 中添加 Widget Extension 并配置同一 App Group 后真机编译；Windows 替换新版安装包；Web 重新 `flutter build web --release` 并覆盖静态站点。
4. **仅当版本说明涉及归因/解析口径或官方定价目录升级**，才需在服务器执行 `bash repair-history.sh`，再在每台电脑执行 `token-pulse rescan --json`（详见下文「历史数据重刷」）。
5. **备份与恢复**（在服务器 `/www/wwwroot/token-pulse-server`，备份 `tokenpulse.sqlite` 及 `-wal` / `-shm`）：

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

> 使用 `upgrade.sh` 自动生成的 `backups/tokenpulse-<old_version>-YYYYMMDD-HHMMSS.tar.gz` 时，恢复前同样先 `docker compose stop token-pulse-server`，再以只读方式把 `backups` 挂载到 `/restore`，执行 `tar -xzf /restore/<备份文件名> -C /data && chown 1000:1000 /data/tokenpulse.sqlite*`，最后 `docker compose start token-pulse-server`；升级失败时脚本会直接打印完整可复制的回滚命令。

6. **修改配置**：编辑 `.env` 后执行 `docker compose up -d`（无需 `--build`）。修改 `TOKEN_PULSE_ADMIN_KEY` 不影响已签发的 Token；修改 `TOKEN_PULSE_PORT` 必须同步修改 Nginx 两处 `proxy_pass`；修改 `CORS_ORIGIN` 后执行 `docker compose up -d` 让容器按新环境变量重建。

### 10. 联动故障定位表

| 现象 | 最可能原因 | 处理 |
| --- | --- | --- |
| 浏览器访问域名返回 502 / 504 | 容器未启动、端口不一致或 `proxy_pass` 写错 | `docker compose ps`、`docker compose logs --tail=100 token-pulse-server`、`curl http://127.0.0.1:8787/health`；改过端口则同步 Nginx 两处 `proxy_pass` 后 reload |
| SSE 不实时刷新，或 `curl -N` 几秒后断开 | Nginx 未粘贴 SSE 专用 `location`，或缓冲未关闭 | 粘贴 `nginx-baota-snippet.conf` 的 `stream/live` 段并 reload；确认 `proxy_buffering off` 等项；检查 EventSource URL 是否带 `?token=<READ_TOKEN>` |
| 浏览器报 CORS，但 `curl` 正常 | `CORS_ORIGIN` 未包含浏览器页面来源 | 在 `.env` 填页面来源（不带路径/末尾斜杠），`docker compose up -d` |
| 看板提示 Read Token 无效或连接失败（401/403） | Token 粘贴错（带 `Bearer`、引号、空格）、用了 device Token、Token 被吊销，或用了明文 `http://` | 只粘贴 `tp_rd_…` 本体；用验收清单第 3 步 curl 确认 200；iOS 必须用 HTTPS 域名 |
| 看板「连接正常」但没有数据 | Collector 未运行/未绑定/扫描不到事件，或还没到下一轮上报 | 电脑上 `token-pulse status` 看 daemon 与 `last_error`；`token-pulse scan --once --dry-run --json` 看适配器；`/api/v1/devices` 看 `online: true` 与 `event_count_30d`；等一轮（≤30 秒）或下拉刷新 |
| 设备一直显示离线 | daemon 未启动、电脑重启后未自启、配置被清 | `token-pulse daemon start`；按「Collector 开机自启」注册系统任务；检查 `~/.token-pulse/daemon.log` |
| `rescan` 报 `EBUSY` | `collector-state.sqlite` 仍被 daemon 或其他进程打开 | `token-pulse daemon stop`，等 2–3 秒重试；关闭占用该文件的其它进程 |
| 更新后仍是旧行为/旧界面 | 镜像未重建、App 未更新、浏览器缓存 | `docker compose ps` 确认新容器；看板强刷或重启；确认是否两端都要升级 |
| 构建卡在 `apt-get` 或 npm 拉包失败 | 国内镜像慢或镜像缺包 | 默认已配置阿里云 APT 与 npmmirror；可在 `.env` 设置 `APT_MIRROR` / `NPM_REGISTRY`（缺包时用 `https://registry.npmjs.org`），用 `docker compose build --progress=plain` 查看细节；Docker Hub 拉基础镜像慢请配置镜像加速 |

更多宝塔问题（Q1–Q12）见 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)，日常排障（7.1–7.8）见 [`docs/RUNBOOK.md`](docs/RUNBOOK.md)。

### 11. 安全边界提醒

- 安全组只开 `80/443`，不要把 `8787` 暴露到公网；`.env` 权限保持 `600`，Admin Key 不出现在聊天记录、命令行参数或仓库里。
- 生产环境全程 HTTPS：iOS ATS 会拦截明文 HTTP；SSE 的只读 Token 以 `?token=` 出现在 URL 中，Nginx 已对 `stream/live` 关闭 `access_log`，请保持该项并定期轮换为 Web 单独签发的 Read Token。
- 每台电脑一个 device Token、每个看板/Web 一个 read Token；Token 明文只在签发时显示一次，服务端只存哈希。Collector 只访问你配置的自有云端，不调用任何 AI 厂商接口。

## Collector 开机自启

先完成 `token-pulse init` 与 `pnpm --filter @token-pulse/collector build`，并 `token-pulse daemon stop` 停止手动启动的守护进程；下列配置直接以**前台 `daemon run`** 方式交给系统托管（PID 文件与日志仍写入数据目录）。请把 `<user>`、`<repo>`、Node 路径替换为实际值。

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

- 看板支持 5 种外观：跟随系统、Porcelain Frost（浅色）、Obsidian Glass（深色）、Obsidian Neon（黑曜石黑 + 荧光粉）与自定义调色盘；偏好持久化到 `tp_ui_theme`，琉璃光效持久化到 `tp_ui_liuli`，动效尊重系统「减弱动态效果」。
- **灵动岛声效与 iPhone 触感**：展开/收起用量灵动岛、切换日卡/月卡、导出卡片成功时播放克制的轻提示音；5 种琉璃光效各自对应一段专属音色与 **Core Haptics** 定制节奏（瞬态轻点 + 连续振动，与水滴/极光/星云/日曜/霓虹的音效节拍对齐）。iPhone 上可在「设置 → 声效与触感」分别开关声效/触感、选择轻柔/标准/沉浸三档强度并试听；偏好持久化到 `tp_ui_sound` / `tp_ui_haptic` / `tp_ui_haptic_strength`。声效使用 `AVAudioSession.ambient`，遵循系统静音开关并与其他音频混播；Core Haptics 不可用时回退系统 UIImpact/UISelection/UINotification 反馈。Web 端在支持的浏览器使用系统振动，Windows 仅播放声效。
- **用量回执海报工作室**：保留原有「干净回执版」为默认模板（日卡 / 月卡，新增周卡，右上角带小尺寸 TokenPulse 琉璃棱镜 Logo），并新增「汇总海报」模板：同一张黑曜玻璃回执内整合新品牌 Logo、周期总 Token 与估算费用、迷你 PulseTrace 趋势、Top 3 Harness 与 Top 3 Model 占比细条、Cache 命中率与省钱金额，支持周报（近 7 天）与月报（本月 1 日至今）。两种模板均可一键复制或下载 3× 透明圆角 PNG（桌面 / Web / iOS）；导出瞬间自动隐藏按钮与模板切换控件，快照不出现设备名、域名、Token 等敏感信息。海报仅使用 `context.palette` 与现有琉璃设计 Token，在 5 套主题下保持清晰可读。
- 真机调试：用 Xcode 打开 `apps/ios_flutter/ios/Runner.xcworkspace`，在 Runner target 的 Signing & Capabilities 选择自己的 Team 并修改唯一 Bundle ID（如 `com.example.tokenpulse`），连接 iPhone 后 `flutter run --release`。
- 桌面与锁屏小组件：Flutter 每次刷新后通过 `home_widget` 写入 App Group 共享快照（今日总 Token、今日费用、Cache 命中率、Top 1 Harness、Top 1 Model）；`ios/TokenPulseWidget/TokenPulseWidget.swift` 提供 SwiftUI WidgetKit 模板：Small / Medium 采用 **Obsidian Neon** 深黑曜渐变（#050509 → #0C0812）、荧光粉指标（#FF2E93 / #FF6EB8）、紫罗兰微光（#6C4BD8）、1px 玻璃边框与微弱脉冲装饰线，浅色下自动切换 Porcelain Frost 对应配色；锁屏与 StandBy 新增 **accessoryCircular**（环形显示今日 Cache 命中率，命中率缺失时显示今日 Token 简写，不伪造进度）与 **accessoryRectangular**（两行：今日总 Token · 估算费用 / Top 1 模型），关键数值随系统着色与单色渲染保持清晰。组件只读 App Group 快照、不发网络请求。主 App 与 Widget Extension 需使用同一个 App Group ID，步骤见 [`apps/ios_flutter/ios/WIDGET_SETUP.md`](apps/ios_flutter/ios/WIDGET_SETUP.md)。
- iOS ATS 默认拦截明文 HTTP（非 localhost），云端请配置 HTTPS。

## GitHub Actions 与版本发布

- **无签名 IPA**：[`.github/workflows/ios-ipa.yml`](.github/workflows/ios-ipa.yml)，推送到 `main` 且改动 `apps/ios_flutter/**` 时自动运行，或在 Actions 页手动触发；产物为 Actions Artifacts 中的 `TokenPulse-unsigned-ipa`（保留 30 天）。这是未签名 IPA，可用 AltStore / Sideloadly 以个人 Apple ID 重签安装（免费账号 7 天有效），或用自有证书重签。
- **IPA 不内置云端预设**：App 默认 `baseUrl` / `readToken` 为空，工作流不注入任何 `--dart-define` 或 Secrets，打包后还会扫描 `Runner.app` 确认不含 `tp_rd_` / `tp_dev_` Token 或云端环境变量。你在手机上已经填好的地址与 Token 保存在 iOS 本地安全存储中（升级或重装时可能被系统保留），不属于安装包；新用户首次打开需自行填写自己的服务器地址与 Read Token。
- **版本发布**：[`.github/workflows/release.yml`](.github/workflows/release.yml)，推送 `v*` 标签（如 `git tag v0.4.0 && git push origin v0.4.0`）自动触发：Node 构建与全部测试 → 无签名 IPA → 宝塔部署包 → Windows 免安装 ZIP 与 Setup exe（`windows-latest` 上由 `scripts/build_windows_bundle.py` 构建）→ 发布 GitHub Release，上传 `TokenPulse-unsigned-<tag>.ipa`、`tokenpulse-server-baota-<tag>.zip`、`TokenPulse-v<version>-windows-x64-portable.zip` 与 `TokenPulse-v<version>-windows-x64-setup.exe`。Release 说明来自 `.github/release-notes/<tag>.md`。
- **当前版本**：`v0.4.0`（根 `package.json` 与 `packages/{shared,server,collector}/package.json` 为 `0.4.0`，Flutter 应用 `pubspec.yaml` 为 `0.4.0+11`），说明见 `.github/release-notes/v0.4.0.md`。
- **本地发布归档**：`dist/` 已被 `.gitignore` 忽略、不提交到仓库。需要留存历史安装包时运行 `python scripts/backup_releases.py`：脚本会把所有已发布 Release 的附件镜像到 `dist/archive/<tag>/` 并生成 `SHA256SUMS.txt`，同时把 `dist/` 根目录的历史本地构建按版本归入 `local-builds/` 或 `local-misc/`。
- 计费提示：公开仓库的 GitHub-hosted 标准 runner 免费；私有仓库使用 `macos-*` runner 按 10 倍分钟数计费。

## 安全与隐私边界

- 绝不读取系统 Keychain / Credential Manager；不采集或上传 API Key、OAuth Token、Cookie、邮箱。
- 不采集 Prompt、模型回复、代码片段、项目绝对路径；`session_hash` / `project_hash` / `device_id` 均由每设备独立 Salt（`~/.token-pulse/config.json`，永不上报）做 SHA-256 后使用。项目排行仅展示 `project_hash` 的匿名短标签，本机备注永不上报。
- Collector 不向任何 AI 厂商发起 HTTP 请求，只访问用户配置的自有云端 `server_url`。
- 服务端仅保存 Token 的 SHA-256 哈希；Admin Key 只存在于环境变量；仓库当前受控文件与发布物不包含任何真实域名、服务器地址、密码、Token 或密钥。部署时请把自己的域名、IP、Admin Key、Device/Read Token 只保存在服务器 `.env` 或本地私有笔记中，不要写进 README、截图、Issue 或 PR。
- Web 端 `EventSource` 无法自定义请求头，只读 Token 会以 `?token=` 出现在 SSE URL 中；请通过 HTTPS 访问，为 Web 单独签发可吊销的 Read Token，并避免在反向代理访问日志中记录查询串。
- 自动化测试会向测试日志注入模拟 `sk-ant-...` Key、Prompt 文本与敏感路径，断言 Collector 的待上报 Payload 与本地状态绝不包含上述敏感串（`packages/collector/test`）。
- **提交前自检**：运行 `pnpm scan:secrets`（即 `node scripts/check_secrets.mjs`），同时扫描全部已跟踪文件与 Git 历史 blob；加 `--no-history` 只扫当前工作树。它会拦截 `.env`、`local-secrets/`、`scripts/local-debug/`、数据库/私钥/个人笔记等禁止入库的路径，以及私钥块、`tp_*`/`sk-*` Token、云厂商 Key、URL 内嵌密码与 Windows 个人路径；只报告位置与规则，不回显匹配内容。可选 CI 模板见 [`docs/ci/secret-scan.yml`](docs/ci/secret-scan.yml)：复制为 `.github/workflows/secret-scan.yml` 后，会在 push 到 `main`、Pull Request 与手动触发时自动运行。
- **仅本地生效的私有拒绝词表**：在仓库根目录新建被忽略的 `local-secrets/denylist.txt`（每行一个字面词条，`#` 开头为注释），可加入自己的真实域名、服务器 IP、用户名等；扫描器命中时仅输出条目编号，该文件永不上传。
- **`.gitignore` 已排除** `.env` / `.env.*`（保留 `.env.example`）、`local-secrets/`、`scripts/local-debug/`、`*.sqlite*`、`*.db`、`backups/`、`*.log`、`__pycache__/` 与本地个人笔记草稿。
- **怀疑泄露时**：按 [`SECURITY.md`](SECURITY.md) 立即轮换对应的 Admin Key / Device Token / Read Token / SSH 密钥，并把已推送过的密钥视为已泄露；清理 Git 历史不能替代轮换。

## 常用验证命令

```bash
pnpm --filter @token-pulse/shared test && pnpm --filter @token-pulse/shared typecheck
pnpm --filter @token-pulse/collector test && pnpm --filter @token-pulse/collector typecheck
pnpm --filter @token-pulse/server test && pnpm --filter @token-pulse/server typecheck
cd apps/ios_flutter && flutter analyze && flutter test
```

## 已知限制

- **成本为估算**：默认 catalog 内置归一化规则、模型费率与厂商表，费率同步自各厂商公开定价页（部分国内厂商按汇率折算 USD）；估算成本不是订阅账单，按 Credits 计费的套餐只统计 token 量并按官方 API 目录价估算。长上下文加价分档、部分模型缓存费率、限时折扣与 Batch/Flex/Priority 折扣等未建模，超出边界时金额可能偏离官方账单；新模型可通过 `PUT /api/v1/config/catalog` 或手机端 Catalog 编辑器补充。
- **`vendor_map.multiplier` 只影响 Collector 本地参考估算**；服务端按 catalog 定价表权威重算成本。要体现中转站倍率，请在定价表 `pricing.<canonical_model>.vendors.<vendor>` 配置专属费率。
- **厂商归因**：`vendor_map` 能覆盖未知域名与私人中转；未配置时 `relay-custom` 仅表示无法归类的第三方中转，不冒充官方。
- **Token 口径**：`input` 不含 cache read/write；`output` 含 reasoning；`total = input + output + cache_read + cache_write`，缺明细时保留上报总值并标 `is_unclassified_breakdown`。
- **旧事件不会随服务端升级自动改写解析结果**：归因/解析口径升级后需按「历史数据重刷」执行 `repair-history.sh` + 各电脑 `token-pulse rescan --json`；仅调价/补费率无需清库重扫。
- **非内置 Harness**：可通过 `harness add --adapter <builtin> --path <glob>` 复用内置解析器，或用 `ingest-hook` 实时推送；日志格式不兼容时需新增适配器。
- **归一化规则**：默认 patterns 区分大小写（`cleanModelName` 会先转小写）；自定义规则如匹配原始大小写文本请显式加 `flags: "i"`。
- **无签名 IPA** 需自行重签安装；WidgetKit 真机运行需在 Xcode 配置自己的 Team、Bundle ID 与 App Group；GitHub Actions 产出的 IPA 默认只含主 App。
- **Web 端**：运行时需按上文配置 `CORS_ORIGIN` 与 HTTPS；浏览器 `EventSource` 无法读取 401 响应体，SSE 鉴权失败统一下发为连接错误并自动重连；Web 安全存储由浏览器 WebCrypto / 本地存储实现，不等同于 iOS Keychain。
- **主题**：Obsidian Neon 与自定义调色盘在保存时从主色/强调色/辅色/背景派生整套语义色并按 WCAG 对比度选择前景色；极端配色仍可保存预览，文字可读性由派生算法尽力保证。

## 历史数据重刷（厂商归因 / 解析口径升级后）

服务端启动时会自动替换未改动过的旧默认 catalog，并按事件时间档重算历史事件的计价档位与金额；通过 API/App 编辑过的目录会保留，`PUT /api/v1/config/catalog` 更新后同样重算金额。**厂商归因与事件解析结果不会随服务端升级自动改变**：需要删除服务器上的用量事件，再让 Collector 从本地日志全量重扫上传（事件 `event_id` 不变）。

```bash
# 在云服务器上进入部署目录（发布包解压目录 / 宝塔站点目录）并执行 bash deploy.sh 重建启动后
bash repair-history.sh                 # 重置内置 catalog + 删除所有设备的 usage_events（保留设备、Token、审计日志）
# 只处理某台设备：bash repair-history.sh --device <device_id>
# 保留当前 catalog，只删事件重扫：bash repair-history.sh --keep-catalog
```

随后在**每台采集端**执行：

```bash
token-pulse rescan --json    # 自动停止 daemon → 删除 collector-state.sqlite* → 全量重扫并上传 → 重新启动 daemon
```

重扫完成前看板可能为空，属正常；日志较多的设备首轮扫描+上传需要数秒到数十秒。
