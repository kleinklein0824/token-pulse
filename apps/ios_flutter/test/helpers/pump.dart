import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/theme/app_theme.dart';
import 'package:token_pulse/widgets/glass_card.dart';

/// Sizes the test surface to a phone viewport (default iPhone 14 Pro logical
/// size) so overflow regressions are caught at realistic widths.
void setPhoneViewport(WidgetTester tester, {Size logicalSize = const Size(390, 844), double pixelRatio = 3.0}) {
  tester.view.physicalSize = Size(logicalSize.width * pixelRatio, logicalSize.height * pixelRatio);
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
}

Future<SharedPreferences> mockPrefs([Map<String, Object> values = const <String, Object>{}]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

/// Wraps a page in a MaterialApp + Scaffold with the gradient background, like
/// the real shell does, and settles initial provider loads.
Future<void> pumpPage(
  WidgetTester tester, {
  required Widget child,
  required List<Override> overrides,
  ThemeMode themeMode = ThemeMode.dark,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        home: Scaffold(body: AppBackground(child: child)),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Scrolls the primary vertical list until [target] is built and visible.
Future<void> scrollTo(WidgetTester tester, Finder target, {double delta = 220, Finder? scrollable, int maxScrolls = 80}) async {
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: scrollable ?? find.byType(Scrollable).first,
    maxScrolls: maxScrolls,
  );
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, Finder finder) {
  final widget = tester.widget(finder);
  if (widget is Text) return widget.data ?? widget.textSpan?.toPlainText() ?? '';
  final inner = find.descendant(of: finder, matching: find.byType(Text));
  if (inner.evaluate().isEmpty) return '';
  final text = tester.widget<Text>(inner.first);
  return text.data ?? text.textSpan?.toPlainText() ?? '';
}
