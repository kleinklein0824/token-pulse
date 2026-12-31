import { describe, expect, it } from 'vitest';
import {
  HARNESS_CATALOG,
  HARNESS_IDS,
  canonicalizeHost,
  extractModelPrefix,
  inferVendorContext,
  parseEndpointHint,
  resolveHarnessId,
} from '../src/index';
import type { VendorMapEntry } from '../src/index';

describe('endpoint parsing (privacy: host + port only)', () => {
  it('extracts host and port and never exposes path, query or credentials', () => {
    const hint = parseEndpointHint('https://user:' + 'demo' + '@api.openai.com:8443/v1/chat?api_key=leak#frag');
    expect(hint).toEqual({ host: 'api.openai.com', port: 8443, is_loopback: false });
    expect(parseEndpointHint('https://api.openai.com:443/v1')?.port).toBeNull();
    expect(JSON.stringify(hint)).not.toContain('demo');
    expect(JSON.stringify(hint)).not.toContain('v1');
    expect(JSON.stringify(hint)).not.toContain('api_key');
  });

  it('accepts scheme-less endpoints and IPv6 loopback', () => {
    expect(parseEndpointHint('127.0.0.1:3425/v1')).toMatchObject({ host: '127.0.0.1', port: 3425, is_loopback: true });
    expect(parseEndpointHint('localhost:11434')).toMatchObject({ host: 'localhost', port: 11434, is_loopback: true });
    expect(parseEndpointHint('http://[::1]:8080')).toMatchObject({ host: '::1', port: 8080, is_loopback: true });
    expect(parseEndpointHint('api.example.com/base')).toMatchObject({ host: 'api.example.com', port: null });
  });

  it('rejects garbage and non-http schemes', () => {
    expect(parseEndpointHint('not a url')).toBeNull();
    expect(parseEndpointHint('ftp://example.com')).toBeNull();
    expect(parseEndpointHint('')).toBeNull();
    expect(parseEndpointHint(undefined)).toBeNull();
  });

  it('canonicalizeHost returns hostname only', () => {
    expect(canonicalizeHost('https://api.anthropic.com/v1/messages?x=1')).toBe('api.anthropic.com');
  });
});

describe('inferVendorContext built-in vendors', () => {
  it.each([
    ['https://api.anthropic.com/v1', null, 'anthropic', 'official'],
    ['https://api.openai.com/v1', null, 'openai', 'official'],
    ['https://generativelanguage.googleapis.com/v1beta', null, 'google', 'official'],
    ['https://openrouter.ai/api/v1', null, 'openrouter', 'aggregator'],
    ['https://bedrock-runtime.us-east-1.amazonaws.com', null, 'bedrock', 'cloud_platform'],
    ['https://bedrock.us-east-1.amazonaws.com', null, 'bedrock', 'cloud_platform'],
    ['https://us-central1-aiplatform.googleapis.com', null, 'vertex', 'cloud_platform'],
    ['https://my-resource.openai.azure.com', null, 'azure', 'cloud_platform'],
    ['https://api.deepseek.com', null, 'deepseek', 'official'],
    ['https://api.moonshot.cn/v1', null, 'moonshot', 'official'],
    ['https://api.minimax.chat/v1', null, 'minimax', 'official'],
    ['https://dashscope.aliyuncs.com/compatible-mode/v1', null, 'alibaba', 'cloud_platform'],
    ['https://api.groq.com/openai/v1', null, 'groq', 'cloud_platform'],
    ['https://api.x.ai/v1', null, 'xai', 'official'],
    ['https://open.bigmodel.cn/api/paas/v4', null, 'zhipu', 'official'],
    ['https://api.together.xyz/v1', null, 'together', 'aggregator'],
    ['https://api.fireworks.ai/inference/v1', null, 'fireworks', 'aggregator'],
    ['https://api.mistral.ai/v1', null, 'mistral', 'official'],
  ])('endpoint %s → %s (%s)', (endpointUrl, _hint, vendor, type) => {
    const r = inferVendorContext({ endpointUrl });
    expect(r.provider_vendor).toBe(vendor);
    expect(r.provider_type).toBe(type);
    expect(r.matched_by).toBe('endpoint_host');
  });

  it.each([
    ['openrouter', 'openrouter', 'aggregator'],
    ['openrouter.ai', 'openrouter', 'aggregator'],
    ['bedrock', 'bedrock', 'cloud_platform'],
    ['aws-bedrock', 'bedrock', 'cloud_platform'],
    ['vertex', 'vertex', 'cloud_platform'],
    ['anthropic-official', 'anthropic', 'official'],
    ['claude', 'anthropic', 'official'],
    ['kimi', 'moonshot', 'official'],
    ['dashscope', 'alibaba', 'cloud_platform'],
    ['glm', 'zhipu', 'official'],
  ])('provider hint %s → %s (%s)', (providerHint, vendor, type) => {
    const r = inferVendorContext({ providerHint });
    expect(r.provider_vendor).toBe(vendor);
    expect(r.provider_type).toBe(type);
  });

  it('provider hint wins over an unrecognized loopback endpoint but relays stay relay-custom', () => {
    expect(inferVendorContext({ providerHint: 'openrouter', endpointUrl: 'http://127.0.0.1:9999' }).provider_vendor).toBe('openrouter');
    const relay = inferVendorContext({ providerHint: 'magpie', endpointUrl: 'http://127.0.0.1:3425/v1' });
    expect(relay).toMatchObject({ provider_vendor: 'relay-custom', provider_type: 'relay' });
  });

  it('loopback: known local inference servers vs generic local proxy', () => {
    expect(inferVendorContext({ endpointUrl: 'http://127.0.0.1:11434/v1' })).toMatchObject({ provider_vendor: 'local-ollama', provider_type: 'local', matched_by: 'loopback' });
    expect(inferVendorContext({ endpointUrl: 'http://localhost:1234/v1' })).toMatchObject({ provider_vendor: 'local-lmstudio', provider_type: 'local' });
    expect(inferVendorContext({ endpointUrl: 'http://127.0.0.1:8080/v1' })).toMatchObject({ provider_vendor: 'local-proxy', provider_type: 'relay', matched_by: 'loopback' });
    expect(inferVendorContext({ providerHint: 'lm-studio' })).toMatchObject({ provider_vendor: 'local-lmstudio', provider_type: 'local' });
  });

  it('model prefix is used only when no hint or endpoint exists', () => {
    expect(inferVendorContext({ modelPrefix: 'openrouter' })).toMatchObject({ provider_vendor: 'openrouter', matched_by: 'model_prefix' });
    expect(inferVendorContext({ modelPrefix: 'magpie' })).toMatchObject({ provider_vendor: 'relay-custom', provider_type: 'relay', matched_by: 'fallback' });
    expect(inferVendorContext({ modelPrefix: 'openrouter', endpointUrl: 'http://127.0.0.1:3425' }).provider_vendor).toBe('relay-custom');
  });

  it('unknown / empty input falls back to unknown', () => {
    expect(inferVendorContext({})).toMatchObject({ provider_vendor: 'unknown', provider_type: 'unknown' });
    expect(inferVendorContext()).toMatchObject({ provider_vendor: 'unknown', provider_type: 'unknown' });
  });
});

