import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/feedback/feedback_events.dart';
import 'package:token_pulse/features/settings/settings_page.dart';
import 'package:token_pulse/providers/feedback_provider.dart';
import 'package:token_pulse/services/card_exporter.dart';
import 'package:token_pulse/services/feedback_platform.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

class RecordingFeedbackPlatform implements FeedbackPlatform {
  final List<String> sounds = <String>[];
  final List<({String pattern, double strength})> haptics =
      <({String pattern, double strength})>[];

  @override
  Future<void> prepare() async {}

  @override
  Future<void> playSound(String assetPath, double volume) async {
    sounds.add(assetPath);
  }

  @override
  Future<void> playHaptic(FeedbackEvent event, double strength) async {
    haptics.add((pattern: event.hapticPattern, strength: strength));
  }
}

class _FakeCardExporter extends CardExporter {
  @override
  Future<Uint8List> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async => Uint8List.fromList(<int>[137, 80, 78, 71]);

  @override
  Future<bool> copyPng(Uint8List bytes) async => true;

  @override
  Future<String?> downloadPng(Uint8List bytes, String fileName) async =>
      '/tmp/$fileName';
}

void main() {
  Future<({SharedPreferences prefs, RecordingFeedbackPlatform feedback})>
      pumpApp(
    WidgetTester tester, {
    Map<String, Object> values = const <String, Object>{},
    CardExporter? exporter,
  }) async {
    setPhoneViewport(tester);
    final SharedPreferences prefs = await mockPrefs(values);
    final RecordingFeedbackPlatform fake = RecordingFeedbackPlatform();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...testOverrides(prefs: prefs, repository: FakeRepository()),
          feedbackPlatformProvider.overrideWithValue(fake),
          if (exporter != null)
            cardExporterProvider.overrideWithValue(exporter),
        ],
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    return (prefs: prefs, feedback: fake);
  }

  testWidgets('settings feedback card persists switches, strength and previews', (
    WidgetTester tester,
  ) async {
    final result = await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
    await tester.pumpAndSettle();

    // Selecting a light previews it with its own sound + standard haptic.
    final Finder auroraTile = find.byKey(
      const ValueKey<String>('settings-liuli-aurora'),
    );
    await scrollTo(tester, auroraTile);
    await tester.tap(auroraTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(result.feedback.sounds.last, 'assets/audio/liuli_aurora.wav');
    expect(result.feedback.haptics.last.pattern, 'aurora');
    expect(result.feedback.haptics.last.strength, closeTo(0.8, 1e-9));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final Finder card = find.byKey(
      const ValueKey<String>('settings-feedback-card'),
    );
    await scrollTo(tester, card);
    expect(find.text('声效与触感'), findsOneWidget);
    expect(find.text('试听'), findsOneWidget);

    final Finder preview = find.byKey(
      const ValueKey<String>('settings-feedback-preview'),
    );
    final Finder immersive = find.byKey(
      const ValueKey<String>('settings-feedback-strength-immersive'),
    );
    final Finder soundSwitch = find.byKey(
      const ValueKey<String>('settings-feedback-sound'),
    );
    final Finder hapticSwitch = find.byKey(
      const ValueKey<String>('settings-feedback-haptics'),
    );

    // Choosing the immersive strength scales the next preview's haptic.
    await tester.ensureVisible(immersive);
    await tester.pumpAndSettle();
    await tester.tap(immersive);
    await tester.pumpAndSettle();
    expect(
      result.prefs.getString(AppConstants.uiFeedbackHapticStrengthKey),
      'immersive',
    );
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(result.feedback.sounds.last, 'assets/audio/liuli_aurora.wav');
    expect(result.feedback.haptics.last.pattern, 'aurora');
    expect(result.feedback.haptics.last.strength, 1.0);

    // Sound off keeps haptics; both off disables preview.
    await tester.ensureVisible(soundSwitch);
    await tester.pumpAndSettle();
    await tester.tap(soundSwitch);
    await tester.pumpAndSettle();
    expect(result.prefs.getBool(AppConstants.uiFeedbackSoundKey), isFalse);
    final int soundsBefore = result.feedback.sounds.length;
    final int hapticsBefore = result.feedback.haptics.length;
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(result.feedback.sounds.length, soundsBefore);
    expect(result.feedback.haptics.length, hapticsBefore + 1);

    await tester.ensureVisible(hapticSwitch);
    await tester.pumpAndSettle();
    await tester.tap(hapticSwitch);
    await tester.pumpAndSettle();
    expect(result.prefs.getBool(AppConstants.uiFeedbackHapticKey), isFalse);
    expect(immersive, findsNothing);
    expect(tester.widget<OutlinedButton>(preview).onPressed, isNull);
    expect(tester.takeException(), isNull);

    // Re-enable both and preview again.
    await tester.ensureVisible(soundSwitch);
    await tester.pumpAndSettle();
    await tester.tap(soundSwitch);
    await tester.pumpAndSettle();
    await tester.ensureVisible(hapticSwitch);
    await tester.pumpAndSettle();
    await tester.tap(hapticSwitch);
    await tester.pumpAndSettle();
    expect(result.prefs.getBool(AppConstants.uiFeedbackSoundKey), isTrue);
    expect(result.prefs.getBool(AppConstants.uiFeedbackHapticKey), isTrue);
    final int soundsAfter = result.feedback.sounds.length;
    final int hapticsAfter = result.feedback.haptics.length;
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(result.feedback.sounds.length, soundsAfter + 1);
    expect(result.feedback.haptics.length, hapticsAfter + 1);
    expect(result.feedback.haptics.last.strength, 1.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('island open, day/month switch and close fire matching feedback', (
    WidgetTester tester,
  ) async {
    final result = await pumpApp(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(result.feedback.sounds.last, 'assets/audio/liuli_liquid.wav');
    expect(result.feedback.haptics.last.pattern, 'liquid');
    expect(result.feedback.haptics.last.strength, closeTo(0.8, 1e-9));

    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-tab-month')),
    );
    await tester.pump();
    expect(result.feedback.sounds.last, 'assets/audio/tab_switch.wav');
    expect(result.feedback.haptics.last.pattern, 'tabSwitch');

    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-collapse')),
    );
    await tester.pumpAndSettle();
    expect(result.feedback.sounds.last, 'assets/audio/island_close.wav');
    expect(result.feedback.haptics.last.pattern, 'islandClose');
  });

  testWidgets('island feedback uses neutral open sound when liuli is off', (
    WidgetTester tester,
  ) async {
    final result = await pumpApp(
      tester,
      values: <String, Object>{AppConstants.uiLiuliKey: 'off'},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(result.feedback.sounds.last, 'assets/audio/island_open.wav');
    expect(result.feedback.haptics.last.pattern, 'islandOpen');
  });

  testWidgets('island feedback honours saved sound and haptic switches', (
    WidgetTester tester,
  ) async {
    final noSound = await pumpApp(
      tester,
      values: <String, Object>{AppConstants.uiFeedbackSoundKey: false},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(noSound.feedback.sounds, isEmpty);
    expect(noSound.feedback.haptics.single.pattern, 'liquid');
  });

  testWidgets('island haptics can be turned off independently', (
    WidgetTester tester,
  ) async {
    final noHaptics = await pumpApp(
      tester,
      values: <String, Object>{AppConstants.uiFeedbackHapticKey: false},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(noHaptics.feedback.haptics, isEmpty);
    expect(noHaptics.feedback.sounds.single, 'assets/audio/liuli_liquid.wav');
  });

  testWidgets('successful card export plays the success feedback', (
    WidgetTester tester,
  ) async {
    final result = await pumpApp(
      tester,
      exporter: _FakeCardExporter(),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    final int hapticsBefore = result.feedback.haptics.length;
    final int soundsBefore = result.feedback.sounds.length;

    await tester.tap(find.byKey(const ValueKey<String>('usage-island-copy')));
    await tester.pumpAndSettle();
    expect(result.feedback.sounds.length, soundsBefore + 1);
    expect(result.feedback.sounds.last, 'assets/audio/export_success.wav');
    expect(result.feedback.haptics.length, hapticsBefore + 1);
    expect(result.feedback.haptics.last.pattern, 'exportSuccess');

    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-download')),
    );
    await tester.pumpAndSettle();
    expect(result.feedback.sounds.length, soundsBefore + 2);
    expect(result.feedback.sounds.last, 'assets/audio/export_success.wav');
    expect(result.feedback.haptics.last.pattern, 'exportSuccess');
  });

  testWidgets('settings feedback card fits a 320px phone at 1.3x text scale', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2.0, 568 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await mockPrefs();
    final FakeRepository repo = FakeRepository();
    await pumpPage(
      tester,
      child: Builder(
        builder: (BuildContext context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: const SettingsPage(),
        ),
      ),
      overrides: <Override>[
        ...testOverrides(prefs: prefs, repository: repo),
        feedbackPlatformProvider.overrideWithValue(RecordingFeedbackPlatform()),
      ],
    );
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('settings-feedback-card')),
    );
    expect(tester.takeException(), isNull);
    for (final String key in <String>[
      'settings-feedback-sound',
      'settings-feedback-haptics',
      'settings-feedback-strength-light',
      'settings-feedback-strength-standard',
      'settings-feedback-strength-immersive',
      'settings-feedback-preview',
    ]) {
      final Finder target = find.byKey(ValueKey<String>(key));
      await scrollTo(tester, target);
      expect(target, findsOneWidget, reason: key);
      expect(tester.takeException(), isNull, reason: key);
    }
  });
}
