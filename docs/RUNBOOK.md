# TokenPulse 日常使用与运维手册

> 适用当前版本：看板新增四指标 / Cache 命中率 / 模型排行 / 构成面板，服务端按查看端时区动态分桶（commit `e20ac50` 及以后）。
> 一句话版本：**Read Token 每个客户端只需填一次，之后启动不用再填**；浏览器端务必用固定端口/固定域名打开，否则浏览器会把令牌当成另一个站点的数据。

---

## 1. 令牌存在哪里？什么时候才需要重填？

App 通过 `flutter_secure_storage` 保存「云端服务地址」和「Read Token」。它们只保存在运行 App 的那台设备/浏览器里，不会上传到服务器，也不会写进看板缓存快照。

| 运行端 | 配置保存在哪 | 重跑 / 重启后 | 什么情况才需要重填 |
| --- | --- | --- | --- |
| **Windows 桌面**（`flutter run -d windows`） | 系统安全存储（Windows 上由 DPAPI 加密的本机凭据文件） | 保留，无需重填 | 点了「清除配置」；换了 Windows 用户或重装系统 |
| **iOS 真机 / 模拟器** | iOS Keychain（`first_unlock_this_device`） | 杀掉 App、重启手机都保留；同一 Bundle ID 覆盖安装通常也保留 | 点了「清除配置」；卸载导致系统清掉 Keychain；换 Bundle ID 或换设备 |
| **Chrome / Edge 本地 Web**（`http://localhost:5273`） | 浏览器中**该来源**（协议 + 主机 + 端口）下的 WebCrypto 加密本地存储 | 用 VS Code 具名配置启动时保留（固定 5273 + 独立持久化浏览器配置目录 `.dart_tool/tp-chrome-profile` / `tp-edge-profile`），再次 F5 不用重填 | 换了端口（随机端口）、换成 `127.0.0.1` 打开、直接执行 `flutter run -d chrome`（临时浏览器配置，关掉即丢）、`flutter clean` 删除 `.dart_tool`、清除站点数据 |
| **浏览器访问已部署的 Web 域名** | 同上，按域名保存 | 保留，无需重填 | 换域名 / 清除站点数据 / 换浏览器 |

需要记住的三点：

1. **每个客户端各存一份**：电脑浏览器 + Windows 桌面 + iPhone = 共 3 份，各自填一次；它们之间不会自动同步。可以用同一个 Read Token，也可以每个客户端单独签发一个（方便单独吊销）。
2. **Web 端按来源隔离**：`http://localhost:5273`、`http://127.0.0.1:5273`、`http://localhost:54321` 在浏览器眼里是三个不同的站点，令牌不共享。因此本仓库的 VS Code 启动配置固定用 `--web-port 5273`，并通过 `--web-browser-flag=--user-data-dir=<绝对路径>` 把浏览器配置放进项目 `.dart_tool/` 下持久化；请始终用它启动。直接执行 `flutter run -d chrome` 会使用临时浏览器配置（`Temp\flutter_tools.*`），每次启动都是全新站点存储，且随机端口会被云端 CORS 拦截。
3. **令牌不会自动过期**：只有被吊销/删除后才失效。每次填完点 **「保存并校验」**，看到「连接校验成功，配置已保存」和绿色「连接正常」即完成；以后启动 App 直接看数据即可。

---

## 2. 一次性初始化（首次使用或服务端更新后）

### 2.1 云端服务端（阿里云 + 宝塔）

服务器上已有旧版本时，更新服务端不需要重填任何 App 令牌（数据库卷和 `.env` 都会保留）：

```bash
cd /www/wwwroot
unzip -o tokenpulse-server-baota.zip        # 部署包 dist/tokenpulse-server-baota.zip
cd /www/wwwroot/token-pulse-server
bash deploy.sh
curl -s https://<你的域名>/health           # 期望 {"ok":true,...}
```

