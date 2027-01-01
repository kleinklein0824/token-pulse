# Brand Logo Assets — Sources, Licenses & Normalization Notes

**Retrieval date:** 2027-01-01 (all URLs below were fetched on 2027-01-01; raw.githubusercontent.com URLs use `HEAD`, i.e. the default branch at that date).
**Scope:** `apps/ios_flutter/assets/brands/` and the matching Dart metadata in `apps/ios_flutter/lib/brand/brand_registry.dart`.
**Coverage:** 64 marks — 36 harness ids from `packages/shared/src/constants.ts` (HARNESS_CATALOG) and 28 vendor ids from `packages/shared/src/vendors.ts` (BUILTIN_VENDORS). Files: 57 SVG + 7 PNG.

## Source types (`sourceType` in manifest.json)

| sourceType | Count | Meaning |
|---|---|---|
| `official` | 22 | File fetched from the owning project's GitHub repository (`raw.githubusercontent.com/<owner>/<repo>/HEAD/<path>`) or the owning product's official website / official CDN. Normalized for flutter_svg only; no symbol redrawn. |
| `third-party-index` | 35 | Brand glyph taken from a community-maintained icon index: **Simple Icons** (npm `simple-icons` 16.42.0, plus legacy `13` for OpenAI because the mark was withdrawn from newer releases) or **LobeHub Icons** (npm `@lobehub/icons-static-svg` 1.107.0). The glyphs are the respective brands' marks as curated by those indexes — treat them as third-party copies, not as files downloaded from the brand. |
| `generated-fallback` | 7 | No usable official/indexed logo was adopted. A simple monogram tile was generated (64×64 SVG: rounded square in `color`, white stroke letter paths, no fonts, no `<text>`). `fallback: true`. **These are not official logos.** |

**Important:** every brand name, logo and trademark remains the property of its owner (Anthropic, OpenAI, Google, Microsoft, Amazon, OpenRouter, Together AI, Fireworks AI, Groq, DeepSeek, Moonshot AI, MiniMax, xAI, Zhipu/Z.ai, Alibaba/Alibaba Cloud, ByteDance/TRAE, Tencent/CodeBuddy, WorkBuddy, Baidu, GitHub, Cursor/Anysphere, Cognition/Windsurf, Zed Industries, AWS/Kiro, SST/OpenCode, Cline, Roo Code, Kilo Code, Aider, Block/Goose, Sourcegraph/Amp, Charm/Crush, All Hands AI/OpenHands, Continue, Factory AI, Augment Code, Command Code, OpenDesign, ggml/llama.cpp, Mistral AI, Ollama, LM Studio, etc.). They are used **for identification/nominative purposes only** in the TokenPulse UI — no endorsement or partnership is implied. Before any public/commercial redistribution, review each owner's brand/trademark guidelines; if an owner disallows a usage, replace or remove that asset. The "official" label describes provenance of the file, not a license grant.

**Package licenses:** `simple-icons` — CC0-1.0 (covers the package; symbols remain trademarks of their owners). `@lobehub/icons-static-svg` — MIT (same caveat). Files taken from GitHub repositories remain under those repositories' licenses.

## Normalization (what changed vs. the fetched source)

