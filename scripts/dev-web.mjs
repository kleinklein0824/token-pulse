#!/usr/bin/env node
// 一键开发启动：先确保本机启动助手在线，再运行 Flutter Web（固定 5273 端口）。
import { spawn, spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ensure = spawnSync(process.execPath, [path.join(repoRoot, 'scripts', 'local-launcher.mjs'), '--ensure'], {
  cwd: repoRoot,
  stdio: 'inherit',
});
if (ensure.status !== 0) {
  process.exit(ensure.status ?? 1);
}
const flutter = process.platform === 'win32' ? 'flutter.bat' : 'flutter';
const child = spawn(flutter, ['run', '-d', 'chrome', '--web-port', '5273', ...process.argv.slice(2)], {
  cwd: path.join(repoRoot, 'apps', 'ios_flutter'),
  stdio: 'inherit',
  shell: process.platform === 'win32',
  env: process.env,
});
child.on('exit', (code, signal) => {
  process.exit(code ?? (signal ? 1 : 0));
});
