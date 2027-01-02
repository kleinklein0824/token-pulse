# TokenPulse 通用云服务器部署指南（Ubuntu / Debian + Docker Compose + Nginx + HTTPS）

本指南适用于**任意 Linux 云服务器**（阿里云 ECS、腾讯云 CVM、华为云、AWS Lightsail、VPS 等），不依赖宝塔面板。按本指南部署后，你会得到：

- 一个只监听 `127.0.0.1:8787` 的 TokenPulse 云端 Server（Hono + SQLite WAL，Docker 容器）
- Nginx 反向代理 + Let's Encrypt 免费证书，公网只开放 `80` / `443`
- 通过域名与 HTTPS 访问的 REST / SSE 服务，供电脑 Collector 上报、手机 App / Web 看板只读查询

> 文档中的 `pulse.example.com`、`<server-ip>`、`<user>` 都是占位符，请替换成你自己的值。**不要把真实域名、服务器 IP、密码、Token 或 `.env` 内容提交到 Git、贴到 Issue 或发到聊天里。**
> 习惯宝塔面板？见 [`deploy/baota/DEPLOY_BAOTA.md`](baota/DEPLOY_BAOTA.md)。完整链路说明与验收清单见根目录 [`README.md`](../README.md) 的「云端联动部署」章节。

## 0. 部署前准备

| 项目 | 要求 |
| --- | --- |
| 服务器 | 1 核 1 GB 起步即可（首次构建建议 ≥ 2 GB 内存或临时加 swap）；Ubuntu 22.04/24.04 或 Debian 12 |
| 域名 | 一个（或子域名），A 记录指向服务器公网 IP，例如 `pulse.example.com` |
| 端口 | 云厂商**安全组**只放行：SSH（22 或你自己的端口，建议限制来源 IP）、`80`、`443`。**不要放行 `8787`** |
| 登录方式 | 建议 SSH 密钥登录，禁用密码登录 |
| 本地工具 | `ssh` / `scp`，以及（可选）仓库里的 `python3 scripts/build_baota_bundle.py` |

## 1. 登录并加固服务器

以下命令均以具备 `sudo` 权限的普通用户执行（下文用 `<user>` 代称，例如 `ubuntu` 或 `deploy`）。若你一直使用 root 登录，也请先创建一个普通用户并配置 SSH 公钥。

```bash
# 更新系统
sudo apt-get update && sudo apt-get upgrade -y

# 防火墙：只放行 SSH、HTTP、HTTPS（已用云安全组时也建议保留本机防火墙）
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw status verbose
```

SSH 加固（可选但推荐）：把本地公钥加入 `~/.ssh/authorized_keys`，确认**另开一个终端能用密钥登录**后，再编辑 `/etc/ssh/sshd_config` 设置 `PasswordAuthentication no`、`PermitRootLogin no`，执行 `sudo systemctl reload ssh`。改错可能导致无法登录，请先确认密钥登录正常再操作。

> 云厂商安全组是外层防线：80 / 443 对公网放行；22 只对常用 IP 放行；**任何情况下都不要放行 8787**。

## 2. 安装 Docker Engine 与 Compose 插件

Ubuntu（以下命令来自 Docker 官方 apt 源；Debian 把 `ubuntu` 换成 `debian`，并参考官方文档）：

```bash
sudo apt-get install -y ca-certificates curl gnupg
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"   # 重新登录后生效，之后可省略下面的 sudo
```

验证（如提示权限不足，请先重新登录；或给命令加 `sudo`）：

```bash
docker --version
docker compose version    # 需要 Docker Compose v2.x
```

若访问 Docker 官方源较慢或失败，可改用国内镜像/云厂商提供的 Docker 源，安装完成后以 `docker compose version` 有输出为准。

## 3. 获取并启动 TokenPulse Server

### 3.1 上传部署包

