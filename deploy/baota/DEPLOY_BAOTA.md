# TokenPulse 云端部署指南（云服务器 + 宝塔面板）

这个压缩包只包含 **TokenPulse 云端 Server（Hono + SQLite WAL）**、Docker Compose 配置、一键部署/在线升级/签发 Token 脚本和本指南。它**不包含**你电脑上的 Collector，也不包含 iOS App / IPA；也不包含任何真实密钥或域名。

> 文档里的 `pulse.example.com` 是占位示例，请全部替换成你自己的域名。
>
> 不想用宝塔面板？可以按通用教程 [`deploy/DEPLOY_CLOUD.md`](../DEPLOY_CLOUD.md) 在 Ubuntu / Debian 上用 Docker Compose + Nginx + Let's Encrypt 部署，步骤与本指南等价。

## 0. 先理解数据流

```text
电脑 Collector（token-pulse daemon，扫描 ~/.claude、~/.codex、~/.dsh、opencode 等本机日志）
        │  HTTPS + gzip 上报
        ▼
云服务器（本压缩包部署的 Server：归一化、厂商归因、定价、聚合、SSE）
        │  HTTPS + Read Token 只读
        ▼
手机 App（IPA）/ Flutter Web / Windows 看板 + WidgetKit 小组件
```

- Git 仓库与 GitHub Actions 只负责打包 IPA，**不采集、不中转数据**。
- **Flutter 应用只是只读看板**：`flutter run` 本身不扫描本机 Harness 日志，必须连接一个 Server（云端或本地 Server）。本指南部署的云端供手机在外网查看电脑实时用量。
- 想不买云服务器、只在本机看数据也可以：在本机启动 Server + Collector，然后 `flutter run` 指向 `http://127.0.0.1:8787`；步骤见仓库根目录 README 的「快速开始：本地一键联调」。

## 1. 部署前准备

- 一台 Linux 云服务器（阿里云 ECS、腾讯云 CVM、华为云等均可）并已安装宝塔面板；域名 A 记录已解析到服务器公网 IP。
- **安全组**与宝塔「安全 → 防火墙」只放行 `80`、`443`（以及你登录宝塔面板用的端口）。**不要放行 `8787`**：本包默认只把它绑定在服务器 `127.0.0.1`，公网只能通过 HTTPS 域名访问。
- 在宝塔面板「软件商店」安装 **Docker 管理器**。装好后在宝塔「终端」执行：

  ```bash
  docker --version
  docker compose version   # 应显示 Docker Compose version v2.x
  ```

  两条命令都有版本输出再继续。若没有 `docker compose`，请看第 9 节常见问题，或使用第 10 节的 Node 直装方案。

## 2. 上传压缩包并一键启动（Docker）

1. 宝塔面板 → **文件** → 进入 `/www/wwwroot/` → 上传 `tokenpulse-server-baota.zip`。
2. 右键压缩包 → **解压**，得到目录 `/www/wwwroot/token-pulse-server/`（内含 `deploy.sh`）。
3. 打开宝塔「终端」（或 SSH 登录服务器），执行：

   ```bash
   cd /www/wwwroot/token-pulse-server
   bash deploy.sh
   ```

   脚本会：检查 Docker Compose → 首次运行时自动生成 `.env` 并写入一个随机 Admin Key（权限 600）→ 执行 `docker compose up -d --build` → 等待容器健康检查通过。

   之后升级版本可直接使用部署包自带的 `upgrade.sh` 一键在线升级（见第 7 节「更新到新版本」）。

4. 首次构建需要拉取 `node:22-bookworm-slim` 基础镜像、安装依赖并编译（含 better-sqlite3 原生模块），通常 **3–10 分钟**，取决于服务器网络。看到下面的输出即成功：

   ```text
   [OK] TokenPulse 云端已启动：http://127.0.0.1:8787 ...
   ```

5. 在服务器本机验证（不经过公网）：

   ```bash
   curl http://127.0.0.1:8787/health
   # 期望：{"ok":true,...}
   ```

