import { closeSync, existsSync, openSync, readdirSync, readSync, statSync } from 'node:fs';
import path from 'node:path';

/** Normalize a path to forward slashes (for glob matching / hashing). */
export function toPosixPath(value: string): string {
  return value.replace(/\\/g, '/');
}

/** Expand a leading `~` or `~/` against the supplied home directory. */
export function expandHome(input: string, homeDir: string): string {
  let value = input.trim();
  if (value === '~') return homeDir;
  if (value.startsWith('~/') || value.startsWith('~\\')) value = path.join(homeDir, value.slice(2));
  return value;
}

export function hasGlobMagic(pattern: string): boolean {
  return /[*?]/.test(pattern);
}

/** Compile a glob pattern (`*`, `**`, `?`) into a RegExp over forward-slash absolute paths. */
export function globToRegExp(pattern: string): RegExp {
  let out = '^';
  for (let i = 0; i < pattern.length; i += 1) {
    const ch = pattern[i] as string;
    if (ch === '*') {
      if (pattern[i + 1] === '*') {
        while (pattern[i + 1] === '*') i += 1;
        if (pattern[i + 1] === '/') {
          i += 1;
          out += '(?:[^/]+/)*';
        } else {
          out += '.*';
        }
      } else {
        out += '[^/]*';
      }
    } else if (ch === '?') {
      out += '[^/]';
    } else {
      out += ch.replace(/[.+^${}()|[\]\\]/g, '\\$&');
    }
  }
  out += '$';
  return new RegExp(out, process.platform === 'win32' ? 'i' : '');
}

export interface WalkOptions {
  maxDepth: number;
  /** Return true to include a regular file. */
  fileFilter?: (absPath: string, name: string) => boolean;
  /** Optional directory filter (return false to skip descending). */
  dirFilter?: (absPath: string, name: string) => boolean;
}

/** Walk a directory tree without following symlinks; unreadable directories are skipped silently. */
export function walkFiles(rootDir: string, opts: WalkOptions): string[] {
  const out: string[] = [];
  const stack: Array<{ dir: string; depth: number }> = [{ dir: rootDir, depth: 0 }];
  while (stack.length > 0) {
    const current = stack.pop() as { dir: string; depth: number };
    let entries: import('node:fs').Dirent[];
    try {
      entries = readdirSync(current.dir, { withFileTypes: true });
    } catch {
      continue;
    }
    for (const entry of entries) {
      if (entry.isSymbolicLink()) continue;
      const abs = path.join(current.dir, entry.name);
      if (entry.isDirectory()) {
        if (current.depth >= opts.maxDepth) continue;
        if (opts.dirFilter && !opts.dirFilter(abs, entry.name)) continue;
        stack.push({ dir: abs, depth: current.depth + 1 });
      } else if (entry.isFile()) {
        if (!opts.fileFilter || opts.fileFilter(abs, entry.name)) out.push(abs);
      }
    }
  }
  return out;
}

/** Expand a glob pattern into matching files (sorted). Non-glob patterns return the literal path when it exists. */
export function expandGlob(pattern: string, homeDir: string): string[] {
  const expanded = path.resolve(toPosixPath(expandHome(pattern, homeDir)));
  const posix = toPosixPath(expanded);
  if (!hasGlobMagic(posix)) {
    try {
      return existsSync(expanded) ? [expanded] : [];
    } catch {
      return [];
    }
  }
  const segments = posix.split('/');
  const firstMagic = segments.findIndex((seg) => hasGlobMagic(seg));
  const baseDir = segments.slice(0, firstMagic).join('/') || '/';
  if (!existsSync(baseDir)) return [];
  let baseStat: import('node:fs').Stats;
  try {
    baseStat = statSync(baseDir);
  } catch {
    return [];
  }
  const regex = globToRegExp(posix);
  const matches: string[] = [];
  if (baseStat.isFile()) {
    if (regex.test(toPosixPath(baseDir))) matches.push(baseDir);
    return matches;
  }
  if (!baseStat.isDirectory()) return [];
  const files = walkFiles(baseDir, { maxDepth: 16 });
  for (const file of files) {
    if (regex.test(toPosixPath(file))) matches.push(file);
  }
  matches.sort();
  return matches;
}

export interface ResolvedTargets {
  /** Literal paths (files or directories) from defaults / scanRoot. */
  literalPaths: string[];
  /** Files produced by expanding glob scan_paths. */
  globFiles: string[];
  /** Display roots (expanded, absolute). */
  display: string[];
  /** True when custom scan_paths were supplied. */
  fromScanPaths: boolean;
}

export function resolveScanTargets(opts: {
  scanPaths?: string[];
  scanRoot?: string;
  defaults: string[];
  homeDir: string;
}): ResolvedTargets {
  const literalPaths: string[] = [];
  const globFiles: string[] = [];
  const display: string[] = [];
  const fromScanPaths = Array.isArray(opts.scanPaths) && opts.scanPaths.length > 0;
  const inputs = fromScanPaths ? (opts.scanPaths as string[]) : opts.scanRoot ? [opts.scanRoot] : opts.defaults;
  for (const raw of inputs) {
    const expanded = path.resolve(toPosixPath(expandHome(raw, opts.homeDir)));
    display.push(expanded);
    if (hasGlobMagic(expanded)) {
      globFiles.push(...expandGlob(expanded, opts.homeDir));
    } else {
      literalPaths.push(expanded);
    }
  }
  return { literalPaths, globFiles, display, fromScanPaths };
}

