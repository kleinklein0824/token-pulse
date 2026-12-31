import 'package:flutter/material.dart';

/// Returns [style] with tabular (fixed-width) digits enabled. Every numeric
/// readout in the app goes through this so digits never jitter when updating.
TextStyle withTabularFigures(TextStyle? style) {
  final base = style ?? const TextStyle();
  final existing = base.fontFeatures ?? const <FontFeature>[];
  final others = existing.where((feature) => feature.feature != 'tnum').toList(growable: false);
  return base.copyWith(fontFeatures: <FontFeature>[const FontFeature.tabularFigures(), ...others]);
}

/// Text primitive that always renders digits with [FontFeature.tabularFigures].
class TabularNumber extends StatelessWidget {
  const TabularNumber(
    this.text, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.semanticsLabel,
  });

  final String text;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;
  final int maxLines;
  final TextOverflow overflow;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final effective = withTabularFigures(color == null ? base : base.copyWith(color: color));
    return Text(
      text,
      style: effective,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: false,
      semanticsLabel: semanticsLabel,
    );
  }
}
