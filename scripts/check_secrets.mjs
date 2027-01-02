#!/usr/bin/env node
// TokenPulse secret scanner (zero dependencies).
//
// Usage:
//   node scripts/check_secrets.mjs                 # scan tracked files + all git history blobs
//   node scripts/check_secrets.mjs --no-history    # only scan files tracked in the working tree
//   pnpm scan:secrets                              # same via package.json script
//
// What it checks:
//   1. Forbidden tracked paths (.env, local-secrets/, scripts/local-debug/, private notes, databases, keys, ...).
//   2. High-signal secret patterns in every text file tracked by git and every text blob reachable
//      from any ref (private key blocks, TokenPulse tokens, sk-* API keys, GitHub/AWS/Google/Slack/Stripe
//      tokens, credentials embedded in database/redis URLs, personal Windows user directories).
//   3. Optional private denylist: local-secrets/denylist.txt (one literal string per line, # comments).
//      The file is gitignored; matches report only the location and entry number, never the value.
//
// It never prints matched values. Exit code 0 = clean, 1 = findings, 2 = scanner error.

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const argv = new Set(process.argv.slice(2));
const NO_HISTORY = argv.has('--no-history');
const MAX_TEXT_BYTES = 5 * 1024 * 1024;

function git(args, options = {}) {
  return execFileSync('git', args, { maxBuffer: 1024 * 1024 * 512, ...options });
}

const root = git(['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
process.chdir(root);

// ---------- optional private denylist ----------
const DENYLIST_PATH = path.join(root, 'local-secrets', 'denylist.txt');
const denylist = fs.existsSync(DENYLIST_PATH)
  ? fs.readFileSync(DENYLIST_PATH, 'utf8').split(/\r?\n/).map((s) => s.trim()).filter((s) => s && !s.startsWith('#'))
  : [];

// ---------- content rules ----------
const TEST_USER_RE = /^(?:canary-user|public|default|administrator|user|yourname|your-name|你的用户名|用户名)$/i;
const RULES = [
  { id: 'private-key-block', desc: '私钥块', re: /-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----/g },
  {
    id: 'tokenpulse-token',
    desc: 'TokenPulse device/read Token',
    re: /\btp_(?:rd|dev)_[A-Za-z0-9_-]{16,}\b/g,
    // Documentation placeholders and canary fixtures in tests are not real credentials.
    allow: (m) => !/canary|xxxxxxxx|secret_abcdef|other_token/i.test(m[0]),
  },
  {
    id: 'sk-api-key',
    desc: 'sk- API Key',
    re: /\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{24,}\b/g,
    allow: (m) => !/canary/i.test(m[0]) && !m[0].startsWith('sk-test-'),
  },
  { id: 'github-token', desc: 'GitHub Token', re: /\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})\b/g },
  { id: 'aws-access-key', desc: 'AWS Access Key', re: /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/g },
  { id: 'google-api-key', desc: 'Google API Key', re: /\bAIza[0-9A-Za-z_-]{35}\b/g },
  { id: 'slack-token', desc: 'Slack Token', re: /\bxox[abprs]-[A-Za-z0-9-]{10,}\b/g },
  { id: 'stripe-live-key', desc: 'Stripe Live Key', re: /\bsk_live_[0-9A-Za-z]{16,}\b/g },
  { id: 'url-credentials', desc: 'URL 中的账号密码', re: /\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis|amqp):\/\/[^/\s:@]+:[^/\s:@]+@/gi },
  {
    id: 'windows-user-path',
    desc: 'Windows 个人用户目录',
    re: /[A-Za-z]:\\+Users\\+([A-Za-z0-9._\u4e00-\u9fff-]+)/g,
    allow: (m) => !TEST_USER_RE.test(m[1] ?? ''),
  },
];

