import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/app_theme.dart';
import 'theme_button.dart';

/// Header for pushed detail pages: a circular glass back button, title,
/// optional subtitle and trailing actions (e.g. a save button). The theme
/// workbench button sits at the far right unless [showThemeButton] is false.
/// Pass [below] for a secondary row (e.g. the range selector) so the title
/// keeps enough width on narrow phones.
class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.below,
    this.fallbackLocation,
    this.showThemeButton = true,
    this.titleLeading,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? below;
  final String? fallbackLocation;
  final bool showThemeButton;
  /// Optional brand mark shown between the back button and the title.
  final Widget? titleLeading;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final actions = <Widget>[
      ?trailing,
      if (showThemeButton) const ThemeButton(key: ValueKey<String>('theme-button-detail'), size: 38),
    ];
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        IconButton(
          key: const ValueKey<String>('detail-back'),
          tooltip: '返回',
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            backgroundColor: palette.heroFill,
            side: BorderSide(color: palette.glassBorder, width: 1),
            fixedSize: const Size(42, 42),
            minimumSize: const Size(42, 42),
            shape: const CircleBorder(),
            shadowColor: palette.glassShadow,
            elevation: 2,
          ),
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: palette.ink),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(fallbackLocation ?? '/overview');
            }
          },
        ),
        const SizedBox(width: 10),
        if (titleLeading != null) ...<Widget>[
          titleLeading!,
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4, height: 1.15)),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontSize: 11.5, height: 1.3)),
              ],
            ],
          ),
        ),
        if (actions.isNotEmpty) ...<Widget>[
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var i = 0; i < actions.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 6),
                actions[i],
              ],
            ],
          ),
        ],
      ],
    );
    if (below == null) return header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerRight, child: below),
      ],
    );
  }
}
