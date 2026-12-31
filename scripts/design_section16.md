## 16. 2026-12-31 厂商归因与官方定价同步（历史重刷说明）

本节记录 2026-12-31 将默认目录从早期占位示例价升级为公开官方定价、并补齐渠道归因后的口径；上文章节中如与本节冲突，以本节和 `packages/shared/dist` 为准。

### 16.1 同步结果

- 默认 catalog：`updated_at = 2026-12-31T00:00:00.000Z`，`version = 1`；`DEFAULT_NORMALIZATION.rules` 95 条 + `exact` 4 条；`DEFAULT_PRICING` 85 个模型；`BUILTIN_VENDORS` 28 项。
- Server 启动时 `ensureDefaultCatalog` 会把**未被 API 修改过**的旧默认行（`version=1` 且 `updated_at=2026-01-01T00:00:00.000Z`）自动升级为新默认目录；用户通过 `PUT /api/v1/config/catalog` 修改过的行保留不动。
- 已入库的旧事件不会自动改写厂商/成本，需要清空事件后重扫（见 16.4）。

### 16.2 官方定价来源与折算

- **Anthropic Claude**：官方定价页（USD / 1M tokens，标准按量，缓存按 5 分钟写）：Opus 5.6 / Opus 5.5 `4 / 20 / 0.2 / 5`，Opus 5 `5 / 25 / 0.5 / 6.25`；Sonnet 5.6 / 5.5 `2 / 10 / 0.1 / 2.5`，Sonnet 5 `2 / 10 / 0.2 / 2.5`；Haiku 5.5 `0.1 / 0.5 / 0.01 / 0.125`（>100k 输入分档未建模）；Fable 5.2 `8 / 40 / 0.2 / 10`、5.1 `10 / 50 / 0.25 / 12.5`、5 `10 / 50 / 1 / 12.5`。旧 Claude 4.x / 3.x 保留历史价。Batch 5 折、Fast 2x、data residency 1.1x 不在默认模型内（按 standard 估算）。
- **DeepSeek**：官方 USD 页（2026-12-31 抓取）：`deepseek-flash`（DeepSeek-V4.1-Flash-1214；legacy `deepseek-v4-flash`、`deepseek-v4-flash-vision-exp` 按 Flash 计费）谷价 `0.15 / 0.60 / 0.003 / 0`，峰价 `0.30 / 1.20 / 0.006 / 0`；`deepseek-v4-pro`（V4-Pro-0813）谷价 `0.66 / 1.98 / 0.022 / 0`，峰价 `1.32 / 3.96 / 0.044 / 0`。峰值窗口：UTC 周一至周五 01:00–04:00 与 06:00–10:00，不含中国法定节假日（`excluded_dates` 62 个，2026–2027），其余为谷时。缓存写入官方未单列（0）；官方中文 CNY 价与 USD 页为各自本币，目录取 USD 页而不混算。`deepseek-chat` / `deepseek-reasoner` 官方已于 2026-07-24 15:59 UTC 停用，仅保留旧费率供历史事件，不应再作为现行计费。
- **Google Gemini 4 系列**：1,048,576 ctx，无长上下文加价；`gemini-4-neon` `3 / 15 / 0.15 / 0`、`gemini-4-hydrogen` 与 `gemini-helium` `1.5 / 7.5 / 0.075 / 0`、`gemini-4-carbon` `4 / 20 / 0.20 / 0`；缓存写入 0 仅到 2027-01-12（之后 Standard cache write 为输入价 1.25x，需后续更新）。Batch/Flex 5 折、Priority 1.8x 未建模。output 已含 thinking tokens。
- **Moonshot Kimi**（官方 USD 国际站）：`kimi-k3.2-flash` `0.30 / 1.20 / 0.006 / 5m 写 0.30`（1h 写 0.60 未建模）；`kimi-k3.1-pro` `2 / 10 / 0.20 / 2`；`kimi-k3.1-pro-highspeed` `4 / 20 / 0.20 / 4`；`kimi-k3` `3 / 15 / 0.30 / 3`；K2 系列 deprecated（`kimi-k2.7-code` `0.95 / 4 / 0.19 / 0`、`kimi-k2.7-code-highspeed` `1.9 / 8 / 0.38 / 0`、`kimi-k2.6` `0.95 / 4 / 0.16 / 0`）。思考 token 计入输出；Batch 60% 仅 pro/k3 未建模。
- **阿里百炼（CNY 原价 ÷ 6.6988）**：`qwen4-max` CNY 10 / 30，缓存命中按显式缓存通用示例 10%（约 1），5m 写 12.5；`qwen3.8-max` 与 `qwen3.7-max` 12 / 36（缓存按通用比例 10% / 125% 近似为 1.2 / 15）；`qwen3-coder-flash` 按单次请求输入总量阶梯（0–32K 1/4、32–128K 1.5/6、128–256K 2.5/10、256K–1M 5/25 CNY，阶梯未建模，目录取首档）；`qwen4-35b-a3b` 0.4 / 2.4；`qwen3-max`、非 flash `qwen3-coder` 当前官方定价页无现价，已从默认目录移除。Batch 50% 与缓存互斥未建模。
- **智谱**：`glm-5.4` CNY 8 / 28 / 缓存 2 / 写 0；`glm-5.3-flash` CNY 0.8 / 2.8 / 0.23 / 0；`glm-4.6` 仅 Z.AI 国际站官方 USD `0.6 / 2.2 / 0.11 / 0`。缓存存储限时免费，当前无写入费。
- **MiniMax**：`minimax-m4` 国际站 USD `0.80 / 3.10 / 0.05 / 0`；`minimax-m3.1-flash` `0.15 / 0.60 / 0.015 / 0`；`MiniMax-M2` 已下线，从默认目录移除；无 cache write 单独费用。
- **OpenAI / xAI / 腾讯混元（`hy4` / `hy4-flash`）**：费率来自对应官方定价页（GPT-6.x / GPT-5.x、grok-4.x 等，明细见 `packages/shared/src/catalog.ts` 与 `scripts/update_catalog.mjs`）。OpenAI 长上下文（>272K）与 Pro 缓存分档、xAI 缓存写入/长上下文、腾讯混元限时优惠等特殊口径未逐一建模，按标准公开价估算。
- **CNY → USD 折算**：按 CFETS 2026-12-31 中间价 1 USD = 6.6988 CNY 折算（`cny(v) = round6(v / 6.6988)`），仅用于统一 USD 展示；官方如有 USD 页优先取 USD 页。汇率与官方价会变化，以官方页和 `PUT /api/v1/config/catalog` 热更新为准。