- `deploy.sh` 会保留已有的 `.env`（包括 Admin Key 与自定义端口 `TOKEN_PULSE_PORT`），重建镜像并启动容器。
- 仅当本次升级涉及「厂商归因 / 官方定价」口径且之前未做过时，才需要再执行 `bash repair-history.sh` 并在电脑上 `node packages/collector/dist/cli.js rescan --json`；日常更新不需要。
- 如果浏览器要访问本地开发 Web（`http://localhost:5273`），确认 `.env` 中包含：

  ```dotenv
  CORS_ORIGIN=http://localhost:5273,http://localhost:*
  ```

  修改后重新 `bash deploy.sh` 生效。`http://localhost:*` 表示放行 `localhost` 任意端口（可选，兼容随机端口的本地调试；当前线上 `.env` 若只有 `http://localhost:5273` 也能正常用 VS Code 配置）。iOS 与 Windows 原生客户端不走 CORS，无需此项。
- Nginx 需按 `deploy/baota/nginx-baota-snippet.conf` 配置（SSE 关闭缓冲、访问日志不记录 `?token=`）。

### 2.2 签发令牌（在服务器部署目录执行）

```bash
cd /www/wwwroot/token-pulse-server
bash create-token.sh device "Workstation-Win" "Workstation-Win"   # 给电脑 Collector 用
bash create-token.sh read "iPhone"                                # 给 iPhone 看板用
bash create-token.sh read "Chrome-Web"                            # 给电脑浏览器/桌面看板用
```

- `device` 令牌用于 `token-pulse init` 的 Collector 写入；`read` 令牌用于 App 看板只读。**两者不能混用**（用 device 令牌看看板接口会得到 403）。
- 明文只显示一次，服务端只存 SHA-256 哈希；请立即存到密码管理器。记下返回里的 `token_info.id`，以后吊销时用。
- 令牌不要发在聊天、截图、Issue 或提交进 Git。

### 2.3 电脑 Collector（Windows 示例，只需一次）

```powershell
cd "E:\AI Token 计量系统"
node packages/collector/dist/cli.js init --server-url https://<你的域名> --device-token <DEVICE_TOKEN> --device-name Workstation-Win
node packages/collector/dist/cli.js doctor
node packages/collector/dist/cli.js daemon start
node packages/collector/dist/cli.js status
```

- `init` 会把地址与 device 令牌写入 `%USERPROFILE%\.token-pulse\config.json`，并生成这台电脑独立的设备 salt / device_id；以后重启 daemon 不需要再填。
- 日常只需要确认 `status` 里 daemon 在运行；日志在 `%USERPROFILE%\.token-pulse\daemon.log`。
- 开机自启（任务计划程序）见根目录 `README.md` 的「Collector 开机自启」。
- 更新了模型归因/定价口径后需要清空状态重扫时用 `rescan --json`（会自动停止 daemon → 删除状态库 → 全量重扫上传 → 重启）。

---

## 3. 电脑上日常运行

### 3.1 推荐方式：VS Code 具名配置

1. 用 VS Code 打开仓库根目录 `E:\AI Token 计量系统`（或 `apps/ios_flutter`）。
2. 左侧「运行和调试」下拉选择具名配置，按 F5：
   - **`TokenPulse · Chrome (Web)`**：固定端口 5273 启动 Chrome，并使用持久化浏览器配置目录 `.dart_tool/tp-chrome-profile`（保持来源与站点存储不变，令牌只填一次）。
   - **`TokenPulse · Edge (Web)`**：同上，使用 Edge（配置目录 `.dart_tool/tp-edge-profile`）。
   - **`TokenPulse · Windows 桌面`**：原生桌面窗口，令牌存系统安全存储。
   - **`TokenPulse · 设备选择器（iPhone 模拟器 / 其他浏览器）`**：使用状态栏当前选中的设备。
3. 不要直接按 F5 不选配置，不要在终端直接执行不带参数的 `flutter run`，也不要使用其他端口启动 Chrome（随机端口 + 临时浏览器配置会同时导致「无法连接服务器」和每次重填令牌）。

