# iOS WidgetKit 配置指南（TokenPulse）

TokenPulse 的桌面小组件由两部分组成：

1. **Flutter 端桥接**（`lib/services/widget_bridge.dart` + `home_widget`）：每次 Overview 刷新成功且数据不是离线缓存时，把今日 Token、估算成本、Cache 命中率、Top Harness、Top Model 与更新时间写入 App Group 的 `UserDefaults`，然后调用 `HomeWidget.updateWidget` 让系统刷新时间线。
2. **SwiftUI Widget Extension 模板**（`ios/TokenPulseWidget/TokenPulseWidget.swift`）：只读 App Group 快照，**不发任何网络请求**，提供 Small、Medium（主屏幕与 StandBy）以及 accessoryCircular、accessoryRectangular（锁屏与 StandBy）四种尺寸，包含 `WidgetBundle`（唯一 `@main`）、`TimelineProvider` 与 `EntryView`。

> 本仓库在 Windows 上生成 Flutter iOS 模板，无法运行 Xcode 编译 Swift；`ios/TokenPulseWidget/` 下的 Swift / plist / entitlements 是可直接加入 Xcode 工程的模板源码，首次在 macOS 上按下面步骤添加 Widget Extension target 后即可真机运行。

## 1. 占位符一览（可替换）

| 项 | 占位值 | 出现位置 |
| --- | --- | --- |
| App Bundle ID | `com.example.tokenpulse` | `ios/Runner.xcodeproj/project.pbxproj`（`PRODUCT_BUNDLE_IDENTIFIER`，3 个 Runner 配置；RunnerTests 为 `com.example.tokenpulse.RunnerTests`）、`ios/WidgetConfig.xcconfig` |
| Widget Bundle ID | `com.example.tokenpulse.TokenPulseWidget` | 添加 Widget Extension 时由 Xcode 按 `com.example.tokenpulse` 前缀自动生成，`ios/WidgetConfig.xcconfig` |
| App Group | `group.com.example.tokenpulse` | `ios/Runner/Runner.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.entitlements`、`ios/TokenPulseWidget/TokenPulseWidget.swift`（`WidgetConstants.appGroupId`）、`lib/core/constants/app_constants.dart`（`AppConstants.appGroupId`）、`ios/WidgetConfig.xcconfig` |
| Widget kind | `TokenPulseWidget` | `WidgetConstants.kind` / `TokenPulseWidget` 配置、`AppConstants.widgetKind`、`HomeWidgetBridge.widgetKind` |
| 最低系统 | iOS 16.0 | `project.pbxproj`（`IPHONEOS_DEPLOYMENT_TARGET = 16.0`，3 处）、`ios/Flutter/AppFrameworkInfo.plist`（`MinimumOSVersion`）、Widget target 的 Minimum Deployments |

替换 Bundle ID / App Group 时请一次性改完上表所有位置，并保持 **Runner、Widget Extension、Dart 常量、Swift 常量** 四处一致，否则 Widget 会一直显示「未同步」。

## 2. 已在本仓库完成的配置

- `ios/Runner.xcodeproj/project.pbxproj`
  - `IPHONEOS_DEPLOYMENT_TARGET = 16.0`（Debug / Release / Profile）
  - `PRODUCT_BUNDLE_IDENTIFIER = com.example.tokenpulse`（Runner）、`com.example.tokenpulse.RunnerTests`（测试 target）
  - Runner 三个构建配置均设置 `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;`
- `ios/Flutter/AppFrameworkInfo.plist`：新增 `MinimumOSVersion = 16.0`。
- `ios/Runner/Info.plist`：新增 `NSAppTransportSecurity → NSAllowsLocalNetworking = YES` 与 `NSLocalNetworkUsageDescription`，用于开发阶段访问 `http://127.0.0.1:8787` 或局域网内的 TokenPulse 服务端（生产环境请使用 HTTPS）。
- `ios/Runner/Runner.entitlements`：已声明 App Group `group.com.example.tokenpulse`。
- `ios/TokenPulseWidget/`：Widget Extension 模板目录
  - `TokenPulseWidget.swift`：完整 SwiftUI 源码（Small、Medium、accessoryCircular、accessoryRectangular，单一 `@main` 入口 `TokenPulseWidgetBundle`；深色 Obsidian Neon、浅色 Porcelain Frost）
  - `TokenPulseWidget.entitlements`：App Group 声明
  - `Info.plist`：`NSExtensionPointIdentifier = com.apple.widgetkit-extension`
