import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/feedback/feedback_events.dart';
import 'package:token_pulse/core/theme/liuli_style.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/feedback_provider.dart';
import 'package:token_pulse/services/feedback_platform.dart';

import '../helpers/pump.dart';

class RecordingFeedbackPlatform implements FeedbackPlatform {
  final List<String> sounds = <String>[];
  final List<({String pattern, double strength})> haptics =
      <({String pattern, double strength})>[];
  int prepareCalls = 0;
  bool fail = false;

  @override
  Future<void> prepare() async {
    prepareCalls++;
    if (fail) throw StateError('prepare failed');
  }

  @override
  Future<void> playSound(String assetPath, double volume) async {
    if (fail) throw StateError('sound failed');
    sounds.add(assetPath);
  }

  @override
  Future<void> playHaptic(FeedbackEvent event, double strength) async {
    if (fail) throw StateError('haptic failed');
    haptics.add((pattern: event.hapticPattern, strength: strength));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('feedback events map to distinct bundled assets and haptic patterns', () {
    final Set<String> assets = <String>{};
    final Set<String> patterns = <String>{};
    for (final FeedbackEvent event in FeedbackEvent.values) {
      expect(File(event.soundAsset).existsSync(), isTrue, reason: event.name);
      expect(assets.add(event.soundAsset), isTrue, reason: event.name);
      expect(patterns.add(event.hapticPattern), isTrue, reason: event.name);
      expect(event.volume, inInclusiveRange(0.0, 1.0));
      expect(event.vibrateMs, greaterThan(0));
    }
    expect(
      feedbackEventForLiuli(LiuliEffectStyle.liquid),
      FeedbackEvent.liuliLiquid,
    );
    expect(
      feedbackEventForLiuli(LiuliEffectStyle.aurora),
      FeedbackEvent.liuliAurora,
    );
    expect(
      feedbackEventForLiuli(LiuliEffectStyle.nebula),
      FeedbackEvent.liuliNebula,
    );
    expect(
      feedbackEventForLiuli(LiuliEffectStyle.solar),
      FeedbackEvent.liuliSolar,
    );
    expect(
      feedbackEventForLiuli(LiuliEffectStyle.neon),
      FeedbackEvent.liuliNeon,
    );
    expect(feedbackEventForLiuli(LiuliEffectStyle.off), FeedbackEvent.islandOpen);
    expect(HapticStrength.fromId('light'), HapticStrength.light);
    expect(HapticStrength.fromId('immersive'), HapticStrength.immersive);
    expect(HapticStrength.fromId('unknown'), HapticStrength.standard);
    expect(HapticStrength.fromId(null), HapticStrength.standard);
    expect(HapticStrength.light.scale, lessThan(HapticStrength.standard.scale));
    expect(HapticStrength.standard.scale, lessThan(HapticStrength.immersive.scale));
  });

  test('feedback settings persist and controller respects switches and strength', () async {
    final SharedPreferences prefs = await mockPrefs();
    final RecordingFeedbackPlatform fake = RecordingFeedbackPlatform();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
        feedbackPlatformProvider.overrideWithValue(fake),
      ],
    );
    addTearDown(container.dispose);

    FeedbackSettings initial = container.read(feedbackSettingsProvider);
    expect(initial.soundEnabled, isTrue);
    expect(initial.hapticsEnabled, isTrue);
    expect(initial.hapticStrength, HapticStrength.standard);

    final FeedbackController feedback = container.read(feedbackControllerProvider);
    await feedback.prepare();
    expect(fake.prepareCalls, 1);

    await feedback.play(FeedbackEvent.liuliSolar);
    expect(fake.sounds, <String>['assets/audio/liuli_solar.wav']);
    expect(fake.haptics.single.pattern, 'solar');
    expect(fake.haptics.single.strength, closeTo(0.8, 1e-9));

    final FeedbackSettingsController notifier =
        container.read(feedbackSettingsProvider.notifier);
    await notifier.setSoundEnabled(false);
    expect(prefs.getBool(AppConstants.uiFeedbackSoundKey), isFalse);
    await feedback.play(FeedbackEvent.tabSwitch);
    expect(fake.sounds.length, 1);
    expect(fake.haptics.last.pattern, 'tabSwitch');

    await notifier.setHapticsEnabled(false);
    expect(prefs.getBool(AppConstants.uiFeedbackHapticKey), isFalse);
    await feedback.play(FeedbackEvent.exportSuccess);
    expect(fake.sounds.length, 1);
    expect(fake.haptics.length, 2);

    await notifier.setHapticStrength(HapticStrength.immersive);
    expect(
      prefs.getString(AppConstants.uiFeedbackHapticStrengthKey),
      'immersive',
    );
    await notifier.setHapticsEnabled(true);
    await feedback.playForLiuli(LiuliEffectStyle.liquid);
    expect(fake.haptics.last.pattern, 'liquid');
    expect(fake.haptics.last.strength, 1.0);

    // Saved values are restored by a fresh container sharing the prefs.
    final ProviderContainer restored = ProviderContainer(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
        feedbackPlatformProvider.overrideWithValue(fake),
      ],
    );
    addTearDown(restored.dispose);
    final FeedbackSettings saved = restored.read(feedbackSettingsProvider);
    expect(saved.soundEnabled, isFalse);
    expect(saved.hapticsEnabled, isTrue);
    expect(saved.hapticStrength, HapticStrength.immersive);

    // Platform errors never escape to the UI.
    fake.fail = true;
    await feedback.prepare();
    await feedback.play(FeedbackEvent.islandClose);
    await notifier.setSoundEnabled(true);
    await feedback.play(FeedbackEvent.islandOpen);
  });

  test('off liuli style falls back to the neutral island-open signature', () async {
    final SharedPreferences prefs = await mockPrefs();
    final RecordingFeedbackPlatform fake = RecordingFeedbackPlatform();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
        feedbackPlatformProvider.overrideWithValue(fake),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(feedbackControllerProvider)
        .playForLiuli(LiuliEffectStyle.off);
    expect(fake.sounds, <String>['assets/audio/island_open.wav']);
    expect(fake.haptics.single.pattern, 'islandOpen');
  });
}
