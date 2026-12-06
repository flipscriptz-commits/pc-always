// PC Always window size rule: only the home screen (code field and Connect)
// uses the small bar window. Every other screen in the main window (stick
// Passcode, PC PIN setup, gear menu, Recent & saved PCs, Help, About, Paired
// devices, Share, Settings) asks for room while it is open: the window grows
// to at least [kPcRoomySize], kept on screen, and goes back to its earlier
// size and place once nothing needs room any more.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/platform_model.dart';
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

/// While grown: the home size to remember (the size from before it grew).
Size? get pcHomeSizeWhileGrown => _before?.size;

/// [holder] (a screen or dialog) needs at least [size] while it is open.
/// The window grows at once (never a clipped first look); the returned
/// future completes when it has.
Future<void> pcNeedRoom(Object holder, {Size size = kPcRoomySize}) {
  _holders[holder] = size;
  _timer?.cancel();
  return _apply();
}

/// Called before the window is first shown, when it opens on a Passcode or
/// PIN screen: it opens at [size] straight away, and goes back to the saved
/// size once that screen has closed.
/// With [centre], it opens centred, and so does the bar after.
Future<void> pcOpenRoomy({Size size = kPcRoomySize, bool centre = false}) async {
  _holders[_kStartup] = size;
  await _apply();
  final before = _before;
  if (centre && before != null) {
    try {
      await windowManager.center();
      final grown = await windowManager.getBounds();
      _grown = grown;
      _before = Rect.fromCenter(
          center: grown.center, width: before.width, height: before.height);
    } catch (_) {}
  }
  // The screen takes over as holder once it is built.
  Timer(const Duration(seconds: 3), () => pcReleaseRoom(_kStartup));
}

const _kStartup = 'pc-startup';

/// [holder] is closed.
void pcReleaseRoom(Object holder) {
  if (_holders.remove(holder) != null) _schedule();
}

// Shrinking waits a moment, so going from one screen straight to another
// (menu to Help, one dialog to the next) does not shrink and grow in between.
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
      await windowManager.setBounds(await pcFitOnScreen(
          grown != null && now.topLeft == grown.topLeft
              ? before
              : Rect.fromLTWH(now.left, now.top, before.width, before.height)));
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
    rect = await pcFitOnScreen(rect);
    _grown = rect;
    await windowManager.setBounds(rect);
  } catch (e) {
    debugPrint('PC Always window size: $e');
  }
}

/// The work area (screen minus taskbar) of the monitor [r] is mostly on, in
/// the same logical pixels as the window's bounds; the monitor nearest to
/// [r]'s centre when it is on none. Null when the monitors are unknown.
/// Works for any resolution, aspect ratio, display scale and monitor layout:
/// each monitor's area is divided by its own scale.
Future<Rect?> _workAreaFor(Rect r) async {
  try {
    final screens = await window_size.getScreenList();
    if (screens.isEmpty) return null;
    Rect area(window_size.Screen s) {
      final f = s.visibleFrame, k = s.scaleFactor <= 0 ? 1.0 : s.scaleFactor;
      return Rect.fromLTRB(f.left / k, f.top / k, f.right / k, f.bottom / k);
    }

    final areas = screens.map(area).toList();
    double overlap(Rect a) {
      final i = a.intersect(r);
      return i.width > 0 && i.height > 0 ? i.width * i.height : 0;
    }

    areas.sort((a, b) {
      final o = overlap(b).compareTo(overlap(a));
      if (o != 0) return o;
      return (a.center - r.center)
          .distanceSquared
          .compareTo((b.center - r.center).distanceSquared);
    });
    return areas.first;
  } catch (_) {
    return null;
  }
}

/// [r] made to fit the work area of its monitor: never taller or wider than
/// it, then moved (not resized further) so all of it is on that monitor.
Future<Rect> pcFitOnScreen(Rect r) async {
  final work = await _workAreaFor(r);
  if (work == null || work.isEmpty) return r;
  final w = math.min(r.width, work.width), h = math.min(r.height, work.height);
  var left = r.left, top = r.top;
  if (left + w > work.right) left = work.right - w;
  if (top + h > work.bottom) top = work.bottom - h;
  left = math.max(left, work.left);
  top = math.max(top, work.top);
  return Rect.fromLTWH(left, top, w, h);
}

