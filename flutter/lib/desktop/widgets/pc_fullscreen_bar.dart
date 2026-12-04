// PC Always: a way out of full screen that is always there. While a remote
// session is full screen (by the app's own flag or the window's real state),
// a small "Exit full screen" button is always shown at the top centre; one
// click leaves full screen. Hovering it also offers "Disconnect". In every
// session window, full screen detected or not, pointing at the top edge
// drops the same bar down. It does not
// rely on the session toolbar (which can be hidden) or on hovering.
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
import 'package:flutter_hbb/desktop/widgets/pc_skin.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/pc_auto_resolution.dart';
import 'package:get/get.dart';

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

/// A button on the full-screen bar.
Widget pcFullscreenButton(IconData icon, String label, VoidCallback onTap,
    {Color? color}) {
  return TextButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 16, color: color ?? Colors.white),
    label: Text(label,
        style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: color ?? Colors.white)),
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      minimumSize: const Size(0, 30),
    ),
  );
}

/// A rounded capsule around [child], in the skin's title-bar colour with a
/// faint accent edge (it was a fixed blue-grey that matched no skin).
Widget pcFullscreenPill(Widget child) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: PcSkin.current.bar.withOpacity(.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PcSkin.current.accent.withOpacity(.30)),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
      ),
      child: child,
    );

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

  bool _hover = false;
  bool _native = false;
  bool _covers = false;

  /// Last full-screen state told to the log, Rust and the resolution match.
  bool? _told;
  Timer? _poll;
  Timer? _hideTimer;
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
    _hideTimer?.cancel();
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
    pcLog('full screen = $fs (app flag ${stateGlobal.fullscreen.isTrue}, '
        'window $_native, covers monitor $_covers), exit button '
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

  void _setHover(bool v) {
    _hideTimer?.cancel();
    if (v) {
      if (!_hover) setState(() => _hover = true);
    } else {
      _hideTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _hover = false);
      });
    }
  }

  Widget _button(IconData icon, String label, VoidCallback onTap,
          {Color? color}) =>
      pcFullscreenButton(icon, label, onTap, color: color);

  Widget _pill(Widget child) => pcFullscreenPill(child);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      // Read the flag here so Obx rebuilds when it changes.
      final flag = stateGlobal.fullscreen.isTrue;
      final fs = flag || _native || _covers;
      if (!fs && !_hover) {
        // Every session window, full screen detected or not: a thin strip
        // along the top edge. Pointing at it drops the bar down (Exit full
        // screen, Disconnect). Clicks still go through to the remote PC.
        return Align(
          alignment: Alignment.topCenter,
          child: MouseRegion(
            opaque: false,
            onEnter: (_) => _setHover(true),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              child: const SizedBox(height: 4, width: double.infinity),
            ),
          ),
        );
      }
      final extras = _pill(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _button(Icons.link_off_rounded, 'Disconnect', () {
            pcLog('disconnect (full screen button)');
            closeConnection(id: widget.peerId);
          }, color: const Color(0xFFFF8A80)),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Text(kPcFullscreenKeys,
                style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ),
        ],
      ));
      // Same size as [extras], never seen and never takes clicks: keeps
      // "Exit full screen" in the same centred spot whether or not
      // Disconnect is showing.
      Widget placeholder() => Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: extras,
          );
      return Align(
        alignment: Alignment.topCenter,
        // Never takes keyboard focus: every key (Esc included) keeps going
        // to the remote PC.
        child: ExcludeFocus(
          // From the very top edge down: leaving it hides the bar again
          // when the window was not detected as full screen.
          child: MouseRegion(
            onEnter: (_) => _setHover(true),
            onExit: (_) => _setHover(false),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  placeholder(),
                  const SizedBox(width: 4),
                  // Hovering the exit button or Disconnect keeps Disconnect up.
                  MouseRegion(
                    onEnter: (_) => _setHover(true),
                    onExit: (_) => _setHover(false),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _pill(Tooltip(
                          message: kPcFullscreenKeys,
                          child: _button(
                              Icons.fullscreen_exit_rounded, 'Exit full screen',
                              () {
                            _hover = false;
                            pcExitFullscreen('button');
                          }),
                        )),
                        const SizedBox(width: 4),
                        // Disconnect to the right of the exit button.
                        _hover ? extras : placeholder(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