> `.env` 里的 `TOKEN_PULSE_ADMIN_KEY` 是签发/吊销 Token 的最高权限密钥，**不要发给任何人、不要提交到 Git、不要贴到聊天里**。`deploy.sh` 不会打印它；部署完成后宝塔「文件」中把 `.env` 权限设为 600（脚本已尝试设置）。需要查看时在服务器上执行 `grep '^TOKEN_PULSE_ADMIN_KEY=' .env`。

## 3. 签发 Token

仍在 `/www/wwwroot/token-pulse-server` 目录下执行：

```bash
# ① 设备 Token：给电脑上的 Collector（写入用）
bash create-token.sh device "Workstation-Win" "Workstation-Win"

# ② 只读 Token：给手机 App（如果以后有 Web 看板，建议为 Web 单独再签一个，便于单独吊销）
bash create-token.sh read "iPhone"
bash create-token.sh read "Web"
```

- 第三个参数 `device_name` 只是设备初始显示名提示，可省略。
- 成功时输出一段 JSON，其中 `token` 字段是明文；**明文只显示这一次**，请立刻保存到密码管理器或安全的地方。服务端只存 SHA-256 哈希，丢了只能吊销后重新签发。
- `device` Token 给 Collector 的 `init --device-token`；`read` Token 填到手机 App 的 Settings & Devices 页。
- 查看已签发 Token / 吊销：

  ```bash
  # 在服务器上查看列表（不会显示明文）
  docker compose exec -T token-pulse-server node --input-type=module -e 'const r = await fetch("http://127.0.0.1:8787/api/v1/admin/tokens", { headers: { "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY } }); console.log(JSON.stringify(await r.json(), null, 2));'
  ```

  吊销请把上面的 `fetch(...)` 改为 `fetch("http://127.0.0.1:8787/api/v1/admin/tokens/<token-id>", { method: "DELETE", headers: { "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY } })`。

## 4. 宝塔建站：HTTPS + 反向代理（SSE 不缓冲）

### 4.1 新建站点并申请证书

1. 宝塔 → **网站** → **添加站点**：域名填你的域名（如 `pulse.example.com`），根目录保持默认即可，PHP 版本选「纯静态」，不创建数据库。
2. 站点设置 → **SSL** → **Let's Encrypt** → 勾选域名 → 申请；签发成功后开启 **强制 HTTPS**。
3. 确认云服务器安全组和宝塔防火墙都放行 80、443。

### 4.2 加入反向代理配置

1. 站点设置 → **配置文件**，在 `server { ... }` 内（最后一个 `}` 之前）加入 `nginx-baota-snippet.conf` 的全部内容。这个文件就在 `/www/wwwroot/token-pulse-server/nginx-baota-snippet.conf`，可直接复制。
2. 不要同时在这个站点用「反向代理」界面再添加 `/` 代理，否则会出现重复的 `location /`。如果之前加过，请先删除那条反向代理规则。
3. 保存；宝塔会自动重载 Nginx。若提示语法错误，可在终端执行 `/www/server/nginx/sbin/nginx -t` 查看原因。

配置片段（与包内文件一致）：

```nginx
# --- TokenPulse begin ---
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
    access_log off;  # 不把 ?token=... 写入访问日志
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
# --- TokenPulse end ---
```

> SSE 实时推送的关键是 `location /api/v1/stream/live` 里的 `proxy_buffering off`、`proxy_cache off`、`gzip off` 和长 `proxy_read_timeout`，以及 `access_log off`（浏览器 Web 端只能用 `?token=` 传 Read Token，避免写入日志）。

### 4.3 公网验证

```bash
curl https://pulse.example.com/health
# 期望 {"ok":true,...}

curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"
# 期望先看到 retry: 5000 和 event: hello，然后保持连接不退出；按 Ctrl+C 结束
```

把 `pulse.example.com` 和 `<READ_TOKEN>` 换成实际值。若 `curl -N` 一直卡住没有任何输出，说明 Nginx 没有正确转发或没有生效上面的片段，见第 9 节。

