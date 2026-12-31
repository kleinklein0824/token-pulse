/** Helpers for the loopback-only local pairing endpoint. */

/** True for IPv4 loopback (127.0.0.0/8) or IPv6 loopback (::1), including IPv4-mapped IPv6. */
export function isLoopbackAddress(address: string | null | undefined): boolean {
  const raw = (address ?? '').trim().toLowerCase();
  if (!raw) return false;
  const mapped = raw.startsWith('::ffff:') ? raw.slice('::ffff:'.length) : raw;
  if (mapped === '::1' || mapped === '0:0:0:0:0:0:0:1') return true;
  return /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(mapped);
}

/** True when an Origin/Referer hostname refers to the local machine. */
export function isLoopbackHostname(hostname: string | null | undefined): boolean {
  const raw = (hostname ?? '').trim().toLowerCase();
  if (!raw) return false;
  const unbracketed = raw.startsWith('[') && raw.endsWith(']') ? raw.slice(1, -1) : raw;
  if (unbracketed === 'localhost' || unbracketed === '::1' || unbracketed === '0:0:0:0:0:0:0:1') return true;
  return /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(unbracketed);
}

/** True when a browser Origin header points at a loopback page (or is absent). */
export function isAllowedLocalOrigin(origin: string | null | undefined): boolean {
  if (!origin) return true;
  try {
    const url = new URL(origin);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return false;
    return isLoopbackHostname(url.hostname);
  } catch {
    return false;
  }
}
