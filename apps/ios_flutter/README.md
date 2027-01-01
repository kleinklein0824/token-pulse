# TokenPulse iOS（Flutter）

TokenPulse 的 iOS 客户端：一个面向个人开发者的 AI Token 计量仪表盘，读取 Phase 1 云端聚合服务的只读 API，展示今日用量、24 小时趋势、年度热力图、Harness 排行、模型 × 厂商对比矩阵，并支持在线编辑厂商别名与自定义模型单价、管理开发机设备，以及把今日快照推送到主屏幕 WidgetKit 小组件。

> 设计文档：仓库 `docs/DESIGN.md` §9（API 契约）与 §13（Flutter iOS 与 WidgetKit 契约）；JSON 字段与 `packages/shared/src/api.ts` / `types.ts` 完全对齐（snake_case，客户端不做字段重命名）。
>
> 日常启动、Read Token 保存位置与排障见 [`docs/RUNBOOK.md`](../../docs/RUNBOOK.md)。

## 功能概览

| Tab | 内容 |
| --- | --- |
| **概览 Overview** | 顶部**用量灵动岛**（紧凑胶囊，点击后以顶层全屏模糊蒙版弹窗打开，卡片顶部竖直排版并可滚动；日卡 / 月卡切换，金属流光边框与扫光，右上角可刷新、**复制卡片图片 / 下载 PNG**，点击遮罩 / 关闭 / 切 Tab 收起；弹出时按所选「琉璃光效」从卡片后方扩散无框柔光云雾 2.8 秒（5 款可选 + 关闭，设置页选择并持久化），减少动效时跳过；键盘弹出或未配置时隐藏）、今日 Token 总量与估算成本大数字（等宽数字）、“今日脉冲”趋势线、24 小时消耗折线图、全局 Cache 命中率刻度环、输入/输出比例、Token 构成堆叠条、未分类 Token 提示、**用量四指标**（总输入 / 总输出 / Cache 读取 / Cache 写入，带 ⓘ 口径说明与四项合计对账）、**每小时 / 每日 Cache 命中率柱状图**（点选查看读取 / 提示侧）、**模型用量排行 Top 5**、活跃 Harness 胶囊（带品牌 Logo）、**可切换年份的** GitHub 风格热力图（年份来自 `/heatmap/years`，接口不可用时回退最近 6 年）。前台时通过 SSE `/stream/live` 监听 `usage` 事件并防抖刷新，断线指数退避重连，App 退到后台时暂停；恢复前台或收到 SSE 事件时检查时区偏移并自动按新偏移刷新。 |
| **Harnesses** | 调用 `/matrix/harness-overview` 展示总览与 **Harness 用量构成**（堆叠占比条 + 图例），以及各 Harness 消耗排行（Token 占比、成本、Cache 命中、Top 模型/厂商、品牌 Logo）；点击进入 `/harnesses/:id` 详情：`/summary?harness=` 趋势与缓存、该 Harness 的 models/vendors 分布（带厂商 Logo），以及用 `/matrix/model-vendors` 交叉展示的跨厂商对比。 |
| **Models × Vendors** | 默认「按模型统一统计」：调用 `/matrix/model-overview`，先显示 **模型用量构成**（归一化模型占比）再展示每个 canonical_model 的总 Token、成本、家族、实际厂商数/Harness 数，并在模型卡片内精确列出该模型用过的各厂商 Token 与占该模型比例（厂商带品牌 Logo）；点击模型进入 `/models/:canonicalModel` 跨厂商对比矩阵（`/matrix/model-vendors?canonical_model=&range=`：厂商份额带、堆叠柱状图、Token 占比、Cache 命中率、等效每百万 Token 成本、来源 Harness、`provider_type` 徽标）。切换「按厂商统计」调用 `/matrix/vendor-overview`，先显示 **厂商用量构成** 再展示各厂商总 Token/成本/占比、模型数与 Harness 数，并精确拆出该厂商下各模型的 Token 与占该厂商比例（点模型同样进入矩阵页）。两视角均随 `RangeSelector` 刷新、离线回退缓存快照。 |
| **设置与设备 Settings & Devices** | 配置云端 URL 与 Read Token（`flutter_secure_storage`，保存前用 `/devices` 校验，可清除/切换）；本机 / 云端模式切换与一键拉起本机服务；外观与主题工作台、**琉璃光效**（流光溢彩 / 极光幻彩 / 星云星尘 / 暖阳金辉 / 霓虹脉冲 / 关闭，点击即预览并持久化，可手动重播）；选择时间范围（today / 7d / 30d）；查看设备在线状态、最后同步/心跳时间、平台、collector 版本、已启用 Harness、30 天事件数；在线编辑 Catalog（`GET/PUT /config/catalog`：exact 别名增删改、新增 canonical_model 定价、编辑默认费率与厂商价格覆盖，保存确认与 409 版本冲突处理，PUT 请求体严格为 `{normalization, pricing}` 并带 `If-Match` 版本号）；手动触发同步与清理本地缓存。 |

