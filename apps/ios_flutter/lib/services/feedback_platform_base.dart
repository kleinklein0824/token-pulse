import '../core/feedback/feedback_events.dart';

/// Platform sink for the island's sound and haptic feedback.
///
/// Implementations must never throw or block the UI: unavailable audio, a
/// missing native channel or an unsupported vibration API simply becomes a
/// no-op so the interaction itself keeps working.
abstract class FeedbackPlatform {
  /// Plays [assetPath] once at [volume] (0..1).
  Future<void> playSound(String assetPath, double volume);

  /// Plays the haptic pattern for [event] scaled by [strength] (0..1).
  Future<void> playHaptic(FeedbackEvent event, double strength);

  /// Optional warm-up (preload audio buffers / start the haptic engine).
  Future<void> prepare() async {}
}

class NoopFeedbackPlatform implements FeedbackPlatform {
  const NoopFeedbackPlatform();

  @override
  Future<void> playSound(String assetPath, double volume) async {}

  @override
  Future<void> playHaptic(FeedbackEvent event, double strength) async {}

  @override
  Future<void> prepare() async {}
}
