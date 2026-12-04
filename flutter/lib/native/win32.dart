import 'dart:ffi' hide Size;

import 'package:ffi/ffi.dart';

import 'package:win32/win32.dart' as win32;

/// Get windows target build number.
///
/// [Note]
/// Please use this function wrapped with `Platform.isWindows`.
int getWindowsTargetBuildNumber_() {
  final rtlGetVersion = DynamicLibrary.open('ntdll.dll').lookupFunction<
      Void Function(Pointer<win32.OSVERSIONINFOEX>),
      void Function(Pointer<win32.OSVERSIONINFOEX>)>('RtlGetVersion');
  final osVersionInfo = _getOSVERSIONINFOEXPointer();
  rtlGetVersion(osVersionInfo);
  int buildNumber = osVersionInfo.ref.dwBuildNumber;
  calloc.free(osVersionInfo);
  return buildNumber;
}

/// Get Windows OS version pointer
///
/// [Note]
/// Please use this function wrapped with `Platform.isWindows`.
Pointer<win32.OSVERSIONINFOEX> _getOSVERSIONINFOEXPointer() {
  final pointer = calloc<win32.OSVERSIONINFOEX>();
  pointer.ref
    ..dwOSVersionInfoSize = sizeOf<win32.OSVERSIONINFOEX>()
    ..dwBuildNumber = 0
    ..dwMajorVersion = 0
    ..dwMinorVersion = 0
    ..dwPlatformId = 0
    ..szCSDVersion = ''
    ..wServicePackMajor = 0
    ..wServicePackMinor = 0
    ..wSuiteMask = 0
    ..wProductType = 0
    ..wReserved = 0;
  return pointer;
}

/// PC Always: shows this process's main window (minimised or hidden) in its
/// last size and place without activating it: no focus change, no bring to
/// front, other windows untouched (Win32 SW_SHOWNOACTIVATE). Returns false
/// when the window was not found.
///
/// [Note]
/// Please use this function wrapped with `Platform.isWindows`.
bool pcShowMainWindowNoActivate() =>
    _pcShowMainWindow(win32.SHOW_WINDOW_CMD.SW_SHOWNOACTIVATE);

/// PC Always: puts this process's main window in the taskbar, minimised,
/// without showing it on screen or taking the focus (SW_SHOWMINNOACTIVE).
/// Returns false when the window was not found.
bool pcShowMainWindowMinimizedNoActivate() =>
    _pcShowMainWindow(win32.SHOW_WINDOW_CMD.SW_SHOWMINNOACTIVE);

bool _pcShowMainWindow(int cmd) {
  final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final pid = calloc<Uint32>();
  try {
    final me = win32.GetCurrentProcessId();
    var hwnd = 0;
    while (true) {
      hwnd = win32.FindWindowEx(0, hwnd, cls, nullptr);
      if (hwnd == 0) return false;
      win32.GetWindowThreadProcessId(hwnd, pid);
      if (pid.value == me) break;
    }
    win32.ShowWindow(hwnd, cmd);
    return true;
  } finally {
    calloc.free(cls);
    calloc.free(pid);
  }
}
