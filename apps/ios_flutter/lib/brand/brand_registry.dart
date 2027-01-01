// GENERATED FILE — mirrors apps/ios_flutter/assets/brands/manifest.json.
// Regenerate from the brand manifest instead of hand-editing; see assets/brands/SOURCES.md.

/// Brand mark metadata for TokenPulse's harness list and model/vendor matrix.
///
/// Pure Dart (no Flutter imports) so it can be used from widgets, tests and CLI tools.
///
/// [asset] is the Flutter asset key relative to apps/ios_flutter/, for example
/// assets/brands/harness/claude-code.svg. Declare the directories in pubspec.yaml:
///
/// flutter:
///   assets:
///     - assets/brands/harness/
///     - assets/brands/vendor/
///
/// Use [BrandMark.fallback] (or [BrandMark.sourceType] == generated-fallback) to
/// decide whether a clean monogram tile should be preferred over the SVG, and use
/// [BrandMark.monogram] / [BrandMark.argb] as the universal fallback when an asset
/// fails to load.
class BrandMark {
  const BrandMark({
    required this.asset,
    required this.monogram,
    required this.colorHex,
    required this.fallback,
    this.id = '',
    this.sourceType = '',
  });

  /// Catalog id this mark belongs to (for example 'claude-code' or 'anthropic').
  final String id;

  /// Flutter asset key relative to apps/ios_flutter/ (`assets/brands/<type>/<id>.svg|png`).
  final String asset;

  /// One- or two-character monogram used when rendering a text/colour tile instead of the asset.
  final String monogram;

  /// Brand colour as #RRGGBB (uppercase hex).
  final String colorHex;

  /// true when the mark is a generated monogram tile, not an official brand logo.
  final bool fallback;

  /// 'official', 'third-party-index' or 'generated-fallback'.
  final String sourceType;

  /// Whether the asset is vector (flutter_svg) or raster (Image.asset).
  bool get isSvg => asset.endsWith('.svg');

  /// ARGB colour integer, for example 0xFFD97757 — pass to Color(mark.argb).
  int get argb => 0xFF000000 | int.parse(colorHex.substring(1), radix: 16);
}

