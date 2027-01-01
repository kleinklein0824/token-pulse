import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/feedback/feedback_events.dart';
import '../core/theme/liuli_style.dart';
import '../services/feedback_platform.dart';
import 'core_providers.dart';

/// Platform sink, overridable in tests with a recording fake.
final feedbackPlatformProvider = Provider<FeedbackPlatform>(
  (Ref ref) => createFeedbackPlatform(),
);

/// User preferences for the island's sound and haptic feedback.
class FeedbackSettings {
  const FeedbackSettings({
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.hapticStrength = HapticStrength.standard,
  });

  final bool soundEnabled;
  final bool hapticsEnabled;
  final HapticStrength hapticStrength;

  FeedbackSettings copyWith({
    bool? soundEnabled,
    bool? hapticsEnabled,
    HapticStrength? hapticStrength,
  }) => FeedbackSettings(
    soundEnabled: soundEnabled ?? this.soundEnabled,
    hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    hapticStrength: hapticStrength ?? this.hapticStrength,
  );
}

/// Persists sound/haptic switches and haptic strength in SharedPreferences.
class FeedbackSettingsController extends Notifier<FeedbackSettings> {
  @override
  FeedbackSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return FeedbackSettings(
      soundEnabled: prefs.getBool(AppConstants.uiFeedbackSoundKey) ?? true,
      hapticsEnabled: prefs.getBool(AppConstants.uiFeedbackHapticKey) ?? true,
      hapticStrength: HapticStrength.fromId(
        prefs.getString(AppConstants.uiFeedbackHapticStrengthKey),
      ),
    );
  }

  Future<void> setSoundEnabled(bool value) async {
    if (state.soundEnabled == value) return;
    state = state.copyWith(soundEnabled: value);
    await ref
        .read(sharedPreferencesProvider)
        .setBool(AppConstants.uiFeedbackSoundKey, value);
  }

  Future<void> setHapticsEnabled(bool value) async {
    if (state.hapticsEnabled == value) return;
    state = state.copyWith(hapticsEnabled: value);
    await ref
        .read(sharedPreferencesProvider)
        .setBool(AppConstants.uiFeedbackHapticKey, value);
  }

  Future<void> setHapticStrength(HapticStrength strength) async {
    if (state.hapticStrength == strength) return;
    state = state.copyWith(hapticStrength: strength);
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          AppConstants.uiFeedbackHapticStrengthKey,
          strength.storageId,
        );
  }
}

final feedbackSettingsProvider =
    NotifierProvider<FeedbackSettingsController, FeedbackSettings>(
      FeedbackSettingsController.new,
    );

/// Fires the sound and haptic for an event according to the saved settings.
class FeedbackController {
  FeedbackController(this._ref);

  final Ref _ref;

  Future<void> prepare() async {
    try {
      await _ref.read(feedbackPlatformProvider).prepare();
    } catch (_) {}
  }

  Future<void> play(FeedbackEvent event) async {
    final FeedbackSettings settings = _ref.read(feedbackSettingsProvider);
    final FeedbackPlatform platform = _ref.read(feedbackPlatformProvider);
    final List<Future<void>> tasks = <Future<void>>[];
    if (settings.soundEnabled) {
      tasks.add(_guard(platform.playSound(event.soundAsset, event.volume)));
    }
    if (settings.hapticsEnabled) {
      tasks.add(
        _guard(platform.playHaptic(event, settings.hapticStrength.scale)),
      );
    }
    if (tasks.isNotEmpty) await Future.wait(tasks);
  }

  Future<void> playForLiuli(LiuliEffectStyle style) =>
      play(feedbackEventForLiuli(style));

  Future<void> _guard(Future<void> task) async {
    try {
      await task;
    } catch (_) {
      // Feedback is best-effort and must never surface an error to the UI.
    }
  }
}

final feedbackControllerProvider = Provider<FeedbackController>(
  FeedbackController.new,
);