- Every SVG was rewritten as **one self-contained root** `<svg xmlns="http://www.w3.org/2000/svg" viewBox="…" width="…" height="…">` with explicit fills. The package sources' `width="1em" height="1em"` and inline `style` attributes were dropped; `currentColor` was replaced by a concrete brand hex; trailing `<style>@media (prefers-color-scheme…)` blocks and outer wrapper `<svg>` elements were removed (opencode, factory-droid, augment); favicon `<style>` blocks were inlined as fill attributes; `clip-path` references and their now-unused `<clipPath>` defs were removed where the clip was the full canvas rectangle (continue) or where the clip had no matching def (factory-droid); `<!DOCTYPE>`, `<?xml?>`, comments and `<metadata>` were stripped (aider, command-code).
- Recoloring for visibility on light tiles: OpenHands `fill="white"` → `#111827`; Roo Code `currentColor` → `#111827`; Augment paths #000000; WorkBuddy → `#0EC8A9`; grok/xai → `#000000`; groq → `#F55036`.
- **Raster PNGs** (no modification unless noted): `antigravity.png` 276×276 original; `crush.png` 512×512 original; `iflow-cli.png` 72×72 original; `kiro.png` downscaled 2048→512; `lingma.png` 134×133 original; `opendesign-go.png` 180×180 apple-touch-icon original; `deepseek-harness.png` downscaled 1024→256 from the installed DeepSeek Harness desktop app icon (`E:\DeepSeek Harness\resources\icon.png` on this workstation; dark whale on light rounded tile).
- `iflow-cli.png` and `lingma.png` are hosted on Alibaba's own CDN (`img.alicdn.com`, image URLs extracted from the products' official pages/assets). `openhands.svg`, `continue.svg`, `augment.svg`, `factory-droid.svg` carry non-square or small viewBoxes and are rendered with `BoxFit.contain`.

