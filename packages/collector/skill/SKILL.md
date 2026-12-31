---
name: token-pulse
description: 查询本机 TokenPulse 采集器的用量与同步状态、触发一次扫描、添加自定义 Harness 或厂商映射。Use when the user asks how many tokens were used today, which harness consumed tokens, whether sync is healthy, or how to add a custom harness / relay vendor.
---

# TokenPulse Collector Skill

TokenPulse 采集器在本机增量读取各 AI 编码 Harness 的**用量元数据**（token 计数、模型名、时间），加盐哈希 session/project 后写入本地离线队列，再同步到用户自己配置的 `server_url`。本 Skill 只通过 `token-pulse` CLI 工作，**不直接读取任何日志、配置或数据库文件**。

## 何时使用

- 「今天用了多少 token？」「各 Harness / 各模型消耗多少？」
- 「同步状态怎么样？」「为什么还没上报？」「采集器在跑吗？」
- 「检查一下采集器健康状态」「帮我扫一次」
- 「怎么加一个自定义 Harness？」「怎么把中转站映射成某个厂商？」
- 「启动 / 停止后台采集」

## 前置检查

```bash
token-pulse --version
token-pulse status --json
```

- 退出码 `0`：正常；`1`：运行错误（例如 `not_initialized` 未初始化）；`2`：用法或参数校验错误。
- 未初始化时提示用户运行 `token-pulse init --server-url <url> --device-token <tp_dev_…> --device-name <name>`（token 由服务端管理端创建，**不要**向用户索要或回显完整 token）。
- 若 `token-pulse` 不在 PATH，可改用 `node <collector 包>/dist/cli.js …`（由用户环境决定，不要猜测绝对路径）。

## 可执行命令

| 目的 | 命令 |
| --- | --- |
| 配置 / 用量 / 同步状态 | `token-pulse status --json` |
| 立即扫描一轮并同步 | `token-pulse scan --once --json` |
| 只预览将产生的事件（不入队、不同步） | `token-pulse scan --once --dry-run --json` |
| 只看某个 Harness | `token-pulse scan --once --harness claude-code --json` |
| 扫描但暂不同步（离线） | `token-pulse scan --once --no-sync --json` |
| 健康检查（路径、权限、连通性、厂商映射） | `token-pulse doctor --json` |
| 列出全部 Harness（内置 36 项 + 自定义） | `token-pulse harness list --json` |
| 添加 / 覆盖自定义 Harness | `token-pulse harness add <id> --adapter <base_adapter> [--path <glob>]... [--name <display>] --json` |
| 移除自定义 Harness | `token-pulse harness remove <id> --json` |
| 厂商映射 | `token-pulse vendor-map add (--host <host> \| --alias <alias>) --vendor <name> --provider-type <type> [--multiplier <n>] --json` / `vendor-map list --json` / `vendor-map remove --host <host> --json` |
| 后台守护进程 | `token-pulse daemon start` / `token-pulse daemon status --json` / `token-pulse daemon stop` |
| 通用 Hook 入口（单条 JSON） | `token-pulse ingest-hook [--harness <id>] [--sync] [--json '<payload>']` |

`<base_adapter>` 取值：`claude-code`、`codex`、`deepseek-harness`、`opencode`、`kimi-code`、`minimax`、`antigravity`、`generic-hook`。
`<provider-type>` 取值：`official`、`cloud_platform`、`aggregator`、`relay`、`local`、`unknown`。

## 输出解读（`--json`）

### `status --json`

- `config`：`server_url`、`device_name`、`device_id`、`device_token`（始终掩码为 `tp_dev_****` 之类）、`salt_present`、`interval_seconds`、`batch_size`。
- `outbox`：`{ pending, sent, quarantined }` —— `pending` 是本地待上报事件数（断网时会累积，恢复后自动按顺序补传）；`quarantined` 是被服务端拒绝（4xx 校验失败）而隔离的事件数，不会无限重试。
- `last_scan_at` / `last_sync_at` / `last_heartbeat_at` / `last_error`：最近时间与错误码（只含错误码，不含正文）。
- `catalog`：当前定价/归一化目录来源（`cache` / `builtin`）与版本。
- `cursors`：各 Harness 已跟踪文件数与最近扫描时间。
- `daemon`（在 status JSON 的 `daemon` 字段或 human 输出中）：`{ pid, running }`。

