import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_presets.dart';

/// HSV colour picker used by the custom palette editor. Returns the chosen
/// opaque [Color] from `showDialog<Color>` (null when cancelled).
class ColorPickerDialog extends StatefulWidget {
  const ColorPickerDialog({
    super.key,
    required this.initial,
    required this.title,
  });

  final Color initial;
  final String title;

  @override
  State<ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;
  String? _error;

  static const List<Color> _swatches = <Color>[
    Color(0xFFFF2E93),
    Color(0xFFFF6EB8),
    Color(0xFF38D6F5),
    Color(0xFFA78BFA),
    Color(0xFFFF8A70),
    Color(0xFFFFC15A),
    Color(0xFF4ED6A6),
    Color(0xFF0A7F8C),
    Color(0xFF0C1B26),
    Color(0xFFF8F1F5),
  ];

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial.withValues(alpha: 1.0));
    _hex = TextEditingController(text: colorToHex(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _setHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _error = null;
      _hex.text = colorToHex(next.toColor());
    });
  }

  void _apply() {
    final parsed = parseHexColor(_hex.text);
    if (parsed == null) {
      setState(() => _error = '请输入 6 位 HEX 颜色，例如 #FF2E93');
      return;
    }
    Navigator.of(context).pop(parsed.withValues(alpha: 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = _hsv.toColor();
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final compactHeight =
        MediaQuery.sizeOf(context).height < 620 || keyboardOpen;
    return Dialog(
      key: const ValueKey<String>('color-picker'),
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: 22,
        vertical: keyboardOpen ? 8 : 20,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: palette.glassBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '调整颜色',
                                style: context.texts.labelSmall?.copyWith(
                                  color: palette.onMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.texts.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const ValueKey<String>('color-picker-close'),
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 19,
                            color: palette.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Text(
                        colorToHex(color),
                        style: context.mono.copyWith(
                          color: readableOn(color),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SaturationValuePad(
                      hsv: _hsv,
                      onChanged: _setHsv,
                      height: compactHeight ? 112 : _SaturationValuePad._height,
                    ),
                    const SizedBox(height: 12),
                    _HueSlider(
                      hue: _hsv.hue,
                      onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final swatch in _swatches)
                          _SwatchDot(
                            color: swatch,
                            selected: color.toARGB32() == swatch.toARGB32(),
                            onTap: () => _setHsv(HSVColor.fromColor(swatch)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey<String>('color-hex-field'),
                      controller: _hex,
                      maxLength: 9,
                      textCapitalization: TextCapitalization.characters,
                      style: context.mono.copyWith(
                        color: palette.ink,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: 'HEX',
                        hintText: '#FF2E93',
                        counterText: '',
                        errorText: _error,
                        prefixIcon: Icon(
                          Icons.tag_rounded,
                          size: 16,
                          color: palette.onMuted,
                        ),
                      ),
                      onSubmitted: (_) => _apply(),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('color-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey<String>('color-apply'),
                      onPressed: _apply,
                      child: const Text('应用颜色'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaturationValuePad extends StatelessWidget {
  const _SaturationValuePad({
    required this.hsv,
    required this.onChanged,
    required this.height,
  });

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  final double height;

  static const double _height = 148;
  static const double _thumb = 20;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final pureHue = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
        final padHeight = height;
        void handle(Offset local) {
          final saturation = (local.dx / width).clamp(0.0, 1.0).toDouble();
          final value = (1.0 - local.dy / padHeight).clamp(0.0, 1.0).toDouble();
          onChanged(hsv.withSaturation(saturation).withValue(value));
        }

        return SizedBox(
          height: padHeight,
          child: GestureDetector(
            key: const ValueKey<String>('color-sv-pad'),
            behavior: HitTestBehavior.opaque,
            onPanDown: (details) => handle(details.localPosition),
            onPanUpdate: (details) => handle(details.localPosition),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[Colors.white, pureHue],
                        ),
                      ),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Colors.transparent, Colors.black],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (hsv.saturation * width - _thumb / 2)
                        .clamp(0.0, width - _thumb)
                        .toDouble(),
                    top: ((1 - hsv.value) * padHeight - _thumb / 2)
                        .clamp(0.0, padHeight - _thumb)
                        .toDouble(),
                    child: Container(
                      width: _thumb,
                      height: _thumb,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hsv.toColor(),
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  static const double _height = 26;
  static const double _thumb = 22;
  static const List<Color> _rainbow = <Color>[
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void handle(Offset local) {
          final next = (local.dx / width * 360.0).clamp(0.0, 359.99).toDouble();
          onChanged(next);
        }

        final thumbLeft = (hue / 360.0 * width - _thumb / 2)
            .clamp(0.0, width - _thumb)
            .toDouble();
        return SizedBox(
          height: _height,
          child: GestureDetector(
            key: const ValueKey<String>('color-hue-slider'),
            behavior: HitTestBehavior.opaque,
            onPanDown: (details) => handle(details.localPosition),
            onPanUpdate: (details) => handle(details.localPosition),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 5,
                  height: 16,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      gradient: const LinearGradient(colors: _rainbow),
                    ),
                  ),
                ),
                Positioned(
                  left: thumbLeft,
                  child: Container(
                    width: _thumb,
                    height: _thumb,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hex = colorToHex(color);
    return Semantics(
      button: true,
      selected: selected,
      label: '色板 $hex',
      child: Tooltip(
        message: hex,
        child: GestureDetector(
          key: ValueKey<String>('color-swatch-${hex.substring(1)}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(
                color: selected ? palette.accent : palette.glassBorder,
                width: selected ? 2.4 : 1.2,
              ),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: palette.accent.withValues(alpha: 0.35),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
