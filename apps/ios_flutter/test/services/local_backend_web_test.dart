import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/services/local_backend.dart';
import 'package:token_pulse/services/local_backend_web.dart';
import 'package:token_pulse/services/local_launcher_client.dart';

void main() {
  test('attaches to an already running local backend without calling the launcher helper', () async {
    var launchCalls = 0;
    final supervisor = WebLocalBackendSupervisor(
      probe: (port) async {
        expect(port, 8787);
        return true;
      },
      launch: () async {
        launchCalls += 1;
        return const LocalLauncherResult(ok: true);
      },
    );
    final status = await supervisor.ensureRunning();
    expect(status.state, LocalBackendState.running);
    expect(status.isRunning, isTrue);
    expect(status.owned, isFalse);
    expect(status.launched, isFalse);
    expect(status.port, 8787);
    expect(status.message, '已连接到正在运行的本机后端');
    expect(launchCalls, 0);
    supervisor.dispose();
  });

  test('asks the launcher helper when nothing is listening and reports launched', () async {
    var launchCalls = 0;
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async => false,
      launch: () async {
        launchCalls += 1;
        return const LocalLauncherResult(ok: true, port: 8787, serverUrl: 'http://127.0.0.1:8787');
      },
    );
    final status = await supervisor.ensureRunning();
    expect(launchCalls, 1);
    expect(status.state, LocalBackendState.running);
    expect(status.owned, isFalse);
    expect(status.launched, isTrue);
    expect(status.port, 8787);
    expect(status.message, '本机启动助手已拉起服务');
    supervisor.dispose();
  });

  test('reports already running when the launcher helper found an existing backend', () async {
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async => false,
      launch: () async => const LocalLauncherResult(ok: true, alreadyRunning: true, port: 9001),
    );
    final status = await supervisor.ensureRunning();
    expect(status.state, LocalBackendState.running);
    expect(status.launched, isFalse);
    expect(status.port, 9001);
    expect(status.message, '本机服务已在运行');
    supervisor.dispose();
  });

  test('surfaces the launcher message when the helper reports a failure', () async {
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async => false,
      launch: () async => const LocalLauncherResult(ok: false, message: '后端启动失败'),
    );
    final status = await supervisor.ensureRunning();
    expect(status.state, LocalBackendState.failed);
    expect(status.message, '后端启动失败');
    expect(status.isRunning, isFalse);
    supervisor.dispose();
  });

  test('surfaces LocalLauncherException when the helper is unreachable', () async {
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async => false,
      launch: () async => throw const LocalLauncherException('未检测到本机启动助手'),
    );
    final status = await supervisor.ensureRunning();
    expect(status.state, LocalBackendState.failed);
    expect(status.message, '未检测到本机启动助手');
    supervisor.dispose();
  });

  test('wraps unexpected launcher errors', () async {
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async => false,
      launch: () async => throw StateError('boom'),
    );
    final status = await supervisor.ensureRunning();
    expect(status.state, LocalBackendState.failed);
    expect(status.message, contains('调用本机启动助手失败'));
    supervisor.dispose();
  });

  test('attaches when the backend answers after the helper reported an error', () async {
    var probes = 0;
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) async {
        probes += 1;
        return probes >= 2;
      },
      launch: () async => throw const LocalLauncherException('超时'),
    );
    final status = await supervisor.ensureRunning();
    expect(probes, 2);
    expect(status.state, LocalBackendState.running);
    expect(status.owned, isFalse);
    expect(status.launched, isFalse);
    expect(status.message, '已连接到正在运行的本机后端');
    supervisor.dispose();
  });

  test('treats a hanging probe as unavailable and falls through to the launcher', () async {
    var launchCalls = 0;
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) => Completer<bool>().future,
      probeTimeout: const Duration(milliseconds: 20),
      launch: () async {
        launchCalls += 1;
        return const LocalLauncherResult(ok: true, port: 8787);
      },
    );
    final status = await supervisor.ensureRunning();
    expect(launchCalls, 1);
    expect(status.state, LocalBackendState.running);
    expect(status.launched, isTrue);
    supervisor.dispose();
  });

  test('deduplicates concurrent ensureRunning calls', () async {
    final gate = Completer<bool>();
    var probeCalls = 0;
    var launchCalls = 0;
    final supervisor = WebLocalBackendSupervisor(
      probe: (_) {
        probeCalls += 1;
        return gate.future;
      },
      launch: () async {
        launchCalls += 1;
        return const LocalLauncherResult(ok: true, port: 8787);
      },
    );
    final first = supervisor.ensureRunning();
    final second = supervisor.ensureRunning();
    gate.complete(false);
    final results = await Future.wait(<Future<LocalBackendStatus>>[first, second]);
    expect(probeCalls, 1);
    expect(launchCalls, 1);
    expect(results[0].state, LocalBackendState.running);
    expect(results[1].state, LocalBackendState.running);
    supervisor.dispose();
  });
}
