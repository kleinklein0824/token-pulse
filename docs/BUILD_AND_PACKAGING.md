
# TokenPulse 启动与打包教程（Windows EXE / iOS / Android）

> 适用版本：TokenPulse 服务端 0.4.0，Flutter 客户端 0.4.0+11。
> 如无特别说明，命令在仓库根目录执行（`<repo>` 指你的本地仓库路径）；Windows 命令默认使用 PowerShell。

## 0. 先看结论（速查）

| 目标 | 命令 | 产物 / 入口 |
| --- | --- | --- |
| 本机零部署启动（看板 + 采集 + 本机服务） | `pnpm local` | 浏览器打开 `http://127.0.0.1:8787` |
| 本地开发云端 Server | `pnpm dev:server` | `http://127.0.0.1:8787` |
| Windows 桌面调试 | `cd apps/ios_flutter; flutter run -d windows` | 调试窗口 |
| Windows EXE 发布 | `cd apps/ios_flutter; flutter build windows --release` | `build\windows\x64\runner\Release\token_pulse.exe` |
| iOS 无签名 IPA（Windows 上走 GitHub Actions） | 推送 `main` 或手动触发 `ios-ipa.yml` | Artifact `TokenPulse-unsigned.ipa` |
| iOS 本地打包（需 macOS + Xcode） | `flutter build ipa --release` | `build/ios/ipa/*.ipa` |
| Android APK | 先生成 `android/` 工程，再 `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| Android AAB（上架） | `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` |

三个必须先知道的事实：

1. Flutter 客户端位于 `apps/ios_flutter/`，**现有平台目录只有 `ios/`、`web/`、`windows/`，没有 `android/`**。Android 打包前需要先生成 Android 工程（见第 6 节）。
2. iOS 工程只能在 **macOS + Xcode** 上编译签名；Windows 上可用仓库自带的 GitHub Actions 产出**无签名 IPA**（AltStore / Sideloadly / TrollStore 侧载，或自行重签）。
3. Windows 的 `.exe` 依赖同目录的 DLL 与 `data\` 目录，**必须分发整个 Release 目录**，不能只拷贝 `token_pulse.exe`。

## 1. 环境要求

| 工具 | 版本要求 | 说明 |
| --- | --- | --- |
| Node.js | ≥ 22.15（CI 用 22，开发用 26） | Collector 使用 `node:sqlite`；根 `package.json` 写的是 ≥20，实际请按 22.15+ |
| pnpm | ≥ 10（CI 用 11.21.0） | 根 `package.json` 的 scripts 依赖 pnpm |
| Flutter | 3.44.x（Dart ≥ 3.12.2） | CI 使用 Flutter 3.44.8 |
| Visual Studio 2022 | 勾选「使用 C++ 的桌面开发」 | 仅 Windows 桌面构建需要，`flutter doctor` 中 Visual Studio 应为 √ |
| Xcode | 15+（iOS 最低 16.0） | 仅 macOS 上构建 iOS 需要 |
| Android SDK / JDK | Android SDK（含对应 Platform / Build-Tools）、JDK 17+ | 仅 Android 构建需要 |
| Docker / Docker Compose | 可选 | 仅服务器容器化部署需要 |

检查环境：

```powershell
node -v
pnpm -v
flutter doctor -v
```

若 `flutter doctor` 的 Android toolchain 提示「Some Android licenses not accepted」，执行以下命令并一路输入 `y`：

```powershell
flutter doctor --android-licenses
```

## 2. 首次准备（拉代码后执行一次）

```powershell
cd "<repo>"

# Node 侧：安装依赖并构建 shared / server / collector
pnpm install
pnpm build

# Flutter 侧：安装 Dart 依赖
cd apps\ios_flutter
flutter pub get
```

构建产物：`packages/shared/dist`、`packages/server/dist`、`packages/collector/dist`（CLI 入口为 `packages/collector/dist/cli.js`）。

可选校验：

```powershell
# 仓库根目录
pnpm typecheck
pnpm test