export interface FileStamp {
  size: number;
  mtimeMs: number;
  inode: string;
}

export function statStamp(filePath: string): FileStamp | null {
  try {
    const st = statSync(filePath, { bigint: true });
    if (!st.isFile()) return null;
    return {
      size: Number(st.size),
      mtimeMs: Number(st.mtimeMs),
      inode: `${st.dev}:${st.ino}`,
    };
  } catch {
    return null;
  }
}

const SENSITIVE_SEGMENTS = new Set([
  '.ssh',
  '.aws',
  '.gnupg',
  '.kube',
  '.netrc',
  '.npmrc',
  '.pypirc',
  'keychains',
  'keychain',
  'credentials',
  'secrets',
  'auth.json',
  '.credentials.json',
  '.credentials.yaml',
  'credentials.json',
  'cookies',
  'cookies.sqlite',
  'login.keychain-db',
  'id_rsa',
  'id_ed25519',
]);

/** Reject scan paths that point at credential / key stores (DESIGN §12.1). */
export function isSensitivePath(input: string): boolean {
  const segments = toPosixPath(input).toLowerCase().split('/').filter(Boolean);
  return segments.some((seg) => SENSITIVE_SEGMENTS.has(seg));
}

export interface JsonlChunk {
  lines: Array<{ text: string; lineNumber: number }>;
  nextByteOffset: number;
  nextLineOffset: number;
  /** True when trailing bytes without a newline were left unconsumed. */
  partial: boolean;
  /** True when an oversized unterminated tail was skipped. */
  truncatedLine: boolean;
}

const DEFAULT_MAX_PARTIAL_BYTES = 4 * 1024 * 1024;

/**
 * Read complete lines from `startOffset` to EOF. Bytes after the last newline are a partial line and
 * are NOT consumed: the returned nextByteOffset points at its first byte so the next scan re-reads it.
 */
export function readJsonlChunk(
  filePath: string,
  startOffset: number,
  startLineOffset: number,
  opts: { maxPartialBytes?: number } = {},
): JsonlChunk {
  const maxPartial = opts.maxPartialBytes ?? DEFAULT_MAX_PARTIAL_BYTES;
  const fd = openSync(filePath, 'r');
  try {
    const st = statSync(filePath);
    const size = st.size;
    const safeStart = Math.max(0, Math.min(startOffset, size));
    const length = size - safeStart;
    if (length <= 0) {
      return { lines: [], nextByteOffset: safeStart, nextLineOffset: startLineOffset, partial: false, truncatedLine: false };
    }
    const buffer = Buffer.allocUnsafe(length);
    let readTotal = 0;
    while (readTotal < length) {
      const n = readSync(fd, buffer, readTotal, length - readTotal, safeStart + readTotal);
      if (n <= 0) break;
      readTotal += n;
    }
    const data = readTotal === length ? buffer : buffer.subarray(0, readTotal);
    const lines: Array<{ text: string; lineNumber: number }> = [];
    let lineStart = 0;
    let consumed = 0;
    let lineNumber = startLineOffset;
    for (let i = 0; i < data.length; i += 1) {
      if (data[i] === 0x0a) {
        let end = i;
        if (end > lineStart && data[end - 1] === 0x0d) end -= 1;
        lines.push({ text: data.subarray(lineStart, end).toString('utf8'), lineNumber });
        lineNumber += 1;
        lineStart = i + 1;
        consumed = i + 1;
      }
    }
    let partial = false;
    let truncatedLine = false;
    let nextByteOffset = safeStart + consumed;
    let nextLineOffset = lineNumber;
    const trailing = data.length - consumed;
    if (trailing > 0) {
      if (trailing > maxPartial) {
        // Unterminated garbage / partial line larger than the cap: skip it to avoid unbounded growth.
        nextByteOffset = safeStart + data.length;
        nextLineOffset = lineNumber + 1;
        truncatedLine = true;
      } else {
        partial = true;
      }
    }
    return { lines, nextByteOffset, nextLineOffset, partial, truncatedLine };
  } finally {
    closeSync(fd);
  }
}

/** Read up to maxBytes from the start of a file as UTF-8 text (used only for non-sensitive context headers). */
export function readHeadText(filePath: string, maxBytes = 128 * 1024): string {
  const fd = openSync(filePath, 'r');
  try {
    const st = statSync(filePath);
    const length = Math.min(st.size, maxBytes);
    if (length <= 0) return '';
    const buffer = Buffer.allocUnsafe(length);
    const n = readSync(fd, buffer, 0, length, 0);
    return buffer.subarray(0, Math.max(0, n)).toString('utf8');
  } finally {
    closeSync(fd);
  }
}

export function safeJsonParse(text: string): unknown {
  try {
    return JSON.parse(text) as unknown;
  } catch {
    return undefined;
  }
}

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Coerce an untrusted value to a non-negative finite number (0 otherwise). */
export function num(value: unknown): number {
  if (typeof value === 'number' && Number.isFinite(value) && value > 0) return value;
  if (typeof value === 'string' && value.trim() !== '') {
    const parsed = Number(value);
    if (Number.isFinite(parsed) && parsed > 0) return parsed;
  }
  return 0;
}

/** Best-effort string field (empty string when missing). */
export function str(value: unknown): string {
  return typeof value === 'string' ? value : '';
}