### 16.3 厂商/渠道归因口径

`inferVendorContext` 证据优先级：

1. `vendor_map`（最高，用户自定义）：先按 `host` 匹配 endpoint，再按 `alias` 匹配模型路由前缀 `model_prefix`，再匹配 `providerHint`（`resolveVendorMapEntry`，`VendorMapStage = 'host' | 'prefix' | 'hint'`）。
2. 当 `providerHint === 'magpie'`（本机 Magpie 网关）时：优先按模型路由前缀（如 `bailian-token-plan/...`、`d1/...`、`opendesign-go/...`、`workbuddy-ai/...`、`d1-gpt/...`）匹配内置别名；前缀未命中再看非环回 host；最后回落 `magpie / local`。
3. 其他情况的 `providerHint` 直接匹配内置别名（如 `deepseek-official` → `deepseek / official`、`deepseek-account` → `deepseek / official`、`op` → `openrouter / aggregator`、`d1` / `d1-gpt` → `d1 / relay`、`bailian-token-plan` → `bailian-token-plan / cloud_platform`、`workbuddy-ai` → `workbuddy / cloud_platform`、`opendesign-go` → `opendesign-go / aggregator`）。
4. 非环回 endpoint 的内置 host 匹配。
5. 模型路由前缀匹配内置别名（仅当 endpoint 非环回；可覆盖未知网关 hint）。
6. 环回 endpoint：端口/hint/prefix 判定 Ollama / LM Studio / 其他本机代理 `local-proxy` / 未知 hint 归 `relay-custom`。
7. 有 hint/endpoint/prefix 但未命中 → `relay-custom / relay`；全空 → `unknown / unknown`。

