#!/usr/bin/env bash
# TokenPulse 宝塔一键在线升级脚本自动化校验测试。
# 在隔离临时目录中使用 fake curl / fake docker / mock zip 验证：
#   - --dry-run 只读预览、GITHUB_PROXY 前缀、.env 端口解析
#   - 已是目标版本时友好退出；--force 强制重建
#   - 升级流程、.env 与 backups/ 保护、备份轮转保留最近 7 份
#   - zip 目录穿越与缺失必需文件校验
#   - 宝塔部署包包含 token-pulse-server/upgrade.sh 且权限 0755
# 运行：bash deploy/baota/upgrade.test.sh（Windows 用 Git Bash）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
UPGRADE="$ROOT/deploy/baota/upgrade.sh"

if [ -n "${PYTHON:-}" ]; then
  :
elif [ -n "${MSYSTEM:-}" ] && command -v python >/dev/null 2>&1; then
  PYTHON=python
else
  PYTHON="$(command -v python3 || command -v python || true)"
fi
[ -n "$PYTHON" ] || { echo "需要 python 或 python3（用于构造/检查 zip）" >&2; exit 1; }
"$PYTHON" -c 'import zipfile' >/dev/null 2>&1 || { echo "$PYTHON 不支持 zipfile" >&2; exit 1; }

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/tokenpulse-upgrade-test.XXXXXX")"
cleanup() {
  local rc=$?
  trap - EXIT
  rm -rf -- "$TMP_ROOT" || true
  exit "$rc"
}
trap cleanup EXIT

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'ok %d - %s\n' "$((PASS + FAIL))" "$1"; }
fail_test() { FAIL=$((FAIL + 1)); printf 'not ok %d - %s\n' "$((PASS + FAIL))" "$1" >&2; }
assert_eq() {
  if [ "$1" = "$2" ]; then pass "$3"; else fail_test "$3 (expected [$2], got [$1])"; fi
}
assert_contains() {
  case "$1" in *"$2"*) pass "$3" ;; *) fail_test "$3 (missing [$2])" ;; esac
}
assert_not_contains() {
  case "$1" in *"$2"*) fail_test "$3 (unexpected [$2])" ;; *) pass "$3" ;; esac
}
assert_file_eq() {
  if cmp -s "$1" "$2"; then pass "$3"; else fail_test "$3 ([$1] changed)"; fi
}

install_fakes() {
  mkdir -p "$BIN"
  cat > "$BIN/curl" <<'FAKE_CURL'
#!/bin/sh
STATE_DIR="${FAKE_STATE_DIR:?}"
printf 'curl %s\n' "$*" >> "$STATE_DIR/curl.log"
url=""
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) shift; out="${1:-}"; [ $# -gt 0 ] && shift; continue ;;
    http://*|https://*) url="$1" ;;
  esac
  shift
done
case "$url" in
  *"/health")
    v="$(cat "$STATE_DIR/health_version" 2>/dev/null || true)"
    [ "$v" != "DOWN" ] || exit 7
    printf '{"ok":true,"version":"%s"}\n' "$v"
    ;;
  *"/releases/latest")
    cat "$STATE_DIR/latest.json"
    ;;
  *"/tokenpulse-server-baota-"*".zip")
    [ -n "$out" ] || exit 2
    [ -n "${FAKE_ZIP:-}" ] && [ -f "$FAKE_ZIP" ] || exit 22
    cp "$FAKE_ZIP" "$out"
    ;;
  *) echo "unexpected curl url: $url" >&2; exit 9 ;;
esac
FAKE_CURL
  chmod 755 "$BIN/curl"

  cat > "$BIN/docker" <<'FAKE_DOCKER'
#!/bin/sh
STATE_DIR="${FAKE_STATE_DIR:?}"
printf 'docker %s\n' "$*" >> "$STATE_DIR/docker.log"
case "${1:-}" in
  inspect) printf '%s\n' "${FAKE_RUNNING:-true}"; exit 0 ;;
  info) exit 0 ;;
  compose|docker-compose) exit 0 ;;
  run)
    backup_name=""
    backup_host=""
    prev=""
    for a in "$@"; do
      case "$a" in BACKUP_NAME=*) backup_name="${a#BACKUP_NAME=}" ;; esac
      case "$prev" in *":/backup") backup_host="${prev%:/backup}" ;; esac
      prev="$a"
    done
    [ -n "$backup_name" ] || exit 2
    [ -n "$backup_host" ] || exit 3
    mkdir -p "$backup_host" || exit 4
    printf 'fake-backup-%s\n' "$backup_name" > "$backup_host/$backup_name" || exit 5
    exit 0
    ;;
  *) exit 0 ;;