### `scan --once --json`

```json
{
  "scan": {
    "dry_run": false,
    "totals": { "files_found": 3, "files_scanned": 1, "files_skipped": 2, "records": 2, "enqueued": 2, "duplicates": 0, "parse_errors": 1, "skipped_lines": 1 },
    "harnesses": [{ "harness_id": "claude-code", "enqueued": 2, "parse_errors": 1, "degraded": false }]
  },
  "sync": { "attempted": 2, "inserted": 2, "deduplicated": 0, "quarantined": 0, "retried": 0, "batches": 1 },
  "heartbeat": { "sent": true },
  "catalog": { "updated": true, "version": 1 }
}
```

- `enqueued`：新写入本地 outbox 的事件数；`duplicates`：事件 ID 已存在（重复行去重）。
- `parse_errors`：无法解析而被跳过的行数（不影响其它行）。
- `degraded: true`：该 Harness 的日志缺少 cache 明细，已按 `is_unclassified_breakdown=true` 处理并沿用上报的总 token。
- `sync.inserted` / `deduplicated`：服务端确认新写入 / 去重的事件数；`retried`：因网络/5xx/429 留待重试；`quarantined`：4xx 校验失败被隔离。
- `--dry-run` 时只有 `scan`，且 `scan.events` 给出事件摘要（无 prompt、无路径原文）。
- `--no-sync` 时没有 `sync` / `heartbeat` / `catalog` 字段。

### `harness add` 示例

```bash
token-pulse harness add my-tool --adapter generic-hook --path '~/my-tool/logs/*.jsonl' --name 'My Tool' --json
token-pulse harness add claude-code --path '~/custom-claude/projects/**/*.jsonl' --json
```

- 输出 `{ ok: true, id, updated, builtin, harness: { id, display_name, base_adapter, scan_paths, enabled } }`。
- 同 id 已存在则更新（保留未指定的字段）；覆盖内置项时只替换扫描路径，不改内置适配器（除非显式 `--adapter`）。
- `--path` 可重复；拒绝 `.ssh`、`.aws`、`Keychains`、`credentials`、`auth.json` 等敏感位置以及 TokenPulse 自己的数据目录。
- 移除内置 Harness 返回 `removed: false, reason: builtin_not_removable`（退出码 0），这是预期行为。

### `doctor --json`

输出 `version`、`config`（脱敏）、`permissions`、`harnesses`（每项 `status`、`files_found`、`readable`、`warnings`、`custom`）、`vendor_map`（仅 host/alias → vendor）、`catalog`、`outbox`、`connectivity`（`ok` / `status` / `error` / `latency_ms`）。不包含 salt 或完整 token。

### `ingest-hook`

从 stdin（或 `--json '<payload>'`）读入**一个** JSON 对象，白名单字段：`harness_id`、`harness_version`、`request_id`、`timestamp_utc`、`session_id`、`project_path`、`model`、`provider`（`vendor`/`type`/`base_url`）、`usage`（`input_tokens`/`output_tokens`/`cache_read_tokens`/`cache_write_tokens`/`reasoning_tokens`/`total_tokens`/`is_unclassified_breakdown`）。

```bash
echo '{"model":"claude-sonnet-4-5","usage":{"input_tokens":100,"output_tokens":20}}' | token-pulse ingest-hook --harness my-tool --sync
```