/// Fits the main window to the work area of the monitor it is on (a saved
/// size or place from another screen setup, or one larger than this screen).
/// Not while maximised or full screen.
Future<void> pcFitWindowOnScreen() async {
  try {
    if (await windowManager.isMaximized() ||
        await windowManager.isFullScreen()) {
      return;
    }
    final now = await windowManager.getBounds();
    final fit = await pcFitOnScreen(now);
    if (fit != now) {
      debugPrint('PC Always window: $now fitted to the screen as $fit');
      await windowManager.setBounds(fit);
    }
  } catch (e) {
    debugPrint('PC Always window fit: $e');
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
  // Hidden until the window has grown, so it never shows cut off.
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    pcNeedRoom(this, size: widget.size).whenComplete(() {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    pcReleaseRoom(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: _ready ? 1 : 0, child: widget.child);
}

// ---------------------------------------------------------------------------
// Minimum window sizes, measured from the content (never guessed).

/// What each part shown in the main window needs ("home", "settings"), as a
/// whole window size in logical pixels.
final Map<String, Size> _pcMainMinParts = {};
Size? _pcMainMinApplied;


/// The main window's frame (window size minus content), last measured while
/// the window was neither maximised nor full screen.
Size? _pcFrame;

/// [part] needs [need] of the window's content, plus [chrome] the app draws
/// around it (the tab bar above Settings). The window's own frame is added.
/// The main window then cannot be dragged smaller than what every part
/// needs, but never more than the work area of its monitor (the screen wins:
/// the window is then fitted to the screen). A window that is smaller grows.
Future<void> pcSetMainMinSize(String part, Size need,
    {Size chrome = Size.zero}) async {
  // The frame: window size minus its content (the Flutter view), both now.
  // Not while maximised or full screen: Windows then pushes the window's
  // edges off the screen, which is not frame; the last normal one is kept.
  if (_pcFrame == null ||
      !(await windowManager.isMaximized() ||
          await windowManager.isFullScreen())) {
    final win = await windowManager.getSize();
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final content = view.physicalSize / view.devicePixelRatio;
    _pcFrame = Size(math.max(0.0, win.width - content.width),
        math.max(0.0, win.height - content.height));
  }
  final frame = _pcFrame!;
  _pcMainMinParts[part] = Size(need.width + chrome.width + frame.width,
      need.height + chrome.height + frame.height);
  await _pcApplyMainMin();
}

/// [part] is closed (Settings): it no longer holds the minimum up.
Future<void> pcClearMainMinSize(String part) async {
  if (_pcMainMinParts.remove(part) != null) await _pcApplyMainMin();
}

Future<void> _pcApplyMainMin() async {
  if (_pcMainMinParts.isEmpty) return;
  var w = 0.0, h = 0.0;
  for (final s in _pcMainMinParts.values) {
    w = math.max(w, s.width);
    h = math.max(h, s.height);
  }
  final min = Size(w.ceilToDouble(), h.ceilToDouble());
  if (_pcMainMinApplied == min) return;
  _pcMainMinApplied = min;
  final frame = await windowManager.getBounds();
  final work = await _workAreaFor(frame);
  final fit = work == null
      ? min
      : Size(math.min(min.width, work.width), math.min(min.height, work.height));
  await windowManager.setMinimumSize(fit);
  if (await windowManager.isMaximized() || await windowManager.isFullScreen()) {
    return;
  }
  // Opened compact: sit exactly at the minimum as the content is measured
  // (cards and favourites can come a moment after the first frame).
  final compactUntil = _pcCompactUntil;
  if (compactUntil != null && DateTime.now().isBefore(compactUntil)) {
    await windowManager.setBounds(Rect.fromCenter(
        center: frame.center, width: fit.width, height: fit.height));
    return;
  }
  if (frame.width < fit.width || frame.height < fit.height) {
    await windowManager.setBounds(await pcFitOnScreen(Rect.fromLTWH(
        frame.left,
        frame.top,
        math.max(frame.width, fit.width),
        math.max(frame.height, fit.height))));
  }
}

const _pcMinSizeChannel = MethodChannel('pc_always/min_size');

/// A session window: its content needs a body of [need] (logical pixels).
/// Windows stops a drag there; the screen wins over it, as above.
Future<void> pcSetSubWindowMinSize(Size need) async {
  if (!Platform.isWindows) return;
  try {
    await _pcMinSizeChannel
        .invokeMethod('set', {'w': need.width, 'h': need.height});
  } catch (_) {}
}

/// While shown, the main window cannot be dragged smaller than [child] laid
/// out at its own size, plus [extra] (padding, the title bar). For a screen
/// laid over the home screen (choose a PC PIN, unlock the stick) whose content
/// would otherwise be cut off or have to scroll. Released when it closes.
class PcMinWhileShown extends StatefulWidget {
  const PcMinWhileShown(
      {Key? key, required this.part, required this.extra, required this.child})
      : super(key: key);
  final String part;
  final Size extra;
  final Widget child;

  @override
  State<PcMinWhileShown> createState() => _PcMinWhileShownState();
}

class _PcMinWhileShownState extends State<PcMinWhileShown> {
  Size? _sent;

  @override
  void dispose() {
    pcClearMainMinSize(widget.part);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ro = context.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || ro.size == _sent) return;
      _sent = ro.size;
      pcSetMainMinSize(
          widget.part,
          Size(ro.size.width + widget.extra.width,
              ro.size.height + widget.extra.height));
    });
    return widget.child;
  }
}

