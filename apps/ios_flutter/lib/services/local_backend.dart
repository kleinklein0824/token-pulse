import 'package:flutter/foundation.dart';

/// Lifecycle state of the optional local TokenPulse backend process.
enum LocalBackendState { unavailable, idle, checking, starting, attached, running, failed }

/// Snapshot of the desktop shell's local backend supervision.
@immutable
class LocalBackendStatus {
  const LocalBackendStatus({required this.state, this.owned = false, this.launched = false, this.port, this.message});

  final LocalBackendState state;

  /// True when this desktop app spawned the backend and will stop it on exit.
  final bool owned;
  /// True when this action actually started the backend (e.g. via the web launcher helper).
  final bool launched;
  final int? port;
  final String? message;

  /// False on platforms that cannot host the local backend (web, mobile, tests).
  bool get available => state != LocalBackendState.unavailable;
  bool get isRunning => state == LocalBackendState.running || state == LocalBackendState.attached;
  bool get isBusy => state == LocalBackendState.checking || state == LocalBackendState.starting;

  @override
  String toString() => 'LocalBackendStatus(state: $state, owned: $owned, launched: $launched, port: $port, message: $message)';
}

/// Starts, watches and stops the local backend on desktop shells.
abstract class LocalBackendSupervisor implements ValueListenable<LocalBackendStatus> {
  LocalBackendStatus get status;

  /// Probe the preferred loopback port; attach when a local backend is already
  /// running, otherwise spawn one and wait until it answers.
  Future<LocalBackendStatus> ensureRunning();

  /// Stop the backend if this app owns it; an attached external backend stays up.
  Future<void> shutdown();

  void dispose();
}

/// Default implementation for web, mobile and tests: never starts a process.
class NoopLocalBackendSupervisor extends ChangeNotifier implements LocalBackendSupervisor {
  final LocalBackendStatus _status = const LocalBackendStatus(state: LocalBackendState.unavailable);

  @override
  LocalBackendStatus get status => _status;

  @override
  LocalBackendStatus get value => _status;

  @override
  Future<LocalBackendStatus> ensureRunning() async => _status;

  @override
  Future<void> shutdown() async {}
}
