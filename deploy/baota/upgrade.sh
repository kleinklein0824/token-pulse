#!/usr/bin/env bash
# TokenPulse 宝塔 / Linux 云端一键在线升级脚本。
#
# 用法：
#   bash upgrade.sh                 升级到 GitHub Releases 最新版本
#   bash upgrade.sh v0.3.5          升级到指定版本（也接受 0.3.5）
#   bash upgrade.sh --dry-run       仅检查版本差异、下载 URL 与即将执行的步骤，不修改文件、不重启容器
#   bash upgrade.sh --force         即使当前版本已等于目标版本，也强制重新下载、备份并重建
#
# 环境变量：
#   GITHUB_PROXY=https://gh-proxy.com/   可选，GitHub API 与 Release 压缩包下载的前缀加速
#
# 安全约束：
#   - 只读取 .env 中的 TOKEN_PULSE_PORT（以及 GITHUB_PROXY 环境变量），绝不打印或修改 .env。
#   - 升级覆盖时绝不覆盖 .env 与 backups/ 目录。
#   - 升级前停写容器并只读挂载数据卷，将 /data/tokenpulse.sqlite* 打包到 backups/，保留最近 7 份。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

GITHUB_REPO="kleinklein0824/token-pulse"
GITHUB_API_BASE="https://api.github.com/repos/${GITHUB_REPO}"
GITHUB_RELEASE_BASE="https://github.com/${GITHUB_REPO}/releases/download"
DEFAULT_PORT=8787
BACKUP_DIR="$SCRIPT_DIR/backups"
KEEP_BACKUPS=7

DRY_RUN=0
FORCE=0
TARGET_ARG=""
DC=()
TMP_DIR=""
CONTAINER_STOPPED=0
WAS_RUNNING=0
BACKUP_NAME=""
BACKUP_PATH=""
RESTORE_HINT_PRINTED=0

say() { printf '%s\n' "$*"; }
warn() { printf '⚠️  %s\n' "$*" >&2; }
fail() { printf '❌ %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
TokenPulse 宝塔 / Linux 云端一键在线升级

用法：
  bash upgrade.sh                升级到 GitHub Releases 最新版本
  bash upgrade.sh v0.3.5         升级到指定版本（也接受 0.3.5）
  bash upgrade.sh --dry-run      仅检查版本差异、下载 URL 与即将执行的步骤（不修改文件、不重启容器）
  bash upgrade.sh --force        当前已是目标版本时也强制重新下载、备份并重建
  bash upgrade.sh --help         显示本帮助

环境变量：
  GITHUB_PROXY=https://gh-proxy.com/   可选，GitHub API 与 Release 压缩包下载的前缀加速

示例：
  GITHUB_PROXY=https://gh-proxy.com/ bash upgrade.sh
  bash upgrade.sh --dry-run v0.3.7
USAGE
}

print_restore_help() {
  local name="$BACKUP_NAME"
  [ -n "$name" ] && [ -f "$BACKUP_PATH" ] || return 0
  say ""
  say "❌ 升级未完成。升级前的数据库备份已保存在：backups/${name}"
  say "如需恢复上一份数据库备份（会覆盖当前数据卷内的数据库文件），请执行回滚命令："
  say "  cd \"${SCRIPT_DIR}\""
  say "  ${DC[*]} stop token-pulse-server"
  say "  docker run --rm -v token-pulse-data:/data -v \"${BACKUP_DIR}:/restore:ro\" alpine sh -c \"rm -f /data/tokenpulse.sqlite* && tar -xzf /restore/${name} -C /data && chown 1000:1000 /data/tokenpulse.sqlite*\""
  say "  ${DC[*]} start token-pulse-server"
  say "如果镜像已重建为新版本、旧容器无法启动，请重新上传旧版部署包（或执行 bash upgrade.sh <旧版本>）后再执行 bash deploy.sh。"
  RESTORE_HINT_PRINTED=1
}

cleanup() {
  local rc=$?
  trap - EXIT
  if [ "$CONTAINER_STOPPED" -eq 1 ] && [ "$WAS_RUNNING" -eq 1 ] && [ "${#DC[@]}" -gt 0 ]; then
    "${DC[@]}" start token-pulse-server >/dev/null 2>&1 || true
  fi
  if [ "$rc" -ne 0 ] && [ -n "$BACKUP_PATH" ] && [ -f "$BACKUP_PATH" ] && [ "$RESTORE_HINT_PRINTED" -eq 0 ]; then
    print_restore_help || true
  fi
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf -- "$TMP_DIR" || true
  fi
  exit "$rc"
}
trap cleanup EXIT

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    --*) fail "未知参数：$1（执行 bash upgrade.sh --help 查看用法）" ;;
    *)
      [ -z "$TARGET_ARG" ] || fail "只能指定一个版本号（多余参数：$1）"
      TARGET_ARG="$1"
      ;;
  esac
  shift