esac
FAKE_DOCKER
  chmod 755 "$BIN/docker"
}

setup_case() {
  local name="$1" health="$2" latest_tag="$3"
  CASE="$TMP_ROOT/$name"
  APP="$CASE/app"
  STATE="$CASE/state"
  BIN="$CASE/bin"
  ZIPSRC="$CASE/zipsrc"
  OUT="$CASE/out.txt"
  mkdir -p "$APP" "$STATE" "$BIN" "$ZIPSRC"
  cp "$UPGRADE" "$APP/upgrade.sh"
  chmod 755 "$APP/upgrade.sh"
  printf '%s\n' \
    'TOKEN_PULSE_ADMIN_KEY=sk-test-KEEP-this-secret' \
    'TOKEN_PULSE_PORT=18787' \
    'CORS_ORIGIN=*' > "$APP/.env"
  printf '%s\n' 'services:' '  token-pulse-server:' '    image: token-pulse-server:local' > "$APP/docker-compose.yml"
  printf '%s\n' '#!/usr/bin/env bash' 'echo original-deploy' > "$APP/deploy.sh"
  chmod 755 "$APP/deploy.sh"
  cp "$APP/.env" "$CASE/env.expected"
  printf '%s' "$health" > "$STATE/health_version"
  printf '{"tag_name":"%s"}\n' "$latest_tag" > "$STATE/latest.json"
  printf '%s' "${latest_tag#v}" > "$STATE/target_version"
  install_fakes
}

prepare_zip_src() {
  mkdir -p "$ZIPSRC/packages/server/src" "$ZIPSRC/backups"
  cat > "$ZIPSRC/deploy.sh" <<'STUB_DEPLOY'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="${FAKE_STATE_DIR:?}"
echo "deploy-stub-called" >> "$STATE_DIR/deploy.log"
cat "$STATE_DIR/target_version" > "$STATE_DIR/health_version"
STUB_DEPLOY
  printf '%s\n' 'services:' '  token-pulse-server:' '    image: token-pulse-server:local' '# bundle-marker' > "$ZIPSRC/docker-compose.yml"
  printf '%s\n' '#!/usr/bin/env bash' 'echo new-upgrade-marker' > "$ZIPSRC/upgrade.sh"
  printf '%s\n' 'TOKEN_PULSE_PORT=8787' '# bundle-example-marker' > "$ZIPSRC/.env.example"
  printf '%s\n' 'export const bundleMarker = "new-config";' > "$ZIPSRC/packages/server/src/config.ts"
  printf '%s\n' '# bundle readme' > "$ZIPSRC/README.md"
  printf '%s\n' 'TOKEN_PULSE_ADMIN_KEY=attacker-must-not-overwrite' 'TOKEN_PULSE_PORT=9999' > "$ZIPSRC/.env"
  printf '%s\n' 'nested-attacker' > "$ZIPSRC/packages/server/.env"
  printf '%s\n' 'attacker-backup' > "$ZIPSRC/backups/attacker.txt"
}

make_zip_from_dir() {
  local zip="$1" src="$2"
  "$PYTHON" - "$zip" "$src" <<'PY'
import os, stat, sys, zipfile
zip_path, src_root = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(zip_path), exist_ok=True)
with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
    for dirpath, _, filenames in os.walk(src_root):
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, src_root).replace(os.sep, '/')
            arc = 'token-pulse-server/' + rel
            mode = 0o755 if name.endswith('.sh') else 0o644
            info = zipfile.ZipInfo(arc)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | mode) << 16
            z.writestr(info, open(full, 'rb').read())
PY
}

