#include "pc_min_size.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>
#include <commctrl.h>

#include <algorithm>
#include <cmath>
#include <memory>
#include <vector>

namespace {

constexpr wchar_t kMinW[] = L"PcAlwaysMinW";
constexpr wchar_t kMinH[] = L"PcAlwaysMinH";
constexpr UINT_PTR kSubclassId = 0x50434D53;  // "PCMS"

// One channel per window's engine, kept for the life of the process (the
// handler only acts while its window still exists).
std::vector<std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>>
    g_channels;

LRESULT CALLBACK MinSizeProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam,
                             UINT_PTR id, DWORD_PTR) {
  if (msg == WM_GETMINMAXINFO) {
    LRESULT r = ::DefSubclassProc(hwnd, msg, wparam, lparam);
    auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
    const auto w = static_cast<LONG>(
        reinterpret_cast<INT_PTR>(::GetPropW(hwnd, kMinW)));
    const auto h = static_cast<LONG>(
        reinterpret_cast<INT_PTR>(::GetPropW(hwnd, kMinH)));
    if (w > 0) mmi->ptMinTrackSize.x = (std::max)(mmi->ptMinTrackSize.x, w);
    if (h > 0) mmi->ptMinTrackSize.y = (std::max)(mmi->ptMinTrackSize.y, h);
    return r;
  }
  if (msg == WM_NCDESTROY) {
    ::RemovePropW(hwnd, kMinW);
    ::RemovePropW(hwnd, kMinH);
    ::RemoveWindowSubclass(hwnd, MinSizeProc, id);
  }
  return ::DefSubclassProc(hwnd, msg, wparam, lparam);
}

// [w] x [h] in logical pixels: the content area the window must keep. Turned
// into a window size for this window's DPI and frame, never larger than the
// work area of its monitor (the screen wins), and the window grows to it now
// if it is smaller.
void Apply(HWND view, double w, double h) {
  if (!::IsWindow(view)) return;
  HWND root = ::GetAncestor(view, GA_ROOT);
  if (!root) return;
  const UINT dpi = ::GetDpiForWindow(root);
  const double scale = dpi > 0 ? dpi / 96.0 : 1.0;
  RECT wr{}, cr{};
  ::GetWindowRect(root, &wr);
  ::GetClientRect(root, &cr);
  const LONG frame_w = (wr.right - wr.left) - (cr.right - cr.left);
  const LONG frame_h = (wr.bottom - wr.top) - (cr.bottom - cr.top);
  LONG min_w = static_cast<LONG>(std::ceil(w * scale)) + frame_w;
  LONG min_h = static_cast<LONG>(std::ceil(h * scale)) + frame_h;

  MONITORINFO mi{sizeof(mi)};
  if (::GetMonitorInfoW(::MonitorFromWindow(root, MONITOR_DEFAULTTONEAREST),
                        &mi)) {
    min_w = (std::min)(min_w, mi.rcWork.right - mi.rcWork.left);
    min_h = (std::min)(min_h, mi.rcWork.bottom - mi.rcWork.top);
  }
  ::SetPropW(root, kMinW, reinterpret_cast<HANDLE>(static_cast<INT_PTR>(min_w)));
  ::SetPropW(root, kMinH, reinterpret_cast<HANDLE>(static_cast<INT_PTR>(min_h)));
  ::SetWindowSubclass(root, MinSizeProc, kSubclassId, 0);

  if (::IsZoomed(root) || ::IsIconic(root)) return;
  const LONG cur_w = wr.right - wr.left, cur_h = wr.bottom - wr.top;
  if (cur_w >= min_w && cur_h >= min_h) return;
  LONG x = wr.left, y = wr.top;
  const LONG nw = (std::max)(cur_w, min_w), nh = (std::max)(cur_h, min_h);
  if (mi.cbSize) {
    // Keep all of it on the monitor.
    x = (std::min)(x, mi.rcWork.right - nw);
    y = (std::min)(y, mi.rcWork.bottom - nh);
    x = (std::max)(x, mi.rcWork.left);
    y = (std::max)(y, mi.rcWork.top);
  }
  ::SetWindowPos(root, nullptr, x, y, nw, nh,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
}

}  // namespace

void PcMinSizeRegister(flutter::FlutterViewController* controller) {
  if (!controller || !controller->view()) return;
  HWND view = controller->view()->GetNativeWindow();
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      controller->engine()->messenger(), "pc_always/min_size",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [view](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "set") {
          result->NotImplemented();
          return;
        }
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        double w = 0, h = 0;
        if (args) {
          auto it = args->find(flutter::EncodableValue("w"));
          if (it != args->end()) {
            if (auto* d = std::get_if<double>(&it->second)) w = *d;
          }
          it = args->find(flutter::EncodableValue("h"));
          if (it != args->end()) {
            if (auto* d = std::get_if<double>(&it->second)) h = *d;
          }
        }
        Apply(view, w, h);
        result->Success();
      });
  g_channels.push_back(std::move(channel));
}