在本地仓库执行 `python3 scripts/build_baota_bundle.py` 生成 `dist/tokenpulse-server-baota-<版本>.zip`，或直接从 GitHub Releases 下载同名的部署包（里面的 `deploy.sh`、`upgrade.sh`、`create-token.sh` 在任意 Linux + Docker Compose 上都能用）。然后上传到服务器并解压到 `/opt`：

```bash
# 本地执行（把 <TAG> 换成实际版本号，例如 v0.4.0）
scp dist/tokenpulse-server-baota-<TAG>.zip <user>@<server-ip>:/tmp/
```

```bash
# 服务器执行
sudo apt-get install -y unzip
sudo unzip -q /tmp/tokenpulse-server-baota-<TAG>.zip -d /opt   # 得到 /opt/token-pulse-server/
cd /opt/token-pulse-server
ls    # 应看到 docker-compose.yml、deploy.sh、create-token.sh、upgrade.sh、.env.example 等
```

也可以从源码运行：`git clone` 仓库到服务器，复制 `.env.example` 为 `.env` 并填好 `TOKEN_PULSE_ADMIN_KEY`，在仓库根目录执行 `docker compose up -d --build`。签发 Token 的管理端命令见 [`README.md`](../README.md) 第 4 步或 [`deploy/baota/DEPLOY_BAOTA.md`](baota/DEPLOY_BAOTA.md)。

### 3.2 配置 `.env` 并启动

最简单的方式是直接运行部署脚本，它会在 `.env` 不存在时自动生成一个随机 64 位十六进制 `TOKEN_PULSE_ADMIN_KEY` 并写入 `.env`（权限 600，不打印），随后构建镜像并启动容器：

```bash
cd /opt/token-pulse-server
sudo bash deploy.sh    # 首次构建拉取 node:22 基础镜像并编译 better-sqlite3，通常 3–10 分钟
```

如果想自己控制配置，也可以先编辑 `.env` 再启动：

```bash
cd /opt/token-pulse-server
sudo cp .env.example .env
# 生成 Admin Key 并手动填入 .env 的 TOKEN_PULSE_ADMIN_KEY=（不要用 echo 把它打到终端历史里）
openssl rand -hex 32
sudo nano .env
sudo chmod 600 .env
sudo docker compose up -d --build
```

`.env` 关键项：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `TOKEN_PULSE_ADMIN_KEY` | （必填） | 最高权限管理密钥，用于签发/查看/吊销 Token、修改 Catalog；**只保存在服务器 `.env`** |
| `TOKEN_PULSE_BIND` | `127.0.0.1` | 宿主机监听地址，保持 `127.0.0.1`，公网只经 Nginx 访问 |
| `TOKEN_PULSE_PORT` | `8787` | 宿主机端口；修改后需同步修改 Nginx 的 `proxy_pass` |
| `CORS_ORIGIN` | 空 | 仅浏览器 Web 看板与 API 不同源时需要，填页面来源（不带路径和末尾 `/`）；原生 App 不需要 |
| `INGEST_RENORMALIZE` | `on` | 入库时按服务端规则重算模型/厂商归因 |
| `APT_MIRROR` / `NPM_REGISTRY` | 阿里云 / npmmirror | 构建镜像源，可按网络环境覆盖 |

验证（不需要公网，也无需经过 Nginx）：

```bash
cd /opt/token-pulse-server
sudo docker compose ps
curl -s http://127.0.0.1:8787/health
# 期望：{"ok":true,"name":"token-pulse","version":"0.4.0",...}
sudo docker compose logs --tail=80 token-pulse-server
```

> 数据保存在 Docker 命名卷 `token-pulse-data`（容器内 `/data/tokenpulse.sqlite` 及 WAL 文件），重建/升级容器不会丢数据。重新执行 `sudo bash deploy.sh` 不会覆盖已有 `.env` 与数据卷。

## 4. 签发 device / read Token

服务启动后，在 `/opt/token-pulse-server` 执行（脚本在容器内读取 Admin Key，不会把它写进命令历史）：

