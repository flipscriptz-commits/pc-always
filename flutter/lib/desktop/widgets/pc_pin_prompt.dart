// PC Always: "Enter this PC's PIN" prompt, shown when connecting to a home PC.
// It also shows the server's lockout replies (see src/server/pin_lockout.rs):
// "Wrong PIN. 2 tries left", then "1 try left", then a countdown while locked.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/models/model.dart';

const _pinLength = 6;

/// Text for a wrong-PIN notice from Rust (`pca-wrong:<tries left>`), or ''.
String pcWrongPinText(String notice) {
  if (!notice.startsWith('pca-wrong:')) return '';
  final left = int.tryParse(notice.substring('pca-wrong:'.length)) ?? 99;
  if (left == 1) return 'Wrong PIN. 1 try left';
  if (left == 2) return 'Wrong PIN. 2 tries left';
  return 'Wrong PIN. Try again.';
}

/// "0:59", "15:00", "1:00:00".
String pcLockTime(int secs) {
  final h = secs ~/ 3600, m = (secs % 3600) ~/ 60, s = secs % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// Asks for the PIN. [notice] is the text Rust sent with the request.
void pcPinPrompt(SessionID sessionId, OverlayDialogManager dialogManager,
    {String notice = ''}) {
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) => _PcDialogHost(PcPinPrompt(
        error: pcWrongPinText(notice),
        onSubmit: (pin) {
          gFFI.login('', '', sessionId, pin, false);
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

/// Shown while PINs are locked. Counts down, then [onRetry] reconnects.
void pcPinLockedPrompt(SessionID sessionId, OverlayDialogManager dialogManager,
    {required int secs, required VoidCallback onRetry}) {
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) => _PcDialogHost(PcPinPrompt(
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

class PcPinPrompt extends StatefulWidget {
  const PcPinPrompt({
    this.error = '',
    this.lockedSecs,
    this.onSubmit,
    this.onRetry,
    required this.onCancel,
  });
  final String error;
  final int? lockedSecs;
  final ValueChanged<String>? onSubmit;
  final VoidCallback? onRetry;
  final VoidCallback onCancel;

  @override
  State<PcPinPrompt> createState() => _PcPinPromptState();
}

class _PcPinPromptState extends State<PcPinPrompt> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  DateTime? _lockEnd;
  int _left = 0;

  bool get _locked => _lockEnd != null;
  bool get _waiting => _locked && _left > 0;

  @override
  void initState() {
    super.initState();
    final secs = widget.lockedSecs;
    if (secs != null) {
      // Count from a fixed end time so a busy frame never slows the clock.
      _lockEnd = DateTime.now().add(Duration(seconds: secs));
      _tick();
      _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    }
    _pin.addListener(() => setState(() {}));
  }

  void _tick() {
    final ms = _lockEnd!.difference(DateTime.now()).inMilliseconds;
    final left = ms <= 0 ? 0 : (ms + 999) ~/ 1000;
    if (left != _left) setState(() => _left = left);
    if (left == 0) _timer?.cancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_locked && _pin.text.length == _pinLength;

  void _submit() {
    if (_locked) {
      if (!_waiting) widget.onRetry?.call();
      return;
    }
    if (_canSubmit) widget.onSubmit?.call(_pin.text);
  }

  @override
  Widget build(BuildContext context) {
    final String message;
    final Color messageColor;
    if (_waiting) {
      message = 'Too many tries. Try again in ${pcLockTime(_left)}';
      messageColor = kColorWarn;
    } else if (_locked) {
      message = 'You can try again now.';
      messageColor = PcColors.muted;
    } else {
      message = widget.error;
      messageColor = kColorWarn;
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
        const SingleActivator(LogicalKeyboardKey.enter): _submit,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _submit,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: PcColors.bg,
          elevation: 0,
          shape: RoundedRectangleBorder(
              side: const BorderSide(color: PcColors.edge),
              borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            width: 340,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                      _waiting
                          ? Icons.hourglass_top_rounded
                          : Icons.lock_outline_rounded,
                      size: 30,
                      color: PcColors.yellow),
                  const SizedBox(height: 10),
                  const Text("Enter this PC's PIN",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                  const SizedBox(height: 6),
                  const Text('The 6-digit PIN chosen on the home PC.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 13,
                          height: 1.45,
                          color: Color(0xFFB4B4B4))),
                  const SizedBox(height: 20),
                  _field(),
                  SizedBox(
                    height: 38,
                    child: Center(
                      child: Text(message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                              color: messageColor)),
                    ),
                  ),
                  Row(children: [
                    Expanded(child: _cancelButton()),
                    const SizedBox(width: 10),
                    Expanded(child: _mainButton()),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field() {
    return TextField(
      controller: _pin,
      focusNode: _focus,
      enabled: !_locked,
      autofocus: !_locked,
      obscureText: true,
      maxLength: _pinLength,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      cursorColor: PcColors.yellow,
      enableSuggestions: false,
      autocorrect: false,
      onSubmitted: (_) => _submit(),
      style: const TextStyle(
          fontFamily: kPcCodeFont,
          fontSize: 24,
          fontWeight: FontWeight.w600,
          letterSpacing: 24 * .3,
          color: Colors.white),
      decoration: InputDecoration(
        counterText: '',
        hintText: _locked ? null : '••••••',
        hintStyle: const TextStyle(color: Color(0xFF3A3A3A)),
        filled: true,
        fillColor: _locked ? const Color(0xFF0D0D0D) : PcColors.input,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
                color: widget.error.isNotEmpty && _pin.text.isEmpty
                    ? kColorWarn.withOpacity(.6)
                    : PcColors.edge)),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF1C1C1C))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PcColors.yellow)),
      ),
    );
  }

  Widget _cancelButton() {
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: widget.onCancel,
        style: OutlinedButton.styleFrom(
          backgroundColor: PcColors.bg,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
              fontFamily: kPcUiFont, fontSize: 14, fontWeight: FontWeight.w600),
        ).copyWith(
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.hovered) ? PcColors.yellow : Colors.white),
          side: WidgetStateProperty.resolveWith((s) => BorderSide(
              color: s.contains(WidgetState.hovered)
                  ? PcColors.yellow
                  : PcColors.edge)),
        ),
        child: const Text('Cancel'),
      ),
    );
  }

  Widget _mainButton() {
    final enabled = _locked ? !_waiting : _canSubmit;
    return SizedBox(
      height: 44,
      child: ElevatedButton(
        onPressed: enabled ? _submit : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: PcColors.yellow,
          foregroundColor: PcColors.ink,
          disabledBackgroundColor: const Color(0xFF2A2716),
          disabledForegroundColor: const Color(0xFF6B6440),
          elevation: 0,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
              fontFamily: kPcUiFont, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        child: Text(_locked ? 'Try again' : 'Connect'),
      ),
    );
  }
}
