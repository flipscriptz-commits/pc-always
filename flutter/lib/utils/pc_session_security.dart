// PC Always: whether live connections are actually encrypted, for the status
// line on the home screen.
//
// - Sessions this PC opens run in their own windows; each reports the
//   encryption state the Rust core gave it (connection_ready "secure") to the
//   main window.
// - Incoming connections: the service counts authorized remote-control
//   connections whose stream has no key ("unencrypted_video_conn_count").

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';

const String kPcWindowEventSessionSecure = 'pc_session_secure';

/// Open sessions reported by session windows: "<window>/<peer>" -> encrypted.
final RxMap<String, bool> pcOutgoingSessionSecure = <String, bool>{}.obs;

enum PcLinkState { idle, encrypted, notEncrypted }

/// Session window: tell the main window whether this session is encrypted
/// (`secure == null` when the session closes).
void pcReportSessionSecure(String peerId, bool? secure) {
  if (!isDesktop || stateGlobal.windowId <= kMainWindowId) return;
  rustDeskWinManager.call(WindowType.Main, kPcWindowEventSessionSecure, {
    'window': stateGlobal.windowId,
    'peer': peerId,
    'secure': secure,
  });
}

/// Main window: record a report from a session window.
void pcOnSessionSecure(dynamic args) {
  if (args is! Map) return;
  final key = '${args['window']}/${args['peer']}';
  final secure = args['secure'];
  if (secure is bool) {
    pcOutgoingSessionSecure[key] = secure;
  } else {
    pcOutgoingSessionSecure.remove(key);
    pcWatchLocalDisplaysAfterSession(key);
  }
}

/// Main window (debug log): after a session closes, note this PC's display
/// modes and held modifier keys for a minute: right away and at 60s always,
/// in between only when something changed.
void pcWatchLocalDisplaysAfterSession(String key) {
  void snap(String reason) {
    try {
      bind.mainSetCommon(key: 'pca-log-displays', value: reason);
    } catch (_) {}
  }

  snap('session $key closed');
  for (final s in [1, 2, 3, 5, 8, 12, 20, 30, 45]) {
    Future.delayed(Duration(seconds: s), () => snap(''));
  }
  Future.delayed(const Duration(seconds: 60),
      () => snap('60s after session $key closed'));
}

/// Main window: forget sessions whose window has closed.
void pcPurgeClosedSessions() {
  final active = rustDeskWinManager.getActiveWindows();
  pcOutgoingSessionSecure.removeWhere(
      (k, _) => !active.contains(int.tryParse(k.split('/').first)));
}

/// Current state. Read inside an Obx so it updates.
PcLinkState pcLinkState() {
  final incoming = stateGlobal.videoConnCount.value;
  final unencryptedIn = stateGlobal.unencryptedVideoConnCount.value;
  final outgoing = pcOutgoingSessionSecure.values.toList();
  if (incoming == 0 && outgoing.isEmpty) return PcLinkState.idle;
  if (unencryptedIn > 0 || outgoing.any((s) => !s)) {
    return PcLinkState.notEncrypted;
  }
  return PcLinkState.encrypted;
}
