#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "file_picker.h"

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
  SetupWindowControlChannel();
  SetupPipeChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupWindowControlChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "celeste/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (!hwnd) {
          result->Success(flutter::EncodableValue(false));
          return;
        }
        const std::string& method = call.method_name();
        if (method == "startDrag") {
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "show") {
          ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
          SetForegroundWindow(hwnd);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "toggleMaximize") {
          bool maximized = IsZoomed(hwnd) != FALSE;
          ShowWindow(hwnd, maximized ? SW_RESTORE : SW_MAXIMIZE);
          result->Success(flutter::EncodableValue(!maximized));
        } else if (method == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "pickPath") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            PickPath(hwnd, *args, *result);
          } else {
            result->Error("invalid_arguments");
          }
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::SetupPipeChannel() {
  pipe_bridge_ = std::make_unique<PipeBridge>(GetHandle());
  pipe_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "celeste/pipe",
          &flutter::StandardMethodCodec::GetInstance());

  pipe_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (!pipe_bridge_) {
          result->Success(flutter::EncodableValue(false));
          return;
        }
        const std::string& method = call.method_name();
        if (method == "connect") {
          std::string name_utf8 = "CelesteMusicPlayer.Bridge.v1";
          if (const auto* s = std::get_if<std::string>(call.arguments())) {
            if (!s->empty()) name_utf8 = *s;
          }
          int wlen = MultiByteToWideChar(CP_UTF8, 0, name_utf8.c_str(), -1,
                                         nullptr, 0);
          std::wstring wide_name(wlen > 0 ? wlen - 1 : 0, L'\0');
          if (wlen > 1) {
            MultiByteToWideChar(CP_UTF8, 0, name_utf8.c_str(), -1,
                                wide_name.data(), wlen);
          }
          bool ok = pipe_bridge_->Connect(wide_name);
          result->Success(flutter::EncodableValue(ok));
        } else if (method == "sendLine") {
          if (const auto* line = std::get_if<std::string>(call.arguments())) {
            bool ok = pipe_bridge_->SendLine(*line);
            result->Success(flutter::EncodableValue(ok));
          } else {
            result->Success(flutter::EncodableValue(false));
          }
        } else if (method == "disconnect") {
          pipe_bridge_->Disconnect();
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::OnDestroy() {
  if (pipe_bridge_) {
    pipe_bridge_->Disconnect();
    pipe_bridge_ = nullptr;
  }
  pipe_channel_ = nullptr;
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case kMsgPipeLinesReady:
      if (pipe_bridge_ && pipe_channel_) {
        auto lines = pipe_bridge_->DrainIncomingLines();
        for (auto& line : lines) {
          pipe_channel_->InvokeMethod(
              "onLine",
              std::make_unique<flutter::EncodableValue>(std::move(line)));
        }
      }
      return 0;
    case kMsgPipeDisconnected:
      if (pipe_channel_) {
        pipe_channel_->InvokeMethod("onDisconnected", nullptr);
      }
      return 0;
    case WM_SIZE:
      if (window_channel_ &&
          (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED)) {
        bool maximized = (wparam == SIZE_MAXIMIZED);
        window_channel_->InvokeMethod(
            "windowStateChanged",
            std::make_unique<flutter::EncodableValue>(maximized));
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