## 5. 配置 CORS（仅 Web 看板需要）

- iPhone App 是原生客户端，不走浏览器 CORS，`CORS_ORIGIN` **留空即可**。
- 只有当你用浏览器打开 Flutter Web 看板、且看板来源与 API 域名不同源时，才需要设置 `CORS_ORIGIN`。例如 Web 部署在 `https://web.example.com`，或本机开发 `http://localhost:5273`：

  ```bash
  cd /www/wwwroot/token-pulse-server
  # 编辑 .env，把 CORS_ORIGIN= 改成（多个来源用英文逗号分隔，不要带末尾斜杠）：
# CORS_ORIGIN=https://web.example.com,http://localhost:5273
# 也支持 http://localhost:* 放行本机任意端口（兼容 Flutter 随机端口调试；需重新 bash deploy.sh 生效）
  docker compose up -d   # 只重建配置，不需要 --build
  ```

- 不建议在生产环境写 `*`；如果只是临时调试，也请用完改回。

## 6. 接入电脑 Collector 与手机 App

### 电脑 Collector（Windows / macOS）

在仓库目录（已执行过 `pnpm install` 与 `pnpm --filter @token-pulse/collector build`）：

```bash
# 首次：把云端 URL 与设备 Token 写入本机配置（生成本机独立 Salt 与 device_id）
token-pulse init --server-url https://pulse.example.com --device-token <DEVICE_TOKEN> --device-name Workstation-Win
# 或未做全局链接时：node packages/collector/dist/cli.js init --server-url ... --device-token ... --device-name ...

token-pulse doctor              # 探测本机 Harness、日志路径与厂商映射（只读）
token-pulse scan --once         # 单次增量扫描并上报
token-pulse daemon start        # 后台守护：默认每 30 秒增量扫描，断网自动暂存补传
token-pulse status              # 查看 daemon 状态与待传队列
```

### 手机 App（IPA）/ 其他看板

1. 打开 TokenPulse App → **Settings & Devices**。
2. 云端 URL 填 `https://pulse.example.com`（不要带末尾斜杠，必须 HTTPS）。
3. Read Token 填第 3 步签发的 `read` Token，保存。
4. 回到 Overview 下拉刷新；Collector 上报后，App 前台通过 SSE 实时刷新，切到后台/断线后靠下拉与定时刷新兜底。

> 如果看到设备在线但数据为 0：先在电脑上执行 `token-pulse scan --once` 看是否识别到 Harness 日志（日志里有 `sk-...` 等敏感串也不会被采集，可放心）；如果 Collector 报告 401/403，检查是否用成了 read Token 或设备 Token 绑定了另一台设备。

## 7. 日常运维

以下命令都在 `/www/wwwroot/token-pulse-server` 执行。

### 查看状态与日志

```bash
docker compose ps
docker compose logs --tail=100 token-pulse-server
docker compose logs -f token-pulse-server       # 实时跟踪，Ctrl+C 退出
docker compose restart token-pulse-server
```

### 更新到新版本（一键在线升级，推荐）

新版部署包根目录内置 `upgrade.sh`。如果当前目录还没有该脚本（例如从尚未包含它的旧版部署包升级），请先按本节末尾「备选：手动上传部署包更新」上传一次新版 zip；此后所有云端版本更新都可以在服务器上直接执行：

```bash
cd /www/wwwroot/token-pulse-server
bash upgrade.sh --dry-run          # 仅检查版本差异、下载 URL 与即将执行的步骤，不修改文件、不重启容器
bash upgrade.sh                    # 升级到 GitHub Releases 最新版本
bash upgrade.sh v0.3.5             # 升级到指定版本（也接受 0.3.5）
bash upgrade.sh --force            # 当前已是目标版本也强制重新下载、备份并重建
GITHUB_PROXY=https://gh-proxy.com/ bash upgrade.sh   # 国内服务器可给 API 与压缩包下载加代理前缀
```

