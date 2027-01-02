import 'package:flutter/services.dart';

import 'tray_platform.dart';

/// [TrayPlatform] backed by the native Windows runner's `tokenpulse/tray`
/// method channel (see `windows/runner/flutter_window.cpp`).
class MethodChannelTrayPlatform implements TrayPlatform {
  MethodChannelTrayPlatform({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('tokenpulse/tray') {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String channelName = 'tokenpulse/tray';

  final MethodChannel _channel;
  TrayActionHandler? _handler;

  @override
  bool get isSupported => true;

  @override
  void setActionHandler(TrayActionHandler? handler) {
    _handler = handler;
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method == 'action') {
      final Object? args = call.arguments;
      if (args is Map) {
        final Object? action = args['action'];
        if (action is String && action.isNotEmpty) {
          _handler?.call(action);
        }
      }
    }
    return null;
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<bool> initialize() async => await _invoke<bool>('initialize') ?? false;

  @override
  Future<void> setCloseToTray(bool enabled) async {
    await _invoke<bool>('setCloseToTray', <String, Object?>{'enabled': enabled});
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    await _invoke<bool>('setTooltip', <String, Object?>{'tooltip': tooltip});
  }

  @override
  Future<void> setSummary(String summary) async {
    await _invoke<bool>('setSummary', <String, Object?>{'summary': summary});
  }

  @override
  Future<void> setLanState({required bool available, required bool enabled}) async {
    await _invoke<bool>('setLanState', <String, Object?>{
      'available': available,
      'enabled': enabled,
    });
  }

  @override
  Future<void> showWindow() async {
    await _invoke<bool>('showWindow');
  }

  @override
  Future<void> quit() async {
    await _invoke<bool>('quit');
  }

  @override
  Future<bool> getAutoStart() async => await _invoke<bool>('getAutoStart') ?? false;

  @override
  Future<bool> setAutoStart(bool enabled) async {
    return await _invoke<bool>('setAutoStart', <String, Object?>{'enabled': enabled}) ?? false;
  }
}
