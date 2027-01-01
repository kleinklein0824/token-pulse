import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_presets.dart';
import '../../providers/theme_provider.dart';
import '../../widgets/glass_card.dart';
import 'color_picker_dialog.dart';

/// Custom palette section of the theme workbench: starts / activates a custom
/// palette, lets the user rebuild it from any built-in preset, and lists the
/// nine editable colour roles. Every edit applies and persists immediately.
class CustomPaletteEditor extends ConsumerWidget {
  const CustomPaletteEditor({
    super.key,
    required this.state,
    required this.platformBrightness,
  });

  final ThemeState state;
  final Brightness platformBrightness;

  Future<void> _pickColor(
    BuildContext context,
    WidgetRef ref,
    ThemeSpec spec,
    ThemeToken token,
  ) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (dialogContext) =>
          ColorPickerDialog(initial: spec.colorOf(token), title: token.label),
    );
    if (picked == null) return;
    final latest = ref.read(themeProvider).custom ?? spec;
    await ref
        .read(themeProvider.notifier)
        .updateCustom(latest.withToken(token, picked));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final custom = state.isCustomActive ? state.custom : null;
    if (custom == null) {
      final hasSaved = state.custom != null;
      return GlassCard(
        tier: GlassTier.inset,
        borderRadius: 18,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.accent.withValues(alpha: 0.14),
                    border: Border.all(
                      color: palette.accent.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Icon(
                    Icons.palette_outlined,
                    size: 19,
                    color: palette.accent,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '我的调色盘',
                        style: context.texts.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasSaved
                            ? '已保存一套自定义配色，随时可以重新启用'
                            : '从当前配色出发，自由调整 9 个颜色角色',
                        style: context.texts.labelSmall?.copyWith(
                          color: palette.onMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey<String>('theme-enter-custom'),
              onPressed: () async {
                await ref
                    .read(themeProvider.notifier)
                    .activateCustom(platformBrightness: platformBrightness);
              },
              style: FilledButton.styleFrom(minimumSize: const Size(44, 46)),
              icon: Icon(
                hasSaved ? Icons.palette_rounded : Icons.tune_rounded,
                size: 17,
              ),
              label: Text(hasSaved ? '启用我的调色盘' : '开始自定义调色盘'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '以预设为起点重建（会覆盖当前自定义颜色）',
          style: context.texts.labelSmall?.copyWith(
            color: palette.onMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final preset in builtInPresets)
              OutlinedButton.icon(
                key: ValueKey<String>('theme-seed-${preset.id.name}'),
                onPressed: () async {
                  await ref
                      .read(themeProvider.notifier)
                      .seedCustomFrom(preset.id);
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: palette.hairline),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: _PresetDot(colors: preset.swatches),
                label: Text(preset.name),
              ),
          ],
        ),
        const SizedBox(height: 12),
        GlassCard(
          tier: GlassTier.inset,
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            children: <Widget>[
              for (var i = 0; i < ThemeToken.values.length; i++) ...<Widget>[
                _TokenRow(
                  key: ValueKey<String>(
                    'theme-token-${ThemeToken.values[i].name}',
                  ),
                  token: ThemeToken.values[i],
                  color: custom.colorOf(ThemeToken.values[i]),
                  onTap: () =>
                      _pickColor(context, ref, custom, ThemeToken.values[i]),
                ),
                if (i < ThemeToken.values.length - 1)
                  Divider(height: 1, thickness: 1, color: palette.hairline),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.bolt_rounded, size: 14, color: palette.accent),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '修改即时应用并保存在本机；背景渐变、玻璃层、热力图与文字对比度会自动派生。',
                style: context.texts.labelSmall?.copyWith(
                  color: palette.onMuted,
                  height: 1.4,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PresetDot extends StatelessWidget {
  const _PresetDot({required this.colors});

  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors.length >= 2 ? colors.sublist(0, 2) : colors,
        ),
        border: Border.all(color: context.palette.glassBorder),
      ),
    );
  }
}

class _TokenRow extends StatelessWidget {
  const _TokenRow({
    super.key,
    required this.token,
    required this.color,
    required this.onTap,
  });

  final ThemeToken token;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '${token.label} ${colorToHex(color)}，点击调整',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 9, 2, 9),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: palette.ink.withValues(alpha: 0.18),
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: color.withValues(alpha: 0.32),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              token.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.texts.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                height: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            colorToHex(color),
                            style: context.mono.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: palette.inkSecondary,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: palette.onMuted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        token.hint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.labelSmall?.copyWith(
                          color: palette.onMuted,
                          fontSize: 10.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