`upgrade.sh` 的安全流程：

1. **版本检查**：读取 `.env` 的 `TOKEN_PULSE_PORT`（默认 `8787`），查询 `http://127.0.0.1:<port>/health` 获取当前运行版本；若已等于目标版本且未传 `--force`，直接友好退出，不做任何改动。
2. **下载与校验**：从 GitHub Releases 下载 `tokenpulse-server-baota-<tag>.zip` 到临时目录，校验 zip 完整性、目录结构（必须包含 `token-pulse-server/deploy.sh` 与 `token-pulse-server/docker-compose.yml`）和路径安全（拒绝 `..` 目录穿越、绝对路径、反斜杠、符号链接或顶层目录之外的文件），校验在停止容器与备份之前完成。
3. **停写 + 只读备份**：执行 `docker compose stop token-pulse-server` 停止写入，再用一次性容器只读挂载卷 `token-pulse-data:/data:ro`，将 `/data/tokenpulse.sqlite*` 打包到 `./backups/tokenpulse-<old_version>-YYYYMMDD-HHMMSS.tar.gz`，完成后恢复旧容器运行（随后由 `deploy.sh` 重建）。`upgrade.sh` 生成的 `tokenpulse-*.tar.gz` 只保留最近 **7** 份，更旧的自动清理，`backups/` 中的其它文件不受影响。
4. **解压覆盖**：覆盖当前目录的部署文件（可执行权限随 zip 保留），但**严格跳过并绝不覆盖 `.env` 与 `backups/` 目录**（`.env.example` 模板允许更新）。
5. **重建与验证**：自动执行 `bash deploy.sh` 重建镜像并启动，然后轮询 `/health` 直到返回目标版本号；若 `deploy.sh` 失败或健康检查超时，会打印恢复上一份数据库备份的回滚命令和备份文件路径。

> 升级前会短暂停止服务以完成一致性备份；数据卷 `token-pulse-data`、`.env`、`backups/` 以及已签发的 Token 都会保留。`GITHUB_PROXY` 只作为 GitHub API 与 Release 压缩包地址的前缀（例如 `https://gh-proxy.com/`），不改变其它请求。下载失败或无法访问 GitHub 时可直接使用下面的手动备选方案。

### 备选：手动上传部署包更新

如果部署包尚未包含 `upgrade.sh`（旧版本目录）或服务器无法访问 GitHub，仍可按原方式手动更新：

1. 上传新的 `tokenpulse-server-baota.zip`，解压覆盖到 `/www/wwwroot/token-pulse-server/`。**不要删除或覆盖 `.env`**（脚本也会保留已有 `.env`，不会重新生成 Admin Key）；手动解压时请确认压缩包没有替换你的 `.env`，也不要删除 `backups/`。
2. 执行 `bash deploy.sh` 重新构建并启动；数据在命名卷 `token-pulse-data` 中不受影响。

### 更新到 2026-12-31 归因/官方定价版本后：重刷历史用量

这个版本的 Server 在启动时会自动把**未修改过的旧默认 catalog**（`version=1`、`updated_at=2026-01-01T00:00:00.000Z`）升级为新的官方定价与归因目录；通过手机/API 编辑过的 catalog 会保留。已经入库的旧事件不会自动改厂商和金额，需要清空服务器用量事件并让每台电脑的 Collector 全量重扫：

```bash
cd /www/wwwroot/token-pulse-server
bash repair-history.sh          # 先备份再执行；重置为内置 catalog，并删除所有设备的 usage_events
# 只针对一台设备：bash repair-history.sh --device <device_id>
# 保留当前 catalog 只删事件：bash repair-history.sh --keep-catalog
```

脚本位于部署包根目录（`/www/wwwroot/token-pulse-server/repair-history.sh`）；如果在 git 仓库里执行则路径是 `deploy/baota/repair-history.sh`。**必须先把新版 zip 上传并解压覆盖、再执行 `bash deploy.sh` 重建镜像**，否则 `repair-history.sh` 或容器内的 `dist/repair.js` 尚未存在。