## 环境要求

- Flutter SDK 3.44.x（Dart ≥ 3.12，见 `pubspec.yaml`）；Windows / macOS 均可运行 `flutter pub get`、`flutter test`、`dart analyze`。
- 构建/运行 iOS App 需要 macOS + Xcode 15 或更新版本（iOS 最低版本 16.0）。本仓库在 Windows 上生成，`ios/` 下的工程配置与 Widget 模板已就绪，但未在 Xcode 中编译验证（见“已知限制”）。
- 连接真实数据需要 Phase 1 的 TokenPulse 服务端（`packages/server`，默认端口 8787）或任何兼容 §9 契约的服务端。

## 快速开始

在 `apps/ios_flutter` 目录执行：

```bash
flutter pub get
flutter test                 # 单元测试 + Widget 测试
dart analyze lib test        # 或 flutter analyze
```

运行 App：Web（Chrome / Edge）与 Windows 桌面在 Windows 上即可运行；iOS 需 macOS + Xcode 或连接 iOS 设备 / 模拟器：

```bash
flutter devices              # 列出可用设备（chrome / edge / windows / iPhone 模拟器 …）
flutter run -d chrome        # Web（Chrome）；Edge 用 -d edge
flutter run -d windows       # Windows 桌面本地预览（无需 macOS）
flutter run -d <iphone-id>   # iOS 模拟器 / 真机
flutter build web --release  # Web 生产构建，输出 build/web
flutter build ios --no-codesign   # 仅验证 Dart 侧 iOS 构建，不含 Widget Extension
```

### VSCode 规范启动

仓库根目录与 `apps/ios_flutter/` 各有一份 `.vscode/launch.json`（`type: dart`）。在 VSCode 的 **运行和调试** 面板顶部下拉菜单中选择配置再按 F5，而不是直接按 F5 使用默认自动配置：

| 配置 | 行为 |
| --- | --- |
| `TokenPulse · Chrome (Web)` | 固定端口 5273 启动 Chrome，`--web-browser-flag=--user-data-dir=${workspaceFolder}/.dart_tool/tp-chrome-profile` 持久化浏览器配置（令牌只填一次） |
| `TokenPulse · Edge (Web)` | 固定端口 5273 启动 Edge，配置目录 `.dart_tool/tp-edge-profile` |
| `TokenPulse · Windows 桌面` | 启动 Windows 桌面本地预览 |
| `TokenPulse · 设备选择器（iPhone 模拟器 / 其他浏览器）` | 不锁定设备，使用状态栏当前选中的设备 |

根目录的配置带 `"cwd": "apps/ios_flutter"`，因此无需手动切换工作目录；若用 VSCode 直接打开 `apps/ios_flutter`，使用该目录下的配置即可。首次使用若看不到配置，请确认已安装 **Flutter / Dart-Code** 扩展并重新加载窗口。固定端口 5273 便于配置服务端 CORS；持久化浏览器配置目录必须是绝对路径（使用 `${workspaceFolder}` 变量解析，相对路径会导致 Chrome 启动失败）。直接执行 `flutter run -d chrome` 会使用随机端口和临时浏览器配置：页面来源不在旧服务端 `CORS_ORIGIN`（`http://localhost:5273`）内会显示「无法连接服务器」，且关闭窗口后令牌丢失。

### Web 版（Chrome / Edge）

