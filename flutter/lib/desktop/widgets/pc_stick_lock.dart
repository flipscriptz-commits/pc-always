// PC Always: the USB stick's Passcode screens. When the app runs from a stick,
// nothing else shows until the stick is unlocked:
//   - first time: "Choose a Passcode for this stick";
//   - after that: "Unlock your PC Always stick".
// The Passcode protects the saved PCs and pairing keys on the stick (see
// src/pca_stick.rs). Wrong Passcodes get the same warnings and lockout as the
// PC PIN. "Forgot your Passcode?" wipes the stick, after a confirmation.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_code_card.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// A stick's Passcode: 6 to 20 digits (src/pca_stick.rs checks the same).
const kPcPasscodeMin = 6;
const kPcPasscodeMax = 20;

bool? _pcPortable;

/// Running from a USB stick (the portable build). It only connects out: no
/// PC PIN, no Share, no "This PC's code"; the stick's Passcode instead.
bool pcIsPortable() => _pcPortable ??=
    bind.mainGetCommonSync(key: 'pca-portable') == 'true';

/// "none" (not a stick), "setup", "locked" or "unlocked", and seconds locked.
Future<(String, int)> pcStickState() async {
  try {
    final m = json.decode(await bind.mainGetCommon(key: 'pca-stick-state'));
    return ((m['state'] ?? 'none').toString(), int.tryParse('${m['lock']}') ?? 0);
  } catch (_) {
    return ('none', 0);
  }
}

class PcStickGate extends StatefulWidget {
  const PcStickGate({Key? key, required this.onUnlocked}) : super(key: key);
  final VoidCallback onUnlocked;

  @override
  State<PcStickGate> createState() => _PcStickGateState();
}

class _PcStickGateState extends State<PcStickGate> {
  String _state = '';
  int _lockSecs = 0;
  String _error = '';
  bool _busy = false;
  int _attempt = 0; // new card (fresh field and countdown) after each try

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (state, lock) = await pcStickState();
    if (!mounted) return;
    if (state == 'none' || state == 'unlocked') {
      widget.onUnlocked();
      return;
    }
    setState(() {
      _state = state;
      _lockSecs = lock;
      _attempt++;
    });
  }

  Future<void> _unlock(String code) async {
    setState(() => _busy = true);
    final r = await bind.mainGetCommon(key: 'pca-stick-unlock:$code');
    if (!mounted) return;
    if (r == 'ok') {
      widget.onUnlocked();
      return;
    }
    setState(() {
      _busy = false;
      _attempt++;
      _lockSecs = 0;
      _error = '';
      if (r.startsWith('wrong:')) {
        _error = pcWrongCodeText(
            'Passcode', int.tryParse(r.substring('wrong:'.length)) ?? 99);
      } else if (r.startsWith('locked:')) {
        _lockSecs = int.tryParse(r.substring('locked:'.length)) ?? 60;
      } else {
        _error = r.startsWith('error:') ? r.substring(6) : r;
      }
    });
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _PcConfirmReset(),
    );
    if (ok != true || !mounted) return;
    await bind.mainGetCommon(key: 'pca-stick-reset');
    setState(() {
      _error = '';
      _lockSecs = 0;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_state == 'setup') {
      child = _PcChoosePasscode(onDone: widget.onUnlocked);
    } else if (_state == 'locked') {
      child = PcCodeCard(
        key: ValueKey(_attempt),
        asDialog: false,
        icon: Icons.usb_rounded,
        title: 'Unlock your PC Always stick',
        subtitle: "Enter this stick's Passcode.",
        minLength: kPcPasscodeMin,
        maxLength: kPcPasscodeMax,
        button: 'Unlock',
        error: _error,
        busy: _busy,
        lockedSecs: _lockSecs > 0 ? _lockSecs : null,
        onSubmit: _unlock,
        footer: Center(
          child: TextButton(
            onPressed: _busy ? null : _reset,
            style: TextButton.styleFrom(foregroundColor: PcColors.muted),
            child: const Text('Forgot your Passcode? Reset this stick',
                style: TextStyle(fontFamily: kPcUiFont, fontSize: 12.5)),
          ),
        ),
      );
    } else {
      child = const SizedBox.shrink();
    }
    // The Passcode screens need more room than the bar window.
    if (_state == 'setup' || _state == 'locked') child = PcRoomy(child: child);
    return Container(
      color: PcColors.bg,
      child: Center(
          child: pcScrollNoBar(context, SingleChildScrollView(child: child))),
    );
  }
}