done

validate_tag() {
  case "$1" in
    v[0-9]*.[0-9]*.[0-9]*) ;;
    *) return 1 ;;
  esac
  case "$1" in *..*|*/*|*\\*) return 1 ;; esac
  printf '%s' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$' || return 1
  return 0
}

normalize_tag() {
  local raw="$1" tag
  case "$raw" in
    v*) tag="$raw" ;;
    *) tag="v$raw" ;;
  esac
  validate_tag "$tag" || return 1
  printf '%s' "$tag"
}

[ -f "$SCRIPT_DIR/.env" ] || fail "未找到 $SCRIPT_DIR/.env，请在已部署的 token-pulse-server 目录执行本脚本"

PORT="$DEFAULT_PORT"
PORT_RAW="$(awk -F= '/^TOKEN_PULSE_PORT=/{ v=$2; gsub(/[[:space:]\r]/, "", v); print v; exit }' .env 2>/dev/null || true)"
if [ -n "$PORT_RAW" ]; then
  case "$PORT_RAW" in
    *[!0-9]*) warn "TOKEN_PULSE_PORT=${PORT_RAW} 不是数字，改用默认端口 ${DEFAULT_PORT}" ;;
    *)
      if [ "$PORT_RAW" -ge 1 ] && [ "$PORT_RAW" -le 65535 ]; then
        PORT="$PORT_RAW"
      else
        warn "TOKEN_PULSE_PORT=${PORT_RAW} 超出端口范围，改用默认端口 ${DEFAULT_PORT}"
      fi
      ;;
  esac
fi
HEALTH_URL="http://127.0.0.1:${PORT}/health"

PROXY_RAW="${GITHUB_PROXY:-}"
PROXY=""
if [ -n "$PROXY_RAW" ]; then
  case "$PROXY_RAW" in
    http://*|https://*) PROXY="${PROXY_RAW%/}/" ;;
    *) fail "GITHUB_PROXY 必须以 http:// 或 https:// 开头：${PROXY_RAW}" ;;
  esac
fi
proxied() {
  if [ -n "$PROXY" ]; then printf '%s%s' "$PROXY" "$1"; else printf '%s' "$1"; fi
}

fetch_health_body() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsS --connect-timeout 3 --max-time 5 "$HEALTH_URL" 2>/dev/null || return 1
  elif command -v wget >/dev/null 2>&1; then
    wget -qO- --timeout=5 "$HEALTH_URL" 2>/dev/null || return 1
  else
    return 1
  fi
}

get_health_version() {
  local body version
  body="$(fetch_health_body)" || return 1
  version="$(printf '%s' "$body" | tr -d '\r\n' | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  [ -n "$version" ] || return 1
  printf '%s' "$version"
}

CURRENT_VERSION="$(get_health_version || true)"
CURRENT_VERSION="${CURRENT_VERSION#v}"
if [ -z "$CURRENT_VERSION" ]; then
  CURRENT_VERSION="unknown"
  warn "无法从 ${HEALTH_URL} 获取当前运行版本；将继续按目标版本流程处理"
fi
CURRENT_SAFE="$(printf '%s' "$CURRENT_VERSION" | tr -cd 'A-Za-z0-9._-')"
[ -n "$CURRENT_SAFE" ] || CURRENT_SAFE="unknown"

if [ -n "$TARGET_ARG" ]; then
  TAG="$(normalize_tag "$TARGET_ARG")" || fail "版本号格式非法：${TARGET_ARG}（示例：v0.3.7 或 0.3.7）"
else
  command -v curl >/dev/null 2>&1 || fail "查询最新版本需要 curl；也可以直接指定版本：bash upgrade.sh v0.3.7"
  API_URL="$(proxied "${GITHUB_API_BASE}/releases/latest")"
  say "[TokenPulse] 查询 GitHub Releases 最新版本：${API_URL}"
  if ! API_JSON="$(curl -fsSL --connect-timeout 15 --max-time 60 -H 'Accept: application/vnd.github+json' -H 'User-Agent: token-pulse-upgrade' "$API_URL" 2>/dev/null)"; then
    fail "查询 GitHub Releases 失败：${API_URL}。可设置 GITHUB_PROXY=https://gh-proxy.com/ 加速，或直接指定版本：bash upgrade.sh v0.3.7"
  fi
  TAG="$(printf '%s' "$API_JSON" | tr -d '\r\n' | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  [ -n "$TAG" ] || fail "GitHub API 响应中未找到 tag_name（${API_URL}）"
  validate_tag "$TAG" || fail "GitHub API 返回的 tag 非法：${TAG}"
fi
TARGET_VERSION="${TAG#v}"
ZIP_URL="$(proxied "${GITHUB_RELEASE_BASE}/${TAG}/tokenpulse-server-baota-${TAG}.zip")"

say "[TokenPulse] 当前运行版本：${CURRENT_VERSION}（${HEALTH_URL}）"
say "[TokenPulse] 目标版本：${TAG}（${TARGET_VERSION}）"
say "[TokenPulse] 部署包地址：${ZIP_URL}"

if [ "$CURRENT_VERSION" = "$TARGET_VERSION" ] && [ "$FORCE" -eq 0 ]; then
  say "✅ 当前运行版本已是 ${TARGET_VERSION}，无需升级。"
  [ "$DRY_RUN" -eq 1 ] || say "如需强制重新下载、备份并重建：bash upgrade.sh ${TAG} --force"
  exit 0
fi

if [ "$DRY_RUN" -eq 1 ]; then
  FORCE_NOTE=""
  if [ "$FORCE" -eq 1 ]; then FORCE_NOTE="（--force 强制重建已开启）"; fi
  say ""
  say "[dry-run] 仅检查，不会下载、修改任何文件，也不会停止/重启容器。"
  say "[dry-run] 目标版本与当前版本${FORCE_NOTE}：${CURRENT_VERSION} → ${TARGET_VERSION}"
  say "[dry-run] 下载 URL：${ZIP_URL}"
  say "[dry-run] 即将执行的步骤："
  say "  1. 读取 .env 的 TOKEN_PULSE_PORT（当前解析为 ${PORT}）并查询 ${HEALTH_URL}"
  say "  2. 下载部署包到临时目录并校验 zip：必须包含 token-pulse-server/deploy.sh 与 token-pulse-server/docker-compose.yml，拒绝目录穿越与符号链接"
  say "  3. 停写 backup：只读挂载卷 token-pulse-data，打包 /data/tokenpulse.sqlite* 到 backups/tokenpulse-${CURRENT_SAFE}-YYYYMMDD-HHMMSS.tar.gz，只保留最近 ${KEEP_BACKUPS} 份"
  say "  4. 解压覆盖当前目录文件（跳过并保护 .env 与 backups/，这两处内容绝不覆盖）"
  say "  5. 执行 bash deploy.sh 重建镜像并启动（需要 Docker Compose）"
  say "  6. 轮询 ${HEALTH_URL} 直到 version 返回 ${TARGET_VERSION}；失败时打印恢复上一份备份的回滚命令"
  say ""
  say "[dry-run] 环境：端口=${PORT}；GITHUB_PROXY=${PROXY_RAW:-（未设置）}；输出文件不会产生任何变更。"
  exit 0
fi

startup_version="$CURRENT_VERSION"

# ---------- 实际升级前检查 ----------
command -v curl >/dev/null 2>&1 || fail "需要 curl 下载部署包"
command -v unzip >/dev/null 2>&1 || fail "需要 unzip 校验并解压部署包"
[ -f "$SCRIPT_DIR/docker-compose.yml" ] || fail "当前目录缺少 docker-compose.yml，请确认在已部署的 token-pulse-server 目录执行"
[ -f "$SCRIPT_DIR/deploy.sh" ] || fail "当前目录缺少 deploy.sh，请先按手动方式上传部署包或确认目录正确"

if command -v docker >/dev/null 2>&1; then
  if docker compose version >/dev/null 2>&1; then
    DC=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then
    DC=(docker-compose)
  else
    fail "未找到 docker compose 或 docker-compose，请先在宝塔安装 Docker Compose 插件"
  fi
else
  fail "未找到 docker 命令，请先在宝塔安装 Docker"
fi
docker info >/dev/null 2>&1 || fail "Docker 未运行或当前用户无权限访问 Docker"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tokenpulse-upgrade.XXXXXX")" || fail "无法创建临时目录"
ZIP_FILE="$TMP_DIR/baota.zip"
STAGING_DIR="$TMP_DIR/staging"

# ---------- 下载 ----------
say "[TokenPulse] 下载部署包：${ZIP_URL}"
if ! curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 600 -o "$ZIP_FILE" "$ZIP_URL"; then
  fail "下载部署包失败：${ZIP_URL}。可设置 GITHUB_PROXY=https://gh-proxy.com/ 加速，或按 DEPLOY_BAOTA.md 手动上传部署包。"
fi
[ -s "$ZIP_FILE" ] || fail "下载的部署包为空：${ZIP_URL}"

# ---------- 校验 zip（在停止容器/备份之前完成） ----------
validate_bundle() {
  local zip="$1" staging="$2" entries entry has_deploy=0 has_compose=0
  unzip -tqq "$zip" >/dev/null 2>&1 || fail "部署包不是合法的 zip 或已损坏"
  entries="$(unzip -Z1 "$zip" 2>/dev/null)" || fail "无法读取部署包文件列表"
  while IFS= read -r entry; do
    entry="${entry%$'\r'}"
    [ -n "$entry" ] || continue
    case "$entry" in
      /*|*\\*|..|../*|*/../*|*/..|./*|*/./*|*/.) fail "部署包包含不安全的路径：${entry}" ;;
    esac
    case "/${entry}" in
      *//*|*/./*) fail "部署包包含不安全的路径：${entry}" ;;
    esac
    case "$entry" in
      token-pulse-server/) ;;
      token-pulse-server/*) ;;
      *) fail "部署包包含 token-pulse-server 之外的文件：${entry}" ;;
    esac
    [ "$entry" = "token-pulse-server/deploy.sh" ] && has_deploy=1
    [ "$entry" = "token-pulse-server/docker-compose.yml" ] && has_compose=1
  done <<< "$entries"
  [ "$has_deploy" -eq 1 ] || fail "部署包结构非法：缺少 token-pulse-server/deploy.sh"
  [ "$has_compose" -eq 1 ] || fail "部署包结构非法：缺少 token-pulse-server/docker-compose.yml"
  mkdir -p -- "$staging"
  if ! unzip -qq -o "$zip" -d "$staging" >/dev/null 2>&1; then
    fail "解压部署包失败"
  fi
  [ -f "$staging/token-pulse-server/deploy.sh" ] || fail "部署包结构非法：deploy.sh 不是常规文件"
  [ -f "$staging/token-pulse-server/docker-compose.yml" ] || fail "部署包结构非法：docker-compose.yml 不是常规文件"
  if find "$staging" -type l -print -quit 2>/dev/null | grep -q .; then
    fail "部署包包含符号链接，已拒绝解压结果"
  fi
}

say "[TokenPulse] 校验部署包结构、必需文件与路径安全 ..."
validate_bundle "$ZIP_FILE" "$STAGING_DIR"

# ---------- 停写 + 只读挂载备份 ----------
make_backup() {
  local ts was_running name target old docker_ok=0
  mkdir -p -- "$BACKUP_DIR" || fail "无法创建备份目录：${BACKUP_DIR}"
  chmod 700 "$BACKUP_DIR" 2>/dev/null || true
  ts="$(date +%Y%m%d-%H%M%S)"
  name="tokenpulse-${CURRENT_SAFE}-${ts}.tar.gz"
  target="$BACKUP_DIR/$name"
  if [ -e "$target" ]; then
    name="tokenpulse-${CURRENT_SAFE}-${ts}-$$.tar.gz"
    target="$BACKUP_DIR/$name"
  fi
  was_running="$(docker inspect -f '{{.State.Running}}' token-pulse-server 2>/dev/null || true)"
  WAS_RUNNING=0
  case "$was_running" in true|True) WAS_RUNNING=1 ;; esac
  say "[TokenPulse] 暂停 token-pulse-server 写入，准备一致性备份 ..."
  if ! "${DC[@]}" stop token-pulse-server >/dev/null 2>&1; then
    fail "停止 token-pulse-server 失败，无法进行停写备份，已中止升级"
  fi
  CONTAINER_STOPPED=1
  say "[TokenPulse] 只读挂载卷 token-pulse-data，打包 /data/tokenpulse.sqlite* ..."
  if docker run --rm --user 0:0 -e BACKUP_NAME="$name" \
    -v token-pulse-data:/data:ro \
    -v "$BACKUP_DIR:/backup" \
    --entrypoint sh token-pulse-server:local -c \
    'cd /data || exit 1; set -- tokenpulse.sqlite*; [ -e "$1" ] || { echo "未在 /data 找到 tokenpulse.sqlite*" >&2; exit 2; }; tar -czf "/backup/$BACKUP_NAME" "$@"' >/dev/null 2>&1; then
    docker_ok=1
  fi
  if [ "$docker_ok" -ne 1 ] || [ ! -s "$target" ]; then
    rm -f -- "$target" 2>/dev/null || true
    if [ "$CONTAINER_STOPPED" -eq 1 ] && [ "$WAS_RUNNING" -eq 1 ]; then
      "${DC[@]}" start token-pulse-server >/dev/null 2>&1 || true
    fi
    CONTAINER_STOPPED=0
    fail "数据库备份失败（可能原因：卷 token-pulse-data 中没有 /data/tokenpulse.sqlite，或镜像 token-pulse-server:local 不存在/无法运行）。未修改任何部署文件。"
  fi
  chmod 600 "$target" 2>/dev/null || true
  if [ "$WAS_RUNNING" -eq 1 ]; then
    if ! "${DC[@]}" start token-pulse-server >/dev/null 2>&1; then
      warn "备份已完成，但旧容器启动失败；将继续覆盖文件并执行 deploy.sh 重建"
    fi
  fi
  CONTAINER_STOPPED=0
  BACKUP_NAME="$name"
  BACKUP_PATH="$target"
  # 仅保留最近 KEEP_BACKUPS 份 tokenpulse-*.tar.gz 备份，其它文件不动。
  while IFS= read -r old; do
    [ -n "$old" ] || continue
    rm -f -- "$old" || warn "清理旧备份失败：${old}"
  done < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'tokenpulse-*.tar.gz' -printf '%T@ %p\n' 2>/dev/null | sort -nr | tail -n +"$((KEEP_BACKUPS + 1))" | cut -d' ' -f2-)
  say "[TokenPulse] 已备份数据库：backups/${name}（目录内保留最近 ${KEEP_BACKUPS} 份 tokenpulse-*.tar.gz）"
}

make_backup

# ---------- 解压覆盖（保护 .env 与 backups/） ----------
overlay_bundle() {
  local src_root="$1" src rel base dest tmp_target count=0
  [ -d "$src_root" ] || fail "部署包缺少 token-pulse-server/ 目录"
  while IFS= read -r -d '' src; do
    rel="${src#"$src_root"/}"
    base="${rel##*/}"
    case "/${rel}/" in
      */backups/*) warn "跳过受保护目录 backups/：${rel}"; continue ;;
    esac
    case "$base" in
      .env|.env.*)
        if [ "$rel" != ".env.example" ]; then
          warn "跳过受保护文件：${rel}"
          continue
        fi
        ;;
    esac
    dest="$SCRIPT_DIR/$rel"
    mkdir -p -- "$(dirname "$dest")" || fail "无法创建目录：$(dirname "$dest")"
    tmp_target="${dest}.tokenpulse-upgrade.$$"
    if ! cp -p -- "$src" "$tmp_target"; then
      rm -f -- "$tmp_target" 2>/dev/null || true
      fail "写入文件失败：${rel}"
    fi
    if ! mv -f -- "$tmp_target" "$dest"; then
      rm -f -- "$tmp_target" 2>/dev/null || true
      fail "替换文件失败：${rel}"
    fi
    count=$((count + 1))
  done < <(find "$src_root" -type f -print0)
  say "[TokenPulse] 已覆盖更新 ${count} 个部署文件（.env 与 backups/ 已保护，未覆盖）"
}

say "[TokenPulse] 解压覆盖当前目录文件 ..."
overlay_bundle "$STAGING_DIR/token-pulse-server"

# ---------- 重建并启动 ----------
say "[TokenPulse] 执行 bash deploy.sh 重建镜像并启动 ..."
if ! ( cd "$SCRIPT_DIR" && bash deploy.sh ); then
  fail "deploy.sh 执行失败，升级未完成"
fi

# ---------- 等待健康检查返回目标版本 ----------
say "[TokenPulse] 等待 ${HEALTH_URL} 返回目标版本 ${TARGET_VERSION} ..."
attempt=0
running=""
while [ "$attempt" -lt 60 ]; do
  running="$(get_health_version || true)"
  running="${running#v}"
  if [ "$running" = "$TARGET_VERSION" ]; then
    break
  fi
  attempt=$((attempt + 1))
  if [ "$attempt" -ge 60 ]; then break; fi
  sleep 2
done
if [ "$running" != "$TARGET_VERSION" ]; then
  fail "健康检查未返回目标版本 ${TARGET_VERSION}（当前返回：${running:-unknown}，URL：${HEALTH_URL}）"
fi

say ""
say "✅ TokenPulse 在线升级完成：${startup_version} → ${TARGET_VERSION}"
say "   部署包：${ZIP_URL}"
say "   数据库备份：backups/${BACKUP_NAME}"
