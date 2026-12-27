#pragma once
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <algorithm>
#include <memory>
#include <string>
#include <vector>

namespace classroom {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;

inline HWND panel = nullptr;
inline std::string session;
inline std::vector<unsigned char> pixels;
inline int width = 0, height = 0;
inline std::vector<RECT> choices;

inline void Stop() {
  if (panel) DestroyWindow(panel);
  panel = nullptr;
  pixels.clear();
  session.clear();
}

inline LRESULT CALLBACK Paint(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_DISPLAYCHANGE || msg == WM_CLOSE) {
    Stop();
    return 0;
  }
  if (msg != WM_PAINT) return DefWindowProcW(hwnd, msg, wp, lp);
  PAINTSTRUCT paint{};
  HDC dc = BeginPaint(hwnd, &paint);
  RECT r{};
  GetClientRect(hwnd, &r);
  FillRect(dc, &r, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
  if (!pixels.empty()) {
    BITMAPINFO info{};
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = width;
    info.bmiHeader.biHeight = -height;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    const double zoom = std::min(double(r.right) / width, double(r.bottom) / height);
    const int w = static_cast<int>(width * zoom);
    const int h = static_cast<int>(height * zoom);
    StretchDIBits(dc, (r.right-w)/2, (r.bottom-h)/2, w, h, 0, 0, width, height,
                  pixels.data(), &info, DIB_RGB_COLORS, SRCCOPY);
  }
  EndPaint(hwnd, &paint);
  return 0;
}

inline BOOL CALLBACK Collect(HMONITOR monitor, HDC, LPRECT rect, LPARAM source) {
  if (monitor != reinterpret_cast<HMONITOR>(source)) choices.push_back(*rect);
  return TRUE;
}

inline void Install(flutter::BinaryMessenger* messenger, HWND owner) {
  WNDCLASSW wc{};
  wc.lpfnWndProc = Paint;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"OmegaBoardProjection";
  RegisterClassW(&wc);
  flutter::MethodChannel<Value> channel(messenger, "omega/display",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([owner](const flutter::MethodCall<Value>& call,
      std::unique_ptr<flutter::MethodResult<Value>> result) {
    const auto& method = call.method_name();
    if (method == "panelList") {
      choices.clear();
      EnumDisplayMonitors(nullptr, nullptr, Collect, reinterpret_cast<LPARAM>(
          MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST)));
      flutter::EncodableList rows;
      int i = 0;
      for (const auto& r : choices) {
        const std::string name = "Display " + std::to_string(i+1) + " (" +
            std::to_string(r.right-r.left) + " x " + std::to_string(r.bottom-r.top) + ")";
        rows.emplace_back(Map{{Value("id"), Value(i)}, {Value("name"), Value(name)}});
        ++i;
      }
      result->Success(Value(rows));
      return;
    }
    if (!call.arguments() || !std::holds_alternative<Map>(*call.arguments())) {
      result->NotImplemented();
      return;
    }
    const auto& args = std::get<Map>(*call.arguments());
    const auto& key = std::get<std::string>(args.at(Value("session")));
    if (method == "panelStart") {
      Stop();
      const int i = std::get<int>(args.at(Value("display")));
      if (i >= 0 && static_cast<size_t>(i) < choices.size()) {
        RECT r = choices[static_cast<size_t>(i)];
        HMONITOR dest = MonitorFromRect(&r, MONITOR_DEFAULTTONULL);
        if (dest && dest != MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST)) {
          panel = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
              L"OmegaBoardProjection", L"Lesson", WS_POPUP, r.left, r.top,
              r.right-r.left, r.bottom-r.top, nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
          if (panel) {
            session = key;
            ShowWindow(panel, SW_SHOWNOACTIVATE);
          }
        }
      }
      result->Success(Value(panel != nullptr));
      return;
    }
    if (key != session || !panel) {
      result->Success(Value(false));
      return;
    }
    if (method == "panelStop") {
      Stop();
    } else if (method == "panelFrame") {
      const int w = std::get<int>(args.at(Value("width")));
      const int h = std::get<int>(args.at(Value("height")));
      const auto& rgba = std::get<std::vector<uint8_t>>(args.at(Value("image")));
      if (w <= 0 || w > 1281 || h <= 0 || h > 1281 ||
          rgba.size() != static_cast<size_t>(w*h*4)) {
        result->Success(Value(false));
        return;
      }
      width = w;
      height = h;
      pixels = rgba;
      for (size_t i = 0; i < pixels.size(); i += 4) std::swap(pixels[i], pixels[i+2]);
      InvalidateRect(panel, nullptr, FALSE);
    } else {
      result->NotImplemented();
      return;
    }
    result->Success(Value(true));
  });
}
}  // namespace classroom
