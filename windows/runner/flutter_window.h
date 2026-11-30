#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>

#include "win32_window.h"
#include "window_reveal.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  FlutterWindow(const flutter::DartProject& project, bool start_in_tray);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  void OnClipboardHistoryPaste() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool UpdateWindowMaterial();
  bool material_enabled_ = false;
  bool material_dark_ = true;
  bool material_available_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> material_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> reveal_channel_;
  std::unique_ptr<WindowReveal> reveal_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> clipboard_history_channel_;

  // The project to run.
  flutter::DartProject project_;
  const bool start_in_tray_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
