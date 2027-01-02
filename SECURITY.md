# 安全策略（Security Policy）

## 支持的版本

| 版本 | 是否接收安全修复 |
| --- | --- |
| 最新发布版（当前 `0.4.x`） | ✅ |
| 更早版本 | ❌ 建议先升级到最新 Release |

## 报告安全问题

- **请勿在公开 Issue、Discussion、PR 或截图中披露漏洞细节、真实 Token、`.env`、服务器域名/IP 或密码。**
- 请使用 GitHub 仓库的私密漏洞报告功能：打开仓库 **Security → Report a vulnerability**（Advisories），按提示填写影响版本、复现步骤与修复建议。仓库地址：`https://github.com/kleinklein0824/token-pulse`。
- 如果只是使用或部署问题，请去掉所有敏感信息后再提 Issue。
- 若怀疑自己的 Token 或管理密钥泄露：立即在服务器更换 `TOKEN_PULSE_ADMIN_KEY`（编辑 `.env` 后 `docker compose up -d`），用 `create-token.sh` 重新签发 device / read Token，并吊销旧 Token；若 `.env` 或服务器登录凭据泄露，同时轮换服务器 SSH 密钥与密码。

## 仓库与发布物的安全边界

- 仓库只包含 `.env.example` 等占位模板，**不包含**真实 `TOKEN_PULSE_ADMIN_KEY`、device / read Token、支付或云服务器凭据。
- `.gitignore` 已忽略 `.env`、`.env.*`（保留 `.env.example`）、`*.sqlite*`、`backups/`、`local-secrets/`、`scripts/local-debug/`、日志、IDE 本地设置与个人笔记草稿。
- 维护者与贡献者在提交前应运行：

  ```bash
  pnpm scan:secrets            # 扫描已跟踪文件 + Git 历史中的疑似密钥、私钥与个人路径
  pnpm scan:secrets -- --no-history   # 只扫描当前受控文件（更快）
  ```

  扫描脚本为 [`scripts/check_secrets.mjs`](scripts/check_secrets.mjs)，无第三方依赖，内置真实 Token / API Key / 私钥 / URL 凭据 / 个人用户目录等规则；可把 [`docs/ci/secret-scan.yml`](docs/ci/secret-scan.yml) 复制为 `.github/workflows/secret-scan.yml`，让 push 与 PR 在 CI 中运行同样的扫描。
- **私有拒绝词表（可选）**：在本机 `local-secrets/denylist.txt` 写入你自己的真实域名、主机名、用户名等私人字符串（每行一个，`#` 开头为注释）。该文件已被忽略、不会入库；`pnpm scan:secrets` 会自动读取它，在已跟踪文件与 Git 历史中检查是否误入这些字符串（输出只显示命中位置，不回显内容）。
- 历史扫描覆盖 `git rev-list --all --objects` 可达的全部文本 blob；如果历史上曾提交过真实密钥，仅删除当前文件不够，必须**轮换密钥**并视需要清理 Git 历史（如 `git filter-repo`）。
- 自动化测试中的 `sk-ant-...`、`tp_dev_canary_token_...`、`canary-user` 路径等均为**假数据**，用于断言 Collector 不会把敏感内容写入状态库或上报队列。
- iOS 无签名 IPA 工作流会扫描 `Runner.app`，确保安装包不内置 `tp_rd_` / `tp_dev_` Token 或云端预设。

## 自托管部署安全清单

- 云服务器安全组 / 防火墙**只放行 80、443**（SSH 端口仅对可信 IP 放行）；**不要公网暴露 8787**。容器默认只绑定 `127.0.0.1`。
- `.env` 权限保持 `600`；`TOKEN_PULSE_ADMIN_KEY` 使用至少 32 字节随机值（`deploy.sh` 自动生成 64 位十六进制），不写进命令行参数、镜像、日志或仓库。
- 生产环境全程 HTTPS（iOS ATS 会拦截明文 HTTP）；SSE 的 read Token 通过查询串传递，Nginx 的 `location /api/v1/stream/live` 必须保持 `access_log off`，并为 Web 单独签发可吊销的 read Token。
- 每台电脑一个 device Token、每个看板一个 read Token；Token 明文只在签发时显示一次，服务端只保存 SHA-256 哈希。
- 定期备份 `token-pulse-data` 卷与 `.env`（离线加密保存），升级前先看 Release Notes，按 `upgrade.sh` 流程备份并重建。
- 详细部署步骤与隐私注意事项见 [`deploy/DEPLOY_CLOUD.md`](deploy/DEPLOY_CLOUD.md) 与 [`deploy/baota/DEPLOY_BAOTA.md`](deploy/baota/DEPLOY_BAOTA.md)。

## 安全模型说明

- Collector 只读扫描本机各 AI 编程 Harness 的日志 / SQLite / Hook，**不读取系统钥匙串，不采集 API Key / OAuth Token / Cookie / Prompt / 回复 / 代码片段 / 项目绝对路径**；会话、项目、设备标识均在本机加盐哈希后入库与上报。
- Collector 只访问用户自己配置的云端 `server_url`，不向任何 AI 厂商发起 HTTP 请求。
- 服务端仅保存 Token 的 SHA-256 哈希；Admin Key 只存在于环境变量。