### 3.2 命令行启动（需要手动时）

```powershell
cd "E:\AI Token 计量系统\apps\ios_flutter"
flutter pub get

# Web：必须显式固定 5273，且用 localhost 打开
# 想让命令行启动也持久保存令牌，需指定一个绝对路径的持久化浏览器配置目录：
flutter run -d chrome --web-port 5273 "--web-browser-flag=--user-data-dir=$env:USERPROFILE/.token-pulse/chrome-dev-profile"

# Windows 桌面
flutter run -d windows
```

- 不要省略 `--web-port 5273`（随机端口 = 新的浏览器来源 = 需要重填令牌，而且旧服务端 CORS 不一定放行）。
- 只写 `flutter run -d chrome --web-port 5273` 而不带 `--web-browser-flag=--user-data-dir=...` 时，Flutter 会使用临时浏览器配置，**关闭窗口后令牌丢失**，下次要重填；推荐直接用上面的 VS Code 具名配置。
- `--user-data-dir` 必须是**绝对路径**（相对路径会导致 Flutter 启动 Chrome 失败，报 `Failed to launch browser after 3 tries`）。
- 不要用 `http://127.0.0.1:5273` 打开，它与 `http://localhost:5273` 是不同来源。
- 浏览器直接访问 `http://localhost:5273` 与 `flutter run` 启动的页面共享同一来源和已保存令牌。

### 3.3 App 内首次配置（每个客户端只做一次）

1. 打开底部 Tab **设置与设备 → 云端连接**。
2. 「云端服务地址」填 `https://<你的域名>`（App 会自动补全 `/api/v1`，不要填页面路径）。
3. 「Read Token」只粘贴 `tp_rd_` 开头的令牌本体：**不要带 `Bearer ` 前缀、引号或空格**（App 会自动加 `Bearer `，多带一个会返回 401）。
4. 点 **「保存并校验」**，期望提示「连接校验成功，配置已保存」，状态变为绿色「连接正常 · 已校验云端服务与 Read Token」。
5. 以后直接启动 App 即可。需要更换令牌或地址时重新填一次并保存；点 **「清除配置」** 才会删除本机保存的地址和令牌。

### 3.4 把 Web 版部署到自己的 HTTPS 域名（可选）

```powershell
cd "E:\AI Token 计量系统\apps\ios_flutter"
flutter build web --release       # 产物在 build/web
```

把 `build/web` 放到 HTTPS 静态站点即可。令牌会按该站点域名保存一次。若 Web 与 API 不同域名，需要把该域名加入服务端 `CORS_ORIGIN`；同域名反代则不需要。

---

## 4. iPhone 日常使用

1. **安装**：用 Xcode 或 GitHub Actions 打包 IPA 后，通过 AltStore / Sideloadly 等方式签名安装（未签名 IPA 不能直接装到零售机）。
2. **首次配置**：打开 App → 设置与设备 → 填 `https://<你的域名>` 与 Read Token → 保存并校验。
3. **以后启动**：直接打开看首页即可，Keychain 会记住令牌；杀进程、重启手机、同一 Bundle ID 覆盖安装通常都不需要重填。只有卸载/抹机、更换 Bundle ID 或点了「清除配置」才需要重填。
4. **外网访问**需要有效 HTTPS 证书的公网域名；iOS ATS 默认拒绝明文 HTTP（localhost 调试例外）。
5. **时区 / VPN 切换**：回到 App 或收到 SSE 推送时会自动检测时区偏移变化并重拉，记录不会丢，总量按 UTC 不变，只影响「今日/某日」的自然日归属。
6. **小组件 WidgetKit**：需要在 macOS 的 Xcode 中按 `apps/ios_flutter/ios/WIDGET_SETUP.md` 添加 Widget Extension（GitHub Actions 默认产物只有主 App）。

---

