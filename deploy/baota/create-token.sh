#!/usr/bin/env bash
# Mint a TokenPulse device/read token without exposing the Admin Key on the command line.
# Usage: bash create-token.sh <device|read> [label] [device_name]
set -euo pipefail

cd "$(dirname "$0")"

usage() {
  cat <<'EOF'
用法：bash create-token.sh <device|read> [label] [device_name]

  device  Collector 写入用 Token，电脑端 token-pulse init 使用
  read    只读 Token，手机 App / Web 看板使用；Web 建议单独签发一个
  label   备注名，例如 "Workstation-Win"、"iPhone"、"Web"（可选）
  device_name  仅 device Token 使用，设备初始显示名提示（可选）

示例：
  bash create-token.sh device "Workstation-Win" "Workstation-Win"
  bash create-token.sh read "iPhone"
  bash create-token.sh read "Web"
EOF
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi
if [ $# -lt 1 ]; then
  usage >&2
  exit 1
fi

kind="$1"
label="${2:-}"
device_name="${3:-}"
case "$kind" in
  device|read) ;;
  *) printf '未知 Token 类型：%s（可选 device 或 read）\n\n' "$kind" >&2; usage >&2; exit 1 ;;
esac

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  DC=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  DC=(docker-compose)
else
  printf '未检测到 Docker Compose，请先安装 Docker 管理器。\n' >&2
  exit 1
fi

if ! "${DC[@]}" exec -T token-pulse-server node -e 'process.exit(0)' >/dev/null 2>&1; then
  printf '未检测到正在运行的 token-pulse-server 容器，请先执行：bash deploy.sh\n' >&2
  exit 1
fi

if [ -n "$label" ]; then
  printf '[TokenPulse] 正在签发 %s Token（%s）...\n' "$kind" "$label"
else
  printf '[TokenPulse] 正在签发 %s Token...\n' "$kind"
fi

# The container already holds TOKEN_PULSE_ADMIN_KEY in its environment; the
# admin key never appears in the host process list or shell history.
"${DC[@]}" exec -T \
  -e TP_KIND="$kind" \
  -e TP_LABEL="$label" \
  -e TP_DEVICE_NAME="$device_name" \
  token-pulse-server node --input-type=module -e '
const body = { kind: process.env.TP_KIND };
if (process.env.TP_LABEL) body.label = process.env.TP_LABEL;
if (process.env.TP_DEVICE_NAME) body.device_name = process.env.TP_DEVICE_NAME;
const res = await fetch("http://127.0.0.1:8787/api/v1/admin/tokens", {
  method: "POST",
  headers: {
    "X-Admin-Key": process.env.TOKEN_PULSE_ADMIN_KEY || "",
    "Content-Type": "application/json",
  },
  body: JSON.stringify(body),
});
const text = await res.text();
try {
  console.log(JSON.stringify(JSON.parse(text), null, 2));
} catch {
  console.log(text);
}
if (!res.ok) process.exit(1);
'

printf '\n[提醒] Token 明文只显示这一次，请立即复制保存；服务端只保存 SHA-256 哈希。\n'
