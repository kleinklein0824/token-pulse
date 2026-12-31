# TokenPulse iOS（Flutter）

TokenPulse 的 iOS 客户端：一个面向个人开发者的 AI Token 计量仪表盘，读取 Phase 1 云端聚合服务的只读 API，展示今日用量、24 小时趋势、年度热力图、Harness 排行、模型 × 厂商对比矩阵，并支持在线编辑厂商别名与自定义模型单价、管理开发机设备，以及把今日快照推送到主屏幕 WidgetKit 小组件。

> 设计文档：仓库 `docs/DESIGN.md` §9（API 契约）与 §13（Flutter iOS 与 WidgetKit 契约）；JSON 字段与 `packages/shared/src/api.ts` / `types.ts` 完全对齐（snake_case，客户端不做字段重命名）。

## 功能概览

| Tab | 内容 |
| --- | --- |
| **概览 Overview** | 今日 Token 总量与估算成本大数字（等宽数字）、“今日脉冲”趋势线、24 小时消耗折线图、全局 Cache 命中率刻度环、输入/输出比例、Token 构成堆叠条、未分类 Token 提示、活跃 Harness 胶囊、GitHub 风格年度热力图。前台时通过 SSE `/stream/live` 监听 `usage` 事件并防抖刷新，断线指数退避重连，App 退到后台时暂停。 |
| **Harnesses** | 调用 `/matrix/harness-overview` 展示各 Harness 消耗排行（Token 占比、成本、Cache 命中、Top 模型/厂商）；点击进入 `/harnesses/:id` 详情：`/summary?harness=` 趋势与缓存、该 Harness 的 models/vendors 分布，以及用 `/matrix/model-vendors` 交叉展示的跨厂商对比。 |
| **Models × Vendors** | 从 `/matrix/harness-overview` 的 `models` 聚合去重出 canonical_model 索引（总 Token、成本、厂商数、家族）；点击进入 `/models/:canonicalModel` 跨厂商对比矩阵：`/matrix/model-vendors?canonical_model=&range=` 的厂商份额带、堆叠柱状图、Token 占比、Cache 命中率、等效每百万 Token 成本（`effective_cost_per_mtok` 为 null 时显示 `—`）、来源 Harness、`provider_type` 徽标。 |
| **设置与设备 Settings & Devices** | 配置云端 URL 与 Read Token（`flutter_secure_storage`，保存前用 `/devices` 校验，可清除/切换）；选择时间范围（today / 7d / 30d）；查看设备在线状态、最后同步/心跳时间、平台、collector 版本、已启用 Harness、30 天事件数；在线编辑 Catalog（`GET/PUT /config/catalog`：exact 别名增删改、新增 canonical_model 定价、编辑默认费率与厂商价格覆盖，保存确认与 409 版本冲突处理，PUT 请求体严格为 `{normalization, pricing}` 并带 `If-Match` 版本号）；手动触发同步与清理本地缓存。 |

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

运行 App（需 macOS + Xcode，或连接 iOS 设备/模拟器）：

```bash
flutter run                  # 或 flutter run -d <device-id>
flutter build ios --no-codesign   # 仅验证 Dart 侧 iOS 构建，不含 Widget Extension
```

### Windows 本地预览（无需 iPhone / macOS）

项目已包含 `windows/` 桌面端目标，用于在 Windows 上快速验证界面与交互（正式交付目标仍是 iOS）：

```powershell
flutter pub get
flutter run -d windows
```

