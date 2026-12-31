import { BaseAdapter } from './base.js';
import type {
  AdapterBinding,
  DetectContext,
  DetectResult,
  FileCursor,
  ScanContext,
  ScanResult,
} from './types.js';

/**
 * Generic hook adapter: events arrive through `token-pulse ingest-hook` (stdin JSON) instead of
 * scanning vendor logs. It never reads files; detect() reports not_found with a hint.
 */
export class GenericHookAdapter extends BaseAdapter {
  override readonly baseAdapter = 'generic-hook';
  override readonly parserVersion = 1;

  constructor(binding: AdapterBinding) {
    super(binding);
  }

  override async detect(ctx: DetectContext): Promise<DetectResult> {
    return {
      status: 'not_found',
      files: [],
      roots: [],
      warnings: [],
      message: `harness ${ctx.harnessId} uses the generic hook adapter; push events via \`token-pulse ingest-hook\``,
    };
  }

  override async scanIncremental(_cursor: FileCursor | null, _ctx: ScanContext): Promise<ScanResult> {
    return { records: [], nextByteOffset: 0, nextLineOffset: 0 };
  }
}