- `ios/WidgetConfig.xcconfig`：标识符参考值（默认未接入构建，供自行接入 xcconfig 时使用）。

## 3. 在 Xcode 中添加 Widget Extension（macOS）

前置：macOS + Xcode 15 或更新版本，Flutter SDK 3.44.x；首次在 macOS 上执行 `flutter pub get`（Flutter 会在 `ios/` 下生成 Podfile / SwiftPM 依赖，按模板提示 `pod install` 或使用 Swift Package Manager）。

1. 打开工作区：`open ios/Runner.xcworkspace`。
2. 菜单 **File → New → Target… → iOS → Widget Extension**。
   - Product Name：`TokenPulseWidget`（决定默认 Bundle ID `com.example.tokenpulse.TokenPulseWidget` 与大部分类名）。
   - Team：选择你的 Apple Developer Team；Organization Identifier 可保持 `com.example`。
   - **不要**勾选 *Include Configuration App Intent*（模板使用 `StaticConfiguration`），**不要**勾选 *Include Live Activity*。
   - Finish 后如提示 Activate scheme，可选 Cancel（继续使用 Runner scheme 调试即可）。
3. 用本仓库模板替换 Xcode 生成的源码：
   - 将 `ios/TokenPulseWidget/TokenPulseWidget.swift` 覆盖 Xcode 刚生成的 `TokenPulseWidget/` 目录下的 Swift 文件（通常为 `TokenPulseWidget.swift` 与 `TokenPulseWidgetBundle.swift`）。**整个 target 只能保留一个 `@main`**——模板底部的 `TokenPulseWidgetBundle` 就是唯一入口，请删除 Xcode 生成的其他含 `@main` 的文件，避免 `'main' attribute can only apply to one type` 编译错误。
   - Info.plist：若 Xcode 生成的 target 使用 `GENERATE_INFOPLIST_FILE = YES`，无需额外文件；否则将 `ios/TokenPulseWidget/Info.plist` 设为该 target 的 `INFOPLIST_FILE`（核心是 `NSExtensionPointIdentifier = com.apple.widgetkit-extension`，不要添加 `NSExtensionPrincipalClass`）。
   - 如 Xcode 生成的 target 名称不是 `TokenPulseWidget`，请保持 `WidgetConstants.kind = "TokenPulseWidget"` 不变（它与 Dart 侧 `AppConstants.widgetKind` 对应），并同步修改 `HomeWidget.updateWidget(name:, iOSName:)` 的 `iOSName`。
4. 选择 **TokenPulseWidget** target → **General**：
   - Minimum Deployments 设为 **iOS 16.0**（Xcode 15+ 默认可能更高；模板已用 `if #available(iOS 17.0, *)` 兼容 16）。
   - Bundle Identifier 应为 `com.example.tokenpulse.TokenPulseWidget`。
5. **Signing & Capabilities**（两个 target 都要做）：
   - 选择 **Runner** target → + Capability → **App Groups** → 勾选/添加 `group.com.example.tokenpulse`。确认 Build Settings 的 *Code Signing Entitlements* 为 `Runner/Runner.entitlements`（pbxproj 已配置）。
   - 选择 **TokenPulseWidget** target → + Capability → **App Groups** → 勾选同一个 `group.com.example.tokenpulse`；*Code Signing Entitlements* 指向 `TokenPulseWidget/TokenPulseWidget.entitlements`。
   - 两个 target 的 App Group 必须**完全一致**（含大小写）。