- 首次在浏览器中打开后，进入 **设置与设备 → 云端连接**，云端地址填服务端地址（例如 `http://127.0.0.1:8787`，会自动补全 `/api/v1`），Read Token 粘贴只读 Token 并保存。Web 端配置存储使用 `flutter_secure_storage` 的 Web 实现（浏览器 WebCrypto / 本地存储）。
- **服务端必须允许跨域**：启动服务端时设置 `CORS_ORIGIN`，例如本地开发用 `CORS_ORIGIN=http://localhost:5273,http://localhost:*`（`http://localhost:*` 放行本机任意端口，兼容随机端口调试；仅本机可临时用 `*`）；生产环境写明确的 HTTPS 来源并重启服务端。未配置或当前页面来源不在白名单时，浏览器会拦截请求，Web 端显示「无法连接服务器」（并提示检查 CORS 与 5273）。
- Web 端 SSE 通过浏览器 `EventSource` 连接 `GET /api/v1/stream/live?token=<read_token>`；`EventSource` 不能自定义请求头且无法区分 401，鉴权失败会以连接错误呈现并自动退避重连。请通过 HTTPS 提供页面并避免代理日志记录查询串。
- 界面可直接在 Chrome 设备工具栏切换到手机视口预览；桌面宽屏下内容自动居中。浏览器标签页标题、favicon 与 PWA manifest 使用 TokenPulse 品牌图标（黑曜底 + 霓虹粉脉冲折线），启动时显示品牌加载遮罩直至 Flutter 首帧绘制完成。
- 品牌图标由 `tool/generate_brand_icons.py`（Pillow + numpy）生成，产出 `web/favicon.png`、`web/icons/*`、iOS `AppIcon.appiconset/Icon-App-*.png` 与 `windows/runner/resources/app_icon.ico`；重新生成后无需手改配置。

### Windows 本地预览（无需 iPhone / macOS）

项目已包含 `windows/` 桌面端目标，用于在 Windows 上快速验证界面与交互（正式交付目标仍是 iOS）：

```powershell
flutter pub get
flutter run -d windows
```

- 需要 Visual Studio 2022 的「使用 C++ 的桌面开发」工作负载；可用 `flutter doctor` 确认 Visual Studio 一项为 √。
- 在 VSCode 中选择 `TokenPulse · Windows 桌面` 配置再按 F5；或直接运行已构建的 `build/windows/x64/runner/Debug/token_pulse.exe`。
- 本地服务端监听 `http://127.0.0.1:8787` 时，App 设置页的云端地址填 `http://127.0.0.1:8787` 即可（Windows 桌面端不受 iOS ATS 与本地网络权限弹窗限制）。

### 本机模式（零部署）与桌面一键启动

- 电脑上先构建仓库（`pnpm build`），再运行 `node packages/collector/dist/cli.js local`（或 `pnpm local`）：同一进程启动仅监听 `127.0.0.1:8787` 的本机 Server、SQLite 与 Collector 扫描循环，自动生成本机 Token 并托管 `build/web` 看板（详见仓库根 `README.md` 的「零部署本机模式」）。
- 默认纯本机；若本机已有云端模式生成的 `~/.token-pulse/config.json`、`local.json` 保存过同步目标，或设置了 `TOKEN_PULSE_CLOUD_SYNC_URL` / `TOKEN_PULSE_CLOUD_SYNC_TOKEN`，`token-pulse local` 会自动进入混合同步：本机 SQLite 仍是主存储，事件按 `event_id` 幂等补传到云端，断网时保留待传并在后续轮次重试，云端 Catalog 版本更高时会回写本机；云端故障不影响本机看板。也可用 `--cloud-url` / `--cloud-token` 显式指定（保存到 `local.json`），或用 `--no-cloud-sync` 在本次启动强制纯本机。桌面应用自动拉起后端时不带额外参数，因此已有云端配置的电脑会默认启用混合同步。
- **Windows 桌面应用**启动时会自动识别启动依赖（Node.js 按 `TOKEN_PULSE_NODE` → PATH → 常见安装目录查找），并探测、拉起本机后端（仓库中的 `packages/collector/dist/cli.js local --no-open --port 8787`，可用 `TOKEN_PULSE_LOCAL_CLI` 指定 CLI，或把 `cli.js` 放进可执行文件旁 `local-backend/`，或让 PATH 中有 `token-pulse`）。后端已运行则直接复用、不重复启动；每 10 秒守护一次，后端意外退出会自动重启；退出应用时仅关闭由自己启动的后端（CLI 通过 `--parent-pid` 感知父进程退出后自动结束）。
- 在 **设置与设备 → 数据来源** 切换「本机模式 / 云端模式」：两套配置同时保存、互不覆盖。本机模式下点击「一键拉起本机服务」即自动拉起/复用本机后端并完成配对与校验；Web 开发模式（`localhost:5273`）通过本机启动助手 `http://127.0.0.1:8790` 的 `POST /launch` 拉起服务（VS Code 运行配置的 `TokenPulse: 启动本机启动助手` 任务或 `pnpm run local:helper` 会启动它，也可直接 `pnpm run dev:web`）；助手还会在检测到 `~/.token-pulse/config.json` 且云端 collector daemon 未运行时自动 `daemon start`。也可点击「自动发现本机服务」调用本机 `GET /api/v1/local/pair` 自动取得地址与只读 Token 并校验（Web 页面走同源，Windows 访问 `http://127.0.0.1:8787`）；后端连接状态行显示「桌面应用已启动并守护本机后端（127.0.0.1:8787）」「已拉起本机后端并连接」或「已连接到正在运行的本机后端（127.0.0.1:8787）」。
- 纯本机模式下数据只在当前电脑可见；手机远程查看可开启混合同步后切到云端配置档，或自行在同一局域网把本机端口经反向代理暴露给手机。
- 构建提示：Windows 桌面构建（CMake/MSBuild）对含中文的工作区路径可能报 `Unable to read file ... app.dill` 编码错误；将仓库放到纯 ASCII 路径，或用 `New-Item -ItemType Junction -Path C:\tp-build -Target <仓库路径>` 建立 ASCII 目录联接后在该目录构建即可。

