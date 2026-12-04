// PC Always: the home window steps aside while a session is open and comes
// back when the last session window closes.
//
// When the first session window (remote desktop, file transfer and so on)
// opens, the home window is hidden (no second taskbar entry). When the last one closes, the home
// window comes back where it was without being activated (no focus change,
// nothing moved or reordered), also if it was closed (hidden) meanwhile: the
// app no longer quits just because a session ended.

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/native/win32.dart'
    if (dart.library.html) 'package:flutter_hbb/web/win32.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:window_manager/window_manager.dart';

/// A session window has been open since the home window last came back.
bool _hadSession = false;

/// Busy restoring the home window (its own re-registration calls back here).
bool _restoring = false;

/// Call whenever the set of open windows changes, in the main window only.
/// Returns true when it brought the home window back after the last session
/// closed; the caller must then not close the app.
Future<bool> pcHomeFollowSessions() async {
  if (!isDesktop || _restoring) return false;
  final sessions = rustDeskWinManager
      .getActiveWindows()
      .where((id) => id != kMainWindowId)
      .length;
  if (sessions > 0) {
    if (!_hadSession) {
      _hadSession = true;
      try {
        // Hidden, not minimised: no second PC Always entry on the taskbar
        // while the session is open.
        if (await windowManager.isVisible()) {
          await windowManager.hide();
        }
      } catch (e) {
        debugPrint('PC Always home window: $e');
      }
    }
    return false;
  }
  if (!_hadSession) return false;
  _hadSession = false;
  _restoring = true;
  try {
    // Back in its own size and place without activating it: no focus
    // change, no bring to front, other windows not moved or reordered.
    if (!(isWindows && pcShowMainWindowNoActivate())) {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show(inactive: true);
    }
    await rustDeskWinManager.registerActiveWindow(kWindowMainId);
  } catch (e) {
    debugPrint('PC Always home window: $e');
  } finally {
    _restoring = false;
  }
  return true;
}
