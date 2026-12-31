import { randomUUID } from 'node:crypto';
import type { LiveHeartbeatEvent } from '@token-pulse/shared';

export interface SseMessage {
  event: string;
  data: unknown;
}

export interface SseConnection {
  id: string;
  tzOffsetMinutes: number;
  queue: SseMessage[];
  closed: boolean;
  pumping: boolean;
  write: (event: string, data: unknown) => Promise<void>;
  close: () => void;
}

export const SSE_MAX_QUEUE = 1000;

/**
 * In-process SSE fan-out hub with per-connection bounded queues.
 * Slow consumers have their oldest queued events dropped and receive a
 * "resync" extension event so clients know to refetch snapshots.
 */
export class SseHub {
  private readonly conns = new Map<string, SseConnection>();
  private heartbeatTimer: NodeJS.Timeout | null = null;

  add(options: { tzOffsetMinutes: number; write: (event: string, data: unknown) => Promise<void>; close: () => void }): SseConnection {
    const conn: SseConnection = {
      id: randomUUID(),
      tzOffsetMinutes: options.tzOffsetMinutes,
      queue: [],
      closed: false,
      pumping: false,
      write: options.write,
      close: options.close,
    };
    this.conns.set(conn.id, conn);
    return conn;
  }

  remove(id: string): void {
    const conn = this.conns.get(id);
    if (conn) {
      conn.closed = true;
      this.conns.delete(id);
    }
  }

  enqueue(conn: SseConnection, event: string, data: unknown): void {
    if (conn.closed) return;
    if (conn.queue.length >= SSE_MAX_QUEUE) {
      conn.queue.shift();
      const hasResync = conn.queue.some((m) => m.event === 'resync');
      if (!hasResync) {
        conn.queue.push({ event: 'resync', data: { type: 'resync', reason: 'slow_consumer' } });
      }
    }
    conn.queue.push({ event, data });
    void this.pump(conn);
  }

  private async pump(conn: SseConnection): Promise<void> {
    if (conn.pumping || conn.closed) return;
    conn.pumping = true;
    try {
      while (conn.queue.length > 0 && !conn.closed) {
        const msg = conn.queue.shift() as SseMessage;
        try {
          await conn.write(msg.event, msg.data);
        } catch {
          this.remove(conn.id);
          try {
            conn.close();
          } catch {
            // stream already closed
          }
          break;
        }
      }
    } finally {
      conn.pumping = false;
    }
  }

  broadcast(event: string, data: unknown): void {
    for (const conn of this.conns.values()) {
      this.enqueue(conn, event, data);
    }
  }

  broadcastWith<T>(event: string, makeData: (conn: SseConnection) => T): void {
    for (const conn of this.conns.values()) {
      this.enqueue(conn, event, makeData(conn));
    }
  }

  startHeartbeat(intervalMs = 15_000): void {
    this.stopHeartbeat();
    this.heartbeatTimer = setInterval(() => {
      const data: LiveHeartbeatEvent = { type: 'heartbeat', at: new Date().toISOString() };
      this.broadcast('heartbeat', data);
    }, intervalMs);
    this.heartbeatTimer.unref?.();
  }

  stopHeartbeat(): void {
    if (this.heartbeatTimer) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = null;
    }
  }

  /** Flush a shutdown event to each connection and then close it. */
  closeAll(): void {
    const at = new Date().toISOString();
    for (const conn of Array.from(this.conns.values())) {
      conn.queue = [{ event: 'shutdown', data: { type: 'shutdown', at } }];
      void this.pump(conn).then(() => {
        if (!conn.closed) {
          try {
            conn.close();
          } catch {
            // ignore
          }
          this.remove(conn.id);
        }
      });
    }
  }

  /** Hard-close every connection (used by tests/teardown). */
  destroyAll(): void {
    for (const conn of Array.from(this.conns.values())) {
      conn.closed = true;
      try {
        conn.close();
      } catch {
        // ignore
      }
      this.conns.delete(conn.id);
    }
  }

  get size(): number {
    return this.conns.size;
  }
}