`extractModelPrefix` 会先剥离 `magpie/`、`local-magpie/` 等本机网关前缀再取真实上游路由段；DeepSeek Harness（`assistant/message` 与 `compaction/summary`）、Kimi Code（`usageScope=turn`）与 MiniMax（`custom_provider:magpie/<upstream>~<model>`）适配器均会把路由前缀写入 `model_prefix`，从而把 `magpie/bailian-token-plan/deepseek-v4.1-flash-1214`、`d1/kimi-k3.2-flash` 等准确归到对应渠道，而不是笼统的 `relay-custom`。`VendorNameSchema` 放宽为允许 Unicode 及空格、下划线、括号、`·`、`&`、`+` 等（如「Magpie 网关」「百炼 Token Plan」）。无法从日志/配置确定的私人中转，仍需通过 `token-pulse vendor-map add --host <host> --vendor <name> --provider-type <type> [--multiplier <n>]` 映射一次。

### 16.4 历史数据重刷（升级后必须执行一次）

1. 更新并重启 Server。启动时自动把旧默认 catalog 升级为新默认目录（API 改过的 catalog 保留）；如希望强制重置为内置目录，在部署包根目录用 `bash repair-history.sh`（仓库内为 `bash deploy/baota/repair-history.sh`；默认会重置 catalog 并删除所有设备的 `usage_events`；`--device <device_id>` 仅删某设备事件；`--keep-catalog` 保留当前 catalog 只删事件）。脚本先备份后执行，设备/Token/审计日志保留。
2. 在每台装了 Collector 的电脑上更新代码并构建后执行 `token-pulse rescan --json`（等价：`daemon stop` → 删除 `~/.token-pulse/collector-state.sqlite*` → `scan --once` → `daemon start`），全量重读本机日志并按新归因与官方定价重新上传。重扫完成前看板为空属正常。
3. Server 端 `PUT /api/v1/config/catalog` 只影响之后入库事件的成本计算；旧事件的 `provider_vendor / canonical_model / estimated_cost_usd` 不会自动重算，因此推荐按上述步骤重刷。

### 16.5 已知限制

- 所有金额为按公开定价与日志 token 数计算的估算值，不包含 Batch / Flex / Priority / Fast / 区域附加费、阶梯价（qwen3-coder-flash、Claude Haiku >100K、OpenAI >272K）、长上下文加价、订阅/Credits 套餐、赠送额度、汇率浮动与税费。
- DeepSeek 分时依赖事件 `timestamp_utc` 与节假日日历；2028 年及以后节假日不在 `excluded_dates` 内，需更新 catalog。
- 厂商归因仅依据本机日志中出现的模型路由前缀、provider hint、非敏感 endpoint host 与 `vendor_map`，不探测网络、不读取任何 API Key；日志未暴露上游的代理/中转只能归为 `relay-custom` 或由用户手动映射。
- Claude Code 同一 `message.id` 的流式多条记录在适配器侧折叠（保留最大 total 与最早时间戳）；服务端在重复 `event_id` 收到更大 `total_tokens` 时会修正旧行并重算成本（`IngestBatchResponse.corrected`）。
- 旧的 `usage_events.pricing_tier` 列默认 `'default'`；新入库事件按 `resolveRatesAt` 写入 `peak` / `default`，聚合查询按 `pricing_tier` 分组后使用 `resolveRatesForTier` 重算。
