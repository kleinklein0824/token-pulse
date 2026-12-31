import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../features/theme/theme_workbench.dart';

/// Circular glass action that opens the theme workbench (built-in presets and
/// the custom palette editor). The button itself only depends on the active
/// [AppPalette], so it can be placed on any page, header or detail view.
class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key, this.size = 42});

  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final radius = size / 2;
    return Semantics(
      button: true,
      label: '主题与调色盘',
      child: Tooltip(
        message: '主题与调色盘',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: () => showThemeWorkbench(context),
            child: Ink(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: palette.heroFill,
                border: Border.all(color: palette.glassBorder, width: 1),
                boxShadow: <BoxShadow>[BoxShadow(color: palette.glassShadow, blurRadius: 12, offset: const Offset(0, 4))],
              ),
              child: Center(
                child: Container(
                  width: size * 0.54,
                  height: size * 0.54,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: palette.accentGradient)),
                  child: Icon(Icons.palette_outlined, size: size * 0.34, color: palette.onAccent),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
