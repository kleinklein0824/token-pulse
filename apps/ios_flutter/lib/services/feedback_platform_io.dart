import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../core/feedback/feedback_events.dart';
import 'feedback_platform_base.dart';

FeedbackPlatform createFeedbackPlatform() => _IoFeedbackPlatform();

typedef _PlaySoundNative = Int32 Function(
  Pointer<Utf16> sound,
  IntPtr module,
  Uint32 flags,
);
typedef _PlaySoundDart = int Function(
  Pointer<Utf16> sound,
  int module,
  int flags,
);

const int _sndAsync = 0x0001;
const int _sndNoDefault = 0x0002;
const int _sndFileName = 0x00020000;

class _IoFeedbackPlatform implements FeedbackPlatform {
  static const MethodChannel _channel = MethodChannel('tokenpulse/feedback');

  static _PlaySoundDart? _playSound;
  static Pointer<Utf16> _lastSoundPointer = nullptr;

  @override
  Future<void> prepare() async {
    if (Platform.isIOS) {
      try {
        await _channel.invokeMethod<void>('prepare');
      } catch (_) {
        // Channel missing (tests / unsupported embedder): stay quiet.
      }
    }
  }

  @override
  Future<void> playSound(String assetPath, double volume) async {
    if (Platform.isIOS) {
      try {
        await _channel.invokeMethod<void>('playSound', <String, Object>{
          'asset': assetPath,
          'volume': volume,
        });
      } catch (_) {
        // Missing plugin (tests / unsupported embedder): stay silent.
      }
      return;
    }
    if (Platform.isWindows) {
      _playWindowsSound(assetPath);
    }
  }

  @override
  Future<void> playHaptic(FeedbackEvent event, double strength) async {
    if (Platform.isIOS) {
      try {
        await _channel.invokeMethod<void>('playHaptic', <String, Object>{
          'pattern': event.hapticPattern,
          'strength': strength.clamp(0.0, 1.0),
        });
      } catch (_) {
        // Core Haptics unavailable or channel missing: no haptic, no crash.
      }
      return;
    }
    // Android is not a shipping target today, but keep a graceful fallback
    // for embedders that build it.
    if (Platform.isAndroid) {
      try {
        await HapticFeedback.lightImpact();
      } catch (_) {}
    }
  }

  /// Plays a WAV through winmm's PlaySoundW (async, no file association).
  void _playWindowsSound(String assetPath) {
    try {
      final String? file = _resolveAssetFile(assetPath);
      if (file == null) return;
      final _PlaySoundDart play = _playSound ??= _loadPlaySound();
      if (_lastSoundPointer != nullptr) {
        malloc.free(_lastSoundPointer);
        _lastSoundPointer = nullptr;
      }
      final Pointer<Utf16> pointer = file.toNativeUtf16();
      _lastSoundPointer = pointer;
      play(pointer, 0, _sndFileName | _sndAsync | _sndNoDefault);
    } catch (_) {
      // Never let an audio failure interrupt the UI.
    }
  }

  static _PlaySoundDart _loadPlaySound() {
    final DynamicLibrary winmm = DynamicLibrary.open('winmm.dll');
    return winmm.lookupFunction<_PlaySoundNative, _PlaySoundDart>(
      'PlaySoundW',
    );
  }

  static String? _resolveAssetFile(String assetPath) {
    final String sep = Platform.pathSeparator;
    final String relative = assetPath.replaceAll('/', sep);
    final String exeDir = File(Platform.resolvedExecutable).parent.path;
    final List<String> candidates = <String>[
      '$exeDir${sep}data${sep}flutter_assets$sep$relative',
      // Debugging convenience when running from the Flutter project root.
      '${Directory.current.path}${sep}assets$sep$relative',
    ];
    for (final String candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }
}
