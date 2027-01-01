import 'package:flutter/foundation.dart';

import 'local_backend.dart';
import 'local_launcher_client.dart';

/// Web supervisor that asks the loopback launcher helper to start the local
/// backend (and install/build dependencies when needed). Only used when the
/// Flutter web app itself is served from localhost / 127.0.0.1.
class WebLocalBackendSupervisor extends ChangeNotifier implements LocalBackendSupervisor {
  WebLocalBackendSupervisor({LocalLauncherClient? client, this.preferredPort = 8787})
      : _client = client ?? LocalLauncherClient();

  final LocalLauncherClient _client;
  final int preferredPort;

  LocalBackendStatus _status = const LocalBackendStatus(state: LocalBackendState.idle);
  Future<LocalBackendStatus>? _inFlight;

  @override
  LocalBackendStatus get status => _status;

  @override
  LocalBackendStatus get value => _status;

  void _set(LocalBackendStatus next) {
    _status = next;
    notifyListeners();
  }

  @override
  Future<LocalBackendStatus> ensureRunning() {
    final running = _inFlight;
    if (running != null) return running;
    final future = _ensureRunning().whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<LocalBackendStatus> _ensureRunning() async {
    _set(const LocalBackendStatus(state: LocalBackendState.checking, message: '正在联系本机启动助手…'));
    try {
      final result = await _client.launch();
      if (!result.ok) {
        final message = result.message ?? '本机启动助手未能启动服务';
        _set(LocalBackendStatus(state: LocalBackendState.failed, message: message));
        return _status;
      }
      final port = result.port ?? preferredPort;
      _set(LocalBackendStatus(
        state: LocalBackendState.running,
        owned: false,
        launched: !result.alreadyRunning,
        port: port,
        message: result.alreadyRunning ? '本机服务已在运行' : '本机启动助手已拉起服务',
      ));
      return _status;
    } on LocalLauncherException catch (error) {
      _set(LocalBackendStatus(state: LocalBackendState.failed, message: error.message));
      return _status;
    } catch (error) {
      _set(LocalBackendStatus(state: LocalBackendState.failed, message: '调用本机启动助手失败：$error'));
      return _status;
    }
  }

  @override
  Future<void> shutdown() async {
    // The launcher helper owns the backend process; closing the browser tab must not kill it.
  }

  @override
  void dispose() {
    _inFlight = null;
    super.dispose();
  }
}
