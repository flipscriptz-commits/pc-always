// PC Always: knows whether a remote session is full screen (by the app's own
// flag, the window's real state, or a window covering its monitor), logs it
// and tells Rust. While it is, the session toolbar (top centre) shows an
// "Exit full screen" button with the other tools ([pcSessionFullscreen]);
// build 45 moved it there from a bar in the top-left corner, which is gone
// (Disconnect is the toolbar's Close).
// Ctrl+Alt+Shift+Enter also leaves full screen: it is caught on this PC even
// while the keyboard is captured, and even with shortcuts off or in
// pass-through (src/keyboard/shortcuts.rs). The button never takes keyboard
// focus, so every other key, Esc included, still goes to the remote PC.

import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/shortcut_constants.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcUiFont;
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/pc_auto_resolution.dart';
import 'package:get/get.dart';

/// "Exit full screen" pill fill: the brand yellow, the same on every skin, so
/// it stands out on any remote screen.
const kPcExitFullscreenFill = Color(0xFFFFD500);

/// Its icon and text: near-black on the yellow.
const kPcExitFullscreenInk = Color(0xFF0B0B0C);

/// Label shown beside the icon.
const kPcExitFullscreenLabel = 'Exit full screen';

/// The session toolbar's "Exit full screen" button: a yellow pill,
/// toolbar-button height (32), icon plus "Exit full screen", a thin dark
/// outline and soft shadow so it reads on light and dark remote screens.
/// [showLabel] false (toolbar docked to a side edge) keeps only the icon, in a
/// 32 px square. Takes no keyboard focus.
class PcExitFullscreenPill extends StatefulWidget {
  const PcExitFullscreenPill(
      {Key? key,
      required this.onPressed,
      required this.tooltip,
      this.showLabel = true})
      : super(key: key);
  final VoidCallback onPressed;
  final String tooltip;
  final bool showLabel;

  @override
  State<PcExitFullscreenPill> createState() => _PcExitFullscreenPillState();
}

class _PcExitFullscreenPillState extends State<PcExitFullscreenPill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fill = _hover
        ? Color.lerp(kPcExitFullscreenFill, Colors.white, .25)!
        : kPcExitFullscreenFill;
    const icon = Icon(Icons.fullscreen_exit_rounded,
        color: kPcExitFullscreenInk, size: 20);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            height: 32,
            width: widget.showLabel ? null : 32,
            padding: widget.showLabel
                ? const EdgeInsets.fromLTRB(8, 0, 11, 0)
                : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.black.withOpacity(.55)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(.45),
                    blurRadius: 6,
                    offset: const Offset(0, 1)),
              ],
            ),
            child: widget.showLabel
                ? Row(mainAxisSize: MainAxisSize.min, children: const [
                    icon,
                    SizedBox(width: 5),
                    Text(kPcExitFullscreenLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: kPcExitFullscreenInk)),
                  ])
                : const Center(child: icon),
          ),
        ),
      ),
    );
  }
}

/// The keys that leave full screen, as shown on the bar.
const kPcFullscreenKeys = 'Ctrl+Alt+Shift+Enter or Alt+Shift+F11';

const _kFsMods = ['primary', 'alt', 'shift'];
const _kFsKey = 'enter';

Map<String, dynamic> _fsBinding() => {
      'action': kShortcutActionToggleFullscreen,
      'mods': List<String>.of(_kFsMods),
      'key': _kFsKey,
    };

/// Whether [b] is pressed with Ctrl+Alt+Shift+Enter (modifier order ignored).
bool _isFsCombo(dynamic b) {
  if (b is! Map || '${b['key']}' != _kFsKey) return false;
  final mods = b['mods'];
  if (mods is! List) return false;
  final set = mods.map((m) => '$m').toSet();
  return set.length == _kFsMods.length && set.containsAll(_kFsMods);
}

