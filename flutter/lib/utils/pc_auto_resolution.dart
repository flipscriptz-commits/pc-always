// PC Always: on connect, set the home PC's screen to this PC's resolution
// (or the closest one it supports). The home PC puts its own resolution back
// when the last session ends (display_service::restore_resolutions).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// This PC's main screen size in pixels, or null.
Resolution? pcLocalResolution() {
  try {
    final d = json.decode(bind.mainGetMainDisplay());
    final w = d['w'], h = d['h'];
    if (w is int && h is int && w > 0 && h > 0) return Resolution(w, h);
  } catch (e) {
    debugPrint('PC Always: no local display info: $e');
  }
  return null;
}

/// The supported resolution closest to [want]: an exact match if there is
/// one, otherwise the smallest width + height difference (the smaller one on
/// a tie).
Resolution? pcClosestResolution(Resolution want, List<Resolution> supported) {
  Resolution? best;
  int bestDiff = 1 << 30;
  for (final r in supported) {
    final diff = (r.width - want.width).abs() + (r.height - want.height).abs();
    if (diff < bestDiff ||
        (diff == bestDiff &&
            best != null &&
            r.width * r.height < best.width * best.height)) {
      best = r;
      bestDiff = diff;
    }
  }
  return best;
}

/// Called once peer info arrives for a new desktop session.
void pcMatchLocalResolution(SessionID sessionId, PeerInfo pi) {
  if (!isDesktop) return;
  final idx = pi.currentDisplay;
  if (idx == kAllDisplayValue || idx < 0 || idx >= pi.displays.length) return;
  final local = pcLocalResolution();
  if (local == null) return;
  final display = pi.displays[idx];
  final Resolution? target = display.isVirtualDisplayResolution
      ? local
      : pcClosestResolution(local, pi.resolutions);
  if (target == null) return;
  if (target.width == display.width && target.height == display.height) {
    return;
  }
  debugPrint('PC Always: remote ${display.width}x${display.height} -> '
      '${target.width}x${target.height} (local ${local.width}x${local.height})');
  bind.sessionChangeResolution(
      sessionId: sessionId,
      display: idx,
      width: target.width,
      height: target.height);
}
