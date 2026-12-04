// PC Always: "Choose a PIN" screen on the home PC, shown when setup did not set
// one (silent installs, or upgrades from builds without a PIN).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_code_card.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Whether this PC should be asked for a PIN: installed (not the USB copy),
/// accepts incoming connections, and has no permanent password yet.
Future<bool> pcNeedsPin() async {
  // The USB stick copy has no service and needs no PC PIN (a PC Always
  // installed on the same computer must not make it ask for one).
  if (pcIsPortable()) return false;
  if (!bind.mainIsInstalled() || bind.isOutgoingOnly()) return false;
  if (!pcCanAskPin(
      exe: Platform.resolvedExecutable,
      installDir: bind.installInstallPath(),
      installedIsOlder: bind.mainIsInstalledLowerVersion())) {
    return false;
  }
  return (await bind.mainGetCommon(key: 'permanent-password-set')) == 'false';
}

/// Only the installed app can ask for and save the PIN: the service answers
/// no other exe. A copy run from elsewhere (the single-file EXE unpacks to
/// AppData), or a newer one over an older install, opens the home page
/// instead, where "Click to upgrade" installs it. Asking there would always
/// fail and wrongly claim no PIN is set.
bool pcCanAskPin(
    {required String exe,
    required String installDir,
    required bool installedIsOlder}) {
  String norm(String p) =>
      p.replaceAll('/', r'\').replaceAll(RegExp(r'\\+$'), '').toLowerCase();
  final i = exe.replaceAll('/', r'\').lastIndexOf(r'\');
  final exeDir = i < 0 ? '' : exe.substring(0, i);
  if (installDir.isEmpty || norm(exeDir) != norm(installDir)) return false;
  return !installedIsOlder;
}

/// The app opens on a Passcode or PIN screen (stick to unlock or set up, or
/// a PC PIN to choose), so the window must open full size, not as the bar.
Future<bool> pcOpensOnCodeScreen() async {
  if (pcIsPortable()) {
    final (state, _) = await pcStickState();
    return state == 'setup' || state == 'locked';
  }
  return pcNeedsPin();
}

/// Saves the PIN as the permanent password and makes it the only way in.
Future<bool> pcSavePin(String pin) async {
  final ok = await bind.mainSetPermanentPasswordWithResult(password: pin);
  if (!ok) return false;
  await bind.mainSetOption(key: 'verification-method', value: 'use-permanent-password');
  await bind.mainSetOption(key: 'approve-mode', value: 'password');
  return true;
}

class PcPinSetupPage extends StatefulWidget {
  const PcPinSetupPage({Key? key, required this.onDone, required this.onLater})
      : super(key: key);
  final VoidCallback onDone;
  final VoidCallback onLater;

  @override
  State<PcPinSetupPage> createState() => _PcPinSetupPageState();
}

class _PcPinSetupPageState extends State<PcPinSetupPage> {
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  String _error = '';
  bool _saving = false;
  final _shown = <TextEditingController>{};

  @override
  void dispose() {
    _pin.dispose();
    _pin2.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pin = _pin.text, pin2 = _pin2.text;
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _error = 'The PC PIN must be exactly 6 digits.');
      return;
    }
    if (pin != pin2) {
      setState(() => _error = "The two PC PINs don't match.");
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    final ok = await pcSavePin(pin);
    if (!mounted) return;
    if (ok) {
      widget.onDone();
    } else {
      setState(() {
        _saving = false;
        _error =
            "Couldn't save the PC PIN. Check that the PC Always service is running.";
      });
    }
  }

  Widget _field(TextEditingController c, String label, {bool last = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: PcColors.strong)),
        const SizedBox(height: 7),
        TextField(
          controller: c,
          obscureText: !_shown.contains(c),
          autofocus: !last,
          maxLength: 6,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          cursorColor: PcColors.accent,
          onSubmitted: (_) => last ? _save() : null,
          style: TextStyle(
              fontFamily: kPcCodeFont,
              fontSize: 30,
              fontWeight: FontWeight.w600,
              letterSpacing: 30 * .3,
              color: PcColors.strong),
          decoration: pcEyeDecoration(
              shown: _shown.contains(c),
              onToggle: () => setState(() =>
                  _shown.contains(c) ? _shown.remove(c) : _shown.add(c)),
              InputDecoration(
                counterText: '',
                filled: true,
                fillColor: PcColors.input,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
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
    return pcScrollNoBar(
        context,
        Container(
          color: PcColors.bg,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              // The window keeps room for all of it while it shows, under the
              // title bar.
              child: PcMinWhileShown(
                part: 'pin',
                extra: const Size(40, 40 + 2 * kPcCaptionHeight),
                child: SizedBox(
                  width: 360,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.lock_outline_rounded,
                          size: 30, color: PcColors.accent),
                      const SizedBox(height: 10),
                      Text('Choose a PC PIN',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: PcColors.strong)),
                      const SizedBox(height: 6),
                      Text(
                          'Anyone connecting to this PC will need this 6-digit PC PIN. '
                          'You type it once on each PC or USB stick you connect from.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: 13,
                              height: 1.45,
                              color: PcColors.soft)),
                      const SizedBox(height: 20),
                      _field(_pin, 'PC PIN'),
                      const SizedBox(height: 12),
                      _field(_pin2, 'Type it again', last: true),
                      SizedBox(
                        height: 34,
                        child: Center(
                          child: Text(_error,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontFamily: kPcUiFont,
                                  fontSize: 12.5,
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
                            disabledBackgroundColor:
                                PcColors.accent.withOpacity(.5),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            textStyle: const TextStyle(
                                fontFamily: kPcUiFont,
                                fontSize: 15,
                                fontWeight: FontWeight.w800),
                          ),
                          child: Text(_saving ? 'Saving…' : 'Save PC PIN'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _saving ? null : widget.onLater,
                        style: TextButton.styleFrom(
                            foregroundColor: PcColors.muted),
                        child: const Text('Not now',
                            style: TextStyle(
                                fontFamily: kPcUiFont, fontSize: 12.5)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
  }
}
