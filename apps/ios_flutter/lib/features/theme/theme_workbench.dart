import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_presets.dart';
import '../../providers/theme_provider.dart';
import 'custom_palette_editor.dart';

/// Opens the theme workbench: a bottom sheet on phones and a centered dialog
/// on wide screens. Selection, custom palettes and live preview all come from
/// [themeProvider]; every change applies and persists immediately.
Future<void> showThemeWorkbench(BuildContext context) async {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  final barrier = Colors.black.withValues(alpha: 0.58);
  if (wide) {
    await showDialog<void>(
      context: context,
      barrierColor: barrier,
      builder: (dialogContext) {
        final size = MediaQuery.sizeOf(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: size.height * 0.88,
            ),
            child: const _ThemeWorkbenchBody(roundedTop: false),
          ),
        );
      },
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: barrier,
    builder: (sheetContext) {
      final size = MediaQuery.sizeOf(sheetContext);
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.92),
          child: const _ThemeWorkbenchBody(roundedTop: true),
        ),
      );
    },
  );
}

class _ThemeWorkbenchBody extends ConsumerWidget {
  const _ThemeWorkbenchBody({required this.roundedTop});

  final bool roundedTop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final brightness = Theme.of(context).brightness;
    final state = ref.watch(themeProvider);
    final radius = roundedTop
        ? const BorderRadius.vertical(top: Radius.circular(28))
        : BorderRadius.circular(28);
    final base = Color.alphaBlend(
      palette.ink.withValues(alpha: 0.02),
      palette.surface,
    );
    final panel = Color.alphaBlend(
      palette.accent.withValues(alpha: 0.04),
      base,
    );
    return Material(
      key: const ValueKey<String>('theme-workbench'),
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: panel.withValues(alpha: 0.985),
          border: Border.all(color: palette.glassBorder, width: 1),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 42,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 9),
            if (roundedTop)
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.onMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 11, 10, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '主题与调色盘',
                          style: context.texts.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '预设一键切换 · 调色盘自由定义 · 实时保存',
                          style: context.texts.labelSmall?.copyWith(
                            color: palette.onMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('theme-close'),
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).maybePop(),
                    style: IconButton.styleFrom(
                      backgroundColor: palette.ink.withValues(alpha: 0.06),
                      foregroundColor: palette.inkSecondary,
                      fixedSize: const Size(36, 36),
                      minimumSize: const Size(36, 36),
                      padding: EdgeInsets.zero,
                      shape: const CircleBorder(),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                key: const ValueKey<String>('theme-workbench-scroll'),
                padding: EdgeInsets.fromLTRB(
                  18,
                  6,
                  18,
                  22 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _ThemePreviewCard(),
                    const SizedBox(height: 16),
                    const _SectionLabel(title: '预设配色', trailing: '点击即应用'),
                    const SizedBox(height: 8),
                    _PresetGrid(state: state, platformBrightness: brightness),
                    const SizedBox(height: 16),
                    _SectionLabel(
                      title: '自定义调色盘',
                      trailing: state.isCustomActive
                          ? '正在使用'
                          : (state.custom != null ? '已保存一套' : '9 个颜色角色'),
                    ),
                    const SizedBox(height: 8),
                    CustomPaletteEditor(
                      state: state,
                      platformBrightness: brightness,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Human readable label for the active theme state, shared with Settings.
String themeStateLabel(ThemeState state, Brightness resolved) {
  switch (state.preset) {
    case ThemePresetId.system:
      return '跟随系统 · ${resolved == Brightness.dark ? '深色' : '浅色'}';
    case ThemePresetId.porcelainFrost:
      return porcelainPreset.name;
    case ThemePresetId.obsidianGlass:
      return obsidianGlassPreset.name;
    case ThemePresetId.obsidianNeon:
      return obsidianNeonPreset.name;
    case ThemePresetId.custom:
      return '自定义调色盘';
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: <Widget>[
        Container(
          width: 3,
          height: 13,
          decoration: BoxDecoration(
            color: palette.accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.1,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            trailing,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: context.texts.labelSmall?.copyWith(
              color: palette.onMuted,
              fontSize: 10.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemePreviewCard extends ConsumerWidget {
  const _ThemePreviewCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(themeProvider);
    final label = themeStateLabel(state, Theme.of(context).brightness);
    const weights = <int>[46, 20, 28, 6];
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey<String>('theme-preview'),
        padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.backgroundGradient,
          ),
          border: Border.all(color: palette.glassBorder),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: palette.glassShadow,
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '实时预览',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: palette.onMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.ink.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: palette.accent,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '今日 Tokens',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: palette.onMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 7,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: <Widget>[
                          Text(
                            '128,430',
                            style: TextStyle(
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              height: 1.05,
                              letterSpacing: -0.9,
                              color: palette.ink,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '+12.4%',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: palette.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '估算花费 \$1.284 · 缓存命中率 68%',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: palette.onMuted,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: <Widget>[
                    for (var i = 0; i < 4; i++)
                      Expanded(
                        flex: weights[i],
                        child: Container(color: palette.chartSeries[i]),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 11),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '保存',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: palette.onAccent,
                      height: 1.2,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.hairline),
                  ),
                  child: Text(
                    '取消',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                      height: 1.2,
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.accentSecondary,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Output',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.chartSeries[2],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Cache',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetGrid extends ConsumerWidget {
  const _PresetGrid({required this.state, required this.platformBrightness});

  final ThemeState state;
  final Brightness platformBrightness;

  Future<void> _select(WidgetRef ref, ThemePresetId id) async {
    HapticFeedback.selectionClick();
    await ref
        .read(themeProvider.notifier)
        .selectPreset(id, platformBrightness: platformBrightness);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = state.preset;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final tileWidth = ((constraints.maxWidth - gap) / 2).floorToDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                SizedBox(
                  width: tileWidth,
                  child: _PresetTile(
                    key: const ValueKey<String>('theme-preset-system'),
                    name: '跟随系统',
                    subtitle: '浅色 / 深色自动切换',
                    selected: selected == ThemePresetId.system,
                    onTap: () => _select(ref, ThemePresetId.system),
                    preview: const _MiniSwatch(
                      palettes: <AppPalette>[AppPalette.light, AppPalette.dark],
                    ),
                  ),
                ),
                for (final preset in builtInPresets)
                  SizedBox(
                    width: tileWidth,
                    child: _PresetTile(
                      key: ValueKey<String>('theme-preset-${preset.id.name}'),
                      name: preset.name,
                      subtitle: preset.subtitle,
                      selected: selected == preset.id,
                      onTap: () => _select(ref, preset.id),
                      preview: _MiniSwatch(
                        palettes: <AppPalette>[preset.palette],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: gap),
            _CustomTile(
              key: const ValueKey<String>('theme-preset-custom'),
              selected: state.isCustomActive,
              hasSaved: state.custom != null,
              onTap: () => _select(ref, ThemePresetId.custom),
            ),
          ],
        );
      },
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    super.key,
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.preview,
  });

  final String name;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget preview;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Semantics(
      button: true,
      selected: selected,
      label: '主题预设 $name，$subtitle',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
            decoration: BoxDecoration(
              color: selected
                  ? palette.accent.withValues(alpha: 0.10)
                  : palette.ink.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? palette.accent.withValues(alpha: 0.82)
                    : palette.hairline,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: preview),
                    if (selected) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.check_circle_rounded,
                        size: 17,
                        color: palette.accent,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: palette.onMuted,
                    height: 1.3,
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

class _MiniSwatch extends StatelessWidget {
  const _MiniSwatch({required this.palettes});

  final List<AppPalette> palettes;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 24,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.glassBorder, width: 0.8),
        color: palettes.first.backgroundGradient.first,
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: <Widget>[
          for (final entry in palettes)
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: entry.backgroundGradient),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: entry.accentSecondary,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: entry.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CustomTile extends StatelessWidget {
  const _CustomTile({
    super.key,
    required this.selected,
    required this.hasSaved,
    required this.onTap,
  });

  final bool selected;
  final bool hasSaved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Semantics(
      button: true,
      selected: selected,
      label: '自定义调色盘',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: duration,
            padding: const EdgeInsets.fromLTRB(11, 10, 12, 10),
            decoration: BoxDecoration(
              color: selected
                  ? palette.accent.withValues(alpha: 0.10)
                  : palette.ink.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? palette.accent.withValues(alpha: 0.82)
                    : palette.hairline,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    gradient: LinearGradient(colors: palette.accentGradient),
                  ),
                  child: Icon(
                    Icons.tune_rounded,
                    size: 17,
                    color: palette.onAccent,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '自定义调色盘',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasSaved ? '已保存一套 · 点击启用后逐色微调' : '从当前配色出发，自由调整 9 个颜色角色',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: palette.onMuted,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                  size: selected ? 17 : 20,
                  color: selected ? palette.accent : palette.onMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
