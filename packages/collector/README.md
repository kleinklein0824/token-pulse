# @token-pulse/collector

TokenPulse 本地计量插件：增量读取本机 AI 编程 Harness 的**用量元数据**（token 计数、模型名、时间），在本地用每设备独立 Salt 对 session / project 做 SHA-256 哈希，写入离线 outbox，再以 gzip 批量同步到用户自己的云端服务器。

- 不读取系统 Keychain / Credential Manager；不采集 API Key、OAuth Token、Cookie、邮箱。
- 不采集 Prompt、模型回复、代码片段、项目绝对路径；只保存并上报 23 个白名单字段的 `UsageEvent`。
- 不向任何 AI 厂商或计费 API 发起请求；唯一网络出口是配置的 `server_url`（`/api/v1/ingest/batch`、`/api/v1/devices/heartbeat`、`/api/v1/config/catalog`、`/health`）。
- 运行时依赖：Node.js >= 22.15（使用内置 `node:sqlite`、`fetch`、`zlib`），npm 依赖仅 `@token-pulse/shared` 与 `zod`。

## 构建与安装

```bash
pnpm --filter @token-pulse/shared build
pnpm --filter @token-pulse/collector build
# 任选其一：直接使用 node dist/cli.js，或在包目录 npm link 后使用 token-pulse 命令
cd packages/collector && npm link
```

构建产物位于 `dist/`，可执行入口 `dist/cli.js`（`bin` 名 `token-pulse`）。

## 数据目录

默认 `~/.token-pulse`（可用全局参数 `--config <dir|config.json>` 或环境变量 `TOKEN_PULSE_HOME` 覆盖）：

```text
~/.token-pulse/
├── config.json              # 0600（Windows 用 icacls 收紧 ACL）；服务器地址、设备 Token、随机 Salt、device_id、interval 等
├── collector-state.sqlite   # node:sqlite；file_cursors / outbox / kv / seen_sources
├── cache/catalog.json       # 从云端拉取的归一化规则与定价目录缓存（失败时回退内置默认）
├── daemon.pid / daemon.log  # daemon 运行状态与日志（不输出 token 或 salt）
```

所有文件仅保存在用户本机；`config.json` 中的 `salt` 与 `device_token` **永不上报**。`init` 可用环境变量临时覆盖 `TOKEN_PULSE_SERVER_URL` / `TOKEN_PULSE_DEVICE_TOKEN` / `TOKEN_PULSE_DEVICE_NAME` / `TOKEN_PULSE_INTERVAL_SECONDS`（仅内存覆盖，不落盘）。

## CLI 速查

```text
token-pulse [--config <dir|config.json>] <command> [options]
```

| 命令 | 说明 |
| --- | --- |
| `init --server-url <url> --device-token <tp_dev_…> [--device-name <name>] [--interval <seconds>] [--json]` | 写入配置、生成随机 Salt 与 `device_id`（派生并打印，不泄漏 Salt）。`--interval` 范围 1–86400，默认 30 |
| `doctor [--json]` | 诊断配置、数据目录权限、Harness 路径可读性、厂商映射、目录版本、outbox 与连通性（输出中 token/salt 始终掩码） |
| `status [--json]` | 配置摘要、outbox（pending / sent / quarantined）、最近扫描/同步/心跳时间、`last_error`、cursors、catalog 来源与 daemon 状态 |
| `scan --once [--harness <id>] [--dry-run] [--no-sync] [--json]` | 单轮增量扫描；`--dry-run` 只解析不写状态不同步；默认完成后同步 outbox 并发送心跳 |
| `rescan [--json]` | 云端历史重置/归因规则升级后使用：若 daemon 在运行先停止 → 删除 `collector-state.sqlite*`（游标与 outbox）→ 全量重扫所有 Harness 并上传 → 若原本在运行则重启 daemon |
| `daemon start` / `daemon stop` / `daemon status [--json]` / `daemon run` | 后台守护：`start` 以 detached 子进程运行 `daemon run`（按 `interval_seconds` 循环扫描并同步，默认 30 秒）；`run` 为前台模式，供 systemd / launchd / 任务计划程序托管 |
| `harness list [--json]` | 列出内置 36 项（标注 enabled/disabled，planned 项默认 disabled）+ 自定义 Harness |
| `harness add <id> --adapter <base> [--path <glob>]... [--name <display>] [--json]` | 添加/更新自定义 Harness（或覆盖内置项的扫描路径）；`--adapter` 为 8 个内置适配器之一 |
| `harness remove <id> [--json]` | 移除自定义 Harness；内置项返回 `removed:false, reason:builtin_not_removable`（退出码 0） |
| `vendor-map add (--host <host[:port]> \| --alias <alias>) --vendor <name> --provider-type <type> [--multiplier <n>] [--json]` | 把中转域名/别名映射到厂商与类型（官方/云平台/聚合/中转/本地）与可选倍率（>0 且 ≤1000）；不接受任何密钥参数 |
| `vendor-map list [--json]` / `vendor-map remove (--host <host> \| --alias <alias>)` | 查看/删除本地厂商映射 |
| `ingest-hook [--harness <id>] [--sync] [--json '<payload>']` | 通用 Hook 入口：从 stdin 或 `--json` 读取单条 JSON，Zod 白名单剥离未知字段后入队并可选立即同步 |
| `version` / `--version` / `--help` / `help <cmd>` | 版本、帮助 |

