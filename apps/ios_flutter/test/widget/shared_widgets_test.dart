import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/formatters/formatters.dart';
import 'package:token_pulse/core/theme/app_theme.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/ui_state_providers.dart';
import 'package:token_pulse/widgets/glass_card.dart';
import 'package:token_pulse/widgets/provider_badge.dart';
import 'package:token_pulse/widgets/range_selector.dart';
import 'package:token_pulse/widgets/state_views.dart';
import 'package:token_pulse/widgets/tabular_number.dart';

import '../helpers/pump.dart';

Widget _host(Widget child, {ThemeData? theme}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.dark(),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('GlassCard', () {
    testWidgets('hero tier renders child inside a blurred, rounded, bordered surface', (tester) async {
      await tester.pumpWidget(_host(const GlassCard(tier: GlassTier.hero, child: Text('glass-content'))));
      expect(find.text('glass-content'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final clip = tester.widget<ClipRRect>(find.descendant(of: find.byType(GlassCard), matching: find.byType(ClipRRect)));
      expect(clip.borderRadius, BorderRadius.circular(22));
      final decorated = tester.widget<DecoratedBox>(find.descendant(of: find.byType(BackdropFilter), matching: find.byType(DecoratedBox)).first);
      final decoration = decorated.decoration as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(22));
      expect(decoration.border, isNotNull);
    });

    testWidgets('standard and inset tiers skip BackdropFilter for list performance', (tester) async {
      await tester.pumpWidget(_host(const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GlassCard(key: ValueKey<String>('standard'), child: Text('standard')),
          GlassCard(key: ValueKey<String>('inset'), tier: GlassTier.inset, child: Text('inset')),
        ],
      )));
      expect(find.text('standard'), findsOneWidget);
      expect(find.text('inset'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      final insetBox = tester.widget<DecoratedBox>(find.descendant(of: find.byKey(const ValueKey<String>('inset')), matching: find.byType(DecoratedBox)).first);
      final decoration = insetBox.decoration as BoxDecoration;
      expect(decoration.border, isNotNull);
      expect(decoration.boxShadow, isNull);
    });

    testWidgets('supports gradient tint, custom radius and onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(GlassCard(
        borderRadius: 16,
        gradient: const LinearGradient(colors: <Color>[Color(0xFF112233), Color(0xFF445566)]),
        onTap: () => taps++,
        child: const Text('tap-me'),
      )));
      expect(find.byType(InkWell), findsOneWidget);
      await tester.tap(find.text('tap-me'));
      expect(taps, 1);
      // The first DecoratedBox is the outer shadow container; the gradient
      // lives on the surface DecoratedBox inside the ClipRRect.
      final surfaces = tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(GlassCard), matching: find.byType(DecoratedBox)))
          .map((widget) => widget.decoration as BoxDecoration)
          .toList();
      expect(surfaces.where((decoration) => decoration.gradient != null), hasLength(1));
      expect(surfaces.firstWhere((decoration) => decoration.gradient != null).gradient, isA<LinearGradient>());
      final clip = tester.widget<ClipRRect>(find.descendant(of: find.byType(GlassCard), matching: find.byType(ClipRRect)));
      expect(clip.borderRadius, BorderRadius.circular(16));
    });

    testWidgets('AppBackground paints a gradient behind its child', (tester) async {
      await tester.pumpWidget(_host(const AppBackground(child: Text('bg'))));
      expect(find.text('bg'), findsOneWidget);
      final box = tester.widget<DecoratedBox>(find.descendant(of: find.byType(AppBackground), matching: find.byType(DecoratedBox)).first);
      expect((box.decoration as BoxDecoration).gradient, isA<LinearGradient>());
    });
  });

  group('TabularNumber', () {
    testWidgets('always renders with FontFeature.tabularFigures', (tester) async {
      await tester.pumpWidget(_host(const TabularNumber('128,000', style: TextStyle(fontSize: 20))));
      final text = tester.widget<Text>(find.text('128,000'));
      final features = text.style!.fontFeatures!;
      expect(features.first, const FontFeature.tabularFigures());
      expect(features.where((f) => f.feature == 'tnum').length, 1);
      expect(text.softWrap, isFalse);
      expect(text.maxLines, 1);
    });

    test('withTabularFigures dedupes existing tnum and keeps other features', () {
      const base = TextStyle(
        fontSize: 12,
        fontFeatures: <FontFeature>[FontFeature('ss01'), FontFeature('tnum', 0)],
      );
      final styled = withTabularFigures(base);
      final features = styled.fontFeatures!;
      expect(features.length, 2);
      expect(features[0], const FontFeature.tabularFigures());
      expect(features[1].feature, 'ss01');
      expect(styled.fontSize, 12);
    });

    test('withTabularFigures works on a null style', () {
      final styled = withTabularFigures(null);
      expect(styled.fontFeatures, <FontFeature>[const FontFeature.tabularFigures()]);
    });
  });

  group('State views', () {
    testWidgets('ErrorState shows title, message and triggers retry', (tester) async {
      var retries = 0;
      await tester.pumpWidget(_host(ErrorState(message: '服务器错误（500）', onRetry: () async => retries++)));
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('服务器错误（500）'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(retries, 1);
    });

    testWidgets('EmptyState shows action and invokes callback', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(_host(EmptyState(title: '暂无数据', message: '稍后再试', actionLabel: '刷新', onAction: () => tapped++)));
      expect(find.text('暂无数据'), findsOneWidget);
      await tester.tap(find.text('刷新'));
      expect(tapped, 1);
    });

    testWidgets('OfflineBanner shows cached-mode message and last sync time', (tester) async {
      final syncedAt = DateTime(2026, 3, 15, 10, 5);
      await tester.pumpWidget(_host(OfflineBanner(lastSyncedAt: syncedAt)));
      expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
      expect(find.text('最后同步：'), findsOneWidget);
      expect(find.text(formatDateTime(syncedAt)), findsOneWidget);
    });

    testWidgets('ConfigurationNeededView routes to settings', (tester) async {
      var opened = 0;
      await tester.pumpWidget(_host(ConfigurationNeededView(message: '请先配置', onOpenSettings: () => opened++)));
      expect(find.text('尚未连接云端服务'), findsOneWidget);
      await tester.tap(find.text('前往设置'));
      expect(opened, 1);
    });

    testWidgets('InfoChip and ProviderTypeBadge render labels', (tester) async {
      await tester.pumpWidget(_host(const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InfoChip(label: '在线', icon: Icons.check),
          ProviderTypeBadge(type: ProviderType.official),
          ProviderTypeBadge(type: ProviderType.aggregator),
          ProviderTypeBadge(type: ProviderType.relay),
          ProviderTypeBadge(type: ProviderType.unknown),
        ],
      )));
      expect(find.text('在线'), findsOneWidget);
      expect(find.text('官方'), findsOneWidget);
      expect(find.text('聚合平台'), findsOneWidget);
      expect(find.text('中转站'), findsOneWidget);
      expect(find.text('未知'), findsOneWidget);
    });
  });

  group('RangeSelector', () {
    testWidgets('persists selection and notifies rangeProvider', (tester) async {
      final prefs = await mockPrefs();
      await tester.pumpWidget(ProviderScope(
        overrides: <Override>[sharedPreferencesProvider.overrideWithValue(prefs)],
        child: _host(Consumer(
          builder: (context, ref, child) {
            final range = ref.watch(rangeProvider);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('current:$range'),
                const RangeSelector(),
              ],
            );
          },
        )),
      ));
      expect(find.text('current:today'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('range-30d')));
      await tester.pumpAndSettle();
      expect(find.text('current:30d'), findsOneWidget);
      expect(prefs.getString(AppConstants.uiRangeKey), '30d');
      await tester.tap(find.byKey(const ValueKey<String>('range-7d')));
      await tester.pumpAndSettle();
      expect(find.text('current:7d'), findsOneWidget);
      expect(prefs.getString(AppConstants.uiRangeKey), '7d');
    });
  });
}
