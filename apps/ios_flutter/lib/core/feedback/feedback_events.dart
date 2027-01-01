import '../theme/liuli_style.dart';

/// Interaction events that carry a sound + haptic signature.
///
/// Each glazed-light (琉璃光) style owns a distinct sound and haptic pattern
/// so the feedback always matches the light the user is seeing. Events keep
/// their asset path and haptic pattern id here so Dart, the iOS Core Haptics
/// implementation and the web/Windows players stay in sync.
enum FeedbackEvent {
  islandOpen(
    soundAsset: 'assets/audio/island_open.wav',
    hapticPattern: 'islandOpen',
    volume: 0.60,
    vibrateMs: 26,
  ),
  islandClose(
    soundAsset: 'assets/audio/island_close.wav',
    hapticPattern: 'islandClose',
    volume: 0.55,
    vibrateMs: 20,
  ),
  tabSwitch(
    soundAsset: 'assets/audio/tab_switch.wav',
    hapticPattern: 'tabSwitch',
    volume: 0.55,
    vibrateMs: 16,
  ),
  exportSuccess(
    soundAsset: 'assets/audio/export_success.wav',
    hapticPattern: 'exportSuccess',
    volume: 0.60,
    vibrateMs: 40,
  ),
  liuliLiquid(
    soundAsset: 'assets/audio/liuli_liquid.wav',
    hapticPattern: 'liquid',
    volume: 0.60,
    vibrateMs: 34,
  ),
  liuliAurora(
    soundAsset: 'assets/audio/liuli_aurora.wav',
    hapticPattern: 'aurora',
    volume: 0.58,
    vibrateMs: 44,
  ),
  liuliNebula(
    soundAsset: 'assets/audio/liuli_nebula.wav',
    hapticPattern: 'nebula',
    volume: 0.58,
    vibrateMs: 46,
  ),
  liuliSolar(
    soundAsset: 'assets/audio/liuli_solar.wav',
    hapticPattern: 'solar',
    volume: 0.60,
    vibrateMs: 38,
  ),
  liuliNeon(
    soundAsset: 'assets/audio/liuli_neon.wav',
    hapticPattern: 'neon',
    volume: 0.58,
    vibrateMs: 30,
  );

  const FeedbackEvent({
    required this.soundAsset,
    required this.hapticPattern,
    required this.volume,
    required this.vibrateMs,
  });

  /// Bundled WAV path (declared under `assets/audio/` in pubspec.yaml).
  final String soundAsset;

  /// Pattern id handled by the iOS Core Haptics coordinator.
  final String hapticPattern;

  /// Playback volume (0..1); the WAV assets are already mastered softly.
  final double volume;

  /// Base vibration duration in milliseconds for web/Android vibration APIs.
  final int vibrateMs;
}

/// Maps a glazed-light style to its feedback event; `off` falls back to the
/// neutral island-open signature.
FeedbackEvent feedbackEventForLiuli(LiuliEffectStyle style) => switch (style) {
  LiuliEffectStyle.liquid => FeedbackEvent.liuliLiquid,
  LiuliEffectStyle.aurora => FeedbackEvent.liuliAurora,
  LiuliEffectStyle.nebula => FeedbackEvent.liuliNebula,
  LiuliEffectStyle.solar => FeedbackEvent.liuliSolar,
  LiuliEffectStyle.neon => FeedbackEvent.liuliNeon,
  LiuliEffectStyle.off => FeedbackEvent.islandOpen,
};

/// User-selectable haptic intensity. The scale multiplies every Core Haptics
/// event parameter and the web/Android vibration duration.
enum HapticStrength {
  light('light', '轻柔', 0.55),
  standard('standard', '标准', 0.80),
  immersive('immersive', '沉浸', 1.0);

  const HapticStrength(this.storageId, this.label, this.scale);

  final String storageId;
  final String label;
  final double scale;

  static HapticStrength fromId(String? id) => values.firstWhere(
    (HapticStrength value) => value.storageId == id,
    orElse: () => HapticStrength.standard,
  );
}
