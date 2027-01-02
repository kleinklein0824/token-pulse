#include "tray_icon.h"

#include <strsafe.h>

#include <vector>

namespace {

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValue[] = L"TokenPulse";
constexpr size_t kMaxAutoStartCommand = 1024;

std::wstring BuildAutoStartCommand() {
  std::vector<wchar_t> buffer(MAX_PATH);
  for (;;) {
    const DWORD length = GetModuleFileNameW(
        nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (length == 0) {
      return std::wstring();
    }
    if (length < buffer.size() - 1) {
      break;
    }
    // The path may be longer than MAX_PATH; grow the buffer and retry.
    if (buffer.size() >= 32768) {
      return std::wstring();
    }
    buffer.resize(buffer.size() * 2);
  }
  std::wstring command = L"\"";
  command += buffer.data();
  command += L"\" --minimized";
  return command;
}

}  // namespace

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int length = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                         static_cast<int>(utf8.size()),
                                         nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), length);
  return wide;
}

bool IsAutoStartEnabled() {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kRunKey, 0, KEY_QUERY_VALUE, &key) !=
      ERROR_SUCCESS) {
    return false;
  }
  wchar_t value[kMaxAutoStartCommand];
  DWORD size = sizeof(value);
  DWORD type = 0;
  const LSTATUS status =
      RegGetValueW(key, nullptr, kRunValue, RRF_RT_REG_SZ, &type, value, &size);
  RegCloseKey(key);
  return status == ERROR_SUCCESS && size > sizeof(wchar_t) && value[0] != L'\0';
}

