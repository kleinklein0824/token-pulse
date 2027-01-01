import { spawn } from 'node:child_process';
import { appendFileSync, existsSync, mkdirSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { sha256Hex } from '@token-pulse/shared';
import { loadConfig } from './config.js';
import type { CollectorConfig, ResolvedPaths } from './config.js';
import { Engine } from './engine.js';
import { VERSION } from './version.js';

export interface DaemonStatusInfo {
  pid: number | null;
  running: boolean;
  stale_pid?: boolean;
}

export function readPidFile(paths: ResolvedPaths): number | null {
  try {
    if (!existsSync(paths.pidPath)) return null;
    const raw = readFileSync(paths.pidPath, 'utf8').trim();
    const pid = Number(raw);
    return Number.isInteger(pid) && pid > 0 ? pid : null;
  } catch {
    return null;
  }
}

export function isProcessAlive(pid: number): boolean {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    return code === 'EPERM';
  }
}

export function daemonStatus(paths: ResolvedPaths): DaemonStatusInfo {
  const pid = readPidFile(paths);
  if (pid === null) return { pid: null, running: false };
  const alive = isProcessAlive(pid);
  if (!alive) return { pid, running: false, stale_pid: true };
  return { pid, running: true };
}

/** True when a live local hybrid session is mirroring the same cloud target. */
function localHybridBlocks(paths: ResolvedPaths, config: CollectorConfig): boolean {
  try {
    const lockPath = path.join(paths.dataDir, 'local', 'hybrid.lock');
    if (!existsSync(lockPath)) return false;
    const lock = JSON.parse(readFileSync(lockPath, 'utf8')) as { pid?: unknown; server_url?: unknown; token_hash?: unknown };
    const pid = typeof lock.pid === 'number' ? lock.pid : 0;
    if (!isProcessAlive(pid)) return false;
    return lock.server_url === config.server_url && lock.token_hash === sha256Hex(config.device_token);
  } catch {
    return false;
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Delete a file, retrying transient lock errors (EBUSY / EPERM / EACCES).
 * On Windows a just-terminated daemon or an antivirus scan can keep the SQLite
 * file handle briefly alive after the process is gone; retrying avoids a hard
 * failure in the middle of `rescan`.
 */
export async function unlinkFileWithRetry(
  filePath: string,
  unlink: (target: string) => void = unlinkSync,
  delay: (ms: number) => Promise<void> = sleep,
  options: { attempts?: number; delayMs?: number } = {},
): Promise<void> {
  const attempts = Math.max(1, options.attempts ?? 50);
  const delayMs = Math.max(0, options.delayMs ?? 100);
  for (let attempt = 1; ; attempt += 1) {
    try {
      unlink(filePath);
      return;
    } catch (error) {
      const code = (error as NodeJS.ErrnoException).code;
      const retryable = code === 'EBUSY' || code === 'EPERM' || code === 'EACCES';
      if (!retryable || attempt >= attempts) throw error;
      await delay(delayMs);
    }
  }
}

function writePid(paths: ResolvedPaths, pid: number): void {
  mkdirSync(paths.dataDir, { recursive: true, mode: 0o700 });
  writeFileSync(paths.pidPath, `${pid}\n`, { encoding: 'utf8', mode: 0o600 });
}

function removePidIfOwned(paths: ResolvedPaths, pid: number): void {
  try {
    if (readPidFile(paths) === pid) unlinkSync(paths.pidPath);
  } catch {
    /* ignore */
  }
}

export interface StartDaemonOptions {
  paths: ResolvedPaths;
  /** Absolute path of the compiled CLI entry (dist/cli.js). */
  cliPath: string;
  foreground?: boolean;
  env?: NodeJS.ProcessEnv;
}

/**
 * Start the daemon. Detached mode spawns `node <cli> --config <config.json> daemon run` with
 * stdio ignored (logs go to daemon.log) and waits for the child to publish its pidfile.
 */
export async function startDaemon(opts: StartDaemonOptions): Promise<{ started: boolean; pid?: number; already_running?: boolean; running_pid?: number; error?: string }> {
  const { paths } = opts;
  try {
    if (localHybridBlocks(paths, loadConfig(paths, opts.env ?? process.env))) {
      return { started: false, error: 'local_hybrid_sync' };
    }
  } catch {
    /* fall through: the daemon will report configuration errors itself */
  }
  const current = daemonStatus(paths);
  if (current.running && current.pid !== null) {
    return { started: false, already_running: true, running_pid: current.pid };
  }
  if (current.stale_pid) removePidIfOwned(paths, current.pid ?? 0);
  if (opts.foreground) {
    const config = loadConfig(paths, opts.env ?? process.env);
    await runDaemonLoop({ paths, config, env: opts.env ?? process.env });
    return { started: true, pid: process.pid };
  }
  const child = spawn(process.execPath, [opts.cliPath, '--config', paths.configPath, 'daemon', 'run'], {
    detached: true,
    stdio: 'ignore',
    windowsHide: true,
    env: opts.env ?? process.env,
  });
  child.unref();
  const childPid = child.pid;
  if (!childPid) return { started: false, error: 'spawn_failed' };
  // Wait briefly for the child to publish its pidfile (it also writes the same pid).
  const deadline = Date.now() + 3000;
  while (Date.now() < deadline) {
    const pid = readPidFile(paths);
    if (pid !== null && isProcessAlive(pid)) return { started: true, pid };
    await sleep(50);
  }
  if (isProcessAlive(childPid)) {
    writePid(paths, childPid);
    return { started: true, pid: childPid };
  }
  return { started: false, error: 'daemon_exited' };
}

export async function stopDaemon(paths: ResolvedPaths): Promise<{ stopped: boolean; pid?: number; reason?: string }> {
  const pid = readPidFile(paths);
  if (pid === null) return { stopped: false, reason: 'not_running' };
  if (!isProcessAlive(pid)) {
    removePidIfOwned(paths, pid);
    return { stopped: false, pid, reason: 'stale_pid_removed' };
  }
  try {
    process.kill(pid, 'SIGTERM');
  } catch {
    return { stopped: false, pid, reason: 'signal_failed' };
  }
  const deadline = Date.now() + 3000;
  while (Date.now() < deadline) {
    if (!isProcessAlive(pid)) {
      removePidIfOwned(paths, pid);
      return { stopped: true, pid };
    }
    await sleep(100);
  }
  try {
    process.kill(pid, 'SIGKILL');
  } catch {
    /* ignore */
  }
  await sleep(150);
  const alive = isProcessAlive(pid);
  if (!alive) {
    removePidIfOwned(paths, pid);
    return { stopped: true, pid };
  }
  return { stopped: false, pid, reason: 'still_running' };
}

export interface RunDaemonOptions {
  paths: ResolvedPaths;
  config: CollectorConfig;
  env?: NodeJS.ProcessEnv;
  /** Max rounds for tests; omitted = run until SIGINT/SIGTERM. */
  maxRounds?: number;
  /** Test hook: resolve when the loop stops. */
  onRound?: (roundIndex: number, summary: string) => void;
}

/** Foreground daemon loop: sequential rounds (no re-entrancy) with graceful shutdown. */
export async function runDaemonLoop(opts: RunDaemonOptions): Promise<void> {
  const { paths, config } = opts;
  const env = opts.env ?? process.env;
  mkdirSync(paths.dataDir, { recursive: true, mode: 0o700 });
  if (localHybridBlocks(paths, config)) {
    try {
      appendFileSync(paths.logPath, `${new Date().toISOString()} daemon refused: local_hybrid_sync\n`, { encoding: 'utf8', mode: 0o600 });
    } catch {
      /* ignore */
    }
    return;
  }
  writePid(paths, process.pid);
  const log = (line: string): void => {
    try {
      appendFileSync(paths.logPath, `${new Date().toISOString()} ${line}\n`, { encoding: 'utf8', mode: 0o600 });
    } catch {
      /* logging must never crash the daemon */
    }
  };
  log(`daemon started pid=${process.pid} version=${VERSION} interval=${config.interval_seconds}s`);
  let stopping = false;
  let timer: NodeJS.Timeout | null = null;
  let wake: (() => void) | null = null;
  const requestStop = (): void => {
    if (stopping) return;
    stopping = true;
    if (timer) clearTimeout(timer);
    if (wake) wake();
  };
  const onSigint = (): void => requestStop();
  const onSigterm = (): void => requestStop();
  process.on('SIGINT', onSigint);
  process.on('SIGTERM', onSigterm);
  const engine = new Engine({ paths, config, env, log });
  const intervalMs = Math.max(1, config.interval_seconds || 30) * 1000;
  let roundIndex = 0;
  try {
    while (!stopping) {
      roundIndex += 1;
      let summary = '';
      try {
        const round = await engine.runRound();
        const scan = round.scan;
        const sync = round.sync;
        const hb = round.heartbeat;
        summary = `round=${roundIndex} files=${scan.totals.files_scanned} skipped=${scan.totals.files_skipped} records=${scan.totals.records} enqueued=${scan.totals.enqueued} dup=${scan.totals.duplicates} parse_errors=${scan.totals.parse_errors} sync=${sync ? `${sync.inserted}/${sync.deduplicated}/${sync.retried}/${sync.quarantined}${sync.error ? ` err=${sync.error}` : ''}` : 'off'} hb=${hb ? (hb.sent ? 'sent' : hb.error ?? hb.skipped ?? 'skipped') : 'off'}`;
      } catch (error) {
        const code = error instanceof Error ? error.name || 'error' : 'error';
        summary = `round=${roundIndex} error=${code}`;
      }
      log(summary);
      opts.onRound?.(roundIndex, summary);
      if (opts.maxRounds !== undefined && roundIndex >= opts.maxRounds) break;
      if (stopping) break;
      await new Promise<void>((resolve) => {
        wake = resolve;
        timer = setTimeout(() => {
          timer = null;
          wake = null;
          resolve();
        }, intervalMs);
      });
    }
  } finally {
    process.off('SIGINT', onSigint);
    process.off('SIGTERM', onSigterm);
    engine.close();
    removePidIfOwned(paths, process.pid);
    log(`daemon stopped pid=${process.pid}`);
  }
}