# apps\ios_flutter 目录
flutter analyze --no-fatal-infos
flutter test
```

## 3. 项目启动命令

### 3.1 方式 A：零部署本机模式（推荐首次体验）

一条命令同时启动本机 Server、SQLite、Collector 扫描循环，并在存在 `apps/ios_flutter/build/web` 时托管 Flutter Web 看板。

```powershell
cd "<repo>"
pnpm build                 # 首次或改动代码后执行
pnpm local                 # 等价于 node packages/collector/dist/cli.js local
```

- 浏览器自动打开 `http://127.0.0.1:8787`；只监听 `127.0.0.1`。
- 数据、Token、SQLite 位于 `~/.token-pulse/local/`（可用 `TOKEN_PULSE_HOME` 或 `--config <目录>` 隔离）。
- 想看 Web 看板需先构建 Web：`cd apps\ios_flutter; flutter build web --release`（产物在 `build/web`，`pnpm local` 会自动探测）。
- 常用参数：

```powershell
node packages/collector/dist/cli.js local --port 8799 --interval 30 --no-open
node packages/collector/dist/cli.js local --no-web          # 只提供 API，不托管 Web 看板
node packages/collector/dist/cli.js local --once --json     # 只扫描并同步一轮后退出
node packages/collector/dist/cli.js local --cloud-url https://<域名> --cloud-token <tp_dev_...>  # 混合同步到云端
node packages/collector/dist/cli.js local --no-cloud-sync   # 本次启动强制纯本机
```

### 3.2 方式 B：本地开发云端 Server + Flutter 客户端

**终端 1 —— 启动 Server（PowerShell）：**

```powershell
cd "<repo>"
$env:TOKEN_PULSE_ADMIN_KEY = (node -e "console.log(require('crypto').randomBytes(32).toString('hex'))")
$env:CORS_ORIGIN = "http://localhost:5273,http://localhost:*"   # 浏览器 Web 端跨域需要；原生 App 不需要
pnpm dev:server        # 等价于 pnpm --filter @token-pulse/server dev，默认 0.0.0.0:8787
```

> bash / zsh 下用 `export TOKEN_PULSE_ADMIN_KEY=...`、`export CORS_ORIGIN=...`。
> `TOKEN_PULSE_ADMIN_KEY` 必填，否则 Server 启动即报错。可用 `PORT`、`HOST`、`DATABASE_PATH` 覆盖默认值（默认数据库 `packages/server/data/tokenpulse.sqlite`）。

验证：

```powershell
curl.exe http://127.0.0.1:8787/health    # 期望返回 {"ok":true,...}
```

生产方式启动（先构建再运行）：

```powershell
pnpm build
$env:TOKEN_PULSE_ADMIN_KEY = "<你的长随机密钥>"
pnpm --filter @token-pulse/server start
```

**终端 2 ——（可选）注入 30 天仿真数据用于 UI 联调：**

```powershell
cd "<repo>"
pnpm seed:mock -- --server http://127.0.0.1:8787 --admin-key "$env:TOKEN_PULSE_ADMIN_KEY" --days 30 --seed 42
# 若当前终端已设置 TOKEN_PULSE_ADMIN_KEY，也可用：
pnpm --filter @token-pulse/server seed-mock -- --server http://127.0.0.1:8787 --days 30 --seed 42
```

脚本结束会打印新签发的 device token 与 read token（只显示一次），请复制保存。

**终端 3 ——（可选）Collector 采集本机真实用量：**

```powershell
cd "<repo>"
node packages/collector/dist/cli.js init --server-url http://127.0.0.1:8787 --device-token <DEVICE_TOKEN> --device-name <设备名>
node packages/collector/dist/cli.js doctor
node packages/collector/dist/cli.js scan --once
node packages/collector/dist/cli.js daemon start
node packages/collector/dist/cli.js status
```

**终端 4 —— 运行 Flutter 看板（三种方式任选）：**

```powershell
cd "<repo>\apps\ios_flutter"

# Windows 桌面（推荐本机验证）
flutter run -d windows

# Web：固定 5273 端口 + 持久化浏览器配置（令牌只填一次）
flutter run -d chrome --web-port 5273 "--web-browser-flag=--user-data-dir=$env:USERPROFILE/.token-pulse/chrome-dev-profile"

# Edge
flutter run -d edge --web-port 5273 "--web-browser-flag=--user-data-dir=$env:USERPROFILE/.token-pulse/edge-dev-profile"
```