## 连接 Phase 1 的 seed-mock 服务

1. 在仓库根目录安装依赖并启动服务端（需要 Node.js ≥ 20 与 pnpm；`TOKEN_PULSE_ADMIN_KEY` 必填，请自行生成足够长的随机串）：

   ```powershell
   pnpm install
   $env:TOKEN_PULSE_ADMIN_KEY = "<your-long-random-admin-key>"
   pnpm dev:server        # 默认监听 0.0.0.0:8787（可用 PORT 覆盖）
   ```

   macOS / Linux 使用 `export TOKEN_PULSE_ADMIN_KEY=...`。数据库默认位于 `packages/server/data/tokenpulse.sqlite`（`DATABASE_PATH` 可覆盖）。

2. 另开终端写入 30 天模拟数据（4 Harness × 3 canonical_model × 4 厂商）：

   ```powershell
   pnpm seed:mock -- --server http://127.0.0.1:8787 --admin-key "<your-long-random-admin-key>" --days 30
   ```

   可选参数：`--seed <n>`（可复现随机数，默认 42）、`--read-token <tok>`（复用已有只读 Token）。脚本结束时会打印 `read token: <token>`（首次运行会创建新的只读 Token），请复制它。

3. 在 App 中打开 **设置与设备 → 云端连接**：
   - **云端服务地址**：模拟器填写 `http://127.0.0.1:8787`（保存时自动规范化为 `http://127.0.0.1:8787/api/v1`；也可直接填写带 `/api/v1` 的地址）。
   - **Read Token**：粘贴第 2 步打印的只读 Token。
   - 点击 **保存并校验**：客户端会用该地址与 Token 请求 `GET /api/v1/devices`，成功后保存到系统安全存储（Keychain / Windows 上的安全存储）并立即加载各 Tab；失败会在状态条与 SnackBar 中提示原因（401、超时、网络错误等）。
   - 真机调试时 `127.0.0.1` 指向手机自身，请改用运行服务端的电脑的局域网 IP（例如 `http://192.168.x.x:8787`），确保手机与电脑同一网络、防火墙允许 8787 端口，并在首次连接时允许“本地网络”权限弹窗。`ios/Runner/Info.plist` 已为开发场景开启 `NSAllowsLocalNetworking`；生产环境请使用 HTTPS。

4. 保存后回到 **概览** 即可看到今日用量；前台时顶部状态胶囊显示「实时」（SSE 已连接），SSE `usage` 事件到达后约 700ms 防抖刷新。

## 目录结构

