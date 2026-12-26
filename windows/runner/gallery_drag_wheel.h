#ifndef RUNNER_GALLERY_DRAG_WHEEL_H_
#define RUNNER_GALLERY_DRAG_WHEEL_H_

#include <windows.h>
#include <windowsx.h>

// OLE's nested DoDragDrop loop removes mouse messages before Flutter's
// normal window procedure sees them. Only relay the wheel on the host UI
// thread while a local image is being dragged over the gallery.
namespace gallery_drag_wheel {
inline thread_local HHOOK hook = nullptr;
inline thread_local HWND view = nullptr;

inline LRESULT CALLBACK Relay(int code, WPARAM removal, LPARAM data) {
  if (code == HC_ACTION && removal == PM_REMOVE && view) {
    auto* message = reinterpret_cast<MSG*>(data);
    if (message->message == WM_MOUSEWHEEL &&
        (GET_KEYSTATE_WPARAM(message->wParam) & MK_LBUTTON)) {
      const POINT point{GET_X_LPARAM(message->lParam),
                        GET_Y_LPARAM(message->lParam)};
      RECT bounds{};
      if (GetWindowRect(view, &bounds) && PtInRect(&bounds, point)) {
        // Deliver the original delta and screen coordinates exactly once.
        // Flutter handles DPI conversion and selects the scrollable.
        message->message = WM_NULL;
        SendMessageW(view, WM_MOUSEWHEEL, message->wParam, message->lParam);
      }
    }
  }
  return CallNextHookEx(hook, code, removal, data);
}

inline bool SetView(HWND target) {
  if (!target) {
    view = nullptr;
    if (hook) {
      UnhookWindowsHookEx(hook);
      hook = nullptr;
    }
    return true;
  }
  if (GetWindowThreadProcessId(target, nullptr) != GetCurrentThreadId()) {
    return false;
  }
  if (!hook) {
    hook = SetWindowsHookExW(WH_GETMESSAGE, Relay, nullptr, GetCurrentThreadId());
  }
  if (!hook) return false;
  view = target;
  return true;
}
}  // namespace gallery_drag_wheel

#endif  // RUNNER_GALLERY_DRAG_WHEEL_H_