make_bad_zip() {
  local zip="$1" kind="$2"
  "$PYTHON" - "$zip" "$kind" <<'PY'
import stat, sys, zipfile
zip_path, kind = sys.argv[1], sys.argv[2]
def add(z, arc, data=b'x', mode=0o644):
    info = zipfile.ZipInfo(arc)
    info.create_system = 3
    info.external_attr = (stat.S_IFREG | mode) << 16
    z.writestr(info, data)
with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
    add(z, 'token-pulse-server/deploy.sh', b'#!/bin/sh\necho evil\n', 0o755)
    if kind == 'traversal':
        add(z, 'token-pulse-server/docker-compose.yml', b'services: {}\n')
        add(z, 'token-pulse-server/../evil.txt', b'escaped')
    elif kind == 'missing-compose':
        pass
    elif kind == 'absolute':
        add(z, 'token-pulse-server/docker-compose.yml', b'services: {}\n')
        add(z, '/tmp/tokenpulse-evil.txt', b'escaped')
PY
}

run_script() {
  local app="$1"
  shift
  RC=0
  env PATH="$BIN:$PATH" FAKE_STATE_DIR="$STATE" FAKE_ZIP="${FAKE_ZIP:-}" \
    bash "$app/upgrade.sh" "$@" > "$OUT" 2>&1 || RC=$?
  OUTPUT="$(cat "$OUT")"
}

echo "# TokenPulse 宝塔 upgrade.sh 自动化测试"

# ---------------------------------------------------------------------------
# 1. --dry-run：只读预览、GITHUB_PROXY 前缀、读取 .env 端口
# ---------------------------------------------------------------------------
setup_case "dryrun" "0.3.6" "v0.3.7"
RC=0
env PATH="$BIN:$PATH" FAKE_STATE_DIR="$STATE" GITHUB_PROXY="https://gh-proxy.com/" \
  bash "$APP/upgrade.sh" --dry-run > "$OUT" 2>&1 || RC=$?
OUTPUT="$(cat "$OUT")"
assert_eq "$RC" "0" "dry-run 退出码为 0"
assert_contains "$OUTPUT" "当前运行版本：0.3.6" "dry-run 显示当前运行版本"
assert_contains "$OUTPUT" "目标版本：v0.3.7" "dry-run 显示目标版本"
assert_contains "$OUTPUT" "https://gh-proxy.com/https://api.github.com/repos/kleinklein0824/token-pulse/releases/latest" "GITHUB_PROXY 应用于 GitHub API"
assert_contains "$OUTPUT" "https://gh-proxy.com/https://github.com/kleinklein0824/token-pulse/releases/download/v0.3.7/tokenpulse-server-baota-v0.3.7.zip" "GITHUB_PROXY 应用于 Release 压缩包 URL"
assert_contains "$OUTPUT" "[dry-run]" "dry-run 输出预览标记"
assert_contains "$OUTPUT" "不会下载、修改任何文件" "dry-run 说明不会修改文件"
assert_file_eq "$APP/.env" "$CASE/env.expected" "dry-run 不修改 .env"
if [ ! -e "$APP/backups" ]; then pass "dry-run 不创建 backups 目录"; else fail_test "dry-run 创建了 backups 目录"; fi
if [ ! -e "$STATE/docker.log" ]; then pass "dry-run 不调用 docker（不重启容器）"; else fail_test "dry-run 调用了 docker：$(cat "$STATE/docker.log")"; fi
assert_contains "$(cat "$STATE/curl.log")" "http://127.0.0.1:18787/health" "dry-run 按 .env 的 TOKEN_PULSE_PORT 查询 /health"
assert_contains "$(cat "$STATE/curl.log")" "https://gh-proxy.com/https://api.github.com/repos/kleinklein0824/token-pulse/releases/latest" "dry-run 查询了 GitHub latest（经代理）"
assert_not_contains "$(cat "$STATE/curl.log")" "tokenpulse-server-baota-" "dry-run 未下载部署包"

# 1b. --dry-run 指定版本：不查询 GitHub API，URL 使用指定 tag
setup_case "dryrun-tag" "0.3.6" "v0.3.7"
RC=0
run_script "$APP" --dry-run v0.3.5
assert_eq "$RC" "0" "dry-run 指定版本退出码为 0"
assert_contains "$OUTPUT" "https://github.com/kleinklein0824/token-pulse/releases/download/v0.3.5/tokenpulse-server-baota-v0.3.5.zip" "dry-run 指定版本输出对应下载 URL"
assert_not_contains "$(cat "$STATE/curl.log")" "releases/latest" "指定版本时不查询 latest API"