```text
apps/ios_flutter/
├─ lib/
│  ├─ main.dart / app.dart              入口、ProviderScope（注入 SharedPreferences）、MaterialApp.router
│  ├─ core/
│  │  ├─ constants/app_constants.dart   API 前缀、超时、存储键、Widget 快照键、Harness 显示名
│  │  ├─ errors/api_exception.dart      统一错误模型与 Dio 错误映射（401/409/超时/网络/解析；网络错误判定走 io_errors 条件导出，Web 安全）
│  │  ├─ errors/io_errors.dart          平台网络错误判定（io: SocketException/HttpException；web: 恒为 false；条件导出）
│  │  ├─ formatters/formatters.dart     formatInt/Compact/Usd/Percent/RatePerMtok/日期时间与相对时间
│  │  ├─ network/api_client.dart        Dio 封装：baseUrl + Bearer Token + 15s 超时 + 查询参数压缩
│  │  ├─ network/sse_core.dart          SSE 解析核心（event:/data:/id/retry/注释，忽略未知事件；纯 Dart 跨平台）
│  │  ├─ network/sse.dart               SSE 条件导出（io/web）+ 事件、错误模型
│  │  ├─ network/sse_client_io.dart     IO 平台 SSE 客户端（Bearer 头、退避重连、401 解析）
│  │  ├─ network/sse_client_web.dart    Web 平台 SSE 客户端（EventSource + ?token=）
│  │  ├─ storage/config_store.dart      AppConfig + SecureConfigStore（flutter_secure_storage）+ URL 规范化
│  │  └─ theme/                         app_theme.dart（AppPalette 浅 Porcelain Frost / 深 Obsidian Glass / 霓虹黑曜与 ThemeData）、theme_presets.dart（预设、ThemeSpec、调色板派生、JSON 编解码与对比度工具）
│  ├─ data/                             纯 Dart 层（不 import Flutter）
│  │  ├─ models/                        Summary / ModelVendors / ModelOverview / VendorOverview / HarnessOverview / Heatmap / Devices / Catalog 等 fromJson/toJson
│  │  ├─ cache/snapshot_cache.dart      SharedPreferences 快照缓存（含 fetched_at；不含 Token）
│  │  └─ repository.dart                调用各端点、成功写缓存、网络失败离线回退并标记 stale、Catalog PUT、配置校验
│  ├─ providers/                        Riverpod：配置、时间范围、筛选、各 Tab 数据（含 modelOverviewProvider / vendorOverviewProvider）、SSE 实时刷新控制、timezone_provider（检测系统时区偏移变化并触发刷新）、theme_provider（主题状态与 tp_ui_theme 持久化）、liuli_provider（琉璃光效选择与预览计数）
│  ├─ services/widget_bridge.dart       WidgetSnapshot 构建 + home_widget 写入（App Group）
│  ├─ router/app_router.dart            GoRouter：StatefulShellRoute 4 Tab + /harnesses/:id + /models/:canonicalModel + /settings/catalog
│  ├─ features/                         页面：overview（含 overview_summary / overview_trend_card / overview_metrics_panel / overview_cache_rate_card / overview_top_models_card）、harnesses、models（models_page 双视角 + model_vendor_matrix_page）、settings（含 catalog_rows / catalog_dialogs）、shell、theme（theme_workbench 主题工作台、custom_palette_editor、color_picker_dialog）
│  ├─ features/usage_island/usage_island.dart  顶部紧凑胶囊 + 顶层蒙版弹窗（日卡 / 月卡、竖直排版、金属流光扫光、复制 / 下载卡片图片）
│  ├─ core/theme/liuli_style.dart       琉璃光效 5 款风格定义、色板解析与色块色
│  ├─ services/card_exporter.dart       卡片 PNG 导出（RepaintBoundary 3× 截图、复制剪贴板 / 下载，条件导入 IO / Web / stub）
│  ├─ widgets/rim_wave.dart             无框柔光扩散 CenterRimWave（按风格调参）、AppScreenRim 与自动预览 LiuliPreview
│  ├─ services/local_launcher_client.dart / local_backend_web.dart  Web 开发模式调用本机启动助手拉起后端
│  ├─ brand/brand_registry.dart         Harness 36 + 厂商 28 的品牌元数据（monogram、品牌色、资产路径、是否回退）
│  ├─ widgets/brand_logo.dart           BrandLogo.harness / BrandLogo.vendor（SVG/PNG，失败回退 monogram）
│  └─ widgets/                          GlassCard（hero/standard/inset 三档）、TabularNumber、PulseTrace、GaugeRing、ShareBar/StackedShareBar/VendorShareRibbon/ShareDistributionCard、StatusPill/PulseDot、GlassSegmentedControl、ThemeButton、DetailHeader、图表（含 CacheHitBars）与状态视图
├─ assets/brands/                       harness/（36）与 vendor/（28）品牌图标、manifest.json、SOURCES.md（来源 / 许可 / 商标声明）
├─ ios/                                 Flutter iOS 模板 + Runner.entitlements + TokenPulseWidget/ 模板 + WIDGET_SETUP.md
├─ web/                                 index.html（品牌启动遮罩、PWA meta）、manifest.json、favicon 与 icons/（由 tool 生成）
├─ tool/generate_brand_icons.py         品牌图标生成脚本（Pillow + numpy）；brand_icon_preview.png 为 512 预览图
├─ .vscode/launch.json                  VSCode 调试配置（Chrome/Edge/Windows/设备选择器）
└─ test/                                模型解析、缓存、Repository（Dio 自定义适配器）、SSE、Providers、WidgetBridge、主题与组件、页面与交互测试
```