// ---------- forbidden path rules ----------
function pathProblems(relPath) {
  const norm = relPath.replace(/\\/g, '/');
  const base = norm.split('/').pop() ?? '';
  const problems = [];
  if (base === '.env' || (base.startsWith('.env.') && base !== '.env.example')) problems.push('环境文件不应入库');
  if (/(^|\/)(local-secrets|scripts\/local-debug|backups|node_modules|__pycache__|\.token-pulse)(\/|$)/.test(norm)) problems.push('忽略目录不应入库');
  if (/\.(sqlite3?|db|log|jks|keystore|p12|pfx|pem|key|pyc)$/i.test(base) || /\.sqlite-(shm|wal)$/i.test(base)) problems.push('本地数据或凭据文件不应入库');
  if (base.startsWith('.dsh-')) problems.push('本地状态文件不应入库');
  if (['idea.md', 'not finish poccess.md', '优化提示词方案.md'].includes(base)) problems.push('个人笔记草稿不应入库');
  if (/^AI models技术框架learning app\//.test(norm)) problems.push('无关个人草稿不应入库');
  return problems;
}

// ---------- scanning ----------
const findings = [];
const stats = { tracked: 0, historyBlobs: 0, skippedBinary: 0, skippedLarge: 0 };

function report(scope, file, line, ruleId, message) {
  findings.push({ scope, file, line, ruleId, message });
}

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index; i += 1) if (text.charCodeAt(i) === 10) line += 1;
  return line;
}

function isProbablyBinary(buf) {
  const n = Math.min(buf.length, 8192);
  for (let i = 0; i < n; i += 1) if (buf[i] === 0) return true;
  return false;
}

function scanContent(text, emit) {
  const seen = new Set();
  const once = (line, ruleId, message) => {
    const key = `${line}|${ruleId}`;
    if (seen.has(key)) return;
    seen.add(key);
    emit(line, ruleId, message);
  };
  for (const rule of RULES) {
    rule.re.lastIndex = 0;
    let m;
    while ((m = rule.re.exec(text)) !== null) {
      if (rule.allow && !rule.allow(m)) continue;
      once(lineNumberAt(text, m.index), rule.id, rule.desc);
    }
  }
  if (denylist.length > 0) {
    const lower = text.toLowerCase();
    for (let i = 0; i < denylist.length; i += 1) {
      const needle = denylist[i].toLowerCase();
      let at = lower.indexOf(needle);
      while (at !== -1) {
        once(lineNumberAt(text, at), 'private-denylist', `命中私有拒绝词表条目 #${i + 1}`);
        at = lower.indexOf(needle, at + Math.max(needle.length, 1));
      }
    }
  }
}

// 1) Working tree: every file currently tracked by git.
const trackedRaw = git(['ls-files', '-z', '--', ':!local-secrets', ':!scripts/local-debug']).toString('utf8');
const tracked = trackedRaw.split('\0').filter(Boolean);
for (const rel of tracked) {
  for (const problem of pathProblems(rel)) report('工作树', rel, 0, 'forbidden-path', problem);
  let buf;
  try {
    buf = fs.readFileSync(rel);
  } catch {
    continue; // deleted in the working tree, still scanned from history if present
  }
  if (buf.length > MAX_TEXT_BYTES) { stats.skippedLarge += 1; continue; }
  if (isProbablyBinary(buf)) { stats.skippedBinary += 1; continue; }
  stats.tracked += 1;
  scanContent(buf.toString('utf8'), (line, ruleId, message) => report('工作树', rel, line, ruleId, message));
}

// 2) History: every text blob reachable from any ref (including HEAD).
const BINARY_EXT = /\.(?:png|jpe?g|gif|webp|ico|icns|bmp|tiff?|pdf|zip|gz|tgz|bz2|xz|7z|rar|jar|apk|aab|ipa|exe|dll|so|dylib|bin|dat|woff2?|ttf|otf|eot|mp[34]|mov|avi|wav|flac|ogg|sqlite3?|db|class|o|a|dSYM)$/i;