脚本在容器内通过 `X-Admin-Key` 调用本机 Server（密钥不出现在命令行和日志），输出 `{catalog, devices, next_steps}`；设备、Token、审计日志都会保留，只删除 `usage_events`。**此操作不可恢复，建议先按上一节备份数据卷。**

然后在**每台运行 Collector 的电脑**上执行（先更新本地代码并重新构建 `packages/collector`、`packages/shared`）：

```bash
token-pulse rescan --json
# 等价：token-pulse daemon stop；删除 ~/.token-pulse/collector-state.sqlite*；token-pulse scan --once；token-pulse daemon start
```

`rescan` 会先停止正在运行的 daemon，清空本地游标与 outbox，重新扫描本机全部日志、按新规则归因并按官方目录计价后上传，最后自动重启 daemon。重扫完成前看板为空属正常；历史日志多的电脑（例如 Claude Code 数万条记录）首轮可能需要数十秒。

### 修复云端重复计数（source_key_hash 逻辑去重，2027-01-01）

旧版云端 Server 只按 `event_id` 去重；同一台电脑上的本地混合模式（`token-pulse local`）与旧云端 daemon 用不同 `device_id` 计算 `event_id`，同一批日志会以两份不同 `event_id` 上传，导致手机云端看板约为电脑端的两倍。新版本新增 `source_key_hash`（由原始 `source_key` 计算的 SHA-256），Server 按 `(device_id, harness_id, source_key_hash)` 做逻辑去重，并在数据更新时保留较大的快照；`/api/v1/*` 响应加 `Cache-Control: no-store`。

**服务器端（只需一次）**：

1. 先按下一节「备份与恢复」备份数据卷（或停容器复制 `/data/tokenpulse.sqlite*`）。
2. 上传新的 `tokenpulse-server-baota.zip` 解压覆盖到 `/www/wwwroot/token-pulse-server/`（保留 `.env`），执行 `bash deploy.sh`；启动时会自动执行迁移 `0004_source_key_hash.sql`。确认 `curl -s http://127.0.0.1:8787/health` 的 `version` 为 `0.3.3` 或更高。
3. 删除这台电脑旧的重复历史：

   ```bash
   cd /www/wwwroot/token-pulse-server
   bash repair-history.sh --device DEVICE_ID --keep-catalog
   ```

   把 `DEVICE_ID` 换成自己云端看板里的设备 ID（或先执行 `bash repair-history.sh` 列出全部设备）。`--keep-catalog` 只清用量事件、不动定价目录；设备、Token、审计日志都会保留。

**电脑端（本地混合模式）**：

1. 停止正在运行的本机服务（`token-pulse local` 进程，或本机启动助手里启动的后端）。
2. 在仓库目录执行（先用 `--dry-run` 检查，再 `--yes`）：

   ```bash
   pnpm --filter @token-pulse/collector build
   node packages/collector/dist/cli.js local resync-cloud --dry-run --rescan --json
   node packages/collector/dist/cli.js local resync-cloud --yes --rescan --json
   ```

   `--yes` 会先用 `VACUUM INTO` 备份 `~/.token-pulse/local/server.sqlite`，清空 `local_cloud_sync` 标记，并删除本地 collector 游标状态；不会删除 `usage_events` 或原始日志。`--rescan` 要求本机后端已停止，若仍在运行会拒绝执行。
3. 重新启动本机后端（桌面端「启动」按钮或 `token-pulse local --no-open --port 8787`）。首轮会重扫全部日志、补齐 `source_key_hash` 并重传云端；等待云端 `cloud_pending` 归零。
4. 在仓库目录运行对账脚本，验证本地与云端在 today/7d/30d、`tz_offset_minutes=-480` 下的总 token、事件数和分 harness 明细完全一致：

   ```bash
   node scripts/verify_sync_parity.mjs
   ```

   脚本只读、不会打印 Token；不匹配时退出码为 1。完成后在 iPhone 上强杀并重开 TokenPulse，下拉刷新即可看到与电脑一致的数字。