分层方向：`core`（网络/存储/主题/格式化）→ `data`（模型/缓存/仓库，纯 Dart）→ `providers` → `features` / `widgets` → `services`。所有 HTTP 请求统一经过 `ApiClient`，鉴权头、超时、错误映射只在一处维护。

## 数据、缓存与离线行为

- **鉴权与配置**：云端 Base URL 与 Read Token 仅保存在 `flutter_secure_storage`（Keychain）；`AppConfig` 不提供 `toString()`，避免 Token 进入日志。
- **本地缓存**：每次请求成功会把响应 JSON 与抓取时间（UTC ISO-8601）写入 `SharedPreferences`（键前缀 `tp_cache_v1_`）；缓存条目**不包含 Token 或任何凭据**。
- **离线回退**：网络错误、超时或 5xx 时，若存在缓存则返回缓存并把结果标记为 `stale`，页面顶部显示「离线快照 · 更新于 …」横幅与“缓存快照”胶囊；401/403/404/409 等非回退错误直接展示错误状态与重试按钮。
- **离线秒开**：启动时先读安全存储中的配置，再并行请求各端点；请求失败时立即回退到最近一次缓存。
- **SSE**：`LiveStreamClient` 解析 `event:` / `data:` 流，支持 `hello`、`usage`、`heartbeat`、`reconnecting`、`unauthorized`、`error`，未知事件被忽略；断线按 1s → 2s → … → 30s 退避重连；App 进入后台（非 resumed）时暂停，回到前台后恢复；`usage` 事件到达后 700ms 防抖刷新概览相关数据。
- **时区 / VPN 切换**：所有日期相关请求（`/summary`、`/matrix/*`、`/heatmap`）都携带设备当前 `tz_offset_minutes`，服务端按 `timestamp_utc` 动态换算查看端自然日；本地缓存键包含时区偏移（`key@tz<offset>`），不同时区的快照互不混用。App 恢复前台以及收到 SSE `hello` / `heartbeat` / `usage` 时检查 UTC 偏移，变化才失效并重拉各数据 provider；记录不会丢失，总量按 UTC 不变，仅“今日/某日”的归属随本地日历变化。
- **Catalog 编辑**：`PUT /api/v1/config/catalog` 的请求体严格为 `{normalization, pricing}`，携带 `If-Match: "<version>"`；版本不匹配返回 409 时弹出冲突提示，可重新加载云端最新版本。

## WidgetKit 小组件

- Flutter 侧：`lib/services/widget_bridge.dart` 在 Overview 刷新成功且数据新鲜时，将今日 Token、估算成本、Cache 命中率、Top 1 Harness（名称 + id + Token）、Top 1 Model（名称 + Token）、更新时间（ISO-8601 UTC）以 snake_case 键写入 App Group，并调用 `HomeWidget.updateWidget`；离线缓存快照不会覆盖小组件数据。
- iOS 侧：`ios/TokenPulseWidget/TokenPulseWidget.swift` 是可直接加入 Xcode 的 SwiftUI WidgetKit 模板（`WidgetBundle` 唯一 `@main`、`TimelineProvider`、Small & Medium 两种 family，读取 App Group `UserDefaults` 快照，不发网络请求，iOS 16 用 `.background`、iOS 17+ 用 `.containerBackground`）。
- 完整配置步骤（Bundle ID、App Group、Xcode 添加 Widget Extension、Capabilities、entitlements、真机签名与排障）见 [`ios/WIDGET_SETUP.md`](ios/WIDGET_SETUP.md)；`ios/WidgetConfig.xcconfig` 提供标识符参考值。
- 占位标识符：Bundle ID `com.example.tokenpulse`（Widget 为 `com.example.tokenpulse.TokenPulseWidget`），App Group `group.com.example.tokenpulse`，Widget kind `TokenPulseWidget`。替换时需同步修改 `ios/Runner.xcodeproj/project.pbxproj`、`ios/Runner/Runner.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.swift`（`WidgetConstants`）与 `lib/core/constants/app_constants.dart`（`appGroupId` / `widgetKind`）。

