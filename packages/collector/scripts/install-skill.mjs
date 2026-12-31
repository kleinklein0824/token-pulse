#!/usr/bin/env node
// Install the TokenPulse SKILL.md into a Harness skills directory.
//
// Usage:
//   node scripts/install-skill.mjs --dir <skills-dir> [--name token-pulse]
//   node scripts/install-skill.mjs --harness <claude-code|codex|deepseek-harness|opencode|kimi-code|generic>
//   node scripts/install-skill.mjs --all-existing
// Options: --force (overwrite a modified copy), --dry-run, --list-harnesses, --help
//
// The script never contains absolute paths, tokens or secrets; target directories are derived
// from the current user's home directory at runtime.
import { copyFileSync, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const sourcePath = path.resolve(scriptDir, '..', 'skill', 'SKILL.md');
const DEFAULT_NAME = 'token-pulse';

/** Skills directory per Harness, relative to the user's home directory. */
const HARNESS_SKILL_DIRS = {
  'claude-code': ['.claude', 'skills'],
  codex: ['.codex', 'skills'],
  'deepseek-harness': ['.dsh', 'skills'],
  dsh: ['.dsh', 'skills'],
  opencode: ['.config', 'opencode', 'skills'],
  'kimi-code': ['.kimi', 'skills'],
  generic: ['.agents', 'skills'],
};

function usage() {
  return [
    'Usage: install-skill.mjs --dir <skills-dir> [--name <skill-dir>] [--force] [--dry-run]',
    '       install-skill.mjs --harness <id> [--name <skill-dir>] [--force] [--dry-run]',
    '       install-skill.mjs --all-existing [--force] [--dry-run]',
    '',
    'Copies skill/SKILL.md to <skills-dir>/<name>/SKILL.md (default name: token-pulse).',
    '',
    'Harness ids and their skills directories (relative to the user home):',
    ...Object.entries(HARNESS_SKILL_DIRS).map(([id, parts]) => `  ${id.padEnd(18)} ${parts.join('/')}`),
    '',
    '--all-existing installs only to Harness skills directories whose parent Harness directory',
    '(for example ~/.claude) already exists.',
    '',
    'Options:',
    '  --dir <dir>        Explicit skills directory (SKILL.md goes to <dir>/<name>/SKILL.md).',
    '  --harness <id>     Install into the known skills directory of one Harness.',
    '  --all-existing     Install into every Harness whose parent directory exists.',
    '  --name <dir>       Skill directory name (default: token-pulse).',
    '  --force            Overwrite an existing SKILL.md that differs from the bundled copy.',
    '  --dry-run          Print what would be written without writing anything.',
    '  --list-harnesses   Print the known Harness ids and exit.',
    '  -h, --help         Show this help.',
  ].join('\n');
}

function fail(message, code = 2) {
  process.stderr.write(`install-skill: ${message}\n`);
  process.exit(code);
}

function parseArgs(argv) {
  const opts = { dir: undefined, harness: undefined, allExisting: false, name: DEFAULT_NAME, force: false, dryRun: false, listHarnesses: false, help: false };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') opts.help = true;
    else if (arg === '--force') opts.force = true;
    else if (arg === '--dry-run') opts.dryRun = true;
    else if (arg === '--all-existing') opts.allExisting = true;
    else if (arg === '--list-harnesses') opts.listHarnesses = true;
    else if (arg === '--dir' || arg === '--harness' || arg === '--name') {
      const value = argv[i + 1];
      if (!value || value.startsWith('--')) fail(`${arg} requires a value`);
      i += 1;
      if (arg === '--dir') opts.dir = value;
      else if (arg === '--harness') opts.harness = value;
      else opts.name = value;
    } else if (arg.startsWith('--dir=')) opts.dir = arg.slice('--dir='.length);
    else if (arg.startsWith('--harness=')) opts.harness = arg.slice('--harness='.length);
    else if (arg.startsWith('--name=')) opts.name = arg.slice('--name='.length);
    else fail(`unknown argument '${arg}' (try --help)`);
  }
  if (!opts.name || opts.name.includes('/') || opts.name.includes('\\') || opts.name === '.' || opts.name === '..') {
    fail('--name must be a single directory name');
  }
  return opts;
}

function resolveTargets(opts, home) {
  if (opts.dir) return [path.resolve(opts.dir)];
  if (opts.harness) {
    const parts = HARNESS_SKILL_DIRS[opts.harness];
    if (!parts) fail(`unknown harness '${opts.harness}' (known: ${Object.keys(HARNESS_SKILL_DIRS).join(', ')})`);
    return [path.join(home, ...parts)];
  }
  if (opts.allExisting) {
    const seen = new Set();
    const targets = [];
    for (const parts of Object.values(HARNESS_SKILL_DIRS)) {
      const parent = path.join(home, parts[0]);
      const target = path.join(home, ...parts);
      if (seen.has(target)) continue;
      seen.add(target);
      if (existsSync(parent) && statSync(parent).isDirectory()) targets.push(target);
    }
    return targets;
  }
  fail('specify --dir <skills-dir>, --harness <id> or --all-existing (try --help)');
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (opts.listHarnesses) {
    for (const [id, parts] of Object.entries(HARNESS_SKILL_DIRS)) process.stdout.write(`${id}\t${parts.join('/')}\n`);
    return;
  }
  if (!existsSync(sourcePath)) fail(`bundled skill not found at ${sourcePath}`, 1);
  const source = readFileSync(sourcePath, 'utf8');
  const home = os.homedir();
  const targets = resolveTargets(opts, home);
  if (targets.length === 0) {
    process.stdout.write('no existing harness skills directory found; nothing installed\n');
    return;
  }
  const results = [];
  for (const skillsRoot of targets) {
    const skillDir = path.join(skillsRoot, opts.name);
    const destPath = path.join(skillDir, 'SKILL.md');
    const existed = existsSync(destPath);
    const same = existed && readFileSync(destPath, 'utf8') === source;
    if (existed && !same && !opts.force) {
      fail(`${destPath} already exists with different content; re-run with --force to overwrite`, 1);
    }
    if (!opts.dryRun) {
      mkdirSync(skillDir, { recursive: true });
      if (same) {
        // Already up to date; rewrite to keep the operation idempotent.
        writeFileSync(destPath, source, 'utf8');
      } else {
        copyFileSync(sourcePath, destPath);
      }
    }
    const action = opts.dryRun ? 'would-install' : same ? 'unchanged' : existed ? 'updated' : 'installed';
    results.push({ path: destPath, action });
  }
  for (const result of results) process.stdout.write(`${result.action}\t${result.path}\n`);
}

main();