/// Brand marks for the 36 ids in HARNESS_CATALOG (packages/shared/src/constants.ts).
const Map<String, BrandMark> harnessBrands = <String, BrandMark>{
  'claude-code': BrandMark(
    id: 'claude-code',
    asset: 'assets/brands/harness/claude-code.svg',
    monogram: 'CC',
    colorHex: '#D97757',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'codex': BrandMark(
    id: 'codex',
    asset: 'assets/brands/harness/codex.svg',
    monogram: 'CX',
    colorHex: '#3941FF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'gemini-cli': BrandMark(
    id: 'gemini-cli',
    asset: 'assets/brands/harness/gemini-cli.svg',
    monogram: 'GC',
    colorHex: '#4285F4',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'grok-cli': BrandMark(
    id: 'grok-cli',
    asset: 'assets/brands/harness/grok-cli.svg',
    monogram: 'GK',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'copilot-cli': BrandMark(
    id: 'copilot-cli',
    asset: 'assets/brands/harness/copilot-cli.svg',
    monogram: 'CP',
    colorHex: '#8C48FF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'cursor-cli': BrandMark(
    id: 'cursor-cli',
    asset: 'assets/brands/harness/cursor-cli.svg',
    monogram: 'CU',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'antigravity': BrandMark(
    id: 'antigravity',
    asset: 'assets/brands/harness/antigravity.png',
    monogram: 'AG',
    colorHex: '#4285F4',
    fallback: false,
    sourceType: 'official',
  ),
  'windsurf': BrandMark(
    id: 'windsurf',
    asset: 'assets/brands/harness/windsurf.svg',
    monogram: 'WS',
    colorHex: '#0B100F',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'zed': BrandMark(
    id: 'zed',
    asset: 'assets/brands/harness/zed.svg',
    monogram: 'ZD',
    colorHex: '#084CCF',
    fallback: false,
    sourceType: 'official',
  ),
  'kiro': BrandMark(
    id: 'kiro',
    asset: 'assets/brands/harness/kiro.png',
    monogram: 'KI',
    colorHex: '#8E48FE',
    fallback: false,
    sourceType: 'official',
  ),
  'opencode': BrandMark(
    id: 'opencode',
    asset: 'assets/brands/harness/opencode.svg',
    monogram: 'OC',
    colorHex: '#131010',
    fallback: false,
    sourceType: 'official',
  ),
  'cline': BrandMark(
    id: 'cline',
    asset: 'assets/brands/harness/cline.svg',
    monogram: 'CL',
    colorHex: '#1C1C24',
    fallback: false,
    sourceType: 'official',
  ),
  'roo-code': BrandMark(
    id: 'roo-code',
    asset: 'assets/brands/harness/roo-code.svg',
    monogram: 'RC',
    colorHex: '#111827',
    fallback: false,
    sourceType: 'official',
  ),
  'kilo-code': BrandMark(
    id: 'kilo-code',
    asset: 'assets/brands/harness/kilo-code.svg',
    monogram: 'KC',
    colorHex: '#FAF74F',
    fallback: false,
    sourceType: 'official',
  ),
  'aider': BrandMark(
    id: 'aider',
    asset: 'assets/brands/harness/aider.svg',
    monogram: 'AI',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'official',
  ),
  'goose': BrandMark(
    id: 'goose',
    asset: 'assets/brands/harness/goose.svg',
    monogram: 'GS',
    colorHex: '#3ECC5F',
    fallback: false,
    sourceType: 'official',
  ),
  'amp': BrandMark(
    id: 'amp',
    asset: 'assets/brands/harness/amp.svg',
    monogram: 'AM',
    colorHex: '#F34E3F',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'crush': BrandMark(
    id: 'crush',
    asset: 'assets/brands/harness/crush.png',
    monogram: 'CR',
    colorHex: '#6B50FF',
    fallback: false,
    sourceType: 'official',
  ),
  'openhands': BrandMark(
    id: 'openhands',
    asset: 'assets/brands/harness/openhands.svg',
    monogram: 'OH',
    colorHex: '#111827',
    fallback: false,
    sourceType: 'official',
  ),
  'continue': BrandMark(
    id: 'continue',
    asset: 'assets/brands/harness/continue.svg',
    monogram: 'CT',
    colorHex: '#33333B',
    fallback: false,
    sourceType: 'official',
  ),
  'factory-droid': BrandMark(
    id: 'factory-droid',
    asset: 'assets/brands/harness/factory-droid.svg',
    monogram: 'FD',
    colorHex: '#020202',
    fallback: false,
    sourceType: 'official',
  ),
  'augment': BrandMark(
    id: 'augment',
    asset: 'assets/brands/harness/augment.svg',
    monogram: 'AU',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'official',
  ),
  'command-code': BrandMark(
    id: 'command-code',
    asset: 'assets/brands/harness/command-code.svg',
    monogram: 'CC',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'official',
  ),
  'deepseek-harness': BrandMark(
    id: 'deepseek-harness',
    asset: 'assets/brands/harness/deepseek-harness.png',
    monogram: 'DS',
    colorHex: '#4D6BFE',
    fallback: false,
    sourceType: 'official',
  ),
  'kimi-code': BrandMark(
    id: 'kimi-code',
    asset: 'assets/brands/harness/kimi-code.svg',
    monogram: 'KM',
    colorHex: '#1783FF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'minimax': BrandMark(
    id: 'minimax',
    asset: 'assets/brands/harness/minimax.svg',
    monogram: 'MM',
    colorHex: '#E73562',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'qwen-code': BrandMark(
    id: 'qwen-code',
    asset: 'assets/brands/harness/qwen-code.svg',
    monogram: 'QW',
    colorHex: '#082DFF',
    fallback: false,
    sourceType: 'official',
  ),
  'iflow-cli': BrandMark(
    id: 'iflow-cli',
    asset: 'assets/brands/harness/iflow-cli.png',
    monogram: 'IF',
    colorHex: '#6E7BFF',
    fallback: false,
    sourceType: 'official',
  ),
  'qoder-cli': BrandMark(
    id: 'qoder-cli',
    asset: 'assets/brands/harness/qoder-cli.svg',
    monogram: 'QD',
    colorHex: '#0F0D0C',
    fallback: false,
    sourceType: 'official',
  ),
  'trae-cli': BrandMark(
    id: 'trae-cli',
    asset: 'assets/brands/harness/trae-cli.svg',
    monogram: 'TR',
    colorHex: '#32F08C',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'codebuddy': BrandMark(
    id: 'codebuddy',
    asset: 'assets/brands/harness/codebuddy.svg',
    monogram: 'CB',
    colorHex: '#6C4DFF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'workbuddy': BrandMark(
    id: 'workbuddy',
    asset: 'assets/brands/harness/workbuddy.svg',
    monogram: 'WB',
    colorHex: '#0EC8A9',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'lingma': BrandMark(
    id: 'lingma',
    asset: 'assets/brands/harness/lingma.png',
    monogram: 'LM',
    colorHex: '#6649F1',
    fallback: false,
    sourceType: 'official',
  ),
  'codegeex': BrandMark(
    id: 'codegeex',
    asset: 'assets/brands/harness/codegeex.svg',
    monogram: 'CG',
    colorHex: '#00BFFF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'comate': BrandMark(
    id: 'comate',
    asset: 'assets/brands/harness/comate.svg',
    monogram: 'CM',
    colorHex: '#2932E1',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
  'generic-hook': BrandMark(
    id: 'generic-hook',
    asset: 'assets/brands/harness/generic-hook.svg',
    monogram: 'GH',
    colorHex: '#64748B',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
};

/// Brand marks for the 28 ids in BUILTIN_VENDORS (packages/shared/src/vendors.ts).
const Map<String, BrandMark> vendorBrands = <String, BrandMark>{
  'anthropic': BrandMark(
    id: 'anthropic',
    asset: 'assets/brands/vendor/anthropic.svg',
    monogram: 'AN',
    colorHex: '#191919',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'openai': BrandMark(
    id: 'openai',
    asset: 'assets/brands/vendor/openai.svg',
    monogram: 'OA',
    colorHex: '#412991',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'google': BrandMark(
    id: 'google',
    asset: 'assets/brands/vendor/google.svg',
    monogram: 'G',
    colorHex: '#4285F4',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'vertex': BrandMark(
    id: 'vertex',
    asset: 'assets/brands/vendor/vertex.svg',
    monogram: 'VX',
    colorHex: '#669DF6',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'azure': BrandMark(
    id: 'azure',
    asset: 'assets/brands/vendor/azure.svg',
    monogram: 'AZ',
    colorHex: '#0078D4',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'bedrock': BrandMark(
    id: 'bedrock',
    asset: 'assets/brands/vendor/bedrock.svg',
    monogram: 'BR',
    colorHex: '#3D8FFF',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'openrouter': BrandMark(
    id: 'openrouter',
    asset: 'assets/brands/vendor/openrouter.svg',
    monogram: 'OR',
    colorHex: '#94A3B8',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'together': BrandMark(
    id: 'together',
    asset: 'assets/brands/vendor/together.svg',
    monogram: 'TG',
    colorHex: '#EF2CC1',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'fireworks': BrandMark(
    id: 'fireworks',
    asset: 'assets/brands/vendor/fireworks.svg',
    monogram: 'FW',
    colorHex: '#5019C5',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'groq': BrandMark(
    id: 'groq',
    asset: 'assets/brands/vendor/groq.svg',
    monogram: 'GQ',
    colorHex: '#F55036',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'deepseek': BrandMark(
    id: 'deepseek',
    asset: 'assets/brands/vendor/deepseek.svg',
    monogram: 'DS',
    colorHex: '#5786FE',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'moonshot': BrandMark(
    id: 'moonshot',
    asset: 'assets/brands/vendor/moonshot.svg',
    monogram: 'MS',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'minimax': BrandMark(
    id: 'minimax',
    asset: 'assets/brands/vendor/minimax.svg',
    monogram: 'MM',
    colorHex: '#E73562',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'xai': BrandMark(
    id: 'xai',
    asset: 'assets/brands/vendor/xai.svg',
    monogram: 'XA',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'zhipu': BrandMark(
    id: 'zhipu',
    asset: 'assets/brands/vendor/zhipu.svg',
    monogram: 'ZP',
    colorHex: '#2D2D2D',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'alibaba': BrandMark(
    id: 'alibaba',
    asset: 'assets/brands/vendor/alibaba.svg',
    monogram: 'AL',
    colorHex: '#FF6A00',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'bailian-token-plan': BrandMark(
    id: 'bailian-token-plan',
    asset: 'assets/brands/vendor/bailian-token-plan.svg',
    monogram: 'BL',
    colorHex: '#615CED',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'd1': BrandMark(
    id: 'd1',
    asset: 'assets/brands/vendor/d1.svg',
    monogram: 'D1',
    colorHex: '#F97316',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
  'opendesign-go': BrandMark(
    id: 'opendesign-go',
    asset: 'assets/brands/vendor/opendesign-go.png',
    monogram: 'OD',
    colorHex: '#1C3528',
    fallback: false,
    sourceType: 'official',
  ),
  'workbuddy': BrandMark(
    id: 'workbuddy',
    asset: 'assets/brands/vendor/workbuddy.svg',
    monogram: 'WB',
    colorHex: '#0EC8A9',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'magpie': BrandMark(
    id: 'magpie',
    asset: 'assets/brands/vendor/magpie.svg',
    monogram: 'MG',
    colorHex: '#7C3AED',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
  'local-llamacpp': BrandMark(
    id: 'local-llamacpp',
    asset: 'assets/brands/vendor/local-llamacpp.svg',
    monogram: 'LL',
    colorHex: '#111111',
    fallback: false,
    sourceType: 'official',
  ),
  'mistral': BrandMark(
    id: 'mistral',
    asset: 'assets/brands/vendor/mistral.svg',
    monogram: 'MI',
    colorHex: '#FA500F',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'local-ollama': BrandMark(
    id: 'local-ollama',
    asset: 'assets/brands/vendor/local-ollama.svg',
    monogram: 'OL',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'local-lmstudio': BrandMark(
    id: 'local-lmstudio',
    asset: 'assets/brands/vendor/local-lmstudio.svg',
    monogram: 'LM',
    colorHex: '#000000',
    fallback: false,
    sourceType: 'third-party-index',
  ),
  'local-proxy': BrandMark(
    id: 'local-proxy',
    asset: 'assets/brands/vendor/local-proxy.svg',
    monogram: 'LP',
    colorHex: '#64748B',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
  'relay-custom': BrandMark(
    id: 'relay-custom',
    asset: 'assets/brands/vendor/relay-custom.svg',
    monogram: 'RC',
    colorHex: '#0EA5E9',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
  'unknown': BrandMark(
    id: 'unknown',
    asset: 'assets/brands/vendor/unknown.svg',
    monogram: '?',
    colorHex: '#94A3B8',
    fallback: true,
    sourceType: 'generated-fallback',
  ),
};

/// Resolves a harness id (built-in or custom) to its [BrandMark].
///
/// Unknown or custom harness ids fall back to the generic-hook mark (a generated
/// generic tile), so this function never returns null.
BrandMark brandForHarness(String id) =>
    harnessBrands[id] ?? harnessBrands['generic-hook']!;

/// Resolves a vendor id to its [BrandMark].
///
/// Unknown vendor ids fall back to the unknown mark (a generated neutral tile),
/// so this function never returns null. Use [brandForVendorOrNull] for a strict lookup.
BrandMark brandForVendor(String id) =>
    vendorBrands[id] ?? vendorBrands['unknown']!;

/// Exact harness lookup: returns null when [id] is not a built-in harness id.
BrandMark? brandForHarnessOrNull(String id) => harnessBrands[id];

/// Exact vendor lookup: returns null when [id] is not a built-in vendor id.
BrandMark? brandForVendorOrNull(String id) => vendorBrands[id];