### 备份与恢复

数据卷名已固定为 `token-pulse-data`（容器内 `/data/tokenpulse.sqlite` 及 WAL 文件）。最稳妥的备份方式是短暂停止写入后复制整个目录：

```bash
cd /www/wwwroot/token-pulse-server
mkdir -p backups
docker compose stop token-pulse-server
docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "cp /data/tokenpulse.sqlite* /backup/"
docker compose start token-pulse-server
ls -lh backups/    # 应看到 tokenpulse.sqlite、tokenpulse.sqlite-wal、tokenpulse.sqlite-shm（如果存在）
```

恢复时先停服务，用备份文件覆盖卷内文件并把所有者改回容器用户 `node`（UID 1000）：

```bash
docker compose stop token-pulse-server
docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "rm -f /data/tokenpulse.sqlite* && cp /backup/tokenpulse.sqlite* /data/ && chown 1000:1000 /data/tokenpulse.sqlite*"
docker compose start token-pulse-server
```

如果使用 `upgrade.sh` 在线升级，脚本会自动生成 `backups/tokenpulse-<old_version>-YYYYMMDD-HHMMSS.tar.gz`（内部是 `/data/tokenpulse.sqlite*` 的 tar.gz 包），失败时也会直接打印带真实文件名的回滚命令。手动恢复这一份自动备份时执行：

```bash
cd /www/wwwroot/token-pulse-server
docker compose stop token-pulse-server
docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/restore:ro" alpine sh -c "rm -f /data/tokenpulse.sqlite* && tar -xzf /restore/<填实际备份文件名>.tar.gz -C /data && chown 1000:1000 /data/tokenpulse.sqlite*"
docker compose start token-pulse-server
```

### 修改环境变量 / 重置 Admin Key

编辑 `.env` 后执行 `docker compose up -d` 即可生效（无需 `--build`）。修改 `TOKEN_PULSE_ADMIN_KEY` 只影响后续的管理端请求；已签发的 device/read Token 仍保存在数据库中继续有效。

## 8. 从宝塔面板图形界面能做什么

- **文件**：上传 zip、解压、编辑 `.env`、查看 `.env` 内容。
- **终端**：执行 `bash deploy.sh`、`bash create-token.sh ...`、`docker compose ...` 等命令。
- **Docker**：查看 `token-pulse-server` 容器状态与日志（若你的宝塔 Docker 管理器显示容器名）。
- **网站 / SSL / 配置文件**：建站、申请证书、粘贴反代片段。
- **安全 → 防火墙 / 云服务器安全组**：只放行 80、443。

`deploy.sh` 与 `create-token.sh` 依赖命令行，宝塔文件管理器无法完全替代；在宝塔「终端」里粘贴执行即可。

## 9. 常见问题

**Q1：`docker compose version` 报错或找不到命令？**
先在宝塔「软件商店」安装/更新 Docker 管理器，并安装 Compose 插件；或按 Docker 官方文档安装 `docker-compose-plugin`。如果面板只带旧版 `docker-compose`，本包脚本也兼容（`docker-compose` 命令）。都没有时可用第 10 节 Node 直装。

