// PC Always window size rule: only the home screen (code field and Connect)
// uses the small bar window. Every other screen in the main window (stick
// Passcode, PC PIN setup, gear menu, Recent & saved PCs, Help, About, Paired
// devices, Share, Settings) asks for room while it is open: the window grows
// to at least [kPcRoomySize], kept on screen, and goes back to its earlier
// size and place once nothing needs room any more.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

/// Smallest window that shows any of the other screens without cutting off.
const kPcRoomySize = Size(520, 560);

/// Settings has a side list and wider cards.
const kPcSettingsRoomySize = Size(860, 620);

// By identity: some holders (GetX flags) compare equal by value.
final Map<Object, Size> _holders = Map<Object, Size>.identity();

/// Window bounds before it grew, and the bounds it grew to.
Rect? _before;
Rect? _grown;
Timer? _timer;

/// True while the window has been grown for another screen. Its frame is
/// not saved then, so the app still reopens as the bar.
bool get pcRoomGrown => _before != null;

/// [holder] (a screen or dialog) needs at least [size] while it is open.
void pcNeedRoom(Object holder, {Size size = kPcRoomySize}) {
  _holders[holder] = size;
  _schedule();
}

/// [holder] is closed.
void pcReleaseRoom(Object holder) {
  if (_holders.remove(holder) != null) _schedule();
}

// Short delay, so going from one screen straight to another (menu to Help,
// one dialog to the next) does not shrink and grow the window in between.
void _schedule() {
  _timer?.cancel();
  _timer = Timer(const Duration(milliseconds: 150), () => _apply());
}

Future<void> _apply() async {
  try {
    if (await windowManager.isMaximized() ||
        await windowManager.isFullScreen()) {
      return;
    }
    if (_holders.isEmpty) {
      final before = _before, grown = _grown;
      _before = null;
      _grown = null;
      if (before == null) return;
      final now = await windowManager.getBounds();
      // Moved meanwhile: keep the new place, only take back the size.
      await windowManager.setBounds(grown != null && now.topLeft == grown.topLeft
          ? before
          : Rect.fromLTWH(now.left, now.top, before.width, before.height));
      return;
    }
    var want = Size.zero;
    for (final s in _holders.values) {
      want = Size(math.max(want.width, s.width), math.max(want.height, s.height));
    }
    final now = await windowManager.getBounds();
    if (now.width >= want.width && now.height >= want.height) return;
    _before ??= now;
    var rect = Rect.fromLTWH(now.left, now.top, math.max(now.width, want.width),
        math.max(now.height, want.height));
    rect = await _keepOnScreen(rect, now.center);
    _grown = rect;
    await windowManager.setBounds(rect);
  } catch (e) {
    debugPrint('PC Always window size: $e');
  }
}

/// Moves [r] (not resizes) so it fits the work area of the screen the window
/// is on.
Future<Rect> _keepOnScreen(Rect r, Offset centre) async {
  try {
    final screens = await window_size.getScreenList();
    if (screens.isEmpty) return r;
    Rect area(window_size.Screen s) {
      final f = s.visibleFrame, k = s.scaleFactor <= 0 ? 1.0 : s.scaleFactor;
      return Rect.fromLTRB(f.left / k, f.top / k, f.right / k, f.bottom / k);
    }

    final work = screens
        .map(area)
        .firstWhere((a) => a.contains(centre), orElse: () => area(screens.first));
    var left = r.left, top = r.top;
    if (r.right > work.right) left = work.right - r.width;
    if (r.bottom > work.bottom) top = work.bottom - r.height;
    left = math.max(left, work.left);
    top = math.max(top, work.top);
    return Rect.fromLTWH(left, top, r.width, r.height);
  } catch (_) {
    return r;
  }
}

/// Wraps a screen or dialog that needs room while it is shown.
class PcRoomy extends StatefulWidget {
  const PcRoomy({Key? key, required this.child, this.size = kPcRoomySize})
      : super(key: key);
  final Widget child;
  final Size size;

  @override
  State<PcRoomy> createState() => _PcRoomyState();
}

class _PcRoomyState extends State<PcRoomy> {
  @override
  void initState() {
    super.initState();
    pcNeedRoom(this, size: widget.size);
  }

  @override
  void dispose() {
    pcReleaseRoom(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