Map<String, dynamic>? _readShortcutJson() {
  final raw = bind.mainGetLocalOption(key: kShortcutLocalConfigKey);
  if (raw.isEmpty) return null;
  try {
    final m = jsonDecode(raw);
    return m is Map ? Map<String, dynamic>.from(m) : <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}

/// Makes sure Ctrl+Alt+Shift+Enter is bound to "Toggle fullscreen". With no
/// shortcut settings yet, sets them up (switched on) with just that binding.
/// Otherwise adds the binding if it is missing, keeping every other binding
/// and the user's on/off and pass-through switches as they are. If that combo
/// is already used for another action, nothing is changed. Call at start-up.
Future<void> pcEnableFullscreenShortcut() async {
  try {
    final json = _readShortcutJson();
    if (json == null) {
      await bind.mainSetLocalOption(
          key: kShortcutLocalConfigKey,
          value: jsonEncode({
            'enabled': true,
            'pass_through': false,
            'bindings': [_fsBinding()],
          }));
      bind.mainReloadKeyboardShortcuts();
      return;
    }
    final bindings = json['bindings'] is List
        ? List<dynamic>.of(json['bindings'] as List)
        : <dynamic>[];
    // Already bound, or the combo belongs to another action: leave it.
    if (bindings.any(_isFsCombo)) return;
    bindings.add(_fsBinding());
    json['bindings'] = bindings;
    await bind.mainSetLocalOption(
        key: kShortcutLocalConfigKey, value: jsonEncode(json));
    bind.mainReloadKeyboardShortcuts();
  } catch (_) {}
}

Future<bool> _nativeFullscreen() async {
  try {
    if (stateGlobal.windowId < 0) return false;
    final wc = WindowController.fromWindowId(stateGlobal.windowId);
    // Maximised counts too: session windows have no native frame, so a
    // maximised one fills the work area like full screen. It need not cover
    // 97% of the monitor as Windows reports it (a guest whose resolution
    // differs from what the monitor list says).
    return await wc.isFullScreen() || await wc.isMaximized();
  } catch (_) {
    return false;
  }
}

/// Last coverage details written to the log.
String? _pcLastCoverLog;

/// The monitor the session window covers (at least 97% of it), or null.
/// This also counts as full screen: a window can open covering the whole
/// screen without the app's flag or the window's full-screen state set.
Future<Rect?> _coveredScreen() async {
  try {
    if (stateGlobal.windowId < 0) return null;
    final frame =
        await WindowController.fromWindowId(stateGlobal.windowId).getFrame();
    final screens = await getScreenListNotWayland();
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final dpr = views.isEmpty ? 1.0 : views.first.devicePixelRatio;
    // The frame may be in logical pixels while the screens are physical, so
    // the frame scaled by the display scale is tried too.
    final frames = <String, Rect>{'frame': frame};
    if ((dpr - 1.0).abs() > 0.01) {
      frames['frame x $dpr'] = Rect.fromLTWH(frame.left * dpr,
          frame.top * dpr, frame.width * dpr, frame.height * dpr);
    }
    Rect? hit;
    String how = 'none';
    for (final e in frames.entries) {
      for (final sc in screens) {
        final i = sc.intersect(e.value);
        if (i.width <= 0 || i.height <= 0) continue;
        if (i.width * i.height >= 0.97 * sc.width * sc.height) {
          hit = sc;
          how = e.key;
          break;
        }
      }
      if (hit != null) break;
    }
    final detail = 'window frame $frame, display scale $dpr, monitors '
        '${screens.join(', ')}, covers a monitor: ${hit != null} ($how)';
    if (detail != _pcLastCoverLog) {
      _pcLastCoverLog = detail;
      pcLog(detail);
    }
    return hit;
  } catch (e) {
    pcLog('could not check window coverage: $e');
    return null;
  }
}

/// Leaves full screen, whichever way it was entered: the app's flag, the
/// window's full-screen state, or a window covering its whole monitor.
Future<void> pcExitFullscreen(String why) async {
  pcLog('exit full screen ($why)');
  if (stateGlobal.fullscreen.isTrue) {
    stateGlobal.setFullscreen(false);
  }
  if (stateGlobal.windowId < 0) return;
  final wc = WindowController.fromWindowId(stateGlobal.windowId);
  try {
    if (await _nativeFullscreen()) {
      await wc.setFullscreen(false);
      await Future.delayed(const Duration(milliseconds: 400));
    }
    final screen = await _coveredScreen();
    if (screen != null) {
      if (await wc.isMaximized()) {
        await wc.unmaximize();
        await Future.delayed(const Duration(milliseconds: 300));
      }
      // Still covering it: a normal window, 70% of the monitor, centred.
      if (await _coveredScreen() != null) {
        final w = screen.width * .7, h = screen.height * .7;
        final frame = Rect.fromLTWH(screen.left + (screen.width - w) / 2,
            screen.top + (screen.height - h) / 2, w, h);
        pcLog('resizing the window to $frame');
        await wc.setFrame(frame);
      }
    }
  } catch (e) {
    pcLog('could not leave full screen: $e');
  }
}

/// The "Toggle fullscreen" shortcut: leaves full screen if the session is
/// full screen in any of those ways, otherwise enters it.
Future<void> pcToggleFullscreen() async {
  if (stateGlobal.fullscreen.isTrue ||
      await _nativeFullscreen() ||
      await _coveredScreen() != null) {
    await pcExitFullscreen('shortcut');
  } else {
    pcLog('enter full screen (shortcut)');
    stateGlobal.setFullscreen(true);
  }
}

/// Build 45: whether this session window is full screen in any of those
/// ways; the session toolbar shows "Exit full screen" while it is.
final pcSessionFullscreen = false.obs;

class PcFullscreenBar extends StatefulWidget {
  const PcFullscreenBar({Key? key, required this.peerId, required this.ffi})
      : super(key: key);
  final String peerId;
  final FFI ffi;

  @override
  State<PcFullscreenBar> createState() => _PcFullscreenBarState();
}

class _PcFullscreenBarState extends State<PcFullscreenBar> {
  /// Per session: the copy of this widget that last told Rust its full-screen
  /// state. The widget can be rebuilt as a new copy while the session stays
  /// open (e.g. when the first picture arrives); the old copy is removed after
  /// the new one has reported, and must not undo the new copy's report.
  static final Map<String, int> _reporter = {};
  static int _nextId = 0;
  final int _id = _nextId++;

  bool _native = false;
  bool _covers = false;

  /// Last full-screen state told to the log, Rust and the resolution match.
  bool? _told;
  Timer? _poll;
  Timer? _matchTimer;
  Worker? _worker;

  bool get _fullscreen => stateGlobal.fullscreen.isTrue || _native || _covers;

  @override
  void initState() {
    super.initState();
    _worker = ever(stateGlobal.fullscreen, (_) => _sync());
    // The window's own state, in case it differs from the app's flag.
    // The window's own state (full screen or maximised) and whether it
    // covers its monitor, in case they differ from the app's flag.
    _logDisplays('session window opened');
    _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
      // This PC's display modes: logged only when they change.
      _logDisplays('');
      final n = await _nativeFullscreen();
      final c = (await _coveredScreen()) != null;
      if (!mounted) return;
      if (n != _native || c != _covers) {
        setState(() {
          _native = n;
          _covers = c;
        });
      }
      _sync();
    });
    _sync();
  }

  @override
  void dispose() {
    _worker?.dispose();
    _poll?.cancel();
    _matchTimer?.cancel();
    // Only the copy that made the latest report undoes it: when the session
    // window really closes. A replaced copy leaves the new copy's report.
    if (_reporter[_sid] == _id) {
      _tellRust(false);
      _reporter.remove(_sid);
      _logDisplays('session window closing');
    }
    super.dispose();
  }

  String get _sid => '${widget.ffi.sessionId}';

  /// Debug log: this PC's display modes and held modifier keys.
  void _logDisplays(String reason) {
    try {
      bind.mainSetCommon(key: 'pca-log-displays', value: reason);
    } catch (_) {}
  }

  void _tellRust(bool on) {
    _reporter[_sid] = _id;
    try {
      bind.mainSetCommon(
          key: 'pca-fullscreen',
          value: '${widget.ffi.sessionId}|${on ? 1 : 0}');
    } catch (_) {}
  }

  void _sync() {
    final fs = _fullscreen;
    if (_told == fs) return;
    final first = _told == null;
    _told = fs;
    pcSessionFullscreen.value = fs;
    pcLog('full screen = $fs (app flag ${stateGlobal.fullscreen.isTrue}, '
        'window $_native, covers monitor $_covers), toolbar exit button '
        '${fs ? 'shown' : 'hidden'}');
    _tellRust(fs);
    if (first) return;
    // Match the remote to this monitor again once the window has settled.
    _matchTimer?.cancel();
    _matchTimer = Timer(const Duration(milliseconds: 900), () {
      pcMatchLocalResolution(
          widget.ffi, fs ? 'entered full screen' : 'left full screen');
    });
  }

  // Nothing on screen: the button is on the session toolbar (build 45).
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
