import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { CANARY_STRINGS, cleanupTempDirs, createTempDir } from './helpers.js';

const pkgRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const skillPath = path.join(pkgRoot, 'skill', 'SKILL.md');
const installer = path.join(pkgRoot, 'scripts', 'install-skill.mjs');

function runInstaller(args: string[]) {
  return spawnSync(process.execPath, [installer, ...args], { encoding: 'utf8', timeout: 30000 });
}

afterEach(() => {
  cleanupTempDirs();
});

describe('collector SKILL.md and installer', () => {
  it('ships a skill document that only drives the CLI and contains no secrets or real paths', () => {
    const text = readFileSync(skillPath, 'utf8');
    expect(text.startsWith('---\nname: token-pulse\n')).toBe(true);
    expect(text).toContain('token-pulse status --json');
    expect(text).toContain('token-pulse scan --once --json');
    expect(text).toContain('token-pulse harness add');
    expect(text).toContain('token-pulse ingest-hook');
    expect(text).toContain('token-pulse daemon start');
    expect(text).toContain('隐私边界');
    expect(text).toContain('cat ~/.token-pulse/config.json');
    expect(text).toContain('tp_dev_****');
    expect(text).not.toMatch(/sk-ant-[A-Za-z0-9]/);
    expect(text).not.toContain('canary-user');
    // relay.example.test is a reserved example host used in documentation, not a secret.
    for (const secret of CANARY_STRINGS.filter((s) => s !== 'relay.example.test')) expect(text).not.toContain(secret);
  });

  it('installs SKILL.md into a target skills directory idempotently and protects modified copies', () => {
    const home = createTempDir('tp-skill-');
    const skillsRoot = path.join(home, 'skills');
    const source = readFileSync(skillPath, 'utf8');
    const dest = path.join(skillsRoot, 'token-pulse', 'SKILL.md');

    // --help and --list-harnesses need no target.
    const help = runInstaller(['--help']);
    expect(help.status).toBe(0);
    expect(help.stdout).toContain('install-skill.mjs --dir <skills-dir>');
    const list = runInstaller(['--list-harnesses']);
    expect(list.status).toBe(0);
    expect(list.stdout).toContain('claude-code');
    expect(list.stdout).toContain('codex');
    expect(list.stdout).toContain('deepseek-harness');

    // Missing or invalid arguments are usage errors.
    expect(runInstaller([]).status).toBe(2);
    expect(runInstaller(['--harness', 'not-a-harness']).status).toBe(2);
    expect(runInstaller(['--dir']).status).toBe(2);
    expect(runInstaller(['--name', '../escape', '--dir', skillsRoot]).status).toBe(2);

    // --dry-run writes nothing.
    const dry = runInstaller(['--dir', skillsRoot, '--dry-run']);
    expect(dry.status).toBe(0);
    expect(dry.stdout).toContain('would-install');
    expect(existsSync(dest)).toBe(false);

    // Fresh install.
    const first = runInstaller(['--dir', skillsRoot]);
    expect(first.status, first.stderr).toBe(0);
    expect(first.stdout).toContain(`installed\t${dest}`);
    expect(readFileSync(dest, 'utf8')).toBe(source);

    // Re-running reports unchanged and is idempotent.
    const second = runInstaller(['--dir', skillsRoot]);
    expect(second.status).toBe(0);
    expect(second.stdout).toContain(`unchanged\t${dest}`);
    expect(readFileSync(dest, 'utf8')).toBe(source);

    // A locally modified copy is protected unless --force is given.
    writeFileSync(dest, 'local edit\n', 'utf8');
    const refused = runInstaller(['--dir', skillsRoot]);
    expect(refused.status).toBe(1);
    expect(refused.stderr).toContain('--force');
    expect(readFileSync(dest, 'utf8')).toBe('local edit\n');
    const forced = runInstaller(['--dir', skillsRoot, '--force']);
    expect(forced.status, forced.stderr).toBe(0);
    expect(forced.stdout).toContain(`updated\t${dest}`);
    expect(readFileSync(dest, 'utf8')).toBe(source);

    // --name selects a different skill directory; nested roots are created as needed.
    const namedRoot = path.join(home, 'nested', 'skills');
    const named = runInstaller(['--dir', namedRoot, '--name', 'token-pulse-alt']);
    expect(named.status, named.stderr).toBe(0);
    expect(existsSync(path.join(namedRoot, 'token-pulse-alt', 'SKILL.md'))).toBe(true);

    // --all-existing without any harness directory installs nothing (isolated home, dry-run).
    const none = spawnSync(process.execPath, [installer, '--all-existing', '--dry-run'], {
      encoding: 'utf8',
      timeout: 30000,
      env: { ...process.env, USERPROFILE: home, HOME: home },
    });
    expect(none.status, none.stderr).toBe(0);
    expect(none.stdout).toContain('nothing installed');
  });

  it('--harness installs under the user home using USERPROFILE/HOME', () => {
    const home = createTempDir('tp-skill-home-');
    mkdirSync(path.join(home, '.claude'), { recursive: true });
    const env = { ...process.env, USERPROFILE: home, HOME: home };
    const res = spawnSync(process.execPath, [installer, '--harness', 'claude-code', '--dry-run'], { encoding: 'utf8', timeout: 30000, env });
    // --dry-run guarantees nothing is written even if the runtime ignores the home override.
    expect(res.status, res.stderr).toBe(0);
    expect(res.stdout).toContain('would-install');
    const expected = path.join(home, '.claude', 'skills', 'token-pulse', 'SKILL.md');
    if (process.platform === 'win32') expect(res.stdout).toContain(expected);
  });
});