- 或在仓库根目录执行 `pnpm run dev:web`（先确保本机启动助手在线，再以固定 5273 启动 Chrome Web）。
- 或先 `pnpm local:helper` 启动本机启动助手（`http://127.0.0.1:8790`），再用 VS Code 的具名配置按 F5（`TokenPulse · Chrome (Web)` / `TokenPulse · Edge (Web)` / `TokenPulse · Windows 桌面`）。
- **不要**直接执行不带参数的 `flutter run -d chrome`：随机端口 + 临时浏览器配置会导致来源变化、令牌失效、CORS 拦截。
- 在 App 内「设置与设备 → 数据来源 → 云端模式」填 `http://127.0.0.1:8787` 与 Read Token。真机 / 模拟器访问宿主机时，`127.0.0.1` 指向手机自身，需改用局域网 IP 或公网 HTTPS 地址。

### 3.3 Docker Compose 部署（可选，服务器）

```bash
cp .env.example .env      # 填写 TOKEN_PULSE_ADMIN_KEY（及可选 CORS_ORIGIN / 端口）
docker compose up -d --build
docker compose ps
curl http://127.0.0.1:8787/health
```

- 默认绑定 `127.0.0.1:8787`，由 Nginx / Caddy / 宝塔反代提供 HTTPS。
- 通用云服务器部署（Ubuntu/Debian + Docker Compose + Nginx）见 `deploy/DEPLOY_CLOUD.md`；
- 宝塔面板部署与签发令牌见 `deploy/baota/DEPLOY_BAOTA.md`；完整联动步骤见根目录 `README.md`。

## 4. Windows EXE 打包

### 4.1 构建

```powershell
cd "<repo>\apps\ios_flutter"
flutter pub get
flutter build windows --release
```

构建产物目录：

```text
apps\ios_flutter\build\windows\x64\runner\Release\
├─ token_pulse.exe                        # 主程序
├─ flutter_windows.dll                    # Flutter 引擎
├─ flutter_secure_storage_windows_plugin.dll
├─ dartjni.dll
├─ native_assets.json
└─ data\                                  # flutter_assets、icudtl.dat、app.so 等
```

可选参数（版本号默认取自 `pubspec.yaml` 的 `version: 0.4.0+11`）：

```powershell
flutter build windows --release --build-name 0.4.0 --build-number 12
```

### 4.2 分发

**整个 `Release\` 目录一起分发**（可压缩为 zip），目标机器解压后双击 `token_pulse.exe` 即可：

```powershell
cd "<repo>"
$release = "apps\ios_flutter\build\windows\x64\runner\Release"
New-Item -ItemType Directory -Force dist | Out-Null
Compress-Archive -Path "$release\*" -DestinationPath "dist\TokenPulse-Windows-x64.zip" -Force
```

- 生成安装包（可选）：用 Inno Setup 或 WiX 把上述整个目录打进安装程序；图标位于 `windows\runner\resources\app_icon.ico`（由 `tool/generate_brand_icons.py` 生成）。

### 4.3 关于「本机模式」的后端依赖

`token_pulse.exe` 只包含 Flutter 客户端，**不包含 Node.js 与本机后端**。Windows 桌面端自动拉起本机后端时会按以下顺序查找（`lib/services/local_backend_io.dart`）：

1. 环境变量 `TOKEN_PULSE_LOCAL_CLI` 指定的 CLI 路径（`.js/.mjs/.cjs` 用 `TOKEN_PULSE_NODE` 或自动找到的 node 执行）；
2. 可执行文件同目录 `local-backend\cli.js`；
3. 可执行文件同目录 `token-pulse.exe`（sidecar）；
4. 从当前目录与 exe 所在目录向上查找 `packages\collector\dist\cli.js`（仓库结构）；
5. PATH 中的 `token-pulse`。

因此：

- 在**开发机**（仓库内）运行 exe：直接可用本机模式，会自动找到仓库里的 `packages\collector\dist\cli.js`。
- 分发到**其他电脑**：
  - 只连云端：不需要本机后端，在 App 里填云端地址 + Read Token 即可；
  - 需要本机模式：目标机器需安装 Node.js ≥ 22.15，并把完整仓库（含 `node_modules` 与 `packages\collector\dist\cli.js`）放在 exe 上层目录，或设置 `TOKEN_PULSE_LOCAL_CLI` 指向 CLI；也可以把 CLI 及其依赖打包成独立后端放到 `local-backend\cli.js`。
- Node 查找顺序：`TOKEN_PULSE_NODE` → PATH → 常见安装目录（`C:\Program Files\nodejs`、`%LOCALAPPDATA%\Programs\nodejs`、Volta、nvm、scoop 等）。

### 4.4 中文路径构建失败的处理

仓库路径含中文或空格时，Windows 桌面 CMake / MSBuild 构建可能报 `Unable to read file ... app.dill` 之类的编码错误。可建立纯 ASCII 目录联接后在其中构建（把 `<repo>` 换成实际仓库路径）：

```powershell
# 目录联接（目标必须已存在）
New-Item -ItemType Junction -Path C:\tp-build -Target "<repo>"
cd C:\tp-build\apps\ios_flutter
flutter clean
flutter pub get
flutter build windows --release
# 产物仍在真实仓库路径下：<repo>\apps\ios_flutter\build\windows\x64\runner\Release\
```

Junction 与目标共享同一份文件，不需要复制仓库。

## 5. iOS 打包

### 5.1 前置条件

- 一台 macOS 机器 + Xcode 15 或更新版本（iOS 最低部署版本 16.0），并安装 CocoaPods（`brew install cocoapods` 或 `sudo gem install cocoapods`）。
- 首次在 macOS 上执行 `flutter pub get`；`cd ios && pod install` 通常由 `flutter build` 自动触发，如失败可手动执行 `pod install --repo-update`。
- 真机 / 上架需要 Apple Developer 账号配置签名；仅验证编译可用 `--no-codesign`。

### 5.2 本地构建（macOS）

```bash
cd apps/ios_flutter
flutter pub get
flutter test
flutter analyze --no-fatal-infos