**Q2：`bash deploy.sh` 卡在 `apt-get` / `pnpm install` 很久，或构建失败？**
- **卡在 `apt-get` 下载 `python3 make g++` 等**：通常是服务器访问 `deb.debian.org` 太慢（不是卡死，但可能要几十分钟）。当前版本部署包的 Docker 构建已默认使用阿里云 Debian 软件源（`mirrors.aliyun.com`）与 npmmirror（`https://registry.npmmirror.com`），无需改 `.env`。如果你正在用旧包构建到这一步：在宝塔终端里按一次 `Ctrl+C` 中止，把新版 `tokenpulse-server-baota.zip` 重新上传并解压覆盖（**保留 `.env`**），再执行 `bash deploy.sh`。
- 若使用其他网络环境，可以在 `.env` 中显式设置 `APT_MIRROR=mirrors.aliyun.com`、`NPM_REGISTRY=https://registry.npmmirror.com`（或换成你需要的源）后重试。若 npm 镜像暂时缺少某个新版本包，把 `NPM_REGISTRY` 改为 `https://registry.npmjs.org`。
- **卡在 `better-sqlite3 install: gyp http GET https://nodejs.org/...` 并报 `ConnectTimeoutError`**：这是 node-gyp 下载 Node 头文件超时。新版 Dockerfile 已让编译直接使用官方 Node 镜像自带的 `/usr/local/include/node` 头文件，并把 `npm_config_disturl` 指向 npmmirror，不再访问 `nodejs.org`。若使用旧部署包，可在服务器上执行 `sed -i '/^WORKDIR \/repo/i ENV npm_config_nodedir=/usr/local' packages/server/Dockerfile`，再执行 `bash deploy.sh`；或重新上传包含该修复的部署包覆盖解压（保留 `.env`）后再构建。
- **卡在拉取 `node:22-bookworm-slim` 基础镜像**：这是 Docker Hub 的问题，请在宝塔 Docker 设置里配置镜像加速（或修改 `/etc/docker/daemon.json` 后重启 Docker），再重新执行 `bash deploy.sh`。
- 查看详细构建日志：`docker compose build --progress=plain`；查看运行日志：`docker compose logs --tail=100 token-pulse-server`。
- 如果服务器访问外网受限严重，也可以直接使用第 10 节 Node 直装方案。

**Q3：浏览器打开 `https://pulse.example.com/health` 返回 502 / 504？**
后端容器没起来或端口不一致。服务器上执行：`docker compose ps`（看 State/Health）、`docker compose logs --tail=100 token-pulse-server`、`curl http://127.0.0.1:8787/health`。如果改了 `.env` 里的 `TOKEN_PULSE_PORT`，Nginx 片段里的 `proxy_pass http://127.0.0.1:8787` 也要同步改。

**Q4：`/health` 正常，但 App 收不到实时数据 / SSE 断流？**
先确认 `nginx-baota-snippet.conf` 中 `location /api/v1/stream/live` 整段已粘进站点配置文件并且 Nginx 已重载（`/www/server/nginx/sbin/nginx -t && /www/server/nginx/sbin/nginx -s reload`）；不要同时启用宝塔反向代理界面里的 `/` 规则。用 `curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"` 验证应输出 `event: hello` 且不断开；App 端按正常刷新也能看到数据，只是实时性依赖 SSE。

**Q5：`bash deploy.sh` 提示 Docker 权限不足？**
用 `sudo bash deploy.sh` 或以 root 身份登录宝塔终端。

**Q6：8787 端口被占用？**
编辑 `.env` 的 `TOKEN_PULSE_PORT=8788`（或其他端口），同时把 Nginx 片段中的两处 `127.0.0.1:8787` 改为新端口，然后 `bash deploy.sh`。仍然只绑定 `127.0.0.1`，不要放行该端口到公网。

**Q7：手机 App 一直加载失败 / 提示网络错误？**
确认使用的是 `https://`（iOS ATS 默认拦截明文 HTTP）；确认填写的是完整域名和 `read` Token（不是 `device` Token）；在手机浏览器打开 `https://pulse.example.com/health` 应返回 JSON。Let's Encrypt 证书需完整签发并在有效期内。

**Q8：App 显示设备在线但没有用量数据？**
电脑 Collector 可能没启动或没识别到日志：在电脑上运行 `token-pulse daemon start` 后看 `token-pulse status`，并运行 `token-pulse scan --once --dry-run --json` 确认适配器是否探测到 Harness。也可以在宝塔上用第 3 节的管理端命令查看设备与数据量。

**Q9：`create-token.sh` 提示标签含特殊字符？**
把 label 放在引号里传：`bash create-token.sh read "My iPhone"`。Token 明文只输出一次，请及时复制。