/// The step a title-bar double-click goes to next:
/// maximised -> small -> medium -> maximised. Any size a drag left behind
/// counts as medium's place in the cycle unless it is the minimum.
enum PcWindowStep { small, medium, large }

PcWindowStep pcNextWindowStep(
    {required bool maximized, required Size current, required Size min}) {
  if (maximized) return PcWindowStep.small;
  final atMin = (current.width - min.width).abs() <= 2 &&
      (current.height - min.height).abs() <= 2;
  return atMin ? PcWindowStep.medium : PcWindowStep.large;
}

/// The step the maximize button goes to next: between compact (the minimum)
/// and the standard size, never maximised. Compact or maximised -> standard;
/// standard or any dragged size -> compact.
PcWindowStep pcMaxButtonStep(
    {required bool maximized, required Size current, required Size min}) {
  if (maximized) return PcWindowStep.medium;
  final atMin = (current.width - min.width).abs() <= 2 &&
      (current.height - min.height).abs() <= 2;
  return atMin ? PcWindowStep.medium : PcWindowStep.small;
}

/// The medium (standard) window size: 1120x700 (16:10).
const kPcMediumSize = Size(1120, 700);

/// Medium: [kPcMediumSize], made smaller in the same 16:10 shape on a screen
/// without room for it (fitted to the work area); never below the minimum
/// and never larger than the work area.
Size pcMediumWindowSize(Size min, Size work) {
  final k = math.min(
      1.0,
      math.min(work.width / kPcMediumSize.width,
          work.height / kPcMediumSize.height));
  return Size(
      (kPcMediumSize.width * k)
          .clamp(math.min(min.width, work.width), work.width),
      (kPcMediumSize.height * k)
          .clamp(math.min(min.height, work.height), work.height));
}

/// The home window's title-bar double-click: steps to the next of the three
/// sizes. Small and medium are centred on the monitor's work area; the
/// minimum and the screen clamp still apply.
Future<void> pcCycleWindowSize() => _pcStepWindowSize(pcNextWindowStep);

/// The home window's maximize button: compact <-> standard (1120x700),
/// centred; never maximised (see [pcMaxButtonStep]).
Future<void> pcMaxButtonWindowSize() => _pcStepWindowSize(pcMaxButtonStep);