# 1) 不签名编译（验证 Dart 侧与 iOS 工程，不含 Widget Extension）
flutter build ios --release --no-codesign

# 2) 有签名配置后构建 IPA（先在 Xcode 配好 Team 与 Bundle ID）
flutter build ipa --release
# 可选导出方式：app-store（默认）/ ad-hoc / development / enterprise
flutter build ipa --release --export-method ad-hoc
# 覆盖版本号（对应 pubspec 的 0.4.0+11）
flutter build ipa --release --build-name 0.4.0 --build-number 12
```

- 产物：`apps/ios_flutter/build/ios/ipa/*.ipa`（无签名编译产物为 `build/ios/iphoneos/Runner.app`）。
- 签名配置：用 Xcode 打开 `ios/Runner.xcworkspace`（不要开 `.xcodeproj`）→ Runner target → Signing & Capabilities → 选择 Team，并把占位 Bundle ID `com.example.tokenpulse` 改成你自己的（如 `com.yourname.tokenpulse`）。
- WidgetKit 小组件：`ios/TokenPulseWidget/TokenPulseWidget.swift` 是模板，Widget Extension target 尚未加入 `project.pbxproj`，需按 `apps/ios_flutter/ios/WIDGET_SETUP.md` 在 Xcode 中手动添加并同步修改 App Group（`group.com.example.tokenpulse`）等标识符。
- `Info.plist` 已为开发场景开启 `NSAllowsLocalNetworking`，生产环境请使用 HTTPS。

### 5.3 手动生成无签名 IPA（macOS，与 CI 相同）

```bash
cd apps/ios_flutter
flutter build ios --release --no-codesign
rm -rf build/ipa && mkdir -p build/ipa/Payload
cp -R build/ios/iphoneos/Runner.app build/ipa/Payload/Runner.app
cd build/ipa
zip -qry ../../TokenPulse-unsigned.ipa Payload
ls -lh ../../TokenPulse-unsigned.ipa
```

- 无签名 IPA 可用 AltStore / Sideloadly / TrollStore 侧载，或用你自己的证书重签（如 `fastlane sigh resign` / `codesign`）。
- `ios/` 工程配置与 Widget 模板已就绪；真机编译与签名需在 macOS + Xcode 中按第 5.1 节完成。

### 5.4 GitHub Actions 自动打包（Windows 上也能拿到 IPA）

仓库已带两个工作流：

- `.github/workflows/ios-ipa.yml`：在 `macos-15` 上使用 Flutter 3.44.8，执行 `flutter doctor -v` → `flutter pub get` → `flutter analyze --no-fatal-infos` → `flutter test` → `flutter build ios --release --no-codesign` → 打包 `TokenPulse-unsigned.ipa` 并上传 Artifact（名称 `TokenPulse-unsigned-ipa`）。
  - 触发：`workflow_dispatch` 手动触发、`workflow_call`，以及推送到 `main` 且改动 `apps/ios_flutter/**`、`packages/shared/**` 或工作流文件本身。
- `.github/workflows/release.yml`：推送 `v*` 标签时触发，并行运行 `build-ipa`、`verify-node`（pnpm install / build / typecheck / test）、`build-server-bundle`（`python3 scripts/build_baota_bundle.py`）与 `build-windows`（便携 ZIP + Inno Setup 安装包），最后发布 GitHub Release，资产为 `TokenPulse-unsigned-<tag>.ipa`、`tokenpulse-server-baota-<tag>.zip`、`TokenPulse-v<版本>-windows-x64-portable.zip` 与 `TokenPulse-v<版本>-windows-x64-setup.exe`。

使用方式：

```powershell
# 1) 手动触发（需已安装并登录 GitHub CLI）
gh workflow run ios-ipa.yml
gh run list --workflow ios-ipa.yml
gh run download <run-id> -n TokenPulse-unsigned-ipa

# 2) 发版：打 tag 推送，自动发布 Release（可先在 .github/release-notes/<tag>.md 写发布说明）
git tag v0.4.1          # 示例：下一个版本标签
git push origin v0.4.1
```

也可以在 GitHub 网页 Actions 页面点击「Run workflow」触发。

## 6. Android 打包

### 6.1 现状与首次生成 Android 工程

仓库的 Flutter 客户端目前**没有 `android/` 目录**（只有 `ios/`、`web/`、`windows/`）。首次打包前在 `apps/ios_flutter` 下生成 Android 平台脚手架：

```powershell
cd "<repo>\apps\ios_flutter"
flutter create --platforms=android --org com.example .
# 如想用自己的包名前缀：--org com.yourcompany（applicationId 会变成 com.yourcompany.token_pulse）
```

- 该命令只补齐缺失的 `android/` 平台目录（以及必要配置），不会覆盖 `lib/`、`pubspec.yaml` 等已有源码；建议先 `git status` 确认改动。
- 生成后默认 `applicationId = com.example.token_pulse`，应用名 `token_pulse`（可在 `android/app/src/main/AndroidManifest.xml` 的 `android:label` 修改）。
- 若 `flutter doctor` 提示 **部分 licenses 未接受**，先执行 `flutter doctor --android-licenses`。
- JDK：需要 JDK 17+；若 Gradle 报 JDK 不兼容，可在 Android Studio 的 Settings → Build Tools → Gradle 中改用 Android Studio 自带 JBR，或设置 `JAVA_HOME` 指向 JDK 17/21。
- 依赖说明：`flutter_secure_storage 11.2.0` 的 Android `minSdk = 24`，`home_widget 0.11.0` 为 23；Flutter 3.44 模板默认 `minSdk = flutter.minSdkVersion`（24）、`compileSdk/targetSdk = 36`，默认即可满足。如模板不同导致报错，把 `android/app/build.gradle.kts` 中 `minSdk` 设为 24 或 `flutter.minSdkVersion`。
- `home_widget` 已作为依赖引入；Android 桌面小组件如需实际显示，需要额外添加 AppWidgetProvider 与 `home_widget` 接收器配置（仓库当前只带了 iOS Widget 模板），不影响 APK 构建。

### 6.2 调试运行与构建

```powershell
cd "<repo>\apps\ios_flutter"
flutter devices
flutter run -d <android-device-id>          # 调试运行（USB 调试或模拟器）
flutter build apk --debug                   # 调试 APK
```

Release 构建：

```powershell
# 通用 APK（包含全部 ABI，体积最大）
flutter build apk --release
# 按 ABI 拆分（体积更小，推荐分发）
flutter build apk --release --split-per-abi
# Google Play 上架用 AAB
flutter build appbundle --release
```

产物路径：

| 命令 | 产物 |
| --- | --- |
| `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| `flutter build apk --release --split-per-abi` | `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk`、`app-arm64-v8a-release.apk`、`app-x86_64-release.apk` |
| `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` |

安装到设备：

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
# adb 位于 %ANDROID_HOME%\platform-tools\adb.exe
```

> 未配置签名时，Flutter 模板的 release 构建默认使用 debug 签名（`signingConfig = signingConfigs.getByName("debug")`），可本机安装但**不能上架**。正式发布前按 6.3 配置签名。

### 6.3 配置正式签名（release keystore）

1）生成上传密钥（Windows PowerShell，密码自行设置并妥善保存）：

```powershell
keytool -genkey -v -keystore "$env:USERPROFILE\upload-keystore.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

2）新建 `apps\ios_flutter\android\key.properties`（**不要提交到 Git**）：

```properties
storePassword=你的keystore密码
keyPassword=你的key密码
keyAlias=upload
storeFile=C:/Users/你的用户名/upload-keystore.jks
```

> Windows 路径请用正斜杠 `/` 或双反斜杠 `\\`；也可以把 keystore 放到 `android/app/` 下，`storeFile` 写相对路径（相对 `android/app`）。

3）编辑 `apps\ios_flutter\android\app\build.gradle.kts`（Flutter 3.44 默认是 Kotlin DSL）。文件开头写成：

```kotlin
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
```

然后在 `android { ... }` 块内加入签名配置，并把 `buildTypes` 的 release 改为使用它：

```kotlin
android {
    // ... namespace / compileSdk / defaultConfig 等保持模板默认

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
```

> 若生成的工程是 Groovy 版 `build.gradle`，对应写法为 `storeFile file(keystoreProperties['storeFile'])` 等。

4）重新构建：

```powershell
cd "<repo>\apps\ios_flutter"
flutter build apk --release
flutter build appbundle --release
```

5）把以下内容加入 `apps\ios_flutter\.gitignore`（若尚未存在）：

```gitignore
android/key.properties
**/*.jks
**/*.keystore
```

### 6.4 Android 连接本地 HTTP 服务

Android 9+ 默认禁止明文 HTTP。调试时如果 App 连接 `http://192.168.x.x:8787` 失败（`CLEARTEXT communication not permitted`），可在 `android/app/src/main/AndroidManifest.xml` 的 `<application>` 上临时加 `android:usesCleartextTraffic="true"`（仅调试用），或改用 HTTPS / 反向代理；生产环境不要开启明文。

## 7. 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| Server 启动报 `TOKEN_PULSE_ADMIN_KEY is required` | 先设置环境变量 `TOKEN_PULSE_ADMIN_KEY` 再启动 |
| Web 端显示「无法连接服务器」 | 固定端口 5273、用 `http://localhost:5273` 打开、服务端设置 `CORS_ORIGIN` 后重启 |
| 每次启动都要重填 Token | 用了随机端口或临时浏览器配置；用 `--web-port 5273` + 持久 `--user-data-dir`（绝对路径）或 VS Code 具名配置 |
| Windows 构建报 `Unable to read file ... app.dill` | 中文路径问题，用 `C:\tp-build` Junction 后在 ASCII 路径下构建（4.4 节） |
| Windows 双击 exe 后无法用本机模式 | 目标机缺 Node.js 或找不到 collector CLI；只连云端则无需本机后端（4.3 节） |
| iOS 在 Windows 上无法构建 | iOS 只能在 macOS + Xcode 构建；Windows 上可用 GitHub Actions `ios-ipa.yml` 获取无签名 IPA |
| iOS 真机连接失败 | `127.0.0.1` 在手机上指向手机自身，改用电脑局域网 IP，并允许本地网络权限；生产用 HTTPS |
| Android 构建提示 licenses 未接受 | `flutter doctor --android-licenses` 逐条接受 |
| Android 无 `android/` 目录 | 先执行 `flutter create --platforms=android --org com.example .`（6.1 节） |
| Android release 不能上架 | 默认是 debug 签名，按 6.3 配置 release keystore 后重新构建 |
| Android 访问本地 HTTP 被拒 | 调试时开启 `usesCleartextTraffic` 或使用 HTTPS（6.4 节） |
| Widget Extension 缺失 | 不在 `project.pbxproj` 中，需按 `ios/WIDGET_SETUP.md` 在 Xcode 手动添加 |

## 8. 相关文档

- `README.md`：项目总览、快速开始、云端联动部署、本机模式
- `docs/RUNBOOK.md`：日常运行、令牌保存位置、排障
- `docs/DESIGN.md`：架构、API 契约、安全清单
- `apps/ios_flutter/README.md`：Flutter 客户端说明、VSCode 启动配置、已知限制
- `apps/ios_flutter/ios/WIDGET_SETUP.md`：WidgetKit 小组件配置
- `deploy/DEPLOY_CLOUD.md`：通用云服务器部署（Ubuntu/Debian + Docker Compose + Nginx + Let's Encrypt HTTPS）
- `deploy/baota/DEPLOY_BAOTA.md`：宝塔面板部署
- `SECURITY.md`：安全策略与漏洞报告方式