## 视觉与设计系统

- **主题**：提供 5 种外观：跟随系统（`ThemeMode.system` 自适应）、浅色 *Porcelain Frost*（冷调霜玻璃底 + 墨蓝文字 + 青绿主色 + 珊瑚强调）、深色 *Obsidian Glass*（深墨玻璃底 + 浅青主色 + 珊瑚强调）、深色 *Obsidian Neon*（黑曜石质感黑底 `#050509 → #0C0812 → #050408` + 霓虹粉主色 `#FF2E93` + 暖橙辅色 `#FF7A59` + 粉调文字 `#F8F1F5`，黑为主、霓虹粉脉冲为点缀），以及**自定义调色盘**（在默认黑曜霓虹或任一预设基础上，用 HSV 颜色选择器与色块调整核心 token 与明暗基底，保存时自动派生整套语义色与对比度前景）。所有颜色集中在 `AppPalette`（ThemeExtension），无页面内散落硬编码颜色（仅玻璃高光与始终深色背景的 tooltip 白字除外）。
- **主题入口**：四个 Tab 页头（`theme-button-overview` / `theme-button-harnesses` / `theme-button-models` / `theme-button-settings`）、详情页头（`theme-button-detail`）与设置页「外观与主题」卡片（`settings-open-theme`）均可打开主题工作台；手机端为底部弹层，宽屏为居中对话框，包含实时预览卡、预设列表与自定义调色编辑器。保存后写入 `SharedPreferences` 的 `tp_ui_theme`，重启保持；「跟随系统」会同时提供浅色与深色两套 AppTheme，由平台亮度切换。
- **材质层级**：`GlassCard` 提供 `hero`（BackdropFilter 毛玻璃 + 渐变高光，用于 Overview Hero 与底部胶囊 Tab Bar）、`standard`（半透明纯色 + 1px hairline + 轻阴影）与 `inset`（iOS inset grouped 行）三档；列表用 hairline 分隔的 inset 分组而非每项一张卡。
- **脉冲与仪表**：`PulseTrace` 由真实趋势数据驱动连续脉冲线（Hero 一次性描边动画、SSE 在线端点呼吸光点，其他页面静态小版）；`GaugeRing` 为自绘刻度环仪表（非普通进度环），展示 Cache 命中率。
- **数字排版**：系统字体（SF / 平台默认，无字体二进制资源）；所有数字经 `TabularNumber` 使用 `FontFeature.tabularFigures()` 等宽数字；等宽字体（Menlo）仅用于 Token 掩码、ID/版本号等技术文本。
- **可访问性**：图表/仪表带 `Semantics` 标签；`MediaQuery.disableAnimations` 时关闭脉冲描边与呼吸动画；大数字使用 `FittedBox` 与 `minimumSize` 防溢出，支持 1.3× 动态字号；主要按钮最小触控高度 ≥ 44pt。
- **状态设计**：玻璃骨架屏、带脉冲线的空状态、错误重试、`RefreshIndicator` 下拉刷新、离线快照横幅。

## 测试

```bash
flutter test
flutter test test/data/models_test.dart              # 单个文件
dart analyze lib test                                 # 静态检查
```

