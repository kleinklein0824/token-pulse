import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'local_backend.dart';

/// Minimal process handle so supervision can be unit-tested without dart:io.
abstract class LocalBackendProcess {
  Stream<List<int>> get stdout;
  Stream<List<int>> get stderr;
  Future<int> get exitCode;
  bool kill([ProcessSignal signal]);
  int get pid;
}

class _IoProcess implements LocalBackendProcess {
  _IoProcess(this._process);
  final Process _process;
  @override
  Stream<List<int>> get stdout => _process.stdout;
  @override
  Stream<List<int>> get stderr => _process.stderr;
  @override
  Future<int> get exitCode => _process.exitCode;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => _process.kill(signal);
  @override
  int get pid => _process.pid;
}

/// A candidate command for starting the local backend on [port].
class LocalBackendCommand {
  const LocalBackendCommand(this.executable, this.arguments, {this.workingDirectory, this.environment, this.runInShell = false, this.label = ''});

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;
  final Map<String, String>? environment;
  final bool runInShell;
  final String label;
}

typedef LocalBackendCommandBuilder = LocalBackendCommand Function(int port);
typedef LocalBackendProbe = Future<bool> Function(int port);
typedef LocalBackendSpawner = Future<LocalBackendProcess> Function(LocalBackendCommand command);

const int defaultLocalBackendPort = 8787;

/// Supervises a loopback TokenPulse local backend for desktop shells.
class IoLocalBackendSupervisor extends ChangeNotifier implements LocalBackendSupervisor {
  IoLocalBackendSupervisor({
    List<LocalBackendCommandBuilder> Function()? commands,
    LocalBackendProbe? probe,
    LocalBackendSpawner? spawner,
    this.preferredPort = defaultLocalBackendPort,
    this.watchdogInterval = const Duration(seconds: 10),
    this.startTimeout = const Duration(seconds: 12),
    this.probeInterval = const Duration(milliseconds: 200),
    this.probeTimeout = const Duration(milliseconds: 900),
  })  : _commandBuilders = commands,
        _probeFn = probe,
        _spawnFn = spawner;

  final List<LocalBackendCommandBuilder> Function()? _commandBuilders;
  final LocalBackendProbe? _probeFn;
  final LocalBackendSpawner? _spawnFn;
  final int preferredPort;
  final Duration watchdogInterval;
  final Duration startTimeout;
  final Duration probeInterval;
  final Duration probeTimeout;

  LocalBackendStatus _status = const LocalBackendStatus(state: LocalBackendState.idle);
  LocalBackendProcess? _process;
  bool _owned = false;
  bool _exited = false;
  bool _disposed = false;
  bool _shutdownRequested = false;
  Future<LocalBackendStatus>? _inFlight;
  Timer? _watchdog;
  final List<StreamSubscription<String>> _subscriptions = <StreamSubscription<String>>[];
  String? _lastLogLine;

  @override
  LocalBackendStatus get status => _status;

  @override
  LocalBackendStatus get value => _status;

  void _set(LocalBackendStatus next) {
    if (_disposed) return;
    _status = next;
    notifyListeners();
  }

