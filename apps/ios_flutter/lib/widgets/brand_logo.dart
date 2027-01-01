import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../brand/brand_registry.dart';
import '../core/theme/app_theme.dart';

/// Rounded brand mark tile used across the harness list, model/vendor cards
/// and detail headers. Official/third-party logos render from bundled assets
/// (SVG via flutter_svg, PNG via Image.asset); generated fallback marks render
/// a brand-coloured monogram tile. Any asset load failure degrades to the
/// same monogram so a missing file never breaks a row.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    required this.mark,
    this.size = 28,
    this.tile = true,
    this.semanticLabel,
  });

  /// Convenience wrapper for a harness catalog id.
  factory BrandLogo.harness(String harnessId, {Key? key, double size = 28, bool tile = true}) =>
      BrandLogo(key: key, mark: brandForHarness(harnessId), size: size, tile: tile);

  /// Convenience wrapper for a provider vendor slug.
  factory BrandLogo.vendor(String vendorId, {Key? key, double size = 28, bool tile = true}) =>
      BrandLogo(key: key, mark: brandForVendor(vendorId), size: size, tile: tile);

  final BrandMark mark;
  final double size;
  final bool tile;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final brand = Color(mark.argb);
    final monogram = _MonogramTile(mark: mark, size: size, brand: brand);
    if (mark.fallback) {
      return Semantics(
        label: semanticLabel ?? '${mark.id} 标志',
        image: true,
        child: ExcludeSemantics(child: monogram),
      );
    }
    final glyphSize = size * 0.64;
    final Widget glyph;
    if (mark.isSvg) {
      glyph = SvgPicture.asset(
        mark.asset,
        width: glyphSize,
        height: glyphSize,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => SizedBox(width: glyphSize, height: glyphSize),
        errorBuilder: (_, _, _) => _MonogramGlyph(mark: mark, size: size, brand: brand, onBrand: false),
      );
    } else {
      glyph = Image.asset(
        mark.asset,
        width: glyphSize,
        height: glyphSize,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _MonogramGlyph(mark: mark, size: size, brand: brand, onBrand: false),
      );
    }
    final background = isDark ? const Color(0xFFF4F6FA) : const Color(0xFFFFFFFF);
    final border = isDark ? Colors.white.withValues(alpha: 0.10) : palette.hairline;
    final child = tile
        ? Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(size * 0.28),
              border: Border.all(color: border, width: 0.8),
            ),
            child: glyph,
          )
        : SizedBox(width: size, height: size, child: Center(child: glyph));
    return Semantics(
      label: semanticLabel ?? '${mark.id} 标志',
      image: true,
      child: ExcludeSemantics(child: child),
    );
  }
}

/// Solid brand-colour tile with the monogram, used for generated fallback
/// marks (unknown/relay/custom vendors, generic hook harness).
class _MonogramTile extends StatelessWidget {
  const _MonogramTile({required this.mark, required this.size, required this.brand});

  final BrandMark mark;
  final double size;
  final Color brand;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: brand,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
      ),
      child: _MonogramGlyph(mark: mark, size: size, brand: brand, onBrand: true),
    );
  }
}

class _MonogramGlyph extends StatelessWidget {
  const _MonogramGlyph({required this.mark, required this.size, required this.brand, required this.onBrand});

  final BrandMark mark;
  final double size;
  final Color brand;
  final bool onBrand;

  @override
  Widget build(BuildContext context) {
    final text = mark.monogram.isEmpty ? '?' : mark.monogram;
    final Color color;
    if (onBrand) {
      color = brand.computeLuminance() > 0.55 ? const Color(0xFF101418) : Colors.white;
    } else {
      color = brand.computeLuminance() > 0.55 ? const Color(0xFF101418) : brand;
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * (text.length > 1 ? 0.36 : 0.5),
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: color,
          height: 1.0,
        ),
      ),
    );
  }
}
