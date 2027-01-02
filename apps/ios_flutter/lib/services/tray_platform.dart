
/// Callback invoked when the native tray forwards a user action. Known
/// actions: `show`, `openDashboard`, `openIsland`, `toggleLan`, `exit`.
typedef TrayActionHandler = void Function(String action);

/// Platform abstraction for the Windows system tray integration.
///
/// The production implementation on Windows talks to the native runner over
/// the `tokenpulse/tray` method channel; every other platform (iOS, Web, tests,
/// macOS/Linux) receives [UnsupportedTrayPlatform], so no Windows-only plugin
/// leaks into those builds.
abstract class TrayPlatform {
  /// True only on the Windows desktop build with a native tray implementation.
  bool get isSupported;

  /// Registers (or clears) the handler for tray-originated user actions.
  void setActionHandler(TrayActionHandler? handler);

  /// Wires up the tray icon. Returns true when the tray icon was created.
  Future<bool> initialize();

  /// Tells the native window whether the close button hides to the tray.
  Future<void> setCloseToTray(bool enabled);

  /// Updates the hover tooltip, e.g. `TokenPulse · 今日 12.4M tokens · $1.85`.
  Future<void> setTooltip(String tooltip);

  /// Updates the read-only today-usage line shown in the tray menu.
  Future<void> setSummary(String summary);

  /// Updates the LAN toggle state shown (and toggled) by the tray menu.
  Future<void> setLanState({required bool available, required bool enabled});

  /// Shows, restores and focuses the main window.
  Future<void> showWindow();

  /// Really quits the process (after Dart has stopped the local backend).
  Future<void> quit();

  /// Reads the per-user Windows auto-start registry entry.
  Future<bool> getAutoStart();

  /// Writes the per-user Windows auto-start registry entry and returns whether
  /// the persisted state matches [enabled].
  Future<bool> setAutoStart(bool enabled);
}

/// No-op implementation used on iOS, Web, macOS, Linux and tests.
class UnsupportedTrayPlatform implements TrayPlatform {
  const UnsupportedTrayPlatform();

  @override
  bool get isSupported => false;

  @override
  void setActionHandler(TrayActionHandler? handler) {}

  @override
  Future<bool> initialize() async => false;

  @override
  Future<void> setCloseToTray(bool enabled) async {}

  @override
  Future<void> setTooltip(String tooltip) async {}

  @override
  Future<void> setSummary(String summary) async {}

  @override
  Future<void> setLanState({required bool available, required bool enabled}) async {}

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> quit() async {}

  @override
  Future<bool> getAutoStart() async => false;

  @override
  Future<bool> setAutoStart(bool enabled) async => false;
}