describe('vendor map (custom relays, local only)', () => {
  const relayEntries: VendorMapEntry[] = [
    { host: '127.0.0.1:3425', vendor: 'relay-a', provider_type: 'relay', multiplier: 1.2 },
    { alias: 'magpie', vendor: 'relay-a', provider_type: 'relay' },
  ];

  it('binds a custom host:port to a friendly vendor and carries the multiplier', () => {
    const r = inferVendorContext({ endpointUrl: 'http://127.0.0.1:3425/v1', providerHint: 'customEndpoint', vendorMap: relayEntries });
    expect(r).toEqual({ provider_vendor: 'relay-a', provider_type: 'relay', matched_by: 'vendor_map', multiplier: 1.2 });
  });

  it('binds a provider alias or model prefix to a friendly vendor', () => {
    const r = inferVendorContext({ providerHint: 'magpie', endpointUrl: 'https://some-host.example/v1', vendorMap: relayEntries });
    expect(r).toMatchObject({ provider_vendor: 'relay-a', matched_by: 'vendor_map' });
    const r2 = inferVendorContext({ modelPrefix: 'magpie', vendorMap: relayEntries });
    expect(r2).toMatchObject({ provider_vendor: 'relay-a', matched_by: 'vendor_map' });
  });

  it('does not match a different port', () => {
    const r = inferVendorContext({ endpointUrl: 'http://127.0.0.1:9999/v1', vendorMap: relayEntries });
    expect(r.provider_vendor).toBe('local-proxy');
  });

  it('supports non-ASCII friendly names and validates entries', () => {
    const r = inferVendorContext({ providerHint: 'my-chain', vendorMap: [{ alias: 'my-chain', vendor: '公司中转', provider_type: 'relay' }] });
    expect(r.provider_vendor).toBe('公司中转');
    const bad = inferVendorContext({ providerHint: 'my-chain', vendorMap: [{ alias: 'my-chain', vendor: 'x', provider_type: 'bogus' as never }] });
    expect(bad.provider_vendor).toBe('relay-custom');
  });

  it('never leaks raw endpoints in the resolved context', () => {
    const r = inferVendorContext({ endpointUrl: 'http://127.0.0.1:3425/secret-path?token=abc', providerHint: 'magpie', vendorMap: relayEntries });
    expect(JSON.stringify(r)).not.toContain('3425');
    expect(JSON.stringify(r)).not.toContain('secret-path');
    expect(JSON.stringify(r)).not.toContain('token');
  });
});

describe('harness catalog', () => {
  it('covers built-in adapters plus popular global / China harnesses', () => {
    for (const id of ['claude-code', 'codex', 'deepseek-harness', 'opencode', 'antigravity', 'kimi-code', 'minimax', 'generic-hook']) {
      expect(HARNESS_IDS).toContain(id);
    }
    for (const id of ['gemini-cli', 'cursor-cli', 'copilot-cli', 'cline', 'roo-code', 'aider', 'qwen-code', 'trae-cli', 'codebuddy', 'qoder-cli', 'iflow-cli', 'lingma', 'codegeex', 'comate', 'grok-cli']) {
      expect(HARNESS_IDS).toContain(id);
    }
    const origins = new Set(HARNESS_CATALOG.map((h) => h.origin));
    expect(origins.has('global')).toBe(true);
    expect(origins.has('china')).toBe(true);
    expect(origins.has('generic')).toBe(true);
  });

  it('resolves aliases and passes custom harness ids through', () => {
    expect(resolveHarnessId('dsh')).toBe('deepseek-harness');
    expect(resolveHarnessId('Kimi')).toBe('kimi-code');
    expect(resolveHarnessId('qodercli')).toBe('qoder-cli');
    expect(resolveHarnessId('my-company-agent')).toBe('my-company-agent');
  });

  it('extracts routing prefixes from raw models', () => {
    expect(extractModelPrefix('custom_provider:magpie/workbuddy~minimax-m4')).toBe('magpie');
    expect(extractModelPrefix('DeepSeek/deepseek-chat')).toBe('deepseek');
    expect(extractModelPrefix('claude-sonnet-4')).toBe('claude-sonnet-4');
    expect(extractModelPrefix('')).toBe('');
  });
});
