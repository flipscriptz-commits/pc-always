// PC Always: a way out of full screen that is always there. While a remote
// session is full screen, moving the mouse to the top centre of the screen
// shows a slim bar with "Exit full screen" and "Disconnect". It does not rely
// on the session toolbar (which can be hidden). Ctrl+Alt+Shift+Enter also
// toggles full screen (see pcEnableFullscreenShortcut).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/shortcut_constants.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';

/// The key that toggles full screen, as shown on the bar.
const kPcFullscreenKeys = 'Ctrl+Alt+Shift+Enter';

/// Switches on the built-in "Toggle fullscreen" shortcut (Ctrl+Alt+Shift+
/// Enter), and only that one, unless keyboard shortcuts were already set up
/// (then the user's own settings are kept). Call once at start-up.
Future<void> pcEnableFullscreenShortcut() async {
  try {
    if (bind.mainGetLocalOption(key: kShortcutLocalConfigKey).isNotEmpty) {
      return;
    }
    await bind.mainSetLocalOption(
        key: kShortcutLocalConfigKey,
        value: jsonEncode({
          'enabled': true,
          'pass_through': false,
          'bindings': [
            {
              'action': kShortcutActionToggleFullscreen,
              'mods': ['primary', 'alt', 'shift'],
              'key': 'enter',
            }
          ],
        }));
    bind.mainReloadKeyboardShortcuts();
  } catch (_) {}
}

class PcFullscreenBar extends StatefulWidget {
  const PcFullscreenBar({Key? key, required this.peerId}) : super(key: key);
  final String peerId;

  @override
  State<PcFullscreenBar> createState() => _PcFullscreenBarState();
}

class _PcFullscreenBarState extends State<PcFullscreenBar> {
  /// The invisible strip at the top centre that brings the bar up.
  static const _zoneWidth = 360.0, _zoneHeight = 6.0;

  bool _shown = false;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _show() {
    _hideTimer?.cancel();
    if (!_shown) setState(() => _shown = true);
  }

  void _hideSoon() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  Widget _button(IconData icon, String label, VoidCallback onTap,
      {Color? color}) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 17, color: color ?? Colors.white),
      label: Text(label,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color ?? Colors.white)),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(0, 36),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!stateGlobal.fullscreen.isTrue) {
        _shown = false;
        return const SizedBox.shrink();
      }
      return Align(
        alignment: Alignment.topCenter,
        child: MouseRegion(
          onEnter: (_) => _show(),
          onExit: (_) => _hideSoon(),
          child: _shown
              ? Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xEE10151F),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 16)
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: kPcFullscreenKeys,
                        child: _button(Icons.fullscreen_exit_rounded,
                            'Exit full screen', () {
                          setState(() => _shown = false);
                          stateGlobal.setFullscreen(false);
                        }),
                      ),
                      Container(width: 1, height: 20, color: Colors.white24),
                      _button(Icons.link_off_rounded, 'Disconnect',
                          () => closeConnection(id: widget.peerId),
                          color: const Color(0xFFFF8A80)),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, right: 8),
                        child: Text(kPcFullscreenKeys,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white54)),
                      ),
                    ],
                  ),
                )
              // Invisible hover strip; only a few pixels tall, so the remote
              // screen below keeps almost all its clicks.
              : const SizedBox(
                  width: _zoneWidth,
                  height: _zoneHeight,
                  child: ColoredBox(color: Colors.transparent)),
        ),
      );
    });
  }
}