Future<void> _pcStepWindowSize(
    PcWindowStep Function(
            {required bool maximized, required Size current, required Size min})
        next) async {
  // Not a drag: the next start opens at 1120x700 again.
  pcForgetHomeDrag();
  try {
    if (await windowManager.isFullScreen()) return;
    final maximized = await windowManager.isMaximized();
    final frame = await windowManager.getBounds();
    final work = await _workAreaFor(frame);
    final applied = _pcMainMinApplied ?? frame.size;
    final min = work == null
        ? applied
        : Size(math.min(applied.width, work.width),
            math.min(applied.height, work.height));
    final step = next(maximized: maximized, current: frame.size, min: min);
    if (step == PcWindowStep.large) {
      await windowManager.maximize();
      return;
    }
    if (maximized) await windowManager.unmaximize();
    if (work == null) {
      await windowManager.setSize(step == PcWindowStep.small ? min : frame.size);
      await windowManager.center();
      return;
    }
    final size = step == PcWindowStep.small
        ? min
        : pcMediumWindowSize(min, work.size);
    await windowManager.setBounds(Rect.fromCenter(
        center: work.center, width: size.width, height: size.height));
  } catch (e) {
    debugPrint('PC Always window size: $e');
  }
}

// ---------------------------------------------------------------------------
// The home window's size at start: never maximised or full screen on its own.
// After a fresh install (or on a PC that never ran PC Always): compact, the
// minimum size, centred, whatever was saved before. Otherwise (updates keep
// what the user had): the size of the user's last manual drag (a corner or
// an edge) if that was the last size change, else 1120x700
// ([pcMediumWindowSize]), centred.
// Always fitted to the monitor's work area and never below the minimum (the
// minimum grows the window once the content is measured).

const _kPcHomeDragKey = 'pca-home-drag-size';

/// Set by the installer page on a fresh install (not an update); cleared the
/// first time the home window opens compact.
const _kPcFreshInstallKey = 'pca-open-compact';

/// Compact at start, before the content is measured: the minimum measured
/// from the home screen's content (it grows the window if more is needed).
const kPcCompactOpenSize = Size(968, 470);

/// Until when the home window, opened compact, follows the minimum as it is
/// measured.
DateTime? _pcCompactUntil;

void pcMarkFreshInstall() {
  try {
    bind.mainSetLocalOption(key: _kPcFreshInstallKey, value: 'Y');
    // Build 39: the welcome splash plays on the next start (see
    // pc_welcome.dart); never set on an upgrade.
    bind.mainSetLocalOption(key: kPcSplashPendingKey, value: 'Y');
  } catch (_) {}
}

/// Build 39: set by the EXE installer on a fresh install; cleared when the
/// welcome splash starts.
const kPcSplashPendingKey = 'pca-splash-pending';

/// The EXE installer marked a fresh install (not yet opened).
bool pcFreshInstallMarked() {
  try {
    return bind.mainGetLocalOption(key: _kPcFreshInstallKey) == 'Y';
  } catch (_) {
    return false;
  }
}

/// Open compact: right after a fresh install, or when this PC's settings
/// hold no home window at all (never ran PC Always: a fresh MSI install).
bool _pcOpenCompact() {
  try {
    if (bind.mainGetLocalOption(key: _kPcFreshInstallKey) == 'Y') return true;
  } catch (_) {}
  return pcHomeDragFrame() == null && _pcLastHomePlace() == null;
}

/// The frame (logical pixels) the user last dragged the home window to, or
/// null. Its place follows later moves.
Rect? pcHomeDragFrame() {
  try {
    final v = bind
        .mainGetLocalOption(key: _kPcHomeDragKey)
        .split(',')
        .map(double.tryParse)
        .toList();
    if (v.length != 4 || v.contains(null)) return null;
    final r = Rect.fromLTWH(v[2]!, v[3]!, v[0]!, v[1]!);
    return r.width <= 0 || r.height <= 0 ? null : r;
  } catch (_) {
    return null;
  }
}

