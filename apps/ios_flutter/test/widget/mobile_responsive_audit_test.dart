import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/app.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('tiny phone 320x568 @1.3x: all tabs scroll without overflow', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await mockPrefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    void noError(String stage) {
      final ex = tester.takeException();
      expect(ex, isNull, reason: '$stage: $ex');
    }
    noError('overview initial');
    const listKeys = <String>['overview-list', 'harnesses-list', 'models-list', 'settings-list'];
    for (var tab = 0; tab < 4; tab++) {
      await tester.tap(find.byKey(ValueKey<String>('tab-$tab')));
      await tester.pumpAndSettle();
      noError('tab $tab open');
      final list = find.byKey(ValueKey<String>(listKeys[tab]));
      expect(list, findsOneWidget, reason: 'tab $tab list');
      for (var step = 0; step < 18; step++) {
        await tester.drag(list, const Offset(0, -320), warnIfMissed: false);
        await tester.pumpAndSettle();
        noError('tab $tab scroll $step');
      }
    }
  });
}