覆盖范围：
- `test/data/models_test.dart`：全部响应模型的 `fromJson`/`toJson`（snake_case、null 处理、provider_type 解析等）。
- `test/data/repository_test.dart`、`snapshot_cache_test.dart`：Dio + 自定义 `HttpClientAdapter` 验证请求路径、查询参数、`Authorization: Bearer` 头、15s 超时配置；成功写缓存；网络/5xx 离线回退并返回 `stale` 与最后同步时间；401/500/超时错误映射；Catalog PUT 的 `If-Match` 与 409 不回退；缓存不含 Token。
- `test/core/network/sse_test.dart`、`test/core/formatters_test.dart`、`test/services/widget_bridge_test.dart`、`test/providers/live_stream_provider_test.dart`：SSE 解析与重连退避（跨平台 SSE 核心、IO/Web 客户端、Web 401 错误映射）、格式化、Widget 快照键与 home_widget 调用、SSE 防抖刷新与后台暂停。
- `test/widget/*`：GlassCard/TabularNumber 等宽数字、状态视图、Overview 主要区块与离线/错误/SSE、Harness 排行与详情、Models 列表与厂商矩阵、Settings 与 Catalog 编辑（含 409 冲突）、底部 Tab 导航与详情路由、浅/深色主题 token、PulseTrace/GaugeRing 语义与 1.3× 动态字号无溢出。
- `test/widget/metrics_and_vibebar_panels_test.dart`、`test/providers/timezone_provider_test.dart`、`test/data/repository_test.dart`：用量四指标与口径对账弹窗、Cache 命中率柱状图点选、模型 Top 5 排行、Harness / 模型 / 厂商构成卡与空态；时区偏移变化检测、恢复前台/SSE 刷新、缓存键按偏移隔离。
- `test/theme_presets_test.dart`、`test/widget/theme_workbench_test.dart`：Obsidian Neon 调色板断言、颜色工具与对比度、ThemeSpec JSON 容错与调色板派生、ThemeState 编解码与持久化、预设切换与主题按钮入口、自定义调色盘 HSV 选择器/HEX 校验/色块/取消、设置页外观卡与详情页入口、1.3× 字号无溢出。
- `test/widget/usage_island_test.dart`：日卡 / 月卡切换与月卡请求区间（当月 1 日至今日）、交互后不自动收起、未交互自动收起、320×568 小屏无溢出。
- `test/widget/heatmap_year_selector_test.dart`：年份按钮来自 `/heatmap/years`、默认选中年份、切换年份按 `/heatmap?year=` 重新拉取并更新汇总文案。
- `test/widget/brand_logo_test.dart`：品牌 registry 资产存在性与回退标记、SVG/PNG 渲染、未知 id 与自定义中转回退 monogram、各页面 Logo 接入与小屏无溢出。
- `test/widget/theme_mobile_layout_test.dart`：320×568 + 1.3× 字号下打开主题工作台、自定义调色盘与 HSV 选色器（含键盘弹出）无溢出。
- `test/widget/settings_local_mode_test.dart`：本机 / 云端配置档切换、自动配对、一键拉起本机服务成功与失败路径、断开本机连接。
- `test/widget/liuli_effect_test.dart`：琉璃光效色板与存储 id 解析、设置页选择持久化与自动/手动预览、关闭后隐藏预览按钮、蒙版光效按风格播放并在 2.8 秒后消散、320×568 + 1.3× 字号无溢出。
- `test/widget/usage_island_export_test.dart`：复制 / 下载卡片图片成功与失败提示、2.6 秒提示过期、日卡 / 月卡文件名前缀、320×568 头部四按钮无溢出、真实 `capturePng` 输出 PNG 头校验。

## 已知限制

- 本仓库在 Windows 上创建：`flutter create` 已生成完整 `ios/` 模板（最低版本 16.0、Bundle ID、entitlements、ATS 本地网络例外已配置），但未在 macOS/Xcode 中编译或真机运行；SwiftUI Widget 模板需按 `ios/WIDGET_SETUP.md` 在 Xcode 中添加 Widget Extension target 后首次编译确认。
- Widget Extension target 不在 `project.pbxproj` 中（跨平台生成无法创建 target），需在 macOS 的 Xcode 中按文档添加一次。
- UI 仅暴露 `today` / `7d` / `30d` 时间范围（API 支持 custom，但未在移动端提供自定义日期选择）。
- Catalog 编辑器支持 exact 别名增删改、canonical_model 默认费率与厂商覆盖的新增/编辑/删除；`normalization.rules` 正则规则为只读展示。
- 不包含字体二进制资源，界面图标全部为矢量/自绘；品牌图标（Web favicon / PWA icons、iOS AppIcon 各尺寸、Windows `app_icon.ico`）为 `tool/generate_brand_icons.py` 生成的 PNG/ICO 位图，风格与 Obsidian Neon 一致（黑曜底 + 霓虹粉脉冲折线）。
- Web 端已通过 `flutter build web --release` 编译与跨平台单测；浏览器运行时需按上文设置服务端 `CORS_ORIGIN`。Web 端 SSE 基于 `EventSource`，无法区分 401，鉴权失败表现为连接错误并自动重连；Web 端安全存储由浏览器提供，不等同于 iOS Keychain。
- 客户端只读访问服务端；不提供写入用量或管理 Token 的能力。
