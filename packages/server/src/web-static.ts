import { existsSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';

/** Content types for the files a Flutter web build ships (plus common extras). */
const CONTENT_TYPES: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.bin': 'application/octet-stream',
};

export interface StaticAsset {
  filePath: string;
  contentType: string;
  cacheControl: string;
}

function isRegularFile(filePath: string): boolean {
  try {
    return statSync(filePath).isFile();
  } catch {
    return false;
  }
}

function extOf(filePath: string): string {
  return path.extname(filePath).toLowerCase();
}

/**
 * Resolve a URL path against a built web bundle without ever escaping its root.
 * Missing extension-less paths fall back to index.html so client-side routes work.
 * Missing files that look like assets (have an extension) return null (a real 404).
 */
export function resolveStaticAsset(webRoot: string, urlPath: string): StaticAsset | null {
  const root = path.resolve(webRoot);
  const indexFile = path.join(root, 'index.html');
  if (!existsSync(indexFile)) return null;
  let decoded: string;
  try {
    decoded = decodeURIComponent(urlPath);
  } catch {
    return null;
  }
  if (decoded.includes('\0')) return null;
  const relative = decoded.replace(/^\/+/, '');
  const resolved = path.resolve(root, relative);
  const insideRoot = resolved === root || resolved.startsWith(root + path.sep);
  if (relative.length > 0 && insideRoot && isRegularFile(resolved)) {
    const ext = extOf(resolved);
    return {
      filePath: resolved,
      contentType: CONTENT_TYPES[ext] ?? 'application/octet-stream',
      cacheControl: ext === '.html' ? 'no-cache' : 'public, max-age=600',
    };
  }
  const lastSegment = relative.split('/').pop() ?? '';
  if (relative.length > 0 && lastSegment.includes('.')) return null;
  return { filePath: indexFile, contentType: CONTENT_TYPES['.html'] as string, cacheControl: 'no-cache' };
}

export interface StaticFileContent {
  body: Buffer;
  contentType: string;
  cacheControl: string;
}

/** Read the static asset for a URL path (or null when it does not exist). */
export function readStaticAsset(webRoot: string, urlPath: string): StaticFileContent | null {
  const asset = resolveStaticAsset(webRoot, urlPath);
  if (!asset) return null;
  try {
    return { body: readFileSync(asset.filePath), contentType: asset.contentType, cacheControl: asset.cacheControl };
  } catch {
    return null;
  }
}