## 5. 令牌管理：查看、吊销、轮换

在服务器的部署目录执行（请先确认 `.env` 中变量名与端口，默认 `TOKEN_PULSE_PORT=8787`，你当前服务器上可能已改为 `8788`）：

```bash
cd /www/wwwroot/token-pulse-server
ADMIN_KEY=$(grep '^TOKEN_PULSE_ADMIN_KEY=' .env | cut -d= -f2-)
PORT=$(grep '^TOKEN_PULSE_PORT=' .env | cut -d= -f2-)

# 列出令牌元数据（id / kind / label / device_id / created_at / last_used_at / revoked_at，不含明文）
curl -s "http://127.0.0.1:$PORT/api/v1/admin/tokens" -H "X-Admin-Key: $ADMIN_KEY"

# 吊销某个令牌（把 <token-id> 换成上一步列出的 id）；吊销立即生效，不可恢复
curl -s -X DELETE "http://127.0.0.1:$PORT/api/v1/admin/tokens/<token-id>" -H "X-Admin-Key: $ADMIN_KEY"
```

- 也可以只吊销设备令牌（该电脑的 Collector 将 401，需要重新签发并 `init`），或只吊销某个 Read Token。
- **轮换步骤**：① 签发新令牌 → ② 在对应客户端设置里填入新令牌并保存校验成功 → ③ 吊销旧令牌 id。历史事件数据不受影响。
- **安全提醒**：如果 Read Token 曾出现在聊天记录、截图或公共日志中，建议按上面步骤轮换一次（签发新的 → App 内更新 → 吊销旧 id）。不要提交 `.env`、`config.json` 或任何令牌明文；本仓库 `.gitignore` 已忽略 `.env`。
- 电脑端的 device 令牌存在 `%USERPROFILE%\.token-pulse\config.json`；如怀疑泄漏，同样在服务器签发新 device 令牌并重新 `token-pulse init`，然后吊销旧设备令牌。

---

## 6. 每次启动前 30 秒检查清单

```powershell
# 1) 云端健康检查（期望 {"ok":true,...}）
curl.exe -s https://<你的域名>/health

# 2) Collector 守护进程与上报状态
node packages/collector/dist/cli.js status
# 若 daemon 没运行：
node packages/collector/dist/cli.js daemon start
```

3. 启动 App：VS Code 按 F5 选 `TokenPulse · Chrome (Web)`（或 `Windows 桌面`），或把已装的 iPhone App 打开。
4. 首页右上角出现实时状态、数据是最新的即可。**不需要再次输入令牌。**

---

## 7. 常见问题排查

### 7.1 填入 Read Token 后没效果 / 保存失败

按顺序检查：