6. 签名：两个 target 的 Signing & Capabilities 选择同一个 Team，开启 *Automatically manage signing*。
7. 运行 Runner scheme 到真机（`flutter run -d <device>` 或在 Xcode 选择真机 + Run），成功刷新一次 Overview 后：
   - 主屏幕 / StandBy：长按主屏幕 → 左上角「+」→ 搜索 **TokenPulse** → 添加 Small 或 Medium 小组件。
   - 锁屏 / StandBy：长按锁屏 → 自定 → 锁定屏幕 → 添加小组件 → 搜索 **TokenPulse**，选择圆形（accessoryCircular）或矩形（accessoryRectangular）。

## 4. Entitlements 示例

`ios/Runner/Runner.entitlements` 与 `ios/TokenPulseWidget/TokenPulseWidget.entitlements` 内容相同：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.application-groups</key>
  <array>
    <string>group.com.example.tokenpulse</string>
  </array>
</dict>
</plist>
```

## 5. 数据契约（App Group UserDefaults，全部 snake_case）

Flutter 侧通过 `HomeWidget.setAppGroupId('group.com.example.tokenpulse')` + `HomeWidget.saveWidgetData(key, value)` 写入；iOS 侧通过 `UserDefaults(suiteName: "group.com.example.tokenpulse")` 读取。键名常量定义在 `lib/core/constants/app_constants.dart`（`AppConstants.widget*`）与 `TokenPulseWidget.swift`（`WidgetConstants.Key`）。

| Key | 类型 | 含义 |
| --- | --- | --- |
| `tp_today_tokens` | Int | 今日 Token 总量 |
| `tp_today_cost_usd` | Double | 今日估算花费（USD） |
| `tp_today_cache_hit_rate` | Double?（0..1） | 今日全局 Cache 命中率；无数据时不写入 |
| `tp_top_harness` | String | 今日消耗最高 Harness 的显示名（缺失为 `—`） |
| `tp_top_harness_id` | String | 今日消耗最高 Harness 的 id（缺失为空串） |
| `tp_top_harness_tokens` | Int | Top Harness 今日 Token（缺失为 0） |
| `tp_top_model` | String | 今日消耗最高 canonical_model（缺失为 `—`） |
| `tp_top_model_tokens` | Int | Top Model 今日 Token（缺失为 0） |
| `tp_updated_at` | String（ISO-8601 UTC） | 快照生成时间；Widget 以其判断是否「未同步」并显示「更新于 HH:mm」 |

写入时机：Overview 页面在 `todaySummaryProvider` 或 `harnessOverviewProvider` 返回**新鲜**数据（`stale == false`）时调用 `buildWidgetSnapshot` 并 `sync`；离线缓存快照不会覆盖小组件数据。签名去重避免重复写入相同快照。

## 6. home_widget 用法（Dart 侧）

```dart
await HomeWidget.setAppGroupId('group.com.example.tokenpulse'); // 仅需一次（HomeWidgetBridge 内部缓存）
await HomeWidget.saveWidgetData<int>('tp_today_tokens', 128000);
await HomeWidget.saveWidgetData<double>('tp_today_cost_usd', 1.23);
await HomeWidget.saveWidgetData<String>('tp_updated_at', '2026-03-15T10:00:00.000Z');
await HomeWidget.updateWidget(name: 'TokenPulseWidget', iOSName: 'TokenPulseWidget');
```

- 小组件不能主动请求网络；它只读取最近一次 App 写入的快照，`getTimeline` 返回单个 entry 并设置 15 分钟后的 fallback 刷新（系统会根据预算调度）。
- App 每次刷新成功并调用 `updateWidget` 时，系统会立即重载时间线。
- Widget 在 iOS 16 上使用 `.background`，iOS 17+ 使用 `.containerBackground(for: .widget)` 与 `.contentMarginsDisabled()`；Small / Medium 两种 family 均已在 `supportedFamilies` 声明。
- 支持的全部 family：`.systemSmall`、`.systemMedium`、`.accessoryCircular`、`.accessoryRectangular`。
  - **Small**：今日 Token（大号等宽数字）、估算费用，右上角「更新于 HH:mm」。
  - **Medium**：左侧今日 Token / 估算费用 / Cache 命中率，右侧玻璃卡片展示 Top Harness 与 Top Model。
  - **accessoryCircular**：环形进度显示今日 Cache 命中率，圆心为百分比；当日命中率缺失时不伪造进度，仅在环形轨道内显示今日 Token 简写（如 `128K`）。
  - **accessoryRectangular**：首行「今日总 Token · 估算费用」，次行 Top 1 模型（含其 Token 数）；未同步时提示打开 App 刷新。
- 视觉：深色采用 **Obsidian Neon**（`#050509 → #0C0812` 深黑曜渐变、荧光粉 `#FF2E93` / `#FF6EB8` 关键指标、紫罗兰 `#6C4BD8` 微光、1px 粉白紫渐变玻璃边框、标题行微弱脉冲装饰线）；浅色采用 **Porcelain Frost** 对应配色并加深关键指标色以保证 WCAG 对比度。
- 锁屏 / StandBy：accessory 组件关键数值标记 `.widgetAccentable()`，在锁屏单色 / 着色渲染模式下跟随系统调色板保持清晰；StandBy 全彩渲染沿用深色黑曜玻璃背景与粉色指标。iOS 16 的 accessory 组件背景由系统材质接管，iOS 17+ 使用 `containerBackground`。
- 隐私：Widget 只读 App Group 中的用量快照键，不包含设备名、API 地址、API Key、Prompt 或本地路径，也不发起网络请求。
- 模板内置 `#Preview`（Small / Medium / Lock Screen Circular / Lock Screen Rectangular），可在 Xcode Canvas 直接预览。

