#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kShowAfterFirstFrame = WM_APP + 1;
constexpr UINT kRefreshVisibleSurface = WM_APP + 2;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  surface_refresh_queued_ = false;
  foreground_surface_refreshed_ = false;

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

  flutter_controller_->engine()->SetNextFrameCallback([window = GetHandle()]() {
    PostMessage(window, kShowAfterFirstFrame, 0, 0);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::QueueSurfaceRefresh() {
  if (!surface_refresh_queued_) {
    surface_refresh_queued_ =
        PostMessage(GetHandle(), kRefreshVisibleSurface, 0, 0) != 0;
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_SETFOCUS && flutter_controller_ &&
      GetFocus() == hwnd && IsWindowEnabled(hwnd)) {
    // The system file dialog can return focus to its owner rather than the
    // Flutter child. Send keyboard input back to the view that owns the editor.
    SetFocus(flutter_controller_->view()->GetNativeWindow());
    return 0;
  }
  if (message == kShowAfterFirstFrame && flutter_controller_) {
    Show();
    QueueSurfaceRefresh();
    return 0;
  }
  if (message == kRefreshVisibleSurface) {
    surface_refresh_queued_ = false;
    if (flutter_controller_ && IsWindowVisible(hwnd) && !IsIconic(hwnd)) {
      foreground_surface_refreshed_ = GetForegroundWindow() == hwnd;
      flutter_controller_->ForceRedraw();
    }
    return 0;
  }
  if (message == WM_ACTIVATE && flutter_controller_ &&
      LOWORD(wparam) != WA_INACTIVE && HIWORD(wparam) == 0 &&
      !foreground_surface_refreshed_) {
    QueueSurfaceRefresh();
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
