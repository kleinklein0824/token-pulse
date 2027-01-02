import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { buildUsageEvent } from '@token-pulse/shared';
import type { BuildUsageEventInput, CreateTokenResponse, UsageEvent } from '@token-pulse/shared';
import { createServerContext } from '../src/app.js';
import type { ServerContext } from '../src/app.js';
import type { ServerConfig } from '../src/config.js';

export const TEST_ADMIN_KEY = 'unit-test-admin-pass-0001';
export const DEFAULT_NOW = new Date('2026-06-15T10:00:00.000Z');

export interface HarnessOptions {
  now?: Date;
  config?: Partial<ServerConfig>;
  startHeartbeat?: boolean;
  /** Fake fetch used for webhook delivery; records calls when provided by the test. */
  webhookFetch?: typeof fetch;
}

export interface TestHarness {
  ctx: ServerContext;
  dir: string;
  config: ServerConfig;
  adminHeaders: Record<string, string>;
  currentNow(): Date;
  setNow(date: Date): void;
  advanceMs(ms: number): void;
  fetch(path: string, init?: RequestInit): Promise<Response>;
  json<T = unknown>(path: string, init?: RequestInit): Promise<{ status: number; body: T; res: Response }>;
  createDeviceToken(deviceName?: string, label?: string): Promise<{ token: string; tokenId: string; deviceId: string | null }>;
  createReadToken(label?: string): Promise<{ token: string; tokenId: string }>;
  /** Resolves once every in-flight webhook delivery has settled. */
  waitForBudgetIdle(): Promise<void>;
  close(): void;
}

export function createHarness(options: HarnessOptions = {}): TestHarness {
  const dir = mkdtempSync(path.join(tmpdir(), 'token-pulse-server-test-'));
  const config: ServerConfig = {
    port: 0,
    host: '127.0.0.1',
    databasePath: path.join(dir, 'test.sqlite'),
    adminKey: TEST_ADMIN_KEY,
    corsOrigin: null,
    ingestRenormalize: true,
    nodeEnv: 'test',
    ...options.config,
  };
  const state = { now: options.now ?? DEFAULT_NOW };
  const ctx = createServerContext(config, {
    now: () => state.now,
    startHeartbeat: options.startHeartbeat ?? false,
    ...(options.webhookFetch ? { webhookFetch: options.webhookFetch } : {}),
  });
  const adminHeaders: Record<string, string> = {
    'X-Admin-Key': TEST_ADMIN_KEY,
    'Content-Type': 'application/json',
  };

  const harness: TestHarness = {
    ctx,
    dir,
    config,
    adminHeaders,
    currentNow: () => state.now,
    setNow(date: Date) {
      state.now = date;
    },
    advanceMs(ms: number) {
      state.now = new Date(state.now.getTime() + ms);
    },
    fetch(p: string, init?: RequestInit) {
      return Promise.resolve(ctx.app.request('http://localhost' + p, init));
    },
    async json<T = unknown>(p: string, init?: RequestInit) {
      const res = await harness.fetch(p, init);
      const text = await res.text();
      let body: unknown = null;
      if (text.length > 0) {
        try {
          body = JSON.parse(text);
        } catch {
          body = text;
        }
      }
      return { status: res.status, body: body as T, res };
    },
    async createDeviceToken(deviceName?: string, label?: string) {
      const payload: Record<string, string> = { kind: 'device' };
      if (deviceName) payload.device_name = deviceName;
      if (label) payload.label = label;
      const created = await harness.json<CreateTokenResponse>('/api/v1/admin/tokens', {
        method: 'POST',
        headers: adminHeaders,
        body: JSON.stringify(payload),
      });
      if (created.status !== 201) throw new Error('Failed to create device token: ' + String(created.status));
      return {
        token: created.body.token,
        tokenId: created.body.token_info.id,
        deviceId: created.body.token_info.device_id,
      };
    },
    async createReadToken(label?: string) {
      const payload: Record<string, string> = { kind: 'read' };
      if (label) payload.label = label;
      const created = await harness.json<CreateTokenResponse>('/api/v1/admin/tokens', {
        method: 'POST',
        headers: adminHeaders,
        body: JSON.stringify(payload),
      });
      if (created.status !== 201) throw new Error('Failed to create read token: ' + String(created.status));
      return { token: created.body.token, tokenId: created.body.token_info.id };
    },
    waitForBudgetIdle() {
      return ctx.deps.budget.waitForIdle();
    },
    close() {
      ctx.close();
      rmSync(dir, { recursive: true, force: true });
    },
  };
  return harness;
}

export function makeEvent(partial: Partial<BuildUsageEventInput> = {}): UsageEvent {
  return buildUsageEvent({
    deviceId: partial.deviceId ?? 'a'.repeat(64),
    deviceName: partial.deviceName ?? 'Device A',
    harnessId: partial.harnessId ?? 'claude-code',
    harnessVersion: partial.harnessVersion ?? '1.0.0-test',
    timestamp: partial.timestamp ?? '2026-06-15T09:30:00.000Z',
    localDate: partial.localDate ?? '2026-06-15',
    utcOffsetMinutes: 0,
    sessionHash: partial.sessionHash ?? 'a'.repeat(64),
    projectHash: partial.projectHash ?? 'b'.repeat(64),
    rawModel: partial.rawModel ?? 'anthropic/claude-sonnet-4',
    sourceKey: partial.sourceKey ?? 'req-1',
    tokens: partial.tokens ?? { input: 1000, output: 200, cacheRead: 300, cacheWrite: 100 },
    vendor: partial.vendor ?? { provider_vendor: 'openrouter', provider_type: 'aggregator' },
    catalog: partial.catalog,
    canonicalModel: partial.canonicalModel,
  });
}

export function ingestInit(events: unknown[], token: string, extraHeaders: Record<string, string> = {}): RequestInit {
  return {
    method: 'POST',
    headers: {
      Authorization: 'Bearer ' + token,
      'Content-Type': 'application/json',
      ...extraHeaders,
    },
    body: JSON.stringify({ schema_version: 1, events }),
  };
}

export function bearer(token: string): Record<string, string> {
  return { Authorization: 'Bearer ' + token };
}