1. **是否只粘贴了令牌本体**：以 `tp_rd_` 开头，没有 `Bearer `、引号或空格。
2. **Web 是否在 `http://localhost:5273` 打开**：看地址栏。如果是随机端口（例如 `http://localhost:30845`）、`127.0.0.1` 或其他端口，浏览器会按来源拦截跨域请求，界面只会显示「无法连接服务器」（Web 端新版会额外提示 CORS 与 5273）。用 VS Code 具名配置 `TokenPulse · Chrome (Web)` 重启，再重新填一次。
3. **云端是否放行了当前 Web 来源**：`.env` 中 `CORS_ORIGIN` 需包含 `http://localhost:5273`（或 `http://localhost:*` 放行任意本机端口），修改后要重新 `bash deploy.sh`。
4. **地址是否填错**：只填 `https://<你的域名>`（或带 `/api/v1`），不要带尾部页面路径。
5. **用 curl 直接验证令牌是否有效**：

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' \
     -H "Authorization: Bearer <READ_TOKEN>" \
     https://<你的域名>/api/v1/devices
   ```

   - `200`：令牌有效，问题在客户端来源/CORS/地址/旧版本。
   - `401`：令牌错误或已被吊销 → 重新签发并更新 App。
   - `403`：把 device 令牌当成了 read 令牌 → 换 `create-token.sh read` 签发的令牌。

### 7.2 连接已保存、但首页没有数据或不是最新

1. 看板读取的云端数据来自 Collector 上传；先运行 `node packages/collector/dist/cli.js status`，确认 daemon 在运行、`last_error` 为空。
2. 在设置页或 `GET /api/v1/devices` 看设备是否在线（`online: true` 需最近 120 秒内有心跳/上报）。
3. 首页下拉刷新，或等待 SSE 推送 / 最多 30 秒一轮增量采集。
4. 确认时间范围（今日 / 7 天 / 30 天）和时区：采集端与查看端不在同一时区时，「今日」对应的日期会按查看端本地日历计算，差异属于正常口径。
5. 刚刚才重装/重启电脑：daemon 可能还没运行，`daemon start` 即可；或按 README 配置 Windows 计划任务开机自启。

### 7.3 重启电脑后 Collector 不工作

daemon 默认不会随系统自启，需要按根目录 `README.md` 的「Collector 开机自启 → Windows（任务计划程序）」注册一次任务；临时使用只需 `daemon start`。

### 7.4 实时数字偶尔不动，但手动刷新后有

检查宝塔站点 Nginx 是否粘贴了 `deploy/baota/nginx-baota-snippet.conf`（`/api/v1/stream/live` 必须 `proxy_buffering off`、`proxy_read_timeout` 足够长，并关闭该路径的访问日志避免 `?token=` 落盘）。浏览器 `EventSource` 用 `?token=<read_token>`，请确认填写的是 Read Token。

### 7.5 换了端口 / 从 `127.0.0.1` 打开后又要重新填

浏览器按来源保存本地存储：端口或主机名变化就是另一个站点。解决办法：始终用 VS Code 具名配置（`http://localhost:5273` + `.dart_tool/tp-chrome-profile` / `tp-edge-profile` 持久化浏览器配置）；命令行启动要带绝对路径的 `--web-browser-flag=--user-data-dir=...`；生产环境把 Web 部署到固定 HTTPS 域名。

### 7.6 服务端更新后页面/接口还是旧行为

1. 确认服务器上确实重建并运行了新镜像：`docker compose ps`，再看 `bash deploy.sh` 输出健康检查是否通过。
2. 浏览器强制刷新（Ctrl+Shift+R）清掉旧静态缓存；App 重新启动。
3. 时区修复需要「新服务端 + 新 App」同时更新：只更新一端时，旧端仍会传旧逻辑或旧缓存键。

### 7.7 `rescan` 报 EBUSY / 文件被占用

先 `node packages/collector/dist/cli.js daemon stop`，等 2–3 秒后重试；新版 Collector 已对短暂锁文件做重试（约 5 秒），仍失败说明还有别的 collector 进程占用 `collector-state.sqlite`，结束它再试。

### 7.8 令牌泄漏或想换一个

按第 5 节：签发新令牌 → App 内保存校验 → 吊销旧令牌 id。吊销后旧客户端会提示未授权/连接失败，重新填新令牌即可；已有历史数据不丢。

---

## 8. 相关文档

- [README](../README.md)：环境要求、快速开始、部署、Collector 开机自启、已知限制
- [docs/DESIGN.md](DESIGN.md)：数据契约、API、时区口径、安全清单
- [deploy/baota/DEPLOY_BAOTA.md](../deploy/baota/DEPLOY_BAOTA.md)：宝塔部署 / 更新 / 备份 / 反代片段
- [apps/ios_flutter/README.md](../apps/ios_flutter/README.md)：Flutter 功能、目录结构、主题与测试
- [apps/ios_flutter/ios/WIDGET_SETUP.md](../apps/ios_flutter/ios/WIDGET_SETUP.md)：Xcode 添加 Widget Extension 与 App Group
- [packages/collector/README.md](../packages/collector/README.md)：Collector 适配器、自定义 Harness、厂商映射