class _PcConfirmReset extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      title: Text('Reset this stick?',
          style: TextStyle(
              fontFamily: kPcUiFont,
              fontWeight: FontWeight.w800,
              color: PcColors.strong)),
      content: SizedBox(
        width: 320,
        child: Text(
            'This deletes all saved PCs on this stick. You then choose a new '
            "Passcode, and enter each computer's PC PIN once to pair it again.\n\n"
            'There is no other way to recover a forgotten Passcode.',
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: 13,
                height: 1.45,
                color: PcColors.soft)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('Cancel',
              style: TextStyle(fontFamily: kPcUiFont, color: PcColors.strong)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Reset stick',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontWeight: FontWeight.w700,
                  color: kColorWarn)),
        ),
      ],
    );
  }
}

class _PcChoosePasscode extends StatefulWidget {
  const _PcChoosePasscode({required this.onDone});
  final VoidCallback onDone;

  @override
  State<_PcChoosePasscode> createState() => _PcChoosePasscodeState();
}

class _PcChoosePasscodeState extends State<_PcChoosePasscode> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String _error = '';
  bool _saving = false;
  final _shown = <TextEditingController>{};

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_a.text.length < kPcPasscodeMin) {
      setState(() => _error = 'The Passcode must be at least 6 digits.');
      return;
    }
    if (_a.text != _b.text) {
      setState(() => _error = "The two Passcodes don't match.");
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    final r = await bind.mainGetCommon(key: 'pca-stick-setup:${_a.text}');
    if (!mounted) return;
    if (r == 'ok') {
      widget.onDone();
    } else {
      setState(() {
        _saving = false;
        _error = r.startsWith('error:') ? r.substring(6) : r;
      });
    }
  }

  Widget _field(TextEditingController c, String label, {bool last = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontFamily: kPcUiFont, fontSize: 13, color: PcColors.soft)),
        const SizedBox(height: 6),
        TextField(
          controller: c,
          obscureText: !_shown.contains(c),
          autofocus: !last,
          maxLength: kPcPasscodeMax,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          cursorColor: PcColors.accent,
          enableSuggestions: false,
          autocorrect: false,
          onSubmitted: (_) => last ? _save() : null,
          style: TextStyle(
              fontFamily: kPcCodeFont,
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: 24 * .3,
              color: PcColors.strong),
          decoration: pcEyeDecoration(
              shown: _shown.contains(c),
              onToggle: () => setState(() =>
                  _shown.contains(c) ? _shown.remove(c) : _shown.add(c)),
              InputDecoration(
            counterText: '',
            filled: true,
            fillColor: PcColors.input,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: PcColors.edge)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: PcColors.accent)),
          )),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 340,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.usb_rounded, size: 30, color: PcColors.accent),
            const SizedBox(height: 10),
            Text('Choose a Passcode for this stick',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: PcColors.strong)),
            const SizedBox(height: 6),
            Text(
                "Use 6 digits or more. You'll type this Passcode each time you plug the "
                'stick in. If the stick is lost, nobody can use your saved '
                'PCs without it.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 13,
                    height: 1.45,
                    color: PcColors.soft)),
            const SizedBox(height: 20),
            _field(_a, 'Passcode'),
            const SizedBox(height: 12),
            _field(_b, 'Type it again', last: true),
            SizedBox(
              height: 38,
              child: Center(
                child: Text(_error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kColorWarn)),
              ),
            ),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PcColors.accent,
                  foregroundColor: PcColors.ink,
                  disabledBackgroundColor: PcColors.accent.withOpacity(.18),
                  disabledForegroundColor: PcColors.muted,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w800),
                ),
                child: Text(_saving ? 'Saving…' : 'Save Passcode'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