- 成功：stdout `{"ok":true,"event_id":"<64 hex>","queued":true}`；重复投递同一事件时 `queued:false`。
- 失败：stdout `{"ok":false,"error":{"code":"validation_error","message":"…"}}`，退出码 `2`（未初始化为 `1`，`code: "not_initialized"`）。
- 未知字段（`prompt`、`messages`、`response`、`code`、`api_key` 等）一律被丢弃，不进入存储或日志。

## 常见任务示例

1. **今天用了多少 token**：先 `token-pulse scan --once --json` 拉取最新数据，再 `token-pulse status --json` 查看 `outbox.pending` 与 `last_sync_at`；如需按模型/日期汇总，请引导用户在 TokenPulse 服务端 / iOS 看板查看（采集器只上报事件，不保存明文模型明细在日志中）。
2. **同步卡住**：`status --json` 看 `last_error`、`outbox.pending`、`daemon.running`。若 `pending` 持续增长且 `last_error` 为网络类错误（如 `fetch_failed` / `timeout` / `ECONNREFUSED`），检查 `server_url` 是否可达；若 `quarantined` 增长，查看 `quarantine_recent` 中的 `reason`（只含错误码）。
3. **启动后台采集**：`token-pulse daemon start`（后台每 `interval_seconds` 秒扫描一轮），`token-pulse daemon status --json` 确认 `running: true`；停止用 `token-pulse daemon stop`。
4. **添加中转站映射**：`token-pulse vendor-map add --host relay.example.test --vendor my-relay --provider-type relay --multiplier 1.5 --json`（只接受域名/别名/厂商名/provider_type/倍率，**不接受任何密钥**）。

## 隐私边界（必须遵守）

- **只调用 `token-pulse` CLI**；绝不读取或 `cat` 日志文件、`~/.token-pulse/config.json`、`collector-state.sqlite`、`daemon.log` 或任何 Harness 的凭据/配置目录。
- **绝不显示 token 或 salt**：不要执行 `cat ~/.token-pulse/config.json`、`env`、`printenv` 来展示 `device_token`、`TOKEN_PULSE_*`、`salt`；CLI 输出已掩码，请原样转述，不要尝试还原。
- **不要向用户索要或写入** `api_key`、Cookie、OAuth token、Prompt、回复正文、代码、邮箱；`vendor-map` 与 `harness add` 都不接受密钥类参数。
- 采集器只上报 **23 个白名单字段**的 `UsageEvent`：token 计数、模型归一化名、厂商/类型、成本估算、时间与加盐哈希后的 `session_hash`/`project_hash`；**不采集** Prompt、回复、代码、绝对路径、原始 session/project 标识。
- 唯一网络出口是用户配置的 `server_url`（`/api/v1/ingest/batch`、`/api/v1/devices/heartbeat`、`/api/v1/config/catalog`、`/health`）；绝不调用任何 AI 厂商或计费 API。
- 修改配置请用 `token-pulse init`、`harness add/remove`、`vendor-map add/remove`，不要手改 `config.json`；`--config <dir>` 或 `TOKEN_PULSE_HOME` 可隔离数据目录（测试时使用临时目录）。
- 分享输出前确认其中不含 canary/真实 token；本 Skill 自身不包含任何真实域名、Token 或个人路径。

## 故障排查速查

| 现象 | 处理 |
| --- | --- |
| `not_initialized` | 运行 `token-pulse init --server-url … --device-token … --device-name …` |
| `scan requires --once` | 加 `--once`（CLI 只支持单轮扫描；后台循环用 `daemon start`） |
| `--adapter` 非法 | 使用 8 个内置适配器名之一，见上文 |
| `sensitive location` | 换一个非敏感、非数据目录内的 `--path` |
| `invalid vendor-map entry` | 检查至少提供 `--host` 或 `--alias`，`--provider-type` 合法，`--multiplier` 在 (0, 1000] |
| 服务端 4xx | 事件会被隔离（`quarantined`），用 `doctor --json` / `status --json` 查看原因，不要循环重试 |
| 守护进程未运行 | `token-pulse daemon start`；查看 `token-pulse daemon status --json` |
