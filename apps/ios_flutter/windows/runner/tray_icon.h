#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>
#include <shellapi.h>

#include <functional>
#include <string>

// Lightweight native Win32 system tray icon for TokenPulse. It uses the
// runner's own app icon resource (resources/app_icon.ico) and a popup menu;
// actions are forwarded to Dart through the `tokenpulse/tray` method channel.
class TrayIcon {
 public:
  using ActionCallback = std::function<void(const std::string& action)>;

  // Custom window message used by Shell_NotifyIcon callbacks.
  static constexpr UINT kCallbackMessage = WM_APP + 101;

  TrayIcon();
  ~TrayIcon();

  TrayIcon(const TrayIcon&) = delete;
  TrayIcon& operator=(const TrayIcon&) = delete;

  // Creates the tray icon. `icon_resource_id` is an icon resource in
  // `instance` (IDI_APP_ICON). Returns false when Shell_NotifyIcon fails.
  bool Create(HWND window,
              HINSTANCE instance,
              int icon_resource_id,
              ActionCallback on_action);

  // Removes the icon and releases the loaded HICON. Safe to call twice.
  void Destroy();

  // Re-adds the icon after Explorer restarted (TaskbarCreated).
  void ReAdd();

  void SetToolTip(const std::wstring& text);
  void SetSummary(const std::wstring& text);
  void SetLanState(bool available, bool enabled);

  // Handles the tray callback message (left click opens the dashboard, right
  // click shows the context menu).
  void HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Handles WM_COMMAND ids emitted by the popup menu. Returns true when the
  // command belongs to the tray menu.
  bool HandleCommand(WORD command);

  // Brings the main window back from the tray (restores, shows and focuses).
  void ShowAndFocus();

  UINT taskbar_created_message() const { return taskbar_created_message_; }

 private:
  enum TrayMenuCommand : UINT {
    kMenuShow = 1,
    kMenuIsland = 2,
    kMenuLan = 3,
    kMenuExit = 4,
  };

  bool AddIcon();
  void RemoveIcon();
  void UpdateTip();
  void ShowContextMenu();
  void Notify(const std::string& action);

  HWND window_ = nullptr;
  HINSTANCE instance_ = nullptr;
  HICON icon_ = nullptr;
  bool owns_icon_ = false;
  bool icon_added_ = false;
  ActionCallback on_action_;
  std::wstring tooltip_ = L"TokenPulse";
  std::wstring summary_ = L"今日用量速览：暂无数据";
  bool lan_available_ = false;
  bool lan_enabled_ = false;
  UINT taskbar_created_message_ = 0;
};

// Converts a UTF-8 string (from the Dart method channel) to UTF-16.
std::wstring Utf8ToWide(const std::string& utf8);

// Per-user auto-start entry:
//   HKCU\Software\Microsoft\Windows\CurrentVersion\Run
//   value name: TokenPulse
//   value data: "<path to token_pulse.exe>" --minimized
// No administrator privileges are required. Both helpers return false on any
// registry failure.
bool IsAutoStartEnabled();
bool SetAutoStartEnabled(bool enabled);

#endif  // RUNNER_TRAY_ICON_H_
