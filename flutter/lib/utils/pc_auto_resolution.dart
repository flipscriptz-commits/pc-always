// PC Always: the home PC's screen follows this PC's monitor. On connect, and
// again after entering or leaving full screen, the home PC switches to the
// resolution of the monitor the session window is on (or the best one it
// supports). A virtual display is used only if the home PC is already on one;
// nothing is installed there. The home PC puts its own resolution back when
// the last session ends, also when it drops (display_service on the home PC).
//
// Lines starting "PC Always:" go to the debug log (see PCAlways-debug.cmd).

import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';

/// A "PC Always:" line: printed, and written to pca-debug.log in the log
/// folder by the Rust side (kept even with no console attached).
void pcLog(String msg) {
  debugPrint('PC Always: $msg');
  try {
    bind.mainSetCommon(key: 'pca-log', value: msg);
  } catch (_) {}
}

/// This PC's main screen size in pixels, or null.
Resolution? pcLocalResolution() {
  try {
    final d = json.decode(bind.mainGetMainDisplay());
    final w = d['w'], h = d['h'];
    if (w is int && h is int && w > 0 && h > 0) return Resolution(w, h);
  } catch (e) {
    pcLog('no local display info: $e');
  }
  return null;
}

/// Size of the monitor the session window is on (the one holding its
/// centre, else the one it overlaps most), or the main screen.
Future<Resolution?> pcWindowMonitorResolution() async {
  try {
    if (stateGlobal.windowId >= 0) {
      final frame =
          await WindowController.fromWindowId(stateGlobal.windowId).getFrame();
      final screens = await getScreenListNotWayland();
      Rect? best;
      for (final s in screens) {
        if (s.contains(frame.center)) {
          best = s;
          break;
        }
      }
      if (best == null) {
        double bestArea = 0;
        for (final s in screens) {
          final i = s.intersect(frame);
          final area = i.width > 0 && i.height > 0 ? i.width * i.height : 0.0;
          if (area > bestArea) {
            bestArea = area;
            best = s;
          }
        }
      }
      if (best != null && best.width > 0 && best.height > 0) {
        return Resolution(best.width.round(), best.height.round());
      }
    }
  } catch (e) {
    pcLog('could not find the window\'s monitor: $e');
  }
  return pcLocalResolution();
}

/// The best supported resolution for a [local] monitor:
/// 1. an exact match;
/// 2. the largest one with the same shape that fits;
/// 3. the one that fills the monitor most when scaled evenly (least black
///    bars), then the one closest in pixel count.
Resolution? pcChooseResolution(Resolution local, List<Resolution> supported) {
  final valid = supported.where((r) => r.width > 0 && r.height > 0).toList();
  if (valid.isEmpty) return null;
  for (final r in valid) {
    if (r.width == local.width && r.height == local.height) return r;
  }
  final shape = local.width / local.height;
  Resolution? same;
  for (final r in valid) {
    if ((r.width / r.height - shape).abs() / shape < 0.01 &&
        r.width <= local.width &&
        r.height <= local.height &&
        (same == null || r.width * r.height > same.width * same.height)) {
      same = r;
    }
  }
  if (same != null) return same;
  final localPx = local.width * local.height;
  double fill(Resolution r) {
    final s1 = local.width / r.width, s2 = local.height / r.height;
    final s = s1 < s2 ? s1 : s2;
    return (r.width * s) * (r.height * s) / localPx;
  }

  Resolution? best;
  double bestFill = -1;
  int bestPxDiff = 1 << 62;
  for (final r in valid) {
    final f = (fill(r) * 1000).round() / 1000; // ignore rounding noise
    final pxDiff = (r.width * r.height - localPx).abs();
    if (f > bestFill || (f == bestFill && pxDiff < bestPxDiff)) {
      best = r;
      bestFill = f;
      bestPxDiff = pxDiff;
    }
  }
  return best;
}

String _res(int w, int h) => '${w}x$h';

/// Matches the home PC's screen to this PC's monitor. [reason] is for the log.
Future<void> pcMatchLocalResolution(FFI? ffi, String reason) async {
  try {
    await _pcMatchLocalResolution(ffi, reason);
  } catch (e, st) {
    pcLog('resolution ($reason): error: $e | $st');
  }
}

Future<void> _pcMatchLocalResolution(FFI? ffi, String reason) async {
  if (!isDesktop) {
    pcLog('resolution ($reason): skipped, not desktop');
    return;
  }
  if (ffi == null || ffi.closed) {
    pcLog('resolution ($reason): skipped, session '
        '${ffi == null ? 'missing' : 'closed'}');
    return;
  }
  final pi = ffi.ffiModel.pi;
  final sessionId = ffi.sessionId;
  final idx = pi.currentDisplay;
  if (idx == kAllDisplayValue || idx < 0 || idx >= pi.displays.length) {
    pcLog('resolution ($reason): skipped, display index $idx');
    return;
  }
  final local = await pcWindowMonitorResolution();
  if (local == null) {
    pcLog('resolution ($reason): skipped, local monitor unknown');
    return;
  }
  final display = pi.displays[idx];
  final original = display.originalWidth > 0
      ? _res(display.originalWidth, display.originalHeight)
      : 'not reported';
  final supported = pi.resolutions;
  final virtual = display.isVirtualDisplayResolution;
  final Resolution? target =
      virtual ? local : pcChooseResolution(local, supported);
  pcLog('resolution ($reason): local monitor ${_res(local.width, local.height)}, '
      'remote now ${_res(display.width, display.height)}, remote original '
      '$original, remote on a virtual display: $virtual, remote supports '
      '${supported.map((r) => _res(r.width, r.height)).join(', ')}');
  if (target == null) {
    pcLog('resolution ($reason): no supported resolution to choose');
    return;
  }
  if (target.width == display.width && target.height == display.height) {
    pcLog('resolution ($reason): already ${_res(target.width, target.height)}');
    return;
  }
  pcLog('resolution ($reason): asking remote for '
      '${_res(target.width, target.height)}');
  await bind.sessionChangeResolution(
      sessionId: sessionId,
      display: idx,
      width: target.width,
      height: target.height);
  // The remote reports its new size when its capture restarts. If that report
  // has not arrived, ask for a fresh picture so the canvas is laid out for the
  // new size (a stale size draws the picture squashed).
  for (final secs in [3, 7]) {
    await Future.delayed(Duration(seconds: secs == 3 ? 3 : 4));
    if (ffi.closed) return;
    final d = idx < pi.displays.length ? pi.displays[idx] : null;
    final now = d == null ? '?' : _res(d.width, d.height);
    final ok = d != null && d.width == target.width && d.height == target.height;
    pcLog('resolution ($reason): after ${secs}s the remote reports $now'
        '${ok ? '' : ' (expected ${_res(target.width, target.height)})'}');
    if (ok) {
      await ffi.canvasModel.updateViewStyle();
      return;
    }
    if (secs == 3) {
      pcLog('resolution ($reason): asking for a fresh picture');
      await bind.sessionRefresh(sessionId: sessionId, display: idx);
    }
  }
}