## 7. 真机签名注意事项

- App Groups 是显式 Capability：需要在 Apple Developer 后台为 **两个 App ID**（`com.example.tokenpulse` 与 `com.example.tokenpulse.TokenPulseWidget`）启用 App Groups，或让 Xcode 自动管理签名时自动注册。
- 若使用个人免费 Team，Bundle ID 必须全局唯一（`com.example.*` 可能已被占用）：替换成你自己的反向域名，并同步更新本指南第 1 节所有位置。
- 真机调试时 Widget Extension 与主 App 必须使用同一个 Team 签名，且安装到同一台设备；模拟器不需要签名。
- `flutter build ios --no-codesign` 可验证 Dart 侧编译但不验证 Widget Extension（Widget target 由 Xcode 工程管理，不在 Flutter 构建脚本内）。
- 修改 entitlements / Bundle ID 后，建议在设备上删除旧 App 与旧小组件、重新安装，再添加一次小组件以刷新系统缓存。

## 8. 常见问题

| 现象 | 排查 |
| --- | --- |
| Widget 显示「未同步」 | 确认 App 至少成功刷新过一次 Overview（非离线缓存）；确认 App Group ID 在 entitlements / Swift / Dart 三处一致；确认 Runner 与 Widget 两个 target 都勾选了 App Groups；确认 `HomeWidget.updateWidget` 被调用（Debug 日志 `TokenPulse widget sync failed`）。 |
| 编译报 `'main' attribute can only apply to one type` | 删掉 Xcode 生成的其他含 `@main` 的 Swift 文件，仅保留模板底部的 `TokenPulseWidgetBundle`。 |
| 编译报 `containerBackground` / `contentMarginsDisabled` 不可用 | 检查 Widget target 的 Deployment Target 是否为 16.0 且 Xcode 15+（代码已用 `#available(iOS 17.0, *)` 分支，iOS 16 走 `.background`）。 |
| 添加小组件时找不到 TokenPulse | 先真机运行一次主 App；确认 Widget Extension 已嵌入 Runner（Xcode 新建 target 时自动添加 Embed Foundation Extensions 构建阶段）。 |
| 数据不更新 | Widget 刷新受系统预算限制；在 App 中下拉刷新 Overview 会触发 `updateWidget` 立即重载。 |
| 锁屏组件显示「— / 未同步」或命中率显示「—」 | 先确认主屏幕小组件能显示数据（同一份 App Group 快照）；锁屏 accessory 由系统决定材质与着色，拒绝在深/浅色或 StandBy 中消失时，请在真机切换「显示为全彩 / 单色」核对是否为系统渲染所致。 |