### Selection notes / rejected candidates
- **amp (harness):** Simple Icons' `amp` is AMP / amp.dev, **not** Sourcegraph Amp. Used LobeHub `amp-color` (#F34E3F).
- **workbuddy:** official `logo.svg` (40×40) uses `filter` + gradients (flutter_svg risk); the pure-path LobeHub `workbuddy` glyph was recolored to WorkBuddy's official teal #0EC8A9 (official gradient stops: #0EC8A9 → #01C886).
- **zhipu:** LobeHub/simple-icons `zdotai` (Z.ai glyph; index metadata lists source `https://z-cdn.chatglm.cn/z-ai/static/logo.svg`). The raw official `zai-logo.svg` (30×30, Illustrator CSS-class styles) is harder for flutter_svg, so the indexed vector was used.
- **openai:** removed from recent Simple Icons releases; fetched `simple-icons@13/icons/openai.svg` from jsDelivr (CC0 package), rendered in #412991.
- **opencode:** official `mark.svg` is the dark-square favicon-style mark (#131010, grey + white paths), not the light monochrome outline.
- **cline / roo-code / goose / kilo-code / aider / continue / factory-droid / augment / command-code / qoder-cli / zed / qwen-code / local-llamacpp:** official repository or website favicon/logo files (see table). Roo Code is the kangaroo silhouette (106×69, transparent, recolored #111827).
- **deepseek-harness:** icon comes from the DeepSeek Harness desktop application installed on this machine (no public repository URL found for the app icon); it is the official app icon of the product. DeepSeek vendor uses Simple Icons `deepseek` (#5786FE).
- **antigravity:** official site PNG (colorful arch); the site's favicon.svg uses mask/filter and was not used.
- **magpie:** `magpie.im` is an unrelated marketing company — deliberately **not** used; magpie is an internal local gateway in `vendors.ts`.
- **d1:** third-party New API relay (`d1api.xin`) — site favicon not used; generated monogram.
- **comate:** `comate.baidu.com` is a Next.js app that only exposes a site `favicon.ico`; no standalone official logo file was retrievable at probe time → generated monogram in Baidu blue.
- **openrouter / together / fireworks / groq / xai / vertex / azure / bedrock / bailian-token-plan / mistral / google / minimax / moonshot / alibaba / ollama / lmstudio / anthropic / cursor-cli / windsurf / minimax (harness) / claude-code / codex / gemini-cli / grok-cli / copilot-cli / kimi-code / trae-cli / codebuddy / codegeex:** LobeHub / Simple Icons index vectors (see per-item URLs below).

## Generated fallbacks (7)

| id | type | monogram | color | reason |
|---|---|---|---|---|
| comate | harness | CM | #2932E1 | Official site exposes only favicon.ico; no standalone official logo file found. Baidu-blue placeholder. |
| generic-hook | harness | GH | #64748B | Functional adapter category, no commercial brand. |
| d1 | vendor | D1 | #F97316 | Third-party relay; no official brand asset adopted. |
| magpie | vendor | MG | #7C3AED | Internal local gateway; magpie.im is an unrelated company (rejected). |
| local-proxy | vendor | LP | #64748B | Functional category. |
| relay-custom | vendor | RC | #0EA5E9 | Functional category. |
| unknown | vendor | ? | #94A3B8 | Placeholder for unknown vendors. |

Fallback SVGs are plain path/stroke tiles (no text elements), so they render identically in flutter_svg and in browsers; the UI may also skip them and draw `BrandMark.monogram` + `BrandMark.argb` itself.

## Display guidance (suggested)

- Harness list / vendor matrix leading mark: **20–24 logical px** inside a 32 px (radius 8) container; detail/header 40–56 px. All assets use `BoxFit.contain`; wide/tall marks (roo-code, openhands, opencode, aider, command-code) rely on contain.
- SVGs are single-color or self-colored vectors; PNGs keep their baked colours. Dark monochrome marks (cursor-cli, grok-cli, xai, moonshot, ollama, lmstudio, openrouter grey, workbuddy/grok recolored) look best on a light tile or on a neutral surface; alternatively render the monogram tile with `mark.argb`.
- When a file fails to load or `mark.fallback == true`, draw a rounded square `Color(mark.argb)` with `mark.monogram` centered in white.

## Flutter wiring (not edited here — lead owns pubspec)

```yaml
# apps/ios_flutter/pubspec.yaml
dependencies:
  flutter_svg: ^2.x   # add per lead
flutter:
  assets:
    - assets/brands/harness/
    - assets/brands/vendor/
```

```dart
// apps/ios_flutter/lib/brand/brand_registry.dart  (pure Dart, no imports)
class BrandMark {
  const BrandMark({required this.asset, required this.monogram, required this.colorHex,
                   required this.fallback, this.id = '', this.sourceType = ''});
  final String id; final String asset; final String monogram; final String colorHex;
  final bool fallback; final String sourceType;
  bool get isSvg => asset.endsWith('.svg');
  int get argb => 0xFF000000 | int.parse(colorHex.substring(1), radix: 16);
}
const Map<String, BrandMark> harnessBrands;  // 36 entries
const Map<String, BrandMark> vendorBrands;   // 28 entries
BrandMark brandForHarness(String id);        // unknown → harnessBrands['generic-hook']! (never null)
BrandMark brandForVendor(String id);         // unknown → vendorBrands['unknown']! (never null)
BrandMark? brandForHarnessOrNull(String id); // strict
BrandMark? brandForVendorOrNull(String id);  // strict
```

Asset keys in the registry and manifest are **relative to `apps/ios_flutter/`** (for example `assets/brands/harness/claude-code.svg`), matching Flutter's `AssetBundle` keys for the directory entries above.

## Validation performed (2027-01-01)

- **XML well-formedness:** 57/57 SVG files parsed successfully with .NET `XmlDocument.LoadXml`; every root element is `<svg>` with `xmlns` and `viewBox`.
- **Safety scan (all 64 files, SVGs byte-scanned):** zero matches for `<script`, `href=`/`xlink:href=`, `<image`, `<foreignObject`, `<text`, `<filter`, `<mask`, `<style`, inline `style=`/`class=` attributes, `currentColor`, `<!DOCTYPE`, `<!ENTITY`, `javascript:`, or external `url(http…)`. Exactly one `<svg>` root per file.
- **Coverage cross-check:** 36/36 ids in `packages/shared/src/constants.ts` and 28/28 vendor ids in `packages/shared/src/vendors.ts` are present; all 64 manifest asset paths exist on disk; all 64 registry `asset` values match manifest and exist on disk.
- **Visual QA:** contact sheets built with resvg (@resvg/resvg-js) + sharp rendered every one of the 64 marks; manually inspected. The two sheets used during QA were scratch files outside the repository (not shipped).

## Per-item provenance

| id | type | sourceType | fallback | asset key (relative to apps/ios_flutter/) | color | monogram | source URL |
|---|---|---|---|---|---|---|---|
| claude-code | harness | third-party-index | no | `assets/brands/harness/claude-code.svg` | #D97757 | CC | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/claudecode-color.svg |
| codex | harness | third-party-index | no | `assets/brands/harness/codex.svg` | #3941FF | CX | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/codex-color.svg |
| gemini-cli | harness | third-party-index | no | `assets/brands/harness/gemini-cli.svg` | #4285F4 | GC | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/geminicli-color.svg |
| grok-cli | harness | third-party-index | no | `assets/brands/harness/grok-cli.svg` | #000000 | GK | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/grok.svg |
| copilot-cli | harness | third-party-index | no | `assets/brands/harness/copilot-cli.svg` | #8C48FF | CP | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/copilot-color.svg |
| cursor-cli | harness | third-party-index | no | `assets/brands/harness/cursor-cli.svg` | #000000 | CU | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/cursor.svg |
| antigravity | harness | official | no | `assets/brands/harness/antigravity.png` | #4285F4 | AG | https://antigravity.google/assets/image/antigravity-logo.png |
| windsurf | harness | third-party-index | no | `assets/brands/harness/windsurf.svg` | #0B100F | WS | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/windsurf.svg |
| zed | harness | official | no | `assets/brands/harness/zed.svg` | #084CCF | ZD | https://raw.githubusercontent.com/zed-industries/zed/HEAD/assets/images/zed_logo.svg |
| kiro | harness | official | no | `assets/brands/harness/kiro.png` | #8E48FE | KI | https://raw.githubusercontent.com/kirodotdev/Kiro/HEAD/assets/kiro-icon.png |
| opencode | harness | official | no | `assets/brands/harness/opencode.svg` | #131010 | OC | https://raw.githubusercontent.com/sst/opencode/HEAD/packages/identity/mark.svg |
| cline | harness | official | no | `assets/brands/harness/cline.svg` | #1C1C24 | CL | https://raw.githubusercontent.com/cline/cline/HEAD/apps/cline-hub/src/webview/public/icon.svg |
| roo-code | harness | official | no | `assets/brands/harness/roo-code.svg` | #111827 | RC | https://raw.githubusercontent.com/RooCodeInc/Roo-Code/HEAD/src/assets/images/roo-logo.svg |
| kilo-code | harness | official | no | `assets/brands/harness/kilo-code.svg` | #FAF74F | KC | https://raw.githubusercontent.com/Kilo-Org/kilocode/HEAD/packages/kilo-console/public/kilo-logo.svg |
| aider | harness | official | no | `assets/brands/harness/aider.svg` | #000000 | AI | https://raw.githubusercontent.com/Aider-AI/aider/HEAD/aider/website/assets/icons/safari-pinned-tab.svg |
| goose | harness | official | no | `assets/brands/harness/goose.svg` | #3ECC5F | GS | https://raw.githubusercontent.com/block/goose/HEAD/documentation/static/img/logo.svg |
| amp | harness | third-party-index | no | `assets/brands/harness/amp.svg` | #F34E3F | AM | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/amp-color.svg |
| crush | harness | official | no | `assets/brands/harness/crush.png` | #6B50FF | CR | https://raw.githubusercontent.com/charmbracelet/crush/HEAD/internal/ui/notification/crush-icon.png |
| openhands | harness | official | no | `assets/brands/harness/openhands.svg` | #111827 | OH | https://raw.githubusercontent.com/All-Hands-AI/OpenHands/HEAD/src/assets/branding/openhands-logo.svg |
| continue | harness | official | no | `assets/brands/harness/continue.svg` | #33333B | CT | https://raw.githubusercontent.com/continuedev/continue/HEAD/extensions/intellij/src/main/resources/META-INF/pluginIcon.svg |
| factory-droid | harness | official | no | `assets/brands/harness/factory-droid.svg` | #020202 | FD | https://factory.ai/favicon.svg |
| augment | harness | official | no | `assets/brands/harness/augment.svg` | #000000 | AU | https://www.augmentcode.com/favicon.svg |
| command-code | harness | official | no | `assets/brands/harness/command-code.svg` | #000000 | CC | https://commandcode.ai/favicon/2024/safari-pinned-tab.svg |
| deepseek-harness | harness | official | no | `assets/brands/harness/deepseek-harness.png` | #4D6BFE | DS | app-bundle://DeepSeek Harness/resources/icon.png |
| kimi-code | harness | third-party-index | no | `assets/brands/harness/kimi-code.svg` | #1783FF | KM | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/kimi-color.svg |
| minimax | harness | third-party-index | no | `assets/brands/harness/minimax.svg` | #E73562 | MM | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/minimax.svg |
| qwen-code | harness | official | no | `assets/brands/harness/qwen-code.svg` | #082DFF | QW | https://raw.githubusercontent.com/QwenLM/qwen-code/HEAD/packages/desktop/bootstrap/qwen-code-logo.svg |
| iflow-cli | harness | official | no | `assets/brands/harness/iflow-cli.png` | #6E7BFF | IF | https://img.alicdn.com/imgextra/i4/O1CN01yBfg3x1iNi4YggwIt_!!6000000004401-2-tps-72-72.png |
| qoder-cli | harness | official | no | `assets/brands/harness/qoder-cli.svg` | #0F0D0C | QD | https://qoder.com/favIcon.svg |
| trae-cli | harness | third-party-index | no | `assets/brands/harness/trae-cli.svg` | #32F08C | TR | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/trae-color.svg |
| codebuddy | harness | third-party-index | no | `assets/brands/harness/codebuddy.svg` | #6C4DFF | CB | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/codebuddy-color.svg |
| workbuddy | harness | third-party-index | no | `assets/brands/harness/workbuddy.svg` | #0EC8A9 | WB | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/workbuddy.svg |
| lingma | harness | official | no | `assets/brands/harness/lingma.png` | #6649F1 | LM | https://img.alicdn.com/imgextra/i1/O1CN01BN6Jtc1lCfJNviV7H_!!6000000004783-2-tps-134-133.png |
| codegeex | harness | third-party-index | no | `assets/brands/harness/codegeex.svg` | #00BFFF | CG | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/codegeex-color.svg |
| comate | harness | generated-fallback | yes | `assets/brands/harness/comate.svg` | #2932E1 | CM | generated-fallback |
| generic-hook | harness | generated-fallback | yes | `assets/brands/harness/generic-hook.svg` | #64748B | GH | generated-fallback |
| anthropic | vendor | third-party-index | no | `assets/brands/vendor/anthropic.svg` | #191919 | AN | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/anthropic.svg |
| openai | vendor | third-party-index | no | `assets/brands/vendor/openai.svg` | #412991 | OA | https://cdn.jsdelivr.net/npm/simple-icons@13/icons/openai.svg |
| google | vendor | third-party-index | no | `assets/brands/vendor/google.svg` | #4285F4 | G | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/google-color.svg |
| vertex | vendor | third-party-index | no | `assets/brands/vendor/vertex.svg` | #669DF6 | VX | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/vertexai-color.svg |
| azure | vendor | third-party-index | no | `assets/brands/vendor/azure.svg` | #0078D4 | AZ | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/azure-color.svg |
| bedrock | vendor | third-party-index | no | `assets/brands/vendor/bedrock.svg` | #3D8FFF | BR | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/bedrock-color.svg |
| openrouter | vendor | third-party-index | no | `assets/brands/vendor/openrouter.svg` | #94A3B8 | OR | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/openrouter.svg |
| together | vendor | third-party-index | no | `assets/brands/vendor/together.svg` | #EF2CC1 | TG | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/together-color.svg |
| fireworks | vendor | third-party-index | no | `assets/brands/vendor/fireworks.svg` | #5019C5 | FW | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/fireworks-color.svg |
| groq | vendor | third-party-index | no | `assets/brands/vendor/groq.svg` | #F55036 | GQ | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/groq.svg |
| deepseek | vendor | third-party-index | no | `assets/brands/vendor/deepseek.svg` | #5786FE | DS | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/deepseek.svg |
| moonshot | vendor | third-party-index | no | `assets/brands/vendor/moonshot.svg` | #000000 | MS | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/moonshotai.svg |
| minimax | vendor | third-party-index | no | `assets/brands/vendor/minimax.svg` | #E73562 | MM | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/minimax.svg |
| xai | vendor | third-party-index | no | `assets/brands/vendor/xai.svg` | #000000 | XA | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/xai.svg |
| zhipu | vendor | third-party-index | no | `assets/brands/vendor/zhipu.svg` | #2D2D2D | ZP | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/zdotai.svg |
| alibaba | vendor | third-party-index | no | `assets/brands/vendor/alibaba.svg` | #FF6A00 | AL | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/alibabacloud.svg |
| bailian-token-plan | vendor | third-party-index | no | `assets/brands/vendor/bailian-token-plan.svg` | #615CED | BL | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/bailian-color.svg |
| d1 | vendor | generated-fallback | yes | `assets/brands/vendor/d1.svg` | #F97316 | D1 | generated-fallback |
| opendesign-go | vendor | official | no | `assets/brands/vendor/opendesign-go.png` | #1C3528 | OD | https://go.opendesign.cn/apple-touch-icon.png |
| workbuddy | vendor | third-party-index | no | `assets/brands/vendor/workbuddy.svg` | #0EC8A9 | WB | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/workbuddy.svg |
| magpie | vendor | generated-fallback | yes | `assets/brands/vendor/magpie.svg` | #7C3AED | MG | generated-fallback |
| local-llamacpp | vendor | official | no | `assets/brands/vendor/local-llamacpp.svg` | #111111 | LL | https://raw.githubusercontent.com/ggml-org/llama.cpp/HEAD/ui/lib/ui/static/favicon.svg |
| mistral | vendor | third-party-index | no | `assets/brands/vendor/mistral.svg` | #FA500F | MI | https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons/mistral-color.svg |
| local-ollama | vendor | third-party-index | no | `assets/brands/vendor/local-ollama.svg` | #000000 | OL | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/ollama.svg |
| local-lmstudio | vendor | third-party-index | no | `assets/brands/vendor/local-lmstudio.svg` | #000000 | LM | https://cdn.jsdelivr.net/npm/simple-icons@16.42.0/icons/lmstudio.svg |
| local-proxy | vendor | generated-fallback | yes | `assets/brands/vendor/local-proxy.svg` | #64748B | LP | generated-fallback |
| relay-custom | vendor | generated-fallback | yes | `assets/brands/vendor/relay-custom.svg` | #0EA5E9 | RC | generated-fallback |
| unknown | vendor | generated-fallback | yes | `assets/brands/vendor/unknown.svg` | #94A3B8 | ? | generated-fallback |
## Notes on the table
- `source URL` for `generated-fallback` entries is the literal string `generated-fallback` (no remote file).
- `deepseek-harness` source is `app-bundle://DeepSeek Harness/resources/icon.png` (local installed desktop app; see above).
- Simple Icons source URLs are the jsDelivr CDN paths of the npm packages; the Simple Icons project itself is https://simpleicons.org. LobeHub index package: https://www.npmjs.com/package/@lobehub/icons-static-svg (project: https://github.com/lobehub/lobe-icons).
- Simple Icons metadata `source` fields consulted for: anthropic, claudecode, cline, opencode, zedindustries, kimi/moonshotai (moonshotai.github.io/Branding-Guide), minimax (MiniMax-AI GitHub), deepseek, qwen, trae, codebuddy, alibabacloud, googlegemini/google/googlecloud, openrouter, mistralai, ollama, lmstudio, githubcopilot, cursor, windsurf, zdotai (z-cdn.chatglm.cn/z-ai/static/logo.svg), baidu, bytedance.
- The one-off fetch/normalization scripts and the original fetched files lived outside the repository (scratch) and are not shipped; this document records every source URL so assets can be re-fetched.