```bash
# 每台电脑一个 device Token（第三个参数是设备初始显示名，可省略）
sudo bash create-token.sh device "Workstation-Win" "Workstation-Win"

# 每个看板客户端 / Web 建议单独签发 read Token，便于分别吊销
sudo bash create-token.sh read "iPhone"
sudo bash create-token.sh read "Web"
```

- `token` 字段是明文，**只显示一次**；服务端只保存 SHA-256 哈希，丢失只能吊销后重新签发。请立即保存到密码管理器或对应客户端。
- `device` Token（`tp_dev_…`）→ 电脑 Collector 的 `init --device-token` / `token-pulse init`；绑定设备后不能挪用到另一台设备。
- `read` Token（`tp_rd_…`）→ 手机 App / Web 看板的只读连接，不能用于上报。
- 查看已签发 Token（不显示明文）：

  ```bash
  sudo docker compose exec -T token-pulse-server node --input-type=module -e 'const r = await fetch("http://127.0.0.1:8787/api/v1/admin/tokens", { headers: { "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY } }); console.log(JSON.stringify(await r.json(), null, 2));'
  ```

- 吊销：把上面 URL 改为 `http://127.0.0.1:8787/api/v1/admin/tokens/<token-id>` 并加 `method: "DELETE"`。

## 5. 配置 Nginx + Let's Encrypt HTTPS（含 SSE 不缓冲）

```bash
sudo apt-get install -y nginx certbot python3-certbot-nginx
```

新建站点配置 `/etc/nginx/sites-available/token-pulse.conf`（先只监听 80，证书由 certbot 自动补全 443 与跳转）：

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name pulse.example.com;

    # 实时推送 SSE：必须关闭缓冲 / 缓存 / gzip，并延长读超时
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
}
```

启用站点并签发证书：

```bash
sudo ln -sf /etc/nginx/sites-available/token-pulse.conf /etc/nginx/sites-enabled/token-pulse.conf
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d pulse.example.com    # 按提示填邮箱、同意条款；自动申请证书并配置 80→443 跳转
sudo certbot renew --dry-run                  # 验证自动续期
```

若改了 `TOKEN_PULSE_PORT`，把上面两处 `proxy_pass http://127.0.0.1:8787` 同步改掉，再 `sudo nginx -t && sudo systemctl reload nginx`。也可以直接使用部署包内的 `nginx-baota-snippet.conf`（内容相同），粘贴进 `server { ... }` 块即可。

验证公网 HTTPS 与 SSE（把 `<READ_TOKEN>` 换成第 4 步的 `tp_rd_…`）：

```bash
curl -s https://pulse.example.com/health
curl -N "https://pulse.example.com/api/v1/stream/live?token=<READ_TOKEN>"
# 期望先输出 retry: 5000 与 event: hello，然后保持连接不断开（Ctrl+C 退出）
```

所有 `curl` 验证命令如果在本机执行，也请用 HTTPS 域名，而不是 `http://<server-ip>:8787`（该端口不应对公网开放）。

## 6. 接入 Collector 与看板

**电脑 Collector**（Windows / macOS / Linux 通用；首次使用先在仓库根目录 `pnpm install && pnpm build`）：

```bash
# 写入本机配置（含每设备独立 salt 与 device_id；配置文件在 ~/.token-pulse/config.json，权限 0600）
token-pulse init --server-url https://pulse.example.com --device-token tp_dev_xxxxxxxx --device-name Workstation-Win
# 未全局安装 CLI 时等价写法：node packages/collector/dist/cli.js init ...

token-pulse doctor                  # 自检配置、连通性与适配器（只读）
token-pulse scan --once --dry-run   # 干跑，确认能扫到事件但不写入/上传
token-pulse scan --once             # 正式扫描一轮并上传
token-pulse daemon start            # 后台守护：默认每 30 秒增量扫描上传，断网自动补传
token-pulse status                  # daemon 状态与待传队列
```

