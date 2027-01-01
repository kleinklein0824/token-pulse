import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/services/local_backend.dart';
import 'package:token_pulse/services/local_backend_io.dart';

class FakeBackendProcess implements LocalBackendProcess {
  FakeBackendProcess({this.pid = 1234});

  final _out = StreamController<List<int>>.broadcast();
  final _err = StreamController<List<int>>.broadcast();
  final _exit = Completer<int>();
  @override
  final int pid;
  bool killed = false;

  void emitStderr(String text) => _err.add(utf8.encode(text));
  void finish([int code = 0]) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  Stream<List<int>> get stdout => _out.stream;
  @override
  Stream<List<int>> get stderr => _err.stream;
  @override
  Future<int> get exitCode => _exit.future;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    finish(-1);
    return true;
  }

  Future<void> dispose() async {
    await _out.close();
    await _err.close();
  }
}

void main() {
  test('attaches to an already running local backend without spawning', () async {
    var spawned = 0;
    final supervisor = IoLocalBackendSupervisor(
      probe: (_) async => true,
      spawner: (_) async {
        spawned += 1;
        return FakeBackendProcess();
      },
      watchdogInterval: const Duration(hours: 1),
    );
    try {
      final status = await supervisor.ensureRunning();
      expect(status.state, LocalBackendState.attached);
      expect(status.owned, isFalse);
      expect(status.port, 8787);
      expect(status.isRunning, isTrue);
      expect(spawned, 0);
    } finally {
      await supervisor.shutdown();
      supervisor.dispose();
    }
  });

  test('spawns a candidate, waits for the loopback probe and stops it on shutdown', () async {
    var spawns = 0;
    FakeBackendProcess? spawned;
    final supervisor = IoLocalBackendSupervisor(
      commands: () => [
        (port) => LocalBackendCommand('node', <String>['cli.js', 'local', '--no-open', '--port', '$port'], workingDirectory: '/repo', label: 'test'),
      ],
      probe: (port) async => spawns > 0 && port == 8787,
      spawner: (command) async {
        spawns += 1;
        expect(command.executable, 'node');
        expect(command.arguments, containsAllInOrder(<String>['cli.js', 'local', '--no-open', '--port', '8787']));
        expect(command.workingDirectory, '/repo');
        spawned = FakeBackendProcess(pid: 4321);
        return spawned!;
      },
      watchdogInterval: const Duration(hours: 1),
    );
    try {
      final status = await supervisor.ensureRunning();
      expect(status.state, LocalBackendState.running);
      expect(status.owned, isTrue);
      expect(status.port, 8787);
      expect(spawns, 1);
      await supervisor.shutdown();
      expect(spawned!.killed, isTrue);
      expect(supervisor.status.state, LocalBackendState.idle);
    } finally {
      supervisor.dispose();
      await spawned?.dispose();
    }
  });

  test('reports a failure when no backend command is available', () async {
    final supervisor = IoLocalBackendSupervisor(
      commands: () => const <LocalBackendCommandBuilder>[],
      probe: (_) async => false,
      watchdogInterval: const Duration(hours: 1),
    );
    try {
      final status = await supervisor.ensureRunning();
      expect(status.state, LocalBackendState.failed);
      expect(status.owned, isFalse);
      expect(status.message, contains('未找到 token-pulse 本机后端'));
    } finally {
      await supervisor.shutdown();
      supervisor.dispose();
    }
  });

  test('falls back to the next candidate when the first process exits', () async {
    var spawns = 0;
    var ready = false;
    final processes = <FakeBackendProcess>[];
    final supervisor = IoLocalBackendSupervisor(
      commands: () => [
        (port) => const LocalBackendCommand('first', <String>['local'], label: 'first'),
        (port) => const LocalBackendCommand('second', <String>['local'], label: 'second'),
      ],
      probe: (_) async => ready,
      spawner: (command) async {
        spawns += 1;
        final process = FakeBackendProcess(pid: 100 + spawns);
        processes.add(process);
        if (command.executable == 'first') {
          process.emitStderr('port 8787 already in use\n');
          scheduleMicrotask(() => process.finish(1));
        } else {
          ready = true;
        }
        return process;
      },
      probeInterval: const Duration(milliseconds: 5),
      startTimeout: const Duration(seconds: 2),
      watchdogInterval: const Duration(hours: 1),
    );
    try {
      final status = await supervisor.ensureRunning();
      expect(status.state, LocalBackendState.running);
      expect(status.owned, isTrue);
      expect(spawns, 2);
    } finally {
      await supervisor.shutdown();
      supervisor.dispose();
      for (final process in processes) {
        await process.dispose();
      }
    }
  });

  test('watchdog restarts an owned backend that exits unexpectedly', () async {
    var spawns = 0;
    var ready = false;
    final processes = <FakeBackendProcess>[];
    final supervisor = IoLocalBackendSupervisor(
      commands: () => [(port) => const LocalBackendCommand('node', <String>['cli.js'], label: 'test')],
      probe: (_) async => ready,
      spawner: (command) async {
        spawns += 1;
        final process = FakeBackendProcess(pid: 200 + spawns);
        processes.add(process);
        ready = true;
        return process;
      },
      probeInterval: const Duration(milliseconds: 5),
      startTimeout: const Duration(seconds: 2),
      watchdogInterval: const Duration(milliseconds: 30),
    );
    try {
      final first = await supervisor.ensureRunning();
      expect(first.state, LocalBackendState.running);
      expect(spawns, 1);
      ready = false;
      processes.first.finish(1);
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline) && (spawns < 2 || supervisor.status.state != LocalBackendState.running)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(spawns, 2);
      expect(supervisor.status.state, LocalBackendState.running);
      expect(supervisor.status.owned, isTrue);
    } finally {
      await supervisor.shutdown();
      supervisor.dispose();
      for (final process in processes) {
        await process.dispose();
      }
    }
  });

  test('default commands include the repository collector CLI with the requested port', () {
    final builders = defaultLocalBackendCommands();
    expect(builders, isNotEmpty);
    final commands = builders.map((build) => build(8791)).toList();
    expect(commands.every((command) => command.arguments.contains('local') && command.arguments.contains('--no-open') && command.arguments.contains('8791')), isTrue);
    final repoCli = File('packages/collector/dist/cli.js');
    if (repoCli.existsSync()) {
      final repo = commands.where((command) => command.label == 'repo').toList();
      expect(repo, hasLength(1));
      expect(File(repo.single.arguments.first).existsSync(), isTrue);
      expect(Directory(repo.single.workingDirectory!).existsSync(), isTrue);
      expect(File('${repo.single.workingDirectory}${Platform.pathSeparator}packages${Platform.pathSeparator}collector${Platform.pathSeparator}dist${Platform.pathSeparator}cli.js').existsSync(), isTrue);
    }
  });

  test('bundled Node runtime next to the app executable wins over PATH', () {
    final temp = Directory.systemTemp.createTempSync('tp-bundled-node-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    final exeName = Platform.isWindows ? 'node.exe' : 'node';
    final backendDir = Directory('${temp.path}${sep}local-backend')..createSync();
    final node = File('${backendDir.path}$sep$exeName')..writeAsStringSync('');
    final cli = File('${backendDir.path}${sep}cli.js')..writeAsStringSync('// cli');
    final pathDir = Directory('${temp.path}${sep}path-node')..createSync();
    File('${pathDir.path}$sep$exeName').writeAsStringSync('');
    final env = <String, String>{'PATH': pathDir.path, 'Path': pathDir.path};
    expect(findNodeExecutable(exeDir: temp.path, environment: env), node.path);
    final commands = defaultLocalBackendCommands(executableDir: temp.path, environment: env).map((build) => build(8791)).toList();
    final bundled = commands.singleWhere((command) => command.label == 'bundled');
    expect(bundled.executable, node.path);
    expect(bundled.arguments.first, cli.path);
    expect(bundled.arguments, containsAll(<String>['local', '--no-open', '--port', '8791']));
    expect(bundled.workingDirectory, temp.path);
  });

  test('Noop supervisor is unavailable and never starts anything', () async {
    final supervisor = NoopLocalBackendSupervisor();
    final status = await supervisor.ensureRunning();
    expect(status.available, isFalse);
    expect(status.state, LocalBackendState.unavailable);
    await supervisor.shutdown();
    supervisor.dispose();
  });
}