**Q10：Web 看板出现 CORS 错误？**
在 `.env` 设置 `CORS_ORIGIN` 为浏览器地址栏里的来源（`协议://主机[:端口]`，不带路径和末尾 `/`），然后 `docker compose up -d`；不要填错成 API 域名自身（同源不需要）。

**Q11：`bash upgrade.sh` 下载慢、查询 GitHub API 失败或提示 404？**
先执行 `bash upgrade.sh --dry-run` 查看目标版本与下载 URL；国内服务器可加代理前缀重试：`GITHUB_PROXY=https://gh-proxy.com/ bash upgrade.sh`。若仍失败或指定版本不存在，请使用第 7 节「备选：手动上传部署包更新」。`--dry-run` 不会下载或修改任何文件。

**Q12：`bash upgrade.sh` 提示「不安全的路径」「缺少必需文件」或 zip 校验失败？**
这些是部署包完整性/路径安全校验：会在覆盖任何部署文件、停止容器或备份之前中止，现有服务与 `.env` 不受影响。请重新下载或重新上传官方 `tokenpulse-server-baota.zip` 后重试；不要绕过脚本手动解压来源不明的压缩包。

## 10. 附录：不用 Docker 的 Node 直装方案（可选）

仅在无法使用 Docker 时使用；此时 `deploy.sh` 与 `create-token.sh` 不适用，需要自己用进程守护（如宝塔「进程守护管理器」/ Supervisor 或 systemd）。

1. 在宝塔「软件商店」或 Node 版本管理器安装 **Node.js 22 LTS**（`node -v` >= 22），并安装编译工具（better-sqlite3 可能需要从源码编译）：Debian/Ubuntu 执行 `apt-get update && apt-get install -y python3 make g++`；CentOS/Alibaba Cloud Linux 执行 `yum install -y python3 make gcc-c++`。
2. 安装 pnpm 并安装依赖、构建（在 `/www/wwwroot/token-pulse-server`）：

   ```bash
   npm install -g pnpm@11.21.0
   cd /www/wwwroot/token-pulse-server
   pnpm install --frozen-lockfile
   pnpm --filter @token-pulse/shared build
   pnpm --filter @token-pulse/server build
   mkdir -p data
   ```

   若国外 npm 源很慢，可在 `pnpm install` 后追加 `--registry=https://registry.npmmirror.com`。

3. 准备 `.env`（如果之前用 `deploy.sh` 生成过可直接沿用；否则 `cp .env.example .env` 并填入一个长随机 `TOKEN_PULSE_ADMIN_KEY`）。
4. 前台试运行：

   ```bash
   cd /www/wwwroot/token-pulse-server
   set -a; . ./.env; set +a
   export NODE_ENV=production HOST=127.0.0.1 PORT="${TOKEN_PULSE_PORT:-8787}"
   export DATABASE_PATH="/www/wwwroot/token-pulse-server/data/tokenpulse.sqlite"
   node packages/server/dist/index.js
   ```

   另开一个终端验证 `curl http://127.0.0.1:8787/health`。确认正常后交给进程守护托管（Working Directory 为 `/www/wwwroot/token-pulse-server`，启动命令 `node packages/server/dist/index.js`，上面这些环境变量写进守护配置）。

5. 签发 Token 用 curl（示例，`$TOKEN_PULSE_ADMIN_KEY` 为当前 shell 中已导出的值）：

   ```bash
   curl -sS -X POST http://127.0.0.1:8787/api/v1/admin/tokens \
     -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY" -H "Content-Type: application/json" \
     -d '{"kind":"device","label":"Workstation-Win","device_name":"Workstation-Win"}'
   curl -sS -X POST http://127.0.0.1:8787/api/v1/admin/tokens \
     -H "X-Admin-Key: $TOKEN_PULSE_ADMIN_KEY" -H "Content-Type: application/json" \
     -d '{"kind":"read","label":"iPhone"}'
   ```

6. 反向代理、HTTPS、SSE、CORS、Collector 与 App 接入同第 4–6 节。