**手机 App / Web 看板**：在「设置与设备 → 数据来源」选择云端模式，云端服务地址填 `https://pulse.example.com`（只到域名，不带路径与末尾斜杠），只粘贴 read Token 本体（不要带 `Bearer `、引号或空格），保存并校验。

云端侧可这样确认设备已联上：

```bash
curl -s -H "Authorization: Bearer <READ_TOKEN>" https://pulse.example.com/api/v1/devices
# devices 中该设备 online: true，last_sync_at 为最近时间
```

**可选：Web 看板托管到同一台服务器的子域名**：本地 `cd apps/ios_flutter && flutter build web --release`，把 `build/web/` 上传到另一个 HTTPS 静态站点（如 `dashboard.example.com`），并把该站点来源加入服务器 `.env` 的 `CORS_ORIGIN`，然后 `cd /opt/token-pulse-server && sudo docker compose up -d`。同域名反代则不需要 CORS。

## 7. 日常运维

以下命令均在 `/opt/token-pulse-server` 执行（使用 `sudo`）：

```bash
sudo docker compose ps
sudo docker compose logs --tail=100 token-pulse-server
sudo docker compose logs -f token-pulse-server       # Ctrl+C 退出
sudo docker compose restart token-pulse-server
sudo docker compose up -d                            # 修改 .env 后让配置生效（无需 --build）
```

### 在线升级

部署包自带 `upgrade.sh`，从 GitHub Releases 下载新版本、校验压缩包、停写备份数据库、覆盖部署文件（**不覆盖 `.env` 与 `backups/`**）并重建容器：

```bash
cd /opt/token-pulse-server
sudo bash upgrade.sh --dry-run     # 先看目标版本、下载 URL 与步骤，不改文件、不重启
sudo bash upgrade.sh               # 升级到最新 Release
sudo bash upgrade.sh v0.4.0        # 升级/指定到某个版本
sudo bash upgrade.sh --force       # 当前已是目标版本也强制重拉、备份、重建
sudo GITHUB_PROXY=https://gh-proxy.com/ bash upgrade.sh   # 国内网络可选 GitHub 代理前缀
```

升级前会自动把数据库备份到 `backups/tokenpulse-<旧版本>-<时间>.tar.gz`（保留最近 7 份）。失败时脚本会打印回滚命令。若服务器无法访问 GitHub，可手动上传新 zip 解压覆盖（保留 `.env` 与 `backups/`）后 `sudo bash deploy.sh`。

升级顺序：**Server → 每台电脑的 Collector（拉代码后重新 `pnpm install && pnpm build`，再 `token-pulse daemon stop && token-pulse daemon start`）→ 看板 App / Web**。

### 备份与恢复

```bash
cd /opt/token-pulse-server
sudo mkdir -p backups
sudo docker compose stop token-pulse-server
sudo docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "cp /data/tokenpulse.sqlite* /backup/"
sudo docker compose start token-pulse-server
ls -lh backups/    # tokenpulse.sqlite 及 -wal / -shm（如存在）
```

恢复时先停服务，用备份文件覆盖数据卷内文件并把所有者改回容器用户 `node`（UID 1000）：

```bash
cd /opt/token-pulse-server
sudo docker compose stop token-pulse-server
sudo docker run --rm -v token-pulse-data:/data -v "$PWD/backups:/backup" alpine sh -c "rm -f /data/tokenpulse.sqlite* && cp /backup/tokenpulse.sqlite* /data/ && chown 1000:1000 /data/tokenpulse.sqlite*"
sudo docker compose start token-pulse-server
```

升级脚本生成的 `tokenpulse-<旧版本>-*.tar.gz` 备份在恢复前先解压到 `backups/` 或直接参考 `upgrade.sh` 失败时打印的命令。**恢复会覆盖当前数据库，请确认文件来源。**

### 重置 Admin Key / 轮换 Token

