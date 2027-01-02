import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'local_backend.dart';
import 'local_launcher_client.dart';

typedef LocalBackendProbe = Future<bool> Function(int port);
typedef LocalBackendLauncher = Future<LocalLauncherResult> Function();

/// Web supervisor that asks the loopback launcher helper to start the local
/// backend (and install/build dependencies when needed). Only used when the
/// Flutter web app itself is served from localhost / 127.0.0.1.
class WebLocalBackendSupervisor extends ChangeNotifier implements LocalBackendSupervisor {
  WebLocalBackendSupervisor({
    LocalLauncherClient? client,
    this.preferredPort = 8787,
    this.probe,
    this.launch,
    this.probeTimeout = const Duration(seconds: 2),
  }) : _client = client ?? LocalLauncherClient();

  final LocalLauncherClient _client;
  final int preferredPort;
  final LocalBackendProbe? probe;
  final LocalBackendLauncher? launch;
  final Duration probeTimeout;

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

  Future<bool> _probeBackend(int port) async {
    final probeFn = probe;
    if (probeFn != null) {
      try {
        return await probeFn(port).timeout(probeTimeout, onTimeout: () => false);
      } catch (_) {
        return false;
      }
    }
    final dio = Dio();
    try {
      final response = await dio.get<dynamic>(
        'http://127.0.0.1:$port/api/v1/local/pair',
        options: Options(
          headers: const <String, String>{'Accept': 'application/json'},
          sendTimeout: probeTimeout,
          receiveTimeout: probeTimeout,
          validateStatus: (_) => true,
        ),
      );
      final data = response.data;
      return response.statusCode == 200 &&
          data is Map &&
          data['ok'] == true &&
          data['mode'] == 'local';
    } catch (_) {
      return false;
    } finally {
      dio.close(force: true);
    }
  }

  LocalBackendStatus _attachExisting(int port) {
    _set(LocalBackendStatus(
      state: LocalBackendState.running,
      owned: false,
      port: port,
      message: '已连接到正在运行的本机后端',
    ));
    return _status;
  }

  Future<LocalBackendStatus> _ensureRunning() async {
    // A local backend may already be running (for example the Windows
    // desktop app or a manual `token-pulse local`). Attach to it directly so
    // the one-tap flow never depends on the dev launcher helper being alive.
    _set(const LocalBackendStatus(state: LocalBackendState.checking, message: '正在检查本机后端…'));
    if (await _probeBackend(preferredPort)) {
      return _attachExisting(preferredPort);
    }
    _set(const LocalBackendStatus(state: LocalBackendState.checking, message: '正在联系本机启动助手…'));
    try {
      final result = await (launch ?? _client.launch)();
      if (!result.ok) {
        if (await _probeBackend(preferredPort)) return _attachExisting(preferredPort);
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
      if (await _probeBackend(preferredPort)) return _attachExisting(preferredPort);
      _set(LocalBackendStatus(state: LocalBackendState.failed, message: error.message));
      return _status;
    } catch (error) {
      if (await _probeBackend(preferredPort)) return _attachExisting(preferredPort);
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
