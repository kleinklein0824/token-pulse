import { describe, expect, it } from 'vitest';
import { unlinkFileWithRetry } from '../src/daemon.js';

function errno(code: string): NodeJS.ErrnoException {
  const error = new Error(code) as NodeJS.ErrnoException;
  error.code = code;
  return error;
}

describe('unlinkFileWithRetry', () => {
  it('retries transient EBUSY until the lock is released', async () => {
    const calls: string[] = [];
    const delays: number[] = [];
    let attempts = 0;
    await unlinkFileWithRetry(
      'collector-state.sqlite',
      (target) => {
        calls.push(target);
        attempts += 1;
        if (attempts < 4) throw errno('EBUSY');
      },
      async (ms) => { delays.push(ms); },
      { attempts: 5, delayMs: 100 },
    );
    expect(calls).toHaveLength(4);
    expect(delays).toEqual([100, 100, 100]);
  });

  it('does not retry unrelated errors', async () => {
    let calls = 0;
    await expect(unlinkFileWithRetry(
      'collector-state.sqlite',
      () => { calls += 1; throw errno('ENOENT'); },
      async () => {},
      { attempts: 5, delayMs: 1 },
    )).rejects.toMatchObject({ code: 'ENOENT' });
    expect(calls).toBe(1);
  });

  it('gives up after the configured attempts with the original error', async () => {
    let calls = 0;
    await expect(unlinkFileWithRetry(
      'collector-state.sqlite',
      () => { calls += 1; throw errno('EPERM'); },
      async () => {},
      { attempts: 3, delayMs: 1 },
    )).rejects.toMatchObject({ code: 'EPERM' });
    expect(calls).toBe(3);
  });
});
