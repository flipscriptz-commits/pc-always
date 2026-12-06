// PC Always: "Enter the PC PIN for <name>", shown when connecting to a home PC
// that this stick (or computer) is not paired with yet. With "Remember" ticked,
// a right PC PIN pairs it, and next time it connects without the PC PIN.
// It also shows the home PC's lockout replies (see src/server/pin_lockout.rs).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart';
import 'package:flutter_hbb/desktop/widgets/pc_code_card.dart';

/// What Rust sends with the PC PIN request (see pca_pin_prompt_text in client.rs).
class PcPinRequest {
  String notice = ''; // "", "wrong:<tries left>", "unpaired", "recovery"
  String host = '';
  String remember = ''; // "stick", "computer" or "" (cannot pair)

  PcPinRequest.parse(String text) {
    try {
      final m = json.decode(text);
      if (m is Map && m['pca'] != null) {
        notice = (m['notice'] ?? '').toString();
        host = (m['host'] ?? '').toString();
        remember = (m['remember'] ?? '').toString();
      }
    } catch (_) {}
  }

  String get title =>
      host.isEmpty ? 'Enter the PC PIN' : 'Enter the PC PIN for $host';

  String get error {
    if (!notice.startsWith('wrong:')) return '';
    return pcWrongCodeText(
        'PC PIN', int.tryParse(notice.substring('wrong:'.length)) ?? 99);
  }

  bool get recovery => notice == 'recovery';

  String get note {
    if (recovery) {
      return 'This stick will be paired with your home PC. Any other stick '
          'will stop working.';
    }
    if (notice != 'unpaired') return '';
    return "Your home PC doesn't recognize this device any more. "
        'Enter the PC PIN to pair it again.';
  }

  String? get rememberLabel {
    if (recovery) return null; // a recovery always pairs this stick
    if (remember == 'stick') return 'Remember on this USB stick';
    if (remember == 'computer') return 'Remember on this computer';
    return null;
  }
}

const _pinSubtitle = 'The 6-digit PC PIN you chose on your home PC.';

/// Asks for the PC PIN. [text] is what Rust sent with the request. "Remember"
/// starts ticked, or as chosen in "+ Add a PC" for [peerId].
void pcPinPrompt(SessionID sessionId, OverlayDialogManager dialogManager,
    {String text = '', String peerId = ''}) {
  final req = PcPinRequest.parse(text);
  var remember = pcAddRememberDefault(peerId);
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) => _PcDialogHost(PcCodeCard(
        icon: Icons.lock_outline_rounded,
        title: req.title,
        subtitle: _pinSubtitle,
        button: 'Connect',
        error: req.error,
        note: req.note,
        rememberLabel: req.rememberLabel,
        remember: remember,
        onRemember: (v) => setState(() => remember = v),
        onSubmit: (pin) {
          // Build 40: "Remember" unticked here: no panel, no name step.
          if (req.rememberLabel != null) pcNoteRemember(peerId, remember);
          gFFI.login('', '', sessionId, pin,
              req.rememberLabel != null && remember);
          close();
          dialogManager.showLoading(translate('Logging in...'),
              onCancel: closeConnection);
        },
        onCancel: () {
          close();
          closeConnection();
        },
      )));
}

/// Shown while the PC PIN is locked. Counts down, then [onRetry] reconnects.
void pcPinLockedPrompt(SessionID sessionId, OverlayDialogManager dialogManager,
    {required String text, required VoidCallback onRetry}) {
  var secs = 60;
  var host = '';
  try {
    final m = json.decode(text);
    if (m is Map) {
      secs = int.tryParse('${m['secs']}') ?? 60;
      host = (m['host'] ?? '').toString();
    }
  } catch (_) {
    secs = int.tryParse(text) ?? 60;
  }
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) => _PcDialogHost(PcCodeCard(
        icon: Icons.lock_outline_rounded,
        title: host.isEmpty ? 'Enter the PC PIN' : 'Enter the PC PIN for $host',
        subtitle: _pinSubtitle,
        button: 'Connect',
        lockedSecs: secs,
        onRetry: () {
          close();
          onRetry();
        },
        onCancel: () {
          close();
          closeConnection();
        },
      )));
}

/// The overlay dialog manager only takes a CustomAlertDialog; this one just
/// shows our own widget in its place.
class _PcDialogHost extends CustomAlertDialog {
  _PcDialogHost(this.child) : super(content: child);
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