void _pcSetHomeDrag(String v) {
  try {
    bind.mainSetLocalOption(key: _kPcHomeDragKey, value: v);
  } catch (_) {}
}

void _pcSaveHomeDrag(Rect r) => _pcSetHomeDrag(
    '${r.width.round()},${r.height.round()},${r.left.round()},${r.top.round()}');

/// The last size change was not a drag (maximise button, double-click,
/// Windows maximise): forget the dragged size.
void pcForgetHomeDrag() {
  if (pcHomeDragFrame() != null) _pcSetHomeDrag('');
}

/// Where the home window last was (RustDesk's saved frame), to open on the
/// same monitor.
Offset? _pcLastHomePlace() {
  try {
    final m = jsonDecode(bind.getLocalFlutterOption(k: 'wm_Main'));
    final x = (m['offsetWidth'] as num?)?.toDouble(),
        y = (m['offsetHeight'] as num?)?.toDouble();
    return x == null || y == null ? null : Offset(x, y);
  } catch (_) {
    return null;
  }
}

/// Sizes and places the home window as it opens (see above), in one step
/// and instead of RustDesk's restore (which could maximise it). Call before
/// it is shown.
Future<void> pcOpenHomeWindow() async {
  try {
    if (_pcOpenCompact()) {
      try {
        bind.mainSetLocalOption(key: _kPcFreshInstallKey, value: '');
      } catch (_) {}
      pcForgetHomeDrag();
      _pcCompactUntil = DateTime.now().add(const Duration(seconds: 4));
      final here = await windowManager.getBounds();
      final work = await _workAreaFor(here);
      final size = work == null
          ? kPcCompactOpenSize
          : Size(math.min(kPcCompactOpenSize.width, work.width),
              math.min(kPcCompactOpenSize.height, work.height));
      await windowManager.setBounds(Rect.fromCenter(
          center: (work ?? here).center,
          width: size.width,
          height: size.height));
      return;
    }
    final drag = pcHomeDragFrame();
    if (drag != null) {
      await windowManager.setBounds(await pcFitOnScreen(drag));
      return;
    }
    final last = _pcLastHomePlace();
    final work = await _workAreaFor(last == null
        ? await windowManager.getBounds()
        : Rect.fromLTWH(last.dx, last.dy, 1, 1));
    if (work == null) {
      await windowManager.setSize(kPcMediumSize);
      await windowManager.center();
      return;
    }
    final size = pcMediumWindowSize(_pcMainMinApplied ?? Size.zero, work.size);
    await windowManager.setBounds(Rect.fromCenter(
        center: work.center, width: size.width, height: size.height));
  } catch (e) {
    debugPrint('PC Always open size: $e');
  }
}

/// Remembers a manual drag (window_manager reports "resized" only when a
/// corner or edge drag ends) and its later moves; forgets it on maximise.
class _PcHomeDragWatcher with WindowListener {
  Future<Rect?> _normalFrame() async {
    if (await windowManager.isMaximized() ||
        await windowManager.isFullScreen() ||
        await windowManager.isMinimized()) {
      return null;
    }
    return windowManager.getBounds();
  }

  @override
  void onWindowResized() async {
    try {
      final r = await _normalFrame();
      if (r != null) _pcSaveHomeDrag(r);
    } catch (_) {}
  }

  @override
  void onWindowMoved() async {
    try {
      if (pcHomeDragFrame() == null) return;
      final r = await _normalFrame();
      if (r != null) _pcSaveHomeDrag(r);
    } catch (_) {}
  }

  @override
  void onWindowMaximize() => pcForgetHomeDrag();
}

_PcHomeDragWatcher? _pcHomeDragWatcher;

/// Starts watching the home window for manual drags (once, after it opened).
void pcWatchHomeDrag() {
  if (_pcHomeDragWatcher != null) return;
  _pcHomeDragWatcher = _PcHomeDragWatcher();
  windowManager.addListener(_pcHomeDragWatcher!);
}
