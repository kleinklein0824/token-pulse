import { createHash, randomBytes, randomUUID } from 'node:crypto';

/** Lowercase hex SHA-256 of a UTF-8 string or byte buffer. */
export function sha256Hex(input: string | Uint8Array): string {
  return createHash('sha256').update(input).digest('hex');
}

/**
 * One-way salted hash used for account / session / project identifiers.
 * A fresh random salt is generated per device and never leaves the device.
 */
export function saltedSha256(salt: string, value: string): string {
  return sha256Hex(`${salt}:${value}`);
}

/** 32 random bytes as hex; used as the per-device hashing salt. */
export function generateSalt(): string {
  return randomBytes(32).toString('hex');
}

/**
 * Derive the public device_id (`hashed_device_uuid`) from a raw device UUID and the device salt.
 * A random UUID v4 is generated when none is supplied.
 */
export function deriveDeviceId(salt: string, rawDeviceUuid?: string): string {
  return saltedSha256(salt, rawDeviceUuid ?? randomUUID());
}

/**
 * Stable idempotency key of a usage event:
 *   event_id = sha256(device_id + ':' + harness_id + ':' + source_key)
 * `source_key` is the adapter-provided stable identity of the metered request/record.
 */
export function computeEventId(deviceId: string, harnessId: string, sourceKey: string): string {
  return sha256Hex(`${deviceId}:${harnessId}:${sourceKey}`);
}

/**
 * Device-independent logical identity of a metered record: sha256(source_key).
 * Two collectors that scan the same local log with different device ids derive
 * different event_id values but the same source_key_hash, letting the server
 * deduplicate the physical event regardless of uploader identity.
 */
export function computeSourceKeyHash(sourceKey: string): string {
  return sha256Hex(sourceKey);
}
