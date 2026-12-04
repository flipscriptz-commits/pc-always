// PC Always: the home window steps aside while a session is open and comes
// back when the last session window closes.
//
// When the first session window (remote desktop, file transfer and so on)
// opens, the home window is minimised. When the last one closes, the home
// window is restored and brought to the front, also if it was closed (hidden)
// meanwhile: the app no longer quits just because a session ended.

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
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
        if (await windowManager.isVisible() &&
            !await windowManager.isMinimized()) {
          await windowManager.minimize();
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
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowOnTop(null);
  } catch (e) {
    debugPrint('PC Always home window: $e');
  } finally {
    _restoring = false;
  }
  return true;
}