- 修改 `.env` 中的 `TOKEN_PULSE_ADMIN_KEY` 后 `sudo docker compose up -d` 即可；已签发的 device / read Token 仍有效。
- 轮换 Token：用 `create-token.sh` 签发新 Token → 客户端填入并校验 → 用管理端 `DELETE` 吊销旧 Token。

## 8. 安全清单（重要）

- **不要提交到仓库**：`.env`、`backups/`、`*.sqlite*`、`local-secrets/`、`scripts/local-debug/`、`*.log`、SSH 私钥、证书私钥、Token 明文。仓库的 `.gitignore` 已忽略这些路径；提交前可执行 `pnpm scan:secrets` 自检。
- **只开放 80 / 443**：`8787` 仅绑定 `127.0.0.1`，绝不通过安全组或 Nginx 暴露到公网。
- **`.env` 权限 600**，Admin Key 不进命令行参数、聊天记录、截图或 Issue；怀疑泄露立即更换。
- **全程 HTTPS**：iOS ATS 拦截明文 HTTP；SSE 的读 Token 在 URL 查询串里，Nginx 的 `location /api/v1/stream/live` 已设 `access_log off`，请保持该项，并为 Web 单独签发可吊销的 read Token。
- **最小权限**：每台电脑一个 device Token、每个看板一个 read Token；Collector 只读扫描本地 Harness 日志并上报到你自己的服务器，不调用任何 AI 厂商接口。
- 定期 `sudo apt-get update && sudo apt-get upgrade`、关注 GitHub Releases 的升级说明并运行 `sudo bash upgrade.sh`。
- 你的真实域名、服务器 IP、SSH 登录方式和密码属于个人隐私，**不要写进 README、部署文档、Issue、PR 或截图**。

## 9. 常见问题

| 现象 | 排查 |
| --- | --- |
| `docker: command not found` 或权限不足 | 重新登录使 `docker` 组生效，或命令前加 `sudo`；确认 `docker compose version` 可用 |
| 浏览器访问域名 502 / 504 | `sudo docker compose ps` 看容器是否 Up/healthy；`curl -s http://127.0.0.1:8787/health`；确认 Nginx 的 `proxy_pass` 端口与 `.env` 中 `TOKEN_PULSE_PORT` 一致 |
| 证书申请失败（certbot） | 域名 A 记录是否已解析到本机公网 IP、80 端口是否被安全组/防火墙放行；同一域名短期重复申请会触发 Let's Encrypt 频率限制，可先 `--dry-run` 验证 |
| `curl -N` 卡住或 SSE 不刷新 | 确认 Nginx 里 `location /api/v1/stream/live` 段完整（`proxy_buffering off`、`gzip off`、长超时、`Connection ""`），`sudo nginx -t && sudo systemctl reload nginx` |
| 看板报 CORS | `.env` 填浏览器页面来源（不带路径/末尾斜杠）后 `sudo docker compose up -d`；同源反代无需设置 |
| 看板 401 / 403 | read Token 是否带 `Bearer `、引号或空格；是否误用了 device Token；Token 是否被吊销 |
| 构建卡在 `apt-get` / npm / node-gyp | 默认已用阿里云 APT 源与 npmmirror；可在 `.env` 设置 `APT_MIRROR`、`NPM_REGISTRY`；`sudo docker compose build --progress=plain` 查看细节；Docker Hub 拉镜像慢请配置镜像加速 |
| 升级报「缺少必需文件 / 不安全的路径」 | zip 校验失败，未改动现有服务；重新下载官方 `tokenpulse-server-baota-<TAG>.zip` 后重试 |

更多排障与历史数据重刷（`repair-history.sh`、`token-pulse rescan`）见 [`deploy/baota/DEPLOY_BAOTA.md`](baota/DEPLOY_BAOTA.md) 与 [`docs/RUNBOOK.md`](../docs/RUNBOOK.md)。
