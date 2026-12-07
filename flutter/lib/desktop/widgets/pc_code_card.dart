// PC Always: the card for typing a 6-digit code: the PC PIN (when connecting)
// and the stick's Passcode (when the app opens from a USB stick).
// It shows warnings ("Wrong PC PIN. 2 tries left") and, while locked, a live
// countdown ("Too many tries. Try again in 0:59").

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';

const kPcCodeLength = 6;

/// "0:59", "15:00", "1:00:00".
String pcLockTime(int secs) {
  final h = secs ~/ 3600, m = (secs % 3600) ~/ 60, s = secs % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// "Wrong <what>. 2 tries left" / "1 try left" / "Try again."
String pcWrongCodeText(String what, int left) {
  if (left == 1) return 'Wrong $what. 1 try left';
  if (left == 2) return 'Wrong $what. 2 tries left';
  return 'Wrong $what. Try again.';
}

/// Show/hide eye for a Passcode or PIN field. A blank of the same width on the
/// left keeps the centred digits centred. The eye is skipped by Tab.
InputDecoration pcEyeDecoration(InputDecoration d,
    {required bool shown, required VoidCallback onToggle, bool enabled = true}) {
  return d.copyWith(
    prefixIcon: const SizedBox(width: 44),
    suffixIcon: ExcludeFocus(
      child: IconButton(
        tooltip: shown ? 'Hide' : 'Show',
        splashRadius: 18,
        onPressed: enabled ? onToggle : null,
        icon: Icon(
            shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
            color: PcColors.muted),
      ),
    ),
  );
}

class PcCodeCard extends StatefulWidget {
  const PcCodeCard({
    Key? key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.button,
    this.error = '',
    this.note = '',
    this.lockedSecs,
    this.busy = false,
    this.onSubmit,
    this.onRetry,
    this.onCancel,
    this.rememberLabel,
    this.remember = true,
    this.onRemember,
    this.footer,
    this.asDialog = true,
    this.minLength = kPcCodeLength,
    this.maxLength = kPcCodeLength,
  }) : super(key: key);

  /// Digits allowed: the PC PIN is exactly 6, a stick's Passcode 6 or more.
  final int minLength, maxLength;

  final IconData icon;
  final String title;
  final String subtitle;

  /// Label of the yellow button ("Connect", "Unlock").
  final String button;

  /// Warning under the field (orange).
  final String error;

  /// Plain note under the field (grey), shown when there is no warning.
  final String note;

  /// Locked for this many seconds: the field is off and a countdown shows.
  final int? lockedSecs;

  /// Working (e.g. checking the Passcode): button off.
  final bool busy;
  final ValueChanged<String>? onSubmit;

  /// After a lock ends: "Try again" calls this. Without it, the field simply
  /// comes back on.
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  /// A "Remember ..." tick box, if given.
  final String? rememberLabel;
  final bool remember;
  final ValueChanged<bool>? onRemember;

  /// Extra line at the bottom (e.g. "Forgot your Passcode?").
  final Widget? footer;

  /// A dialog with a border, or a bare card for a full page.
  final bool asDialog;

  @override
  State<PcCodeCard> createState() => _PcCodeCardState();
}

class _PcCodeCardState extends State<PcCodeCard> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  DateTime? _lockEnd;
  int _left = 0;
  bool _shown = false;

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
      _timer =
          Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    }
    _code.addListener(() => setState(() {}));
  }

  void _tick() {
    final ms = _lockEnd!.difference(DateTime.now()).inMilliseconds;
    final left = ms <= 0 ? 0 : (ms + 999) ~/ 1000;
    if (left != _left) setState(() => _left = left);
    if (left == 0) {
      _timer?.cancel();
      if (widget.onRetry == null) {
        // Nothing to reconnect: just let them type again.
        setState(() => _lockEnd = null);
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _focus.requestFocus());
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_locked &&
      !widget.busy &&
      _code.text.length >= widget.minLength &&
      _code.text.length <= widget.maxLength;

  void _submit() {
    if (_locked) {
      if (!_waiting) widget.onRetry?.call();
      return;
    }
    if (_canSubmit) widget.onSubmit?.call(_code.text);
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
    } else if (widget.error.isNotEmpty) {
      message = widget.error;
      messageColor = kColorWarn;
    } else {
      message = widget.note;
      messageColor = PcColors.muted;
    }

    final body = SizedBox(
      width: 340,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(_waiting ? Icons.hourglass_top_rounded : widget.icon,
                size: 30, color: PcColors.accent),
            const SizedBox(height: 10),
            Text(widget.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: PcColors.strong)),
            const SizedBox(height: 6),
            Text(widget.subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 13,
                    height: 1.45,
                    color: PcColors.soft)),
            const SizedBox(height: 20),
            _field(),
            SizedBox(
              height: message.length > 46 ? 52 : 38,
              child: Center(
                child: Text(message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: messageColor)),
              ),
            ),
            if (widget.rememberLabel != null) _remember(),
            Row(children: [
              if (widget.onCancel != null) ...[
                Expanded(child: _cancelButton()),
                const SizedBox(width: 10),
              ],
              Expanded(child: _mainButton()),
            ]),
            if (widget.footer != null) ...[
              const SizedBox(height: 10),
              widget.footer!,
            ],
          ],
        ),
      ),
    );

    return CallbackShortcuts(
      bindings: {
        if (widget.onCancel != null)
          const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel!,
        const SingleActivator(LogicalKeyboardKey.enter): _submit,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _submit,
      },
      child: Focus(
        autofocus: true,
        child: widget.asDialog
            ? Dialog(
                backgroundColor: PcColors.bg,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    side: BorderSide(color: PcColors.edge),
                    borderRadius: BorderRadius.circular(16)),
                child: body,
              )
            : Material(color: Colors.transparent, child: body),
      ),
    );
  }

  Widget _remember() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => widget.onRemember?.call(!widget.remember),
        child: Row(children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Checkbox(
              value: widget.remember,
              onChanged: (v) => widget.onRemember?.call(v ?? false),
              activeColor: PcColors.accent,
              checkColor: PcColors.ink,
              side: BorderSide(color: PcColors.grey, width: 1.5),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(widget.rememberLabel!,
                style: TextStyle(
                    fontFamily: kPcUiFont, fontSize: 13, color: PcColors.text)),
          ),
        ]),
      ),
    );
  }

  Widget _field() {
    return TextField(
      controller: _code,
      focusNode: _focus,
      enabled: !_locked,
      autofocus: !_locked,
      obscureText: !_shown,
      maxLength: widget.maxLength,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      cursorColor: PcColors.accent,
      enableSuggestions: false,
      autocorrect: false,
      onSubmitted: (_) => _submit(),
      style: TextStyle(
          fontFamily: kPcCodeFont,
          fontFamilyFallback: kPcCodeFallback,
          fontSize: 24,
          fontWeight: FontWeight.w600,
          letterSpacing: 24 * .3,
          color: PcColors.strong),
      decoration: pcEyeDecoration(
          shown: _shown,
          enabled: !_locked,
          onToggle: () => setState(() => _shown = !_shown),
          InputDecoration(
        counterText: '',
        hintText: _locked ? null : '••••••',
        hintStyle: TextStyle(color: PcColors.hint),
        filled: true,
        fillColor: _locked ? PcColors.input : PcColors.input,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
                color: widget.error.isNotEmpty && _code.text.isEmpty
                    ? kColorWarn.withOpacity(.6)
                    : PcColors.edge)),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: PcColors.edge)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: PcColors.accent)),
      )),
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
              s.contains(WidgetState.hovered) ? PcColors.accent : PcColors.strong),
          side: WidgetStateProperty.resolveWith((s) => BorderSide(
              color: s.contains(WidgetState.hovered)
                  ? PcColors.accent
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
          backgroundColor: PcColors.accent,
          foregroundColor: PcColors.ink,
          disabledBackgroundColor: PcColors.accent.withOpacity(.18),
          disabledForegroundColor: PcColors.muted,
          elevation: 0,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
              fontFamily: kPcUiFont, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        child: Text(_locked && widget.onRetry != null
            ? 'Try again'
            : (widget.busy ? 'Checking…' : widget.button)),
      ),
    );
  }
}