# ---------------------------------------------------------------------------
# 2. 当前已是目标版本：不带 --force 时友好退出
# ---------------------------------------------------------------------------
setup_case "latest" "0.3.7" "v0.3.7"
run_script "$APP"
assert_eq "$RC" "0" "已是目标版本时退出码为 0"
assert_contains "$OUTPUT" "当前运行版本已是 0.3.7，无需升级" "已是目标版本时友好提示"
if [ ! -e "$APP/backups" ] && [ ! -e "$STATE/docker.log" ]; then pass "已是目标版本时不备份、不重启、不覆盖"; else fail_test "已是目标版本时仍然执行了升级副作用"; fi
assert_not_contains "$(cat "$STATE/curl.log")" "tokenpulse-server-baota-" "已是目标版本时不下载部署包"
assert_file_eq "$APP/.env" "$CASE/env.expected" "已是目标版本时不修改 .env"

# ---------------------------------------------------------------------------
# 3. 完整升级：保护 .env/backups、备份轮转 7 份、校验路径、deploy.sh 与健康检查
# ---------------------------------------------------------------------------
setup_case "full" "0.3.6" "v0.3.7"
prepare_zip_src
make_zip_from_dir "$CASE/mock.zip" "$ZIPSRC"
mkdir -p "$APP/backups"
for i in 1 2 3 4 5 6 7; do
  old_file="$APP/backups/tokenpulse-v0.3.0-20200101000${i}.tar.gz"
  printf 'old-backup-%s\n' "$i" > "$old_file"
  touch -t "20200101000${i}" "$old_file"
done
printf 'keep-me\n' > "$APP/backups/keep.txt"
touch -t 201901010000 "$APP/backups/keep.txt"
OLDEST="$APP/backups/tokenpulse-v0.3.0-202001010001.tar.gz"
OLD_SECOND="$APP/backups/tokenpulse-v0.3.0-202001010002.tar.gz"
FAKE_ZIP="$CASE/mock.zip" run_script "$APP" v0.3.7
assert_eq "$RC" "0" "完整升级退出码为 0"
assert_contains "$OUTPUT" "在线升级完成：0.3.6 → 0.3.7" "完整升级输出目标版本"
assert_contains "$OUTPUT" "backups/tokenpulse-0.3.6-" "备份文件名包含旧版本与时间戳前缀"
assert_file_eq "$APP/.env" "$CASE/env.expected" "升级覆盖绝不覆盖 .env（含管理员密钥）"
if [ ! -e "$APP/backups/attacker.txt" ]; then pass "升级覆盖绝不写入 backups/ 中的文件"; else fail_test "zip 中的 backups/ 文件被写入"; fi
if [ ! -e "$APP/packages/server/.env" ]; then pass "升级覆盖跳过嵌套 .env 文件"; else fail_test "zip 中的嵌套 .env 被写入"; fi
if [ -f "$APP/backups/keep.txt" ] && grep -q 'keep-me' "$APP/backups/keep.txt"; then pass "backups/ 中非备份文件保留"; else fail_test "backups/keep.txt 被删除或覆盖"; fi
if [ ! -e "$OLDEST" ]; then pass "备份轮转删除最旧的一份"; else fail_test "最旧备份未被清理"; fi
if [ -f "$OLD_SECOND" ]; then pass "备份轮转保留较新的旧备份"; else fail_test "较新的旧备份被误删"; fi
NEW_BACKUP="$(find "$APP/backups" -maxdepth 1 -type f -name 'tokenpulse-0.3.6-*.tar.gz' | head -n 1)"
if [ -n "$NEW_BACKUP" ] && [ -s "$NEW_BACKUP" ]; then pass "生成非空的旧版本数据库备份"; else fail_test "未找到本次新增的备份文件"; fi
BACKUP_COUNT="$(find "$APP/backups" -maxdepth 1 -type f -name 'tokenpulse-*.tar.gz' | wc -l | tr -d ' ')"
assert_eq "$BACKUP_COUNT" "7" "备份目录最终只保留最近 7 份"
assert_contains "$(cat "$APP/deploy.sh")" "deploy-stub-called" "部署文件 deploy.sh 被新包覆盖"
assert_contains "$(cat "$APP/docker-compose.yml")" "bundle-marker" "部署文件 docker-compose.yml 被新包覆盖"
assert_contains "$(cat "$APP/upgrade.sh")" "new-upgrade-marker" "upgrade.sh 自身被安全替换"
assert_contains "$(cat "$APP/packages/server/src/config.ts" 2>/dev/null || true)" "bundleMarker" "服务端源码文件被新包覆盖"
assert_contains "$(cat "$APP/.env.example" 2>/dev/null || true)" "bundle-example-marker" "非敏感模板 .env.example 被允许更新"
assert_contains "$(cat "$STATE/deploy.log" 2>/dev/null || true)" "deploy-stub-called" "升级自动执行 bash deploy.sh"
DOCKER_LOG="$(cat "$STATE/docker.log" 2>/dev/null || true)"
assert_contains "$DOCKER_LOG" "compose stop token-pulse-server" "备份前停止容器写入"
assert_contains "$DOCKER_LOG" "run --rm --user 0:0" "使用一次性容器执行备份"
assert_contains "$DOCKER_LOG" "token-pulse-data:/data:ro" "备份数据卷以只读方式挂载"
assert_contains "$DOCKER_LOG" "compose start token-pulse-server" "备份后恢复旧容器运行（随后由 deploy.sh 重建）"
assert_eq "$(cat "$STATE/health_version")" "0.3.7" "升级后健康检查返回目标版本"
assert_contains "$(cat "$STATE/curl.log")" "tokenpulse-server-baota-v0.3.7.zip" "升级流程下载对应 Release 压缩包"
if ! find "$APP" -name '*.tokenpulse-upgrade.*' -print -quit | grep -q .; then pass "覆盖文件未遗留临时文件"; else fail_test "覆盖文件遗留临时文件"; fi

