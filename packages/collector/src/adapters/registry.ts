import { HARNESS_CATALOG, resolveHarnessId } from '@token-pulse/shared';
import type { CustomHarnessConfig, CollectorConfig } from '../config.js';
import { AntigravityAdapter } from './antigravity.js';
import { ClaudeCodeAdapter } from './claude-code.js';
import { ClineAdapter } from './cline.js';
import { CodexAdapter } from './codex.js';
import { DeepSeekHarnessAdapter } from './deepseek-harness.js';
import { GeminiCliAdapter } from './gemini-cli.js';
import { GenericHookAdapter } from './generic-hook.js';
import { KimiCodeAdapter } from './kimi-code.js';
import { MiniMaxAdapter } from './minimax.js';
import { OpenCodeAdapter } from './opencode.js';
import { QwenCodeAdapter } from './qwen-code.js';
import { RooCodeAdapter } from './roo-code.js';
import type { AdapterBinding, BuiltinAdapterName, HarnessCollector } from './types.js';

export interface HarnessBinding {
  id: string;
  display_name: string;
  base_adapter: BuiltinAdapterName;
  scan_paths: string[];
  enabled: boolean;
  origin: 'global' | 'china' | 'generic' | 'custom';
  kind: string;
  catalog_adapter: 'builtin' | 'planned' | 'generic' | 'custom';
  builtin: boolean;
}

function builtinEntry(id: string): (typeof HARNESS_CATALOG)[number] | undefined {
  return HARNESS_CATALOG.find((entry) => entry.id === id);
}

function bindingFromBuiltin(entry: (typeof HARNESS_CATALOG)[number], custom?: CustomHarnessConfig): HarnessBinding {
  const baseAdapter = custom
    ? custom.base_adapter
    : entry.adapter === 'builtin'
      ? entry.id
      : entry.adapter === 'generic'
        ? 'generic-hook'
        : entry.adapter;
  return {
    id: entry.id,
    display_name: custom?.display_name ?? entry.display_name,
    base_adapter: baseAdapter as BuiltinAdapterName,
    scan_paths: custom?.scan_paths ? [...custom.scan_paths] : [],
    enabled: custom ? custom.enabled : entry.adapter !== 'planned',
    origin: entry.origin,
    kind: entry.kind,
    catalog_adapter: custom ? 'custom' : entry.adapter,
    builtin: true,
  };
}

function bindingFromCustom(custom: CustomHarnessConfig): HarnessBinding {
  return {
    id: custom.id,
    display_name: custom.display_name ?? custom.id,
    base_adapter: custom.base_adapter as BuiltinAdapterName,
    scan_paths: custom.scan_paths ? [...custom.scan_paths] : [],
    enabled: custom.enabled,
    origin: 'custom',
    kind: 'custom',
    catalog_adapter: 'custom',
    builtin: false,
  };
}

/** Merge the 36-entry built-in catalog with config.custom_harnesses (custom entries override by id). */
export function listHarnessBindings(config: Pick<CollectorConfig, 'custom_harnesses' | 'enabled_harnesses'>): HarnessBinding[] {
  const customById = new Map<string, CustomHarnessConfig>();
  for (const custom of config.custom_harnesses) customById.set(custom.id, custom);
  const out: HarnessBinding[] = [];
  const seen = new Set<string>();
  for (const entry of HARNESS_CATALOG) {
    const custom = customById.get(entry.id);
    if (entry.adapter === 'planned' && !custom) {
      out.push({
        id: entry.id,
        display_name: entry.display_name,
        base_adapter: 'generic-hook',
        scan_paths: [],
        enabled: false,
        origin: entry.origin,
        kind: entry.kind,
        catalog_adapter: 'planned',
        builtin: true,
      });
      seen.add(entry.id);
      continue;
    }
    out.push(bindingFromBuiltin(entry, custom));
    seen.add(entry.id);
  }
  for (const custom of config.custom_harnesses) {
    if (seen.has(custom.id)) continue;
    out.push(bindingFromCustom(custom));
  }
  if (config.enabled_harnesses && config.enabled_harnesses.length > 0) {
    const allow = new Set(config.enabled_harnesses.map((id) => resolveHarnessId(id)));
    for (const binding of out) {
      if (!allow.has(binding.id)) binding.enabled = false;
    }
  }
  return out;
}

export function createAdapter(baseAdapter: BuiltinAdapterName, binding: AdapterBinding): HarnessCollector {
  switch (baseAdapter) {
    case 'claude-code':
      return new ClaudeCodeAdapter(binding);
    case 'codex':
      return new CodexAdapter(binding);
    case 'deepseek-harness':
      return new DeepSeekHarnessAdapter(binding);
    case 'opencode':
      return new OpenCodeAdapter(binding);
    case 'kimi-code':
      return new KimiCodeAdapter(binding);
    case 'minimax':
      return new MiniMaxAdapter(binding);
    case 'antigravity':
      return new AntigravityAdapter(binding);
    case 'gemini-cli':
      return new GeminiCliAdapter(binding);
    case 'cline':
      return new ClineAdapter(binding);
    case 'roo-code':
      return new RooCodeAdapter(binding);
    case 'qwen-code':
      return new QwenCodeAdapter(binding);
    case 'generic-hook':
      return new GenericHookAdapter(binding);
    default:
      return new GenericHookAdapter(binding);
  }
}

/** Enabled file-scanning adapters for the current config (generic-hook adapters are included but detect nothing). */
export function buildEnabledAdapters(config: CollectorConfig): HarnessCollector[] {
  const out: HarnessCollector[] = [];
  for (const binding of listHarnessBindings(config)) {
    if (!binding.enabled) continue;
    out.push(
      createAdapter(binding.base_adapter, {
        id: binding.id,
        displayName: binding.display_name,
        scanPaths: binding.scan_paths,
      }),
    );
  }
  return out;
}

export function buildAllAdapters(config: CollectorConfig): HarnessCollector[] {
  return listHarnessBindings(config)
    .filter((b) => b.enabled || b.catalog_adapter !== 'planned')
    .map((binding) =>
      createAdapter(binding.base_adapter, {
        id: binding.id,
        displayName: binding.display_name,
        scanPaths: binding.scan_paths,
      }),
    );
}

export function enabledHarnessIds(config: CollectorConfig): string[] {
  return listHarnessBindings(config)
    .filter((b) => b.enabled)
    .map((b) => b.id);
}
