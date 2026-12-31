import { parentPort, workerData } from 'node:worker_threads';
import { Engine } from './engine.js';
import type { CollectorConfig, ResolvedPaths } from './config.js';
import { LocalCloudSync, cloudSyncFailure } from './local-sync.js';
import type { CloudSyncConfig } from './local-sync.js';

export interface LocalWorkerData {
  paths: ResolvedPaths;
  config: CollectorConfig;
  env?: Record<string, string>;
  platform?: NodeJS.Platform;
  homeDir?: string;
  intervalSeconds: number;
  cloudSync?: {
    config: CloudSyncConfig;
    localServerUrl: string;
    localDbPath: string;
    adminKey: string;
    batchSize: number;
  } | null;
}

const port = parentPort;
if (!port) throw new Error('token-pulse local worker requires a parent port');

const data = workerData as LocalWorkerData;
const engine = new Engine({
  paths: data.paths,
  config: data.config,
  env: data.env as NodeJS.ProcessEnv | undefined,
  platform: data.platform,
  homeDir: data.homeDir,
});
const cloudSync = data.cloudSync
  ? new LocalCloudSync({
      ...data.cloudSync.config,
      localDbPath: data.cloudSync.localDbPath,
      localServerUrl: data.cloudSync.localServerUrl,
      adminKey: data.cloudSync.adminKey,
      localDeviceId: data.config.device_id,
      localDeviceName: data.config.device_name,
      batchSize: data.cloudSync.batchSize,
    })
  : null;

let stopped = false;
let running = false;
let timer: NodeJS.Timeout | null = null;

const post = (message: unknown): void => {
  try {
    port.postMessage(message);
  } catch {
    /* parent is gone */
  }
};

const closeEngine = (): void => {
  try {
    engine.close();
  } catch {
    /* ignore */
  }
  try {
    cloudSync?.close();
  } catch {
    /* ignore */
  }
  try {
    port.close();
  } catch {
    /* ignore */
  }
};

function schedule(delayMs: number): void {
  if (stopped) return;
  if (timer) clearTimeout(timer);
  timer = setTimeout(() => {
    timer = null;
    void runRound();
  }, Math.max(0, delayMs));
}

async function runRound(): Promise<void> {
  if (running || stopped) return;
  running = true;
  try {
    const round = await engine.runRound({ catalogTimeoutMs: 5000 });
    if (cloudSync) {
      try {
        round.cloud_sync = await cloudSync.runRound();
      } catch (error) {
        round.cloud_sync = cloudSyncFailure(error);
      }
    }
    post({ type: 'round', round });
  } catch (error) {
    post({ type: 'error', message: error instanceof Error ? error.message : String(error) });
  } finally {
    running = false;
    if (stopped) closeEngine();
    else schedule(Math.max(1, data.intervalSeconds) * 1000);
  }
}

port.on('message', (message: { type?: string } | null | undefined) => {
  if (!message || typeof message !== 'object') return;
  if (message.type === 'runNow') {
    if (running || stopped) return;
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
    void runRound();
  } else if (message.type === 'shutdown') {
    stopped = true;
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
    if (!running) closeEngine();
  }
});

schedule(30);