- 需要 Visual Studio 2022 的「使用 C++ 的桌面开发」工作负载；可用 `flutter doctor` 确认 Visual Studio 一项为 √。
- 在 VSCode 中打开 `apps/ios_flutter` 后，在底部状态栏选择 **Windows (desktop)** 再按 F5；或直接运行已构建的 `build/windows/x64/runner/Debug/token_pulse.exe`。
- 本地服务端监听 `http://127.0.0.1:8787` 时，App 设置页的云端地址填 `http://127.0.0.1:8787` 即可（Windows 桌面端不受 iOS ATS 与本地网络权限弹窗限制）。
- 未启用 Web（Chrome/Edge）目标：SSE 与网络错误层使用 `dart:io`，Windows 桌面端足以完成本地预览。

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
│  │  ├─ errors/api_exception.dart      统一错误模型与 Dio 错误映射（401/409/超时/网络/解析）
│  │  ├─ formatters/formatters.dart     formatInt/Compact/Usd/Percent/RatePerMtok/日期时间与相对时间
│  │  ├─ network/api_client.dart        Dio 封装：baseUrl + Bearer Token + 15s 超时 + 查询参数压缩
│  │  ├─ network/sse.dart               SSE 解析器（event:/data:/id/retry/注释，忽略未知事件）与重连客户端
│  │  ├─ storage/config_store.dart      AppConfig + SecureConfigStore（flutter_secure_storage）+ URL 规范化
│  │  └─ theme/app_theme.dart           AppPalette（浅 Porcelain Frost / 深 Obsidian Glass）与 ThemeData
│  ├─ data/                             纯 Dart 层（不 import Flutter）
│  │  ├─ models/                        Summary / ModelVendors / HarnessOverview / Heatmap / Devices / Catalog 等 fromJson/toJson
│  │  ├─ cache/snapshot_cache.dart      SharedPreferences 快照缓存（含 fetched_at；不含 Token）
│  │  └─ repository.dart                调用各端点、成功写缓存、网络失败离线回退并标记 stale、Catalog PUT、配置校验
│  ├─ providers/                        Riverpod：配置、时间范围、筛选、各 Tab 数据、模型聚合、SSE 实时刷新控制
│  ├─ services/widget_bridge.dart       WidgetSnapshot 构建 + home_widget 写入（App Group）
│  ├─ router/app_router.dart            GoRouter：StatefulShellRoute 4 Tab + /harnesses/:id + /models/:canonicalModel + /settings/catalog
│  ├─ features/                         页面：overview（含 overview_summary / overview_trend_card）、harnesses、models、settings（含 catalog_rows / catalog_dialogs）、shell
│  └─ widgets/                          GlassCard（hero/standard/inset 三档）、TabularNumber、PulseTrace、GaugeRing、ShareBar/StackedShareBar/VendorShareRibbon、StatusPill/PulseDot、GlassSegmentedControl、图表与状态视图
├─ ios/                                 Flutter iOS 模板 + Runner.entitlements + TokenPulseWidget/ 模板 + WIDGET_SETUP.md
└─ test/                                模型解析、缓存、Repository（Dio 自定义适配器）、SSE、Providers、WidgetBridge、页面与交互测试
```

分层方向：`core`（网络/存储/主题/格式化）→ `data`（模型/缓存/仓库，纯 Dart）→ `providers` → `features` / `widgets` → `services`。所有 HTTP 请求统一经过 `ApiClient`，鉴权头、超时、错误映射只在一处维护。

## 数据、缓存与离线行为

- **鉴权与配置**：云端 Base URL 与 Read Token 仅保存在 `flutter_secure_storage`（Keychain）；`AppConfig` 不提供 `toString()`，避免 Token 进入日志。
- **本地缓存**：每次请求成功会把响应 JSON 与抓取时间（UTC ISO-8601）写入 `SharedPreferences`（键前缀 `tp_cache_v1_`）；缓存条目**不包含 Token 或任何凭据**。
- **离线回退**：网络错误、超时或 5xx 时，若存在缓存则返回缓存并把结果标记为 `stale`，页面顶部显示「离线快照 · 更新于 …」横幅与“缓存快照”胶囊；401/403/404/409 等非回退错误直接展示错误状态与重试按钮。
- **离线秒开**：启动时先读安全存储中的配置，再并行请求各端点；请求失败时立即回退到最近一次缓存。
- **SSE**：`LiveStreamClient` 解析 `event:` / `data:` 流，支持 `hello`、`usage`、`heartbeat`、`reconnecting`、`unauthorized`、`error`，未知事件被忽略；断线按 1s → 2s → … → 30s 退避重连；App 进入后台（非 resumed）时暂停，回到前台后恢复；`usage` 事件到达后 700ms 防抖刷新概览相关数据。
- **Catalog 编辑**：`PUT /api/v1/config/catalog` 的请求体严格为 `{normalization, pricing}`，携带 `If-Match: "<version>"`；版本不匹配返回 409 时弹出冲突提示，可重新加载云端最新版本。

## WidgetKit 小组件

- Flutter 侧：`lib/services/widget_bridge.dart` 在 Overview 刷新成功且数据新鲜时，将今日 Token、估算成本、Cache 命中率、Top 1 Harness（名称 + id + Token）、Top 1 Model（名称 + Token）、更新时间（ISO-8601 UTC）以 snake_case 键写入 App Group，并调用 `HomeWidget.updateWidget`；离线缓存快照不会覆盖小组件数据。
- iOS 侧：`ios/TokenPulseWidget/TokenPulseWidget.swift` 是可直接加入 Xcode 的 SwiftUI WidgetKit 模板（`WidgetBundle` 唯一 `@main`、`TimelineProvider`、Small & Medium 两种 family，读取 App Group `UserDefaults` 快照，不发网络请求，iOS 16 用 `.background`、iOS 17+ 用 `.containerBackground`）。
- 完整配置步骤（Bundle ID、App Group、Xcode 添加 Widget Extension、Capabilities、entitlements、真机签名与排障）见 [`ios/WIDGET_SETUP.md`](ios/WIDGET_SETUP.md)；`ios/WidgetConfig.xcconfig` 提供标识符参考值。
- 占位标识符：Bundle ID `com.example.tokenpulse`（Widget 为 `com.example.tokenpulse.TokenPulseWidget`），App Group `group.com.example.tokenpulse`，Widget kind `TokenPulseWidget`。替换时需同步修改 `ios/Runner.xcodeproj/project.pbxproj`、`ios/Runner/Runner.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.swift`（`WidgetConstants`）与 `lib/core/constants/app_constants.dart`（`appGroupId` / `widgetKind`）。

## 视觉与设计系统

- **主题**：`ThemeMode.system` 自适应；浅色 *Porcelain Frost*（冷调霜玻璃底 + 墨蓝文字 + 青绿主色 + 珊瑚强调），深色 *Obsidian Glass*（深墨玻璃底 + 浅青主色 + 珊瑚强调）。所有颜色集中在 `AppPalette`（ThemeExtension），无页面内散落硬编码颜色。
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
- `test/core/network/sse_test.dart`、`test/core/formatters_test.dart`、`test/services/widget_bridge_test.dart`、`test/providers/live_stream_provider_test.dart`：SSE 解析与重连退避、格式化、Widget 快照键与 home_widget 调用、SSE 防抖刷新与后台暂停。
- `test/widget/*`：GlassCard/TabularNumber 等宽数字、状态视图、Overview 主要区块与离线/错误/SSE、Harness 排行与详情、Models 列表与厂商矩阵、Settings 与 Catalog 编辑（含 409 冲突）、底部 Tab 导航与详情路由、浅/深色主题 token、PulseTrace/GaugeRing 语义与 1.3× 动态字号无溢出。

## 已知限制

- 本仓库在 Windows 上创建：`flutter create` 已生成完整 `ios/` 模板（最低版本 16.0、Bundle ID、entitlements、ATS 本地网络例外已配置），但未在 macOS/Xcode 中编译或真机运行；SwiftUI Widget 模板需按 `ios/WIDGET_SETUP.md` 在 Xcode 中添加 Widget Extension target 后首次编译确认。
- Widget Extension target 不在 `project.pbxproj` 中（跨平台生成无法创建 target），需在 macOS 的 Xcode 中按文档添加一次。
- UI 仅暴露 `today` / `7d` / `30d` 时间范围（API 支持 custom，但未在移动端提供自定义日期选择）。
- Catalog 编辑器支持 exact 别名增删改、canonical_model 默认费率与厂商覆盖的新增/编辑/删除；`normalization.rules` 正则规则为只读展示。
- 不包含字体或图片二进制资源；全部使用系统字体与矢量绘制。
- 客户端只读访问服务端；不提供写入用量或管理 Token 的能力。