# ---------------------------------------------------------------------------
# 4. --force：当前已是目标版本也强制重新下载、备份并重建
# ---------------------------------------------------------------------------
setup_case "force" "0.3.7" "v0.3.7"
prepare_zip_src
make_zip_from_dir "$CASE/mock.zip" "$ZIPSRC"
FAKE_ZIP="$CASE/mock.zip" run_script "$APP" --force
assert_eq "$RC" "0" "--force 退出码为 0"
assert_contains "$OUTPUT" "在线升级完成：0.3.7 → 0.3.7" "--force 即使版本相同也执行升级"
if find "$APP/backups" -maxdepth 1 -type f -name 'tokenpulse-0.3.7-*.tar.gz' -print -quit | grep -q .; then pass "--force 也生成备份"; else fail_test "--force 未生成备份"; fi
assert_contains "$(cat "$STATE/deploy.log" 2>/dev/null || true)" "deploy-stub-called" "--force 重新执行 deploy.sh"
assert_file_eq "$APP/.env" "$CASE/env.expected" "--force 仍不覆盖 .env"

# ---------------------------------------------------------------------------
# 4b. deploy.sh 失败：打印可恢复上一份备份的回滚命令，且 .env 仍受保护
# ---------------------------------------------------------------------------
setup_case "deploy-fail" "0.3.6" "v0.3.7"
prepare_zip_src
cat > "$ZIPSRC/deploy.sh" <<'FAIL_DEPLOY'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="${FAKE_STATE_DIR:?}"
echo "deploy-fail-called" >> "$STATE_DIR/deploy.log"
exit 1
FAIL_DEPLOY
make_zip_from_dir "$CASE/mock.zip" "$ZIPSRC"
FAKE_ZIP="$CASE/mock.zip" run_script "$APP" v0.3.7
if [ "$RC" -ne 0 ]; then pass "deploy.sh 失败时升级返回非零退出码"; else fail_test "deploy.sh 失败但升级返回 0"; fi
assert_contains "$OUTPUT" "deploy.sh 执行失败" "deploy.sh 失败时输出错误说明"
assert_contains "$OUTPUT" "回滚命令" "deploy.sh 失败时打印回滚命令"
assert_contains "$OUTPUT" "backups/tokenpulse-0.3.6-" "失败提示包含本次备份文件名"
assert_contains "$OUTPUT" "tar -xzf /restore/tokenpulse-0.3.6-" "回滚命令包含恢复实际备份的 tar 命令"
assert_file_eq "$APP/.env" "$CASE/env.expected" "deploy.sh 失败时 .env 仍未被覆盖"
if find "$APP/backups" -maxdepth 1 -type f -name 'tokenpulse-0.3.6-*.tar.gz' -print -quit | grep -q .; then pass "deploy.sh 失败时备份文件仍保留"; else fail_test "deploy.sh 失败时备份文件缺失"; fi