  Future<bool> _runProbe(int port) async {
    try {
      final probe = _probeFn;
      if (probe != null) return await probe(port).timeout(probeTimeout, onTimeout: () => false);
      return await _httpProbe(port);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _httpProbe(int port) async {
    final client = HttpClient()..connectionTimeout = probeTimeout;
    try {
      final request = await client.getUrl(Uri.parse('http://127.0.0.1:$port/api/v1/local/pair')).timeout(probeTimeout);
      final response = await request.close().timeout(probeTimeout);
      final body = await response.transform(utf8.decoder).join().timeout(probeTimeout);
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(body);
      return decoded is Map && decoded['ok'] == true && decoded['mode'] == 'local';
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<LocalBackendStatus> ensureRunning() {
    final running = _inFlight;
    if (running != null) return running;
    final future = _ensureRunningLocked();
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
    return future;
  }

  Future<LocalBackendStatus> _ensureRunningLocked() async {
    if (_disposed || _shutdownRequested) return _status;
    _shutdownRequested = false;
    final port = preferredPort;
    if (_owned && _process != null && !_exited && await _runProbe(port)) {
      _set(LocalBackendStatus(state: LocalBackendState.running, owned: true, port: port, message: '桌面应用已启动并守护本机后端'));
      _startWatchdog();
      return _status;
    }
    _detachProcess();
    _set(LocalBackendStatus(state: LocalBackendState.checking, port: port, message: '正在检查本机后端…'));
    if (await _runProbe(port)) {
      _set(LocalBackendStatus(state: LocalBackendState.attached, owned: false, port: port, message: '已连接到正在运行的本机后端'));
      _startWatchdog();
      return _status;
    }
    _set(LocalBackendStatus(state: LocalBackendState.starting, port: port, message: '正在启动本机后端…'));
    final builders = (_commandBuilders ?? defaultLocalBackendCommands)();
    if (builders.isEmpty) {
      _set(LocalBackendStatus(
        state: LocalBackendState.failed,
        port: port,
        message: '未找到 token-pulse 本机后端（请先在项目根目录运行 pnpm build，或安装 token-pulse 命令）',
      ));
      _startWatchdog();
      return _status;
    }
    String lastError = '本机后端未能在 127.0.0.1:$port 就绪（端口可能被其他程序占用）';
    for (final build in builders) {
      if (_disposed || _shutdownRequested) break;
      final command = build(port);
      LocalBackendProcess process;
      try {
        final spawner = _spawnFn ?? _defaultSpawn;
        process = await spawner(command);
      } catch (error) {
        lastError = '无法启动本机后端（${command.label.isEmpty ? command.executable : command.label}）：$error';
        continue;
      }
      _process = process;
      _owned = true;
      _exited = false;
      _lastLogLine = null;
      _attachProcess(process);
      final ready = await _waitReady(process, port);
      if (ready) {
        _set(LocalBackendStatus(state: LocalBackendState.running, owned: true, port: port, message: '桌面应用已启动并守护本机后端'));
        _startWatchdog();
        return _status;
      }
      if (!_exited) process.kill(ProcessSignal.sigkill);
      _detachProcess();
      if (await _runProbe(port)) {
        _set(LocalBackendStatus(state: LocalBackendState.attached, owned: false, port: port, message: '已连接到正在运行的本机后端'));
        _startWatchdog();
        return _status;
      }
      lastError = _lastLogLine != null && _lastLogLine!.isNotEmpty
          ? '本机后端未能就绪：$_lastLogLine'
          : '本机后端未能就绪（127.0.0.1:$port 可能被占用，或 node 不可用）';
    }
    if (!_disposed && !_shutdownRequested) {
      _set(LocalBackendStatus(state: LocalBackendState.failed, port: port, message: lastError));
      _startWatchdog();
    }
    return _status;
  }

  Future<LocalBackendProcess> _defaultSpawn(LocalBackendCommand command) async {
    final process = await Process.start(
      command.executable,
      command.arguments,
      workingDirectory: command.workingDirectory,
      environment: command.environment,
      runInShell: command.runInShell,
    );
    return _IoProcess(process);
  }

  void _attachProcess(LocalBackendProcess process) {
    void listen(Stream<List<int>> stream) {
      final subscription = stream.transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          final trimmed = line.trim();
          if (trimmed.isNotEmpty) _lastLogLine = trimmed;
        },
        onError: (_) {},
        cancelOnError: false,
      );
      _subscriptions.add(subscription);
    }

    listen(process.stdout);
    listen(process.stderr);
    process.exitCode.then((_) {
      if (identical(_process, process)) {
        _exited = true;
      }
    }, onError: (_) {
      if (identical(_process, process)) _exited = true;
    });
  }

  void _detachProcess() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _process = null;
    _owned = false;
    _exited = false;
  }

  Future<bool> _waitReady(LocalBackendProcess process, int port) async {
    final deadline = DateTime.now().add(startTimeout);
    while (DateTime.now().isBefore(deadline)) {
      if (_disposed || _shutdownRequested) return false;
      if (await _runProbe(port)) return true;
      if (_exited) return await _runProbe(port);
      await Future<void>.delayed(probeInterval);
    }
    return _runProbe(port);
  }

  void _startWatchdog() {
    _watchdog?.cancel();
    if (_disposed) return;
    _watchdog = Timer.periodic(watchdogInterval, (_) {
      if (_disposed || _shutdownRequested || _inFlight != null) return;
      if (_owned) {
        final process = _process;
        if (process == null || _exited) {
          unawaited(ensureRunning());
        }
      } else if (_status.state == LocalBackendState.attached) {
        unawaited(_recheckAttached());
      }
    });
  }

  Future<void> _recheckAttached() async {
    if (_disposed || _shutdownRequested || _inFlight != null) return;
    final port = _status.port ?? preferredPort;
    if (await _runProbe(port)) return;
    if (!_disposed && !_shutdownRequested && _inFlight == null) {
      unawaited(ensureRunning());
    }
  }

  @override
  Future<void> shutdown() async {
    _shutdownRequested = true;
    _watchdog?.cancel();
    _watchdog = null;
    final process = _process;
    final owned = _owned;
    if (owned && process != null && !_exited) {
      try {
        process.kill(ProcessSignal.sigterm);
      } catch (_) {}
      try {
        await process.exitCode.timeout(const Duration(milliseconds: 1500));
      } catch (_) {
        try {
          process.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    }
    _detachProcess();
    _set(LocalBackendStatus(state: LocalBackendState.idle, port: preferredPort, message: '本机后端已停止'));
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    _watchdog = null;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    super.dispose();
  }
}

String? _findUpwards(String relativePath, {int maxDepth = 9}) {
  final starts = <Directory>[Directory.current, File(Platform.resolvedExecutable).parent];
  for (final start in starts) {
    var dir = start;
    for (var depth = 0; depth < maxDepth; depth += 1) {
      final candidate = File('${dir.path}${Platform.pathSeparator}$relativePath');
      if (candidate.existsSync()) return candidate.path;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  return null;
}

String? _findRepoRoot(String cliPath) {
  // <repo>/packages/collector/dist/cli.js -> <repo>/packages -> <repo>
  final packagesDir = File(cliPath).parent.parent.parent;
  final root = packagesDir.parent;
  return root.existsSync() ? root.path : null;
}

/// Candidate commands for starting the local backend, best first.
List<LocalBackendCommandBuilder> defaultLocalBackendCommands({String? executableDir, Map<String, String>? environment}) {
  final builders = <LocalBackendCommandBuilder>[];
  final env = environment ?? Platform.environment;
  final exeDir = executableDir ?? File(Platform.resolvedExecutable).parent.path;
  final sep = Platform.pathSeparator;
  final nodeBin = findNodeExecutable(exeDir: exeDir, environment: env);
  List<String> localArgs(int port) => <String>['local', '--no-open', '--port', '$port', '--parent-pid', '$pid'];
  final explicit = env['TOKEN_PULSE_LOCAL_CLI']?.trim();
  if (explicit != null && explicit.isNotEmpty) {
    if (explicit.endsWith('.js') || explicit.endsWith('.mjs') || explicit.endsWith('.cjs')) {
      builders.add((port) => LocalBackendCommand(nodeBin, <String>[explicit, ...localArgs(port)], label: 'TOKEN_PULSE_LOCAL_CLI'));
    } else {
      builders.add((port) => LocalBackendCommand(explicit, localArgs(port), runInShell: Platform.isWindows, label: 'TOKEN_PULSE_LOCAL_CLI'));
    }
  }
  final bundled = File('$exeDir${sep}local-backend${sep}cli.js');
  if (bundled.existsSync()) {
    builders.add((port) => LocalBackendCommand(nodeBin, <String>[bundled.path, ...localArgs(port)], workingDirectory: exeDir, label: 'bundled'));
  }
  final sidecar = File('$exeDir$sep${Platform.isWindows ? 'token-pulse.exe' : 'token-pulse'}');
  if (sidecar.existsSync()) {
    builders.add((port) => LocalBackendCommand(sidecar.path, localArgs(port), workingDirectory: exeDir, label: 'sidecar'));
  }
  final cli = _findUpwards('packages${sep}collector${sep}dist${sep}cli.js');
  if (cli != null) {
    final repoRoot = _findRepoRoot(cli);
    builders.add((port) => LocalBackendCommand(nodeBin, <String>[cli, ...localArgs(port)], workingDirectory: repoRoot, label: 'repo'));
  }
  builders.add((port) => LocalBackendCommand('token-pulse', localArgs(port), runInShell: true, label: 'PATH token-pulse'));
  return builders;
}

/// Resolve the Node.js executable automatically: TOKEN_PULSE_NODE, a Node
/// runtime bundled next to the app executable (installer / portable builds),
/// PATH, then standard Windows/macOS/Linux install locations. Falls back to
/// the bare name.
String findNodeExecutable({String? exeDir, Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final explicit = env['TOKEN_PULSE_NODE']?.trim();
  if (explicit != null && explicit.isNotEmpty) return explicit;
  final sep = Platform.pathSeparator;
  final exeName = Platform.isWindows ? 'node.exe' : 'node';
  final appDir = exeDir ?? File(Platform.resolvedExecutable).parent.path;
  for (final dir in <String>['$appDir${sep}local-backend', '$appDir${sep}local-backend${sep}runtime', '$appDir${sep}runtime', appDir]) {
    final candidate = File('$dir$sep$exeName');
    if (candidate.existsSync()) return candidate.path;
  }
  final pathEnv = env['PATH'] ?? env['Path'] ?? '';
  for (final raw in pathEnv.split(Platform.isWindows ? ';' : ':')) {
    final dir = raw.trim().replaceAll('"', '');
    if (dir.isEmpty) continue;
    final candidate = File('$dir$sep$exeName');
    if (candidate.existsSync()) return candidate.path;
  }
  final dirs = <String>[];
  if (Platform.isWindows) {
    final programFiles = env['ProgramFiles'] ?? r'C:\Program Files';
    final programFilesX86 = env['ProgramFiles(x86)'];
    final localAppData = env['LOCALAPPDATA'] ?? '';
    final appData = env['APPDATA'] ?? '';
    final userProfile = env['USERPROFILE'] ?? '';
    final nvmSymlink = env['NVM_SYMLINK'] ?? '';
    dirs.add('$programFiles${sep}nodejs');
    if (programFilesX86 != null && programFilesX86.isNotEmpty) dirs.add('$programFilesX86${sep}nodejs');
    if (localAppData.isNotEmpty) {
      dirs.addAll(<String>[
        '$localAppData${sep}Programs${sep}nodejs',
        '$localAppData${sep}Volta${sep}bin',
        '$localAppData${sep}Microsoft${sep}WinGet${sep}Links',
      ]);
    }
    if (nvmSymlink.isNotEmpty) dirs.add(nvmSymlink);
    if (appData.isNotEmpty) dirs.addAll(<String>['$appData${sep}nvm${sep}current', '$appData${sep}npm']);
    if (userProfile.isNotEmpty) {
      dirs.addAll(<String>['$userProfile$sep.volta${sep}bin', '$userProfile${sep}scoop${sep}shims']);
    }
  } else {
    dirs.addAll(<String>['/usr/local/bin', '/opt/homebrew/bin', '/usr/bin']);
  }
  for (final dir in dirs) {
    final candidate = File('$dir$sep$exeName');
    if (candidate.existsSync()) return candidate.path;
  }
  return exeName;
}
