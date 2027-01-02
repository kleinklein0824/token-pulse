#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <utility>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

const flutter::EncodableMap* ArgumentsMap(
    const flutter::MethodCall<flutter::EncodableValue>& call) {
  if (call.arguments() == nullptr) {
    return nullptr;
  }
  return std::get_if<flutter::EncodableMap>(call.arguments());
}

bool ReadBool(const flutter::EncodableMap& args, const char* key,
              bool fallback) {
  auto it = args.find(flutter::EncodableValue(std::string(key)));
  if (it == args.end()) {
    return fallback;
  }
  if (const bool* value = std::get_if<bool>(&it->second)) {
    return *value;
  }
  return fallback;
}

std::string ReadString(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(std::string(key)));
  if (it == args.end()) {
    return std::string();
  }
  if (const std::string* value = std::get_if<std::string>(&it->second)) {
    return *value;
  }
  return std::string();
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Native tray <-> Dart bridge. Dart receives user actions via the `action`
  // method call and pushes state (tooltip summary, LAN toggle, settings) back.
  tray_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "tokenpulse/tray",
      &flutter::StandardMethodCodec::GetInstance());
  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleTrayMethodCall(call, std::move(result));
      });

  tray_ = std::make_unique<TrayIcon>();
  tray_created_ = tray_->Create(
      GetHandle(), GetModuleHandle(nullptr), IDI_APP_ICON,
      [this](const std::string& action) { NotifyTrayAction(action); });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // `--minimized` starts silently in the tray; if the tray icon could not be
    // created, show the window so the app is never unreachable.
    if (!start_minimized_ || !tray_created_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (tray_) {
    tray_->Destroy();
    tray_.reset();
  }
  tray_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::NotifyTrayAction(const std::string& action) {
  if (!tray_channel_) {
    return false;
  }
  flutter::EncodableMap arguments;
  arguments[flutter::EncodableValue("action")] =
      flutter::EncodableValue(action);
  tray_channel_->InvokeMethod(
      "action", std::make_unique<flutter::EncodableValue>(arguments));
  return true;
}

void FlutterWindow::ShowAndFocus() {
  HWND window = GetHandle();
  if (window == nullptr) {
    return;
  }
  if (IsIconic(window)) {
    ShowWindow(window, SW_RESTORE);
  } else {
    ShowWindow(window, SW_SHOW);
  }
  SetWindowPos(window, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  SetForegroundWindow(window);
}

void FlutterWindow::HandleTrayMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const flutter::EncodableMap* args = ArgumentsMap(call);

  if (method == "initialize") {
    result->Success(flutter::EncodableValue(tray_created_));
  } else if (method == "setCloseToTray") {
    minimize_to_tray_ = args != nullptr
                            ? ReadBool(*args, "enabled", true)
                            : true;
    result->Success(flutter::EncodableValue(true));
  } else if (method == "setTooltip") {
    if (tray_ != nullptr && args != nullptr) {
      tray_->SetToolTip(Utf8ToWide(ReadString(*args, "tooltip")));
    }
    result->Success(flutter::EncodableValue(true));
  } else if (method == "setSummary") {
    if (tray_ != nullptr && args != nullptr) {
      tray_->SetSummary(Utf8ToWide(ReadString(*args, "summary")));
    }
    result->Success(flutter::EncodableValue(true));
  } else if (method == "setLanState") {
    if (tray_ != nullptr && args != nullptr) {
      tray_->SetLanState(ReadBool(*args, "available", false),
                         ReadBool(*args, "enabled", false));
    }
    result->Success(flutter::EncodableValue(true));
  } else if (method == "showWindow") {
    ShowAndFocus();
    result->Success(flutter::EncodableValue(true));
  } else if (method == "quit") {
    // Reply first, then close asynchronously so Dart can finish its cleanup
    // (the local-backend supervisor shuts down the bundled node.exe process).
    force_close_ = true;
    result->Success(flutter::EncodableValue(true));
    HWND window = GetHandle();
    if (window != nullptr) {
      PostMessage(window, WM_CLOSE, 0, 0);
    }
  } else if (method == "getAutoStart") {
    result->Success(flutter::EncodableValue(IsAutoStartEnabled()));
  } else if (method == "setAutoStart") {
    const bool enabled =
        args != nullptr ? ReadBool(*args, "enabled", false) : false;
    result->Success(flutter::EncodableValue(SetAutoStartEnabled(enabled)));
  } else {
    result->NotImplemented();
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Tray callbacks, popup menu commands and Explorer restarts.
  if (tray_ != nullptr) {
    if (message == TrayIcon::kCallbackMessage) {
      tray_->HandleMessage(message, wparam, lparam);
      return 0;
    }
    if (tray_->taskbar_created_message() != 0 &&
        message == tray_->taskbar_created_message()) {
      tray_->ReAdd();
      return 0;
    }
    if (message == WM_COMMAND &&
        tray_->HandleCommand(LOWORD(wparam))) {
      return 0;
    }
  }

  // Close button: hide to tray when enabled; otherwise ask Dart to shut down
  // the local backend before the process exits.
  if (message == WM_CLOSE && !force_close_) {
    if (minimize_to_tray_ && tray_created_) {
      ShowWindow(hwnd, SW_HIDE);
      return 0;
    }
    if (NotifyTrayAction("exit")) {
      return 0;
    }
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }

  // Windows shutdown/logoff must always be able to close the app.
  if (message == WM_ENDSESSION && wparam != 0) {
    force_close_ = true;
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
