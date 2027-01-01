import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/app.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('repro theme workbench on tiny phone with keyboard', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await mockPrefs();
    await tester.pumpWidget(ProviderScope(overrides: testOverrides(prefs: prefs, repository: FakeRepository()), child: const TokenPulseApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('theme-button-overview')));
    await tester.pumpAndSettle();
    final scroll = find.descendant(of: find.byKey(const ValueKey<String>('theme-workbench')), matching: find.byType(Scrollable));
    final custom = find.byKey(const ValueKey<String>('theme-preset-custom'));
    await tester.scrollUntilVisible(custom, 140, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(custom);
    await tester.pumpAndSettle();
    final ex = tester.takeException(); if (ex != null) { debugDumpRenderTree(); } expect(ex, isNull, reason: 'after custom');
    final token = find.byKey(const ValueKey<String>('theme-token-accent'));
    await tester.scrollUntilVisible(token, 140, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after scroll token');
    await tester.tap(token);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after open picker');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 3);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after keyboard');
  });
}