# ---------------------------------------------------------------------------
# 5. zip 路径穿越 / 绝对路径 / 缺失必需文件：必须拒绝且不覆盖任何部署文件
# ---------------------------------------------------------------------------
for bad_kind in traversal absolute missing-compose; do
  setup_case "bad-$bad_kind" "0.3.6" "v0.3.7"
  cp "$APP/deploy.sh" "$CASE/deploy.original"
  make_bad_zip "$CASE/bad.zip" "$bad_kind"
  FAKE_ZIP="$CASE/bad.zip" run_script "$APP" v0.3.7
  if [ "$RC" -ne 0 ]; then pass "非法部署包（$bad_kind）被拒绝（非零退出）"; else fail_test "非法部署包（$bad_kind）被接受"; fi
  if [ "$bad_kind" = "missing-compose" ]; then
    assert_contains "$OUTPUT" "缺少 token-pulse-server/docker-compose.yml" "缺少必需文件时给出明确错误"
  else
    assert_contains "$OUTPUT" "不安全的路径" "非法路径给出明确错误"
  fi
  assert_file_eq "$APP/.env" "$CASE/env.expected" "非法部署包不修改 .env"
  assert_file_eq "$APP/deploy.sh" "$CASE/deploy.original" "非法部署包不覆盖 deploy.sh"
  if [ ! -e "$APP/backups" ] && ! grep -Eq 'docker (compose|docker-compose) (stop|start)|docker run' "$STATE/docker.log" 2>/dev/null; then pass "非法部署包在备份/停容器前即被拒绝（$bad_kind）"; else fail_test "非法部署包触发了备份或容器操作（$bad_kind）"; fi
  if [ ! -e "$APP/../evil.txt" ] && [ ! -e "/tmp/tokenpulse-evil.txt" ]; then pass "非法部署包未写出路径穿越文件（$bad_kind）"; else fail_test "非法部署包写出了路径穿越文件（$bad_kind）"; fi
done

# ---------------------------------------------------------------------------
# 6. 宝塔部署包：包含 token-pulse-server/upgrade.sh 且权限 0755
# ---------------------------------------------------------------------------
BUNDLE_ZIP="$TMP_ROOT/bundle-test.zip"
RC=0
( cd "$ROOT" && "$PYTHON" scripts/build_baota_bundle.py --output "$BUNDLE_ZIP" ) > "$TMP_ROOT/bundle-build.log" 2>&1 || RC=$?
assert_eq "$RC" "0" "python build_baota_bundle.py 构建成功"
if [ -f "$BUNDLE_ZIP" ]; then
  if "$PYTHON" - "$BUNDLE_ZIP" > "$TMP_ROOT/bundle-check.log" 2>&1 <<'PY'
import stat, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    names = z.namelist()
    assert 'token-pulse-server/upgrade.sh' in names, names
    assert 'token-pulse-server/deploy.sh' in names
    assert 'token-pulse-server/docker-compose.yml' in names
    assert 'token-pulse-server/DEPLOY_BAOTA.md' in names
    info = z.getinfo('token-pulse-server/upgrade.sh')
    mode = (info.external_attr >> 16) & 0o777
    assert stat.S_ISREG(info.external_attr >> 16), oct(info.external_attr >> 16)
    assert mode == 0o755, oct(mode)
    deploy_mode = (z.getinfo('token-pulse-server/deploy.sh').external_attr >> 16) & 0o777
    assert deploy_mode == 0o755, oct(deploy_mode)
PY
  then pass "部署包包含 token-pulse-server/upgrade.sh 且权限为 0755"; else fail_test "部署包校验失败：$(cat "$TMP_ROOT/bundle-check.log")"; fi
else
  fail_test "部署包未生成：$(cat "$TMP_ROOT/bundle-build.log")"
fi

echo ""
echo "1..$((PASS + FAIL))"
echo "# 通过: $PASS, 失败: $FAIL"
if [ "$FAIL" -ne 0 ]; then exit 1; fi
exit 0
