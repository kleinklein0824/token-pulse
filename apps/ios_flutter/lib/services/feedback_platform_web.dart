import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../core/feedback/feedback_events.dart';
import 'feedback_platform_base.dart';

FeedbackPlatform createFeedbackPlatform() => _WebFeedbackPlatform();

/// Web implementation: HTMLAudioElement for the bundled WAVs and the
/// Vibration API when the browser supports it (Chrome/Android; Safari simply
/// ignores vibration and keeps the sound).
class _WebFeedbackPlatform implements FeedbackPlatform {
  final Set<String> _primed = <String>{};

  String _assetUrl(String assetPath) {
    final String base =
        web.document.querySelector('base')?.getAttribute('href') ?? '/';
    // Flutter serves declared assets under <base>assets/<asset path>.
    return Uri.base.resolve('${base}assets/$assetPath').toString();
  }

  web.HTMLAudioElement _createAudio(String assetPath) {
    final web.HTMLAudioElement audio = web.HTMLAudioElement();
    audio.src = _assetUrl(assetPath);
    audio.preload = 'auto';
    audio.setAttribute('playsinline', '');
    return audio;
  }

  @override
  Future<void> prepare() async {
    // Warm the browser cache for every sound once; load() is allowed without
    // a user gesture, while play() waits for the first real interaction.
    for (final FeedbackEvent event in FeedbackEvent.values) {
      if (_primed.add(event.soundAsset)) {
        try {
          _createAudio(event.soundAsset).load();
        } catch (_) {}
      }
    }
  }

  @override
  Future<void> playSound(String assetPath, double volume) async {
    try {
      final web.HTMLAudioElement audio = _createAudio(assetPath);
      audio.volume = volume.clamp(0.0, 1.0);
      unawaited(
        audio.play().toDart.then<void>((_) {}, onError: (Object _) {}),
      );
    } catch (_) {
      // Autoplay blocked or audio unsupported: ignore.
    }
  }

  @override
  Future<void> playHaptic(FeedbackEvent event, double strength) async {
    try {
      final int ms = (event.vibrateMs * strength).round().clamp(8, 90);
      web.window.navigator.vibrate(ms.toJS);
    } catch (_) {
      // Vibration API unavailable (e.g. iOS Safari): ignore.
    }
  }
}
