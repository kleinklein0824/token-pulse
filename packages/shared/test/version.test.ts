import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const repoRoot = fileURLToPath(new URL('../../..', import.meta.url));
const read = (relativePath: string): string => readFileSync(path.join(repoRoot, relativePath), 'utf8');

function matchVersion(source: string, pattern: RegExp, label: string): string {
  const match = pattern.exec(source);
  if (!match?.[1]) throw new Error('version not found in ' + label);
  return match[1];
}

describe('release version consistency', () => {
  const rootPackage = JSON.parse(read('package.json')) as { version: string };
  const sharedPackage = JSON.parse(read('packages/shared/package.json')) as { version: string };
  const serverVersion = matchVersion(read('packages/server/src/config.ts'), /SERVER_VERSION\s*=\s*'([^']+)'/, 'packages/server/src/config.ts');
  const collectorVersion = matchVersion(read('packages/collector/src/version.ts'), /VERSION\s*=\s*'([^']+)'/, 'packages/collector/src/version.ts');
  const flutterVersion = matchVersion(read('apps/ios_flutter/lib/core/constants/app_constants.dart'), /appVersion\s*=\s*'([^']+)'/, 'app_constants.dart');

  it('uses a plain semver version everywhere', () => {
    expect(rootPackage.version).toMatch(/^\d+\.\d+\.\d+$/);
  });

  it('keeps the in-app update check version in sync with the server and collector', () => {
    expect(serverVersion).toBe(rootPackage.version);
    expect(collectorVersion).toBe(rootPackage.version);
    expect(flutterVersion).toBe(rootPackage.version);
    expect(sharedPackage.version).toBe(rootPackage.version);
  });

  it('points the in-app update check at the public GitHub releases of this repository', () => {
    const constants = read('apps/ios_flutter/lib/core/constants/app_constants.dart');
    expect(constants).toContain("githubRepository = 'kleinklein0824/token-pulse'");
    expect(constants).toContain('https://api.github.com/repos/');
  });
});