退出码：`0` 成功；`1` 运行错误（例如 `not_initialized`）；`2` 用法或参数校验错误。

### 为什么需要常驻，以及如何开机自启

云端与手机 App 只读取已经上传的用量，**随时打开即可渲染**；但新的用量必须由本机 Collector 读取各 Harness 写入的本地日志（这是零密钥、零账单 API 约束下唯一可靠的事实源）。多数模型厂商与中转站并不提供「按模型返回 token 用量」的公开接口，若存在也通常需要账号级密钥或账单权限，会破坏本项目的零密钥与隐私边界，因此不采用直连厂商接口的方案。

`token-pulse daemon start` 启动的后台进程默认每 30 秒增量扫描并上传，断网期间写入本地 outbox，恢复后自动补传。要长期无人值守，请按根 [README 的「Collector 开机自启」](../../README.md#collector-开机自启) 配置 Windows 任务计划程序、macOS launchd 或 Linux systemd（统一用前台 `daemon run` 交给系统托管）。

### 模块化示例

```bash
token-pulse init --server-url https://pulse.example.com --device-token <DEVICE_TOKEN> --device-name <DEVICE_NAME>
token-pulse doctor --json
token-pulse scan --once --json
token-pulse rescan --json
token-pulse harness add my-tool --adapter generic-hook --path '~/my-tool/logs/*.jsonl' --name 'My Tool' --json
echo '{"model":"claude-opus-4-1","usage":{"input_tokens":100,"output_tokens":20}}' | token-pulse ingest-hook --harness my-tool --sync
token-pulse vendor-map add --host api.my-relay.example --vendor relay-a --provider-type relay --multiplier 1.5 --json
token-pulse daemon start && token-pulse status --json
token-pulse daemon stop
```

`ingest-hook` 白名单字段：`harness_id`、`harness_version`、`request_id`、`timestamp_utc`、`session_id`、`project_path`、`model`、`provider`（`vendor` / `type` / `base_url`）、`usage`（`input_tokens` / `output_tokens` / `cache_read_tokens` / `cache_write_tokens` / `reasoning_tokens` / `total_tokens` / `is_unclassified_breakdown`）。`session_id` / `project_path` 在本地加盐哈希后才进入事件，绝不落盘原文；`prompt`、`messages`、`response`、`code`、`api_key` 等未知字段一律丢弃。

## 适配器

| 适配器 / Harness | 默认日志来源（`~` 为用户主目录） | 说明 |
| --- | --- | --- |
| `claude-code` | `~/.claude/projects/**/*.jsonl` | 读取 assistant 消息的 `message.usage`（input / output / cache_creation / cache_read / thinking）；同一 `message.id` 的多个 content-block 行在同批按最大 total 合并（保留首条时间，避免中间行 `output_tokens=0` 少计），跨批更晚到达的更大快照由服务端修正；读取 `~/.claude/settings*.json` 中仅 `ANTHROPIC_BASE_URL` 归因厂商（其余字段忽略） |
| `codex` | `~/.codex/sessions/**`、`~/.codex/archived_sessions/**` | 解析 `token_usage_record`、`event_msg` 的 `token_usage_record` / `token_count`；同一 `response_id` 去重；读取 `~/.codex/config.toml` 的 `model_provider` 与 `[model_providers.*]` 仅用于厂商归因 |
| `deepseek-harness` | `~/.dsh/sessions/**` | 解析 DSH 会话用量记录（缺少明细时按未分类 token 处理）；读取 `model` 路由前缀（如 `bailian-token-plan/...`、`d1/...`、`workbuddy-ai/...`）配合 provider 归因上游渠道 |
| `opencode` | `opencode.db`（`$XDG_DATA_HOME/opencode/`、`~/.local/share/opencode/`、macOS `~/Library/Application Support/opencode/`） | 读取 SQLite 会话/消息用量（默认回溯 30 天）；schema 不匹配时降级并告警 |
| `kimi-code` | `~/.kimi-code/sessions/**`、`~/.kimi/sessions/**` | 解析其 session 用量记录（`usageScope=turn` 为单轮增量，模型名中的 `magpie/<上游>/<模型>` 路由前缀参与厂商归因） |
| `minimax` | 本机 MiniMax 用量 SQLite 数据库 | 读取 SQLite 用量记录（默认回溯 90 天）；可用 `--path` 覆盖；`custom_provider:magpie/<上游>~<模型>` 会拆出上游渠道（如 `workbuddy`）与模型名 |
| `antigravity`（实验性） | `~/.gemini/antigravity*/conversations/*.db` 等 Antigravity 日志目录（内置默认根路径） | 只读取真实布局的 `gen_metadata`（top.field1.field4 的 `StepUsage`）与生成模型（top.3.field28 / top.1.field19）；不把限额配置当 usage、不把 metadata 字段名当模型；解析不到真实模型时跳过该条，schema 不匹配时标记 degraded；parserVersion=2 会从文件头重读旧 DB |
| `generic-hook` | 由 Harness 的 command hook 调用 `ingest-hook` | 支持任意可配置命令 Hook 的工具（含 `custom` 自定义 Harness） |

未知/计划中的 Harness（`gemini-cli`、`cursor-cli`、`cline`、`qoder-cli`、`trae-cli` 等 28 个 `planned` 项）默认出现在 `harness list` 但 `enabled=false`；可用 `harness add <id> --adapter <某个内置适配器> --path <glob>` 复用最接近的内置解析器启用，或使用 `generic-hook` / `ingest-hook`。`harness add` 拒绝 `.ssh`、`.aws`、`Keychains`、`credentials`、`auth.json` 等敏感位置及 TokenPulse 自身数据目录。

## 增量游标与离线 outbox

- 每文件游标保存在 `collector-state.sqlite`（inode / size / mtime / 行偏移）；追加写入只读新增行，文件截断/轮转后重置；扫描状态中记录每 Harness 的追踪文件数与最近扫描时间。
- 解析失败的单行跳过并计入 `parse_errors`，不影响其它行；缺少 cache 明细的 Harness 标记 `degraded` 并按 `is_unclassified_breakdown=true` 保留上报的总 token。
- 事件以 `event_id`（device + harness + source 的 SHA-256）为主键幂等：本地 outbox 幂等入队，服务端 `inserted` / `deduplicated` 去重。
- 同步按 `batch_size`（默认 200，上限 1000）分批，请求体为 `IngestBatchRequest` JSON 的 gzip（`Content-Encoding: gzip`、`Authorization: Bearer <device_token>`、`X-Device-Id`）。
- 网络错误 / 超时 / 5xx / 429：事件保留在 outbox，指数退避（约 5s → 300s 封顶 + 抖动），恢复后按顺序补传；4xx 校验拒绝：记入隔离区（quarantine）避免无限重试，并在 `status` 中显示计数与原因码。
- 心跳（默认每 60s）`POST /api/v1/devices/heartbeat` 携带启用的 Harness 列表、采集器版本与平台；Cloud 的 `GET /devices` 据此判断在线（120 秒窗口）。

## 隐私与安全测试

`test/security.redaction.test.ts` 使用 canary 假数据（模拟 API Key、Bearer、Cookie、OAuth、Prompt、回复、Windows/POSIX 用户路径、邮箱、session id）驱动完整采集流程，断言：

- 待上报 outbox payload 严格为 23 个白名单字段，不含任何 canary 敏感串；
- 本地状态 SQLite、daemon 日志与 `status` / `doctor` 输出均不含敏感串、完整 token 或 salt；
- `session_hash` / `project_hash` / `device_id` 为加盐 SHA-256，不等于原文也不等于无盐 SHA-256，不同 salt 产出不同；
- 测试期间所有 HTTP 请求仅指向配置的 `server_url`（`http://127.0.0.1:9` 用于验证失败退避与离线保留）。

运行：`pnpm --filter @token-pulse/collector test`（会先执行 `tsc` 构建再运行 vitest；当前 7 个测试文件、57 个测试）。

## Agent Skill 封装

`skill/SKILL.md` 提供面向 AI Agent 的使用说明（何时触发、CLI 命令表、JSON 输出解读、隐私边界：只允许调用 `token-pulse` CLI，禁止读取 config/日志/sqlite 或展示 token、salt）。安装脚本：

```bash
node packages/collector/scripts/install-skill.mjs --help
# 或
bash packages/collector/scripts/install-skill.sh --dir <skills-root> [--harness <name>] [--force] [--dry-run]
# Windows PowerShell
powershell -File packages/collector/scripts/install-skill.ps1 --dir <skills-root> [--harness <name>] [--force] [--dry-run]
```

安装器幂等，默认不会覆盖被用户修改过的副本（除非 `--force`）。

## 已知限制

- `antigravity` 适配器为实验性（protobuf 结构不匹配时降级且不产出事件）；`planned` Harness 无第一方解析器，需复用内置适配器或 `generic-hook`。
- `vendor_map.multiplier` 仅用于本地参考成本估算；服务端始终按 catalog 定价表权威重算成本（倍率固定为 1），详见根 README「已知限制」。
- 采集器只在用户主目录及 `--path` 指定的非敏感路径读取日志；不会提权，也不会尝试绕过文件系统权限。