function scanHistory() {
  const objects = git(['rev-list', '--all', '--objects'], { encoding: 'utf8' });
  const pathByOid = new Map();
  for (const line of objects.split('\n')) {
    const m = /^([0-9a-f]{40,64})(?: (.+))?$/.exec(line);
    if (!m) continue;
    const [, oid, p] = m;
    if (p && !pathByOid.has(oid)) pathByOid.set(oid, p);
  }
  const oids = [...pathByOid.keys()];
  if (oids.length === 0) return;

  const checked = git(['cat-file', '--batch-check=%(objectname) %(objecttype) %(objectsize)'], {
    input: `${oids.join('\n')}\n`,
    encoding: 'utf8',
  });
  const candidates = [];
  for (const line of checked.split('\n')) {
    const [oid, type, sizeStr] = line.trim().split(' ');
    if (type !== 'blob') continue;
    const rel = pathByOid.get(oid);
    if (!rel) continue;
    for (const problem of pathProblems(rel)) report(`历史 ${oid.slice(0, 10)}`, rel, 0, 'forbidden-path', problem);
    const size = Number(sizeStr);
    if (!Number.isFinite(size) || size > MAX_TEXT_BYTES) { stats.skippedLarge += 1; continue; }
    if (BINARY_EXT.test(rel)) { stats.skippedBinary += 1; continue; }
    candidates.push({ oid, rel });
  }
  if (candidates.length === 0) return;

  // Fetch blobs in chunks so the git output buffer stays bounded.
  const CHUNK = 150;
  for (let start = 0; start < candidates.length; start += CHUNK) {
    const chunk = candidates.slice(start, start + CHUNK);
    const buf = git(['cat-file', '--batch'], {
      input: `${chunk.map((c) => c.oid).join('\n')}\n`,
    });
    let off = 0;
    for (const blob of chunk) {
      const nl = buf.indexOf(10, off);
      if (nl === -1) throw new Error('git cat-file --batch 输出格式异常');
      const header = buf.subarray(off, nl).toString('utf8').split(' ');
      off = nl + 1;
      if (header[1] === 'missing') throw new Error(`git 对象缺失：${blob.oid}`);
      const size = Number(header[2]);
      const content = buf.subarray(off, off + size);
      off += size + 1; // trailing LF
      if (isProbablyBinary(content)) { stats.skippedBinary += 1; continue; }
      stats.historyBlobs += 1;
      const scope = `历史 ${blob.oid.slice(0, 10)}`;
      scanContent(content.toString('utf8'), (line, ruleId, message) => report(scope, blob.rel, line, ruleId, message));
    }
  }
}

try {
  if (!NO_HISTORY) scanHistory();
} catch (error) {
  console.error(`[secret-scan] 历史扫描失败：${error instanceof Error ? error.message : String(error)}`);
  process.exit(2);
}

// ---------- output ----------
console.log('[secret-scan] TokenPulse 仓库密钥与隐私自检');
console.log(`  已扫描工作树受控文本文件：${stats.tracked} 个`);
console.log(`  已扫描历史文本 blob：${NO_HISTORY ? '已跳过（--no-history）' : stats.historyBlobs + ' 个'}`);
console.log(`  跳过二进制 ${stats.skippedBinary} 个、超过 5 MB 的文件 ${stats.skippedLarge} 个`);
console.log(`  私有拒绝词表：${denylist.length > 0 ? `已加载 ${denylist.length} 条（local-secrets/denylist.txt）` : '未配置（可选）'}`);

if (findings.length === 0) {
  console.log('  ✅ 未发现疑似密钥、私钥、个人路径或禁止入库的文件。');
  process.exit(0);
}

// De-duplicate identical location + rule reports.
const unique = new Map();
for (const f of findings) {
  const key = `${f.scope}|${f.file}|${f.line}|${f.ruleId}`;
  if (!unique.has(key)) unique.set(key, f);
}
const list = [...unique.values()];
const MAX_PRINT = 80;
console.log(`  ❌ 发现 ${list.length} 处疑似问题（不显示具体内容）：`);
for (const f of list.slice(0, MAX_PRINT)) {
  const where = f.line > 0 ? `${f.file}:${f.line}` : f.file;
  console.log(`    - [${f.scope}] ${where} — ${f.ruleId}: ${f.message}`);
}
if (list.length > MAX_PRINT) console.log(`    … 其余 ${list.length - MAX_PRINT} 处已省略`);
console.log('  请移除敏感内容；如果真实密钥曾经提交，请立即轮换并评估清理 Git 历史。');
process.exit(1);