bool SetAutoStartEnabled(bool enabled) {
  HKEY key = nullptr;
  const LSTATUS open_status = RegCreateKeyExW(
      HKEY_CURRENT_USER, kRunKey, 0, nullptr, 0,
      KEY_SET_VALUE | KEY_QUERY_VALUE, nullptr, &key, nullptr);
  if (open_status != ERROR_SUCCESS) {
    return false;
  }
  LSTATUS status = ERROR_SUCCESS;
  if (enabled) {
    const std::wstring command = BuildAutoStartCommand();
    if (command.empty()) {
      RegCloseKey(key);
      return false;
    }
    status = RegSetValueExW(
        key, kRunValue, 0, REG_SZ,
        reinterpret_cast<const BYTE*>(command.c_str()),
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
  } else {
    status = RegDeleteValueW(key, kRunValue);
    if (status == ERROR_FILE_NOT_FOUND) {
      status = ERROR_SUCCESS;
    }
  }
  RegCloseKey(key);
  if (status != ERROR_SUCCESS) {
    return false;
  }
  // Read back so Dart always sees the persisted registry state.
  return IsAutoStartEnabled() == enabled;
}

TrayIcon::TrayIcon() = default;

TrayIcon::~TrayIcon() {
  Destroy();
}

bool TrayIcon::Create(HWND window,
                      HINSTANCE instance,
                      int icon_resource_id,
                      ActionCallback on_action) {
  Destroy();
  window_ = window;
  instance_ = instance;
  on_action_ = std::move(on_action);
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");

  // Load the small tray icon at the system's configured small-icon size so it
  // stays crisp on high-DPI displays. Fall back to the shared icon resource.
  const int width = GetSystemMetrics(SM_CXSMICON);
  const int height = GetSystemMetrics(SM_CYSMICON);
  if (width > 0 && height > 0) {
    icon_ = static_cast<HICON>(LoadImageW(
        instance_, MAKEINTRESOURCEW(icon_resource_id), IMAGE_ICON, width,
        height, LR_DEFAULTCOLOR));
    owns_icon_ = icon_ != nullptr;
  }
  if (icon_ == nullptr) {
    icon_ = LoadIconW(instance_, MAKEINTRESOURCEW(icon_resource_id));
    owns_icon_ = false;
  }
  if (icon_ == nullptr) {
    icon_ = LoadIcon(nullptr, IDI_APPLICATION);
    owns_icon_ = false;
  }
  return AddIcon();
}

void TrayIcon::Destroy() {
  RemoveIcon();
  if (owns_icon_ && icon_ != nullptr) {
    DestroyIcon(icon_);
  }
  icon_ = nullptr;
  owns_icon_ = false;
  on_action_ = nullptr;
  window_ = nullptr;
}

bool TrayIcon::AddIcon() {
  if (window_ == nullptr || icon_added_) {
    return icon_added_;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(NOTIFYICONDATAW);
  data.hWnd = window_;
  data.uID = 1;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  data.uCallbackMessage = kCallbackMessage;
  data.hIcon = icon_;
  StringCchCopyW(data.szTip, _countof(data.szTip), tooltip_.c_str());
  if (!Shell_NotifyIconW(NIM_ADD, &data)) {
    return false;
  }
  icon_added_ = true;
  return true;
}

void TrayIcon::RemoveIcon() {
  if (!icon_added_ || window_ == nullptr) {
    icon_added_ = false;
    return;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(NOTIFYICONDATAW);
  data.hWnd = window_;
  data.uID = 1;
  Shell_NotifyIconW(NIM_DELETE, &data);
  icon_added_ = false;
}

void TrayIcon::ReAdd() {
  if (window_ == nullptr) {
    return;
  }
  icon_added_ = false;
  AddIcon();
}

void TrayIcon::UpdateTip() {
  if (!icon_added_ || window_ == nullptr) {
    return;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(NOTIFYICONDATAW);
  data.hWnd = window_;
  data.uID = 1;
  data.uFlags = NIF_TIP;
  StringCchCopyW(data.szTip, _countof(data.szTip), tooltip_.c_str());
  Shell_NotifyIconW(NIM_MODIFY, &data);
}

void TrayIcon::SetToolTip(const std::wstring& text) {
  tooltip_ = text.empty() ? L"TokenPulse" : text;
  UpdateTip();
}

void TrayIcon::SetSummary(const std::wstring& text) {
  summary_ = text.empty() ? L"今日用量速览：暂无数据" : text;
}

void TrayIcon::SetLanState(bool available, bool enabled) {
  lan_available_ = available;
  lan_enabled_ = enabled;
}

void TrayIcon::Notify(const std::string& action) {
  if (on_action_) {
    on_action_(action);
  }
}

void TrayIcon::ShowAndFocus() {
  if (window_ == nullptr) {
    return;
  }
  if (IsIconic(window_)) {
    ShowWindow(window_, SW_RESTORE);
  } else {
    ShowWindow(window_, SW_SHOW);
  }
  // Toggle topmost briefly so Windows reliably brings the window to front.
  SetWindowPos(window_, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  SetForegroundWindow(window_);
}

void TrayIcon::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  (void)wparam;
  if (message != kCallbackMessage) {
    return;
  }
  switch (lparam) {
    case WM_LBUTTONUP:
    case WM_LBUTTONDBLCLK:
      ShowAndFocus();
      Notify("show");
      break;
    case WM_RBUTTONUP:
    case WM_CONTEXTMENU:
      ShowContextMenu();
      break;
    default:
      break;
  }
}

void TrayIcon::ShowContextMenu() {
  if (window_ == nullptr) {
    return;
  }
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kMenuShow, L"打开主看板");
  AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, summary_.c_str());
  AppendMenuW(menu, MF_STRING, kMenuIsland, L"打开用量灵动岛");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  UINT lan_flags = MF_STRING;
  lan_flags |= lan_enabled_ ? MF_CHECKED : MF_UNCHECKED;
  if (!lan_available_) {
    lan_flags |= MF_GRAYED;
  }
  const std::wstring lan_label =
      lan_available_ ? L"局域网访问" : L"局域网访问（本机服务未连接）";
  AppendMenuW(menu, lan_flags, kMenuLan, lan_label.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuExit, L"退出 TokenPulse");

  // Required by the shell so the popup menu dismisses when clicking elsewhere.
  SetForegroundWindow(window_);
  POINT cursor{};
  GetCursorPos(&cursor);
  TrackPopupMenuEx(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, cursor.x, cursor.y,
                   window_, nullptr);
  PostMessageW(window_, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

bool TrayIcon::HandleCommand(WORD command) {
  switch (command) {
    case kMenuShow:
      ShowAndFocus();
      Notify("openDashboard");
      return true;
    case kMenuIsland:
      ShowAndFocus();
      Notify("openIsland");
      return true;
    case kMenuLan:
      if (lan_available_) {
        Notify("toggleLan");
      }
      return true;
    case kMenuExit:
      Notify("exit");
      return true;
    default:
      return false;
  }
}
