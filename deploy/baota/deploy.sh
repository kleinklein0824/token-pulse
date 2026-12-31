#!/usr/bin/env bash
# TokenPulse server one-click deploy for Baota Panel / Linux (Docker Compose).
# Usage: bash deploy.sh   (run from the extracted token-pulse-server directory)
set -euo pipefail

cd "$(dirname "$0")"

say() { printf '%s\n' "$*"; }
fail() { printf '\xe2\x9d\x8c %s\n' "$*" >&2; exit 1; }

if [ ! -f docker-compose.yml ]; then
  fail "未找到 docker-compose.yml，请在解压后的 token-pulse-server 目录内执行：bash deploy.sh"
fi

# --- 1. Locate Docker Compose -------------------------------------------------
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  DC=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  DC=(docker-compose)
else
  fail "未检测到 Docker Compose。请先在宝塔「软件商店」安装 Docker 管理器（含 Compose 插件），或参考 DEPLOY_BAOTA.md 第 10 节的 Node 直装方案。"
fi
if ! docker info >/dev/null 2>&1; then
  fail "Docker 未运行，或当前用户无权访问 Docker。请确认宝塔 Docker 管理器已启动；必要时用 root 或 sudo bash deploy.sh 执行。"
fi

# --- 2. Create .env once (never overwrite an existing secret) -----------------
if [ ! -f .env ]; then
  [ -f .env.example ] || fail "缺少 .env.example，请重新解压部署包。"
  if command -v openssl >/dev/null 2>&1; then
    ADMIN_KEY="$(openssl rand -hex 32)"
  else
    ADMIN_KEY="$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
  fi
  if [ "${#ADMIN_KEY}" -lt 32 ]; then
    fail "生成 Admin Key 失败（请确认系统有 openssl 或 /dev/urandom）。"
  fi
  awk -v key="$ADMIN_KEY" '{ if ($0 ~ /^TOKEN_PULSE_ADMIN_KEY=/) { print "TOKEN_PULSE_ADMIN_KEY=" key } else { print } }' .env.example > .env
  chmod 600 .env 2>/dev/null || true
  say "[TokenPulse] 已生成 .env（Admin Key 为随机 64 位 hex，文件权限 600，脚本不会打印它）。"
else
  say "[TokenPulse] 检测到已有 .env，保留现有配置。"
fi
grep -Eq '^TOKEN_PULSE_ADMIN_KEY=.+' .env || fail ".env 中的 TOKEN_PULSE_ADMIN_KEY 为空，请填写一个长随机密钥后重试。"

PORT_VALUE="$(awk -F= '/^TOKEN_PULSE_PORT=/{ gsub(/[ \t\r]/, "", $2); print $2; exit }' .env)"
case "$PORT_VALUE" in ''|*[!0-9]*) PORT_VALUE=8787 ;; esac
LOCAL_URL="http://127.0.0.1:${PORT_VALUE}"

# --- 3. Build and start -------------------------------------------------------
say "[TokenPulse] 开始构建并启动（首次需拉取基础镜像、安装依赖并编译，通常 3-10 分钟）..."
if ! "${DC[@]}" up -d --build; then
  say ""
  say "最近的服务日志："
  "${DC[@]}" logs --tail=80 token-pulse-server || true
  fail "Docker 构建或启动失败。请根据上面的日志排查网络/镜像加速（见 DEPLOY_BAOTA.md 常见问题），修复后重新执行 bash deploy.sh。"
fi

# --- 4. Wait for health inside the container ---------------------------------
attempt=0
healthy=0
while [ "$attempt" -lt 60 ]; do
  if "${DC[@]}" exec -T token-pulse-server node -e 'fetch("http://127.0.0.1:8787/health").then((r) => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))' >/dev/null 2>&1; then
    healthy=1
    break
  fi
  attempt=$((attempt + 1))
  sleep 2
done
if [ "$healthy" -ne 1 ]; then
  say ""
  "${DC[@]}" ps || true
  say ""
  "${DC[@]}" logs --tail=80 token-pulse-server || true
  fail "服务未在 120 秒内通过健康检查，请查看上面的日志。"
fi

"${DC[@]}" ps
say ""
say "[OK] TokenPulse 云端已启动：${LOCAL_URL}（仅绑定本机回环，公网请按 DEPLOY_BAOTA.md 配置 HTTPS 反向代理）"
say "[OK] 数据保存在 Docker 命名卷 token-pulse-data → 容器内 /data/tokenpulse.sqlite"
say ""
say "下一步："
say "  1) 签发设备 Token（给电脑 Collector）：bash create-token.sh device \"Workstation-Win\" \"Workstation-Win\""
say "  2) 签发只读 Token（给手机 App / Web）：bash create-token.sh read \"iPhone\""
say "  3) 宝塔建站 + HTTPS 反向代理：见 DEPLOY_BAOTA.md 第 4 节与 nginx-baota-snippet.conf"
say "  4) Collector 指向 https://你的域名 并 daemon start；App Settings 填同一域名与 Read Token"
