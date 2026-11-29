#include "flutter_window.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  close_state_.reset();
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
    case WM_CLOSE: {
      if (!close_state_ || close_state_->approved || !flutter_controller_) {
        return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      }
      if (close_state_->pending) return 0;
      close_state_->pending = true;
      std::weak_ptr<CloseState> close_state = close_state_;
      flutter::MethodChannel<flutter::EncodableValue> channel(
          flutter_controller_->engine()->messenger(), "flutter/platform",
          &flutter::StandardMethodCodec::GetInstance());
      channel.InvokeMethod(
          "System.requestAppExit", nullptr,
          std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
              [close_state, hwnd](const flutter::EncodableValue* result) {
                const auto state = close_state.lock();
                if (!state) return;
                state->pending = false;
                if (!result) return;
                const auto* response = std::get_if<flutter::EncodableMap>(result);
                if (!response) return;
                const auto decision =
                    response->find(flutter::EncodableValue("response"));
                if (decision == response->end()) return;
                const auto* value =
                    std::get_if<std::string>(&decision->second);
                if (value && *value == "exit") {
                  state->approved = true;
                  PostMessage(hwnd, WM_CLOSE, 0, 0);
                }
              },
              [close_state](const std::string&, const std::string&,
                            const flutter::EncodableValue*) {
                if (const auto state = close_state.lock()) state->pending = false;
              },
              [close_state]() {
                if (const auto state = close_state.lock()) state->pending = false;
              }));
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
