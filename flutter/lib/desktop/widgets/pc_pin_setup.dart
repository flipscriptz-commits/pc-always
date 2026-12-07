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

/// Build 43: the PIN fields' placeholder (six faded dashes), the explainer's
/// size under the title (was 13) and "Not now"'s size (was 12.5).
const kPcPinPlaceholder = '––––––';
const kPcPinExplainerSize = 15.0;
const kPcPinLaterSize = 14.0;

/// Build 43: hover tooltip on the PIN boxes.
const kPcPinTooltip = 'PIN must be 6 digits';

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
  // Build 39: only a clear "no PIN" from the service counts. A stopped or
  // silent service ("unknown") is not "no PIN" (it used to be, and opened
  // this screen ~3 s after the service stopped).
  return (await pcPinState()) == 'N';
}

/// The service's answer about the PC PIN: "Y" (set), "N" (none) or
/// "unknown" (service stopped or not answering).
Future<String> pcPinState() async {
  try {
    return await bind.mainGetCommon(key: 'pca-pin-state');
  } catch (_) {
    return 'unknown';
  }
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
  const PcPinSetupPage(
      {Key? key,
      required this.onDone,
      required this.onLater,
      this.change = false})
      : super(key: key);
  final VoidCallback onDone;
  final VoidCallback onLater;

  /// Build 39: Change PIN (Settings): asks for the current PC PIN first; the
  /// service refuses a new one without it.
  final bool change;

  @override
  State<PcPinSetupPage> createState() => _PcPinSetupPageState();
}

class _PcPinSetupPageState extends State<PcPinSetupPage> {
  final _old = TextEditingController();
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  String _error = '';
  bool _saving = false;
  final _shown = <TextEditingController>{};

  @override
  void dispose() {
    _old.dispose();
    _pin.dispose();
    _pin2.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pin = _pin.text, pin2 = _pin2.text;
    if (widget.change && !RegExp(r'^\d{6}$').hasMatch(_old.text)) {
      setState(() => _error = 'Enter the current 6-digit PC PIN.');
      return;
    }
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
    if (widget.change) {
      final r = await bind.mainGetCommon(key: 'pca-change-pin:${_old.text}|$pin');
      if (!mounted) return;
      if (r == 'Y') {
        await bind.mainSetOption(
            key: 'verification-method', value: 'use-permanent-password');
        await bind.mainSetOption(key: 'approve-mode', value: 'password');
        widget.onDone();
        return;
      }
      setState(() {
        _saving = false;
        _error = switch (r) {
          'W' => "That's not the current PC PIN.",
          'L' => 'Too many wrong PC PINs. Try again in a few minutes.',
          'S' =>
            "Couldn't change the PC PIN. Check that the PC Always service is running.",
          _ => "Couldn't change the PC PIN.",
        };
      });
      return;
    }
    final ok = await pcSavePin(pin);
    if (!mounted) return;
    if (ok) {
      widget.onDone();
    } else {
      // Build 39: the service refuses a new PIN when one is already set.
      final set = await pcPinState() == 'Y';
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = set
            ? 'This PC already has a PC PIN. To change it, use Change PC PIN in Settings.'
            : "Couldn't save the PC PIN. Check that the PC Always service is running.";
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
        Tooltip(
          message: kPcPinTooltip,
          child: TextField(
          controller: c,
          obscureText: !_shown.contains(c),
          autofocus: c == (widget.change ? _old : _pin),
          maxLength: 6,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          cursorColor: PcColors.accent,
          onSubmitted: (_) => last ? _save() : null,
          style: TextStyle(
              fontFamily: kPcCodeFont,
              fontFamilyFallback: kPcCodeFallback,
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
                // Build 43: six faded dashes show it takes six digits.
                hintText: kPcPinPlaceholder,
                hintStyle: TextStyle(
                    fontFamily: kPcCodeFont,
                    fontFamilyFallback: kPcCodeFallback,
                    fontSize: 30,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 30 * .3,
                    color: PcColors.hint),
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
                      Text(widget.change ? 'Change PC PIN' : 'Choose a PC PIN',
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
                              fontSize: kPcPinExplainerSize,
                              height: 1.45,
                              color: PcColors.soft)),
                      const SizedBox(height: 20),
                      if (widget.change) ...[
                        _field(_old, 'Current PC PIN'),
                        const SizedBox(height: 12),
                      ],
                      _field(_pin, widget.change ? 'New PC PIN' : 'PC PIN'),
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
                          child: Text(_saving
                              ? 'Saving…'
                              : (widget.change ? 'Change PC PIN' : 'Save PC PIN')),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _saving ? null : widget.onLater,
                        // Build 43: easier to read (was 12.5 px, muted).
                        style: TextButton.styleFrom(
                            foregroundColor: PcColors.soft),
                        child: Text(widget.change ? 'Cancel' : 'Not now',
                            style: const TextStyle(
                                fontFamily: kPcUiFont,
                                fontSize: kPcPinLaterSize,
                                fontWeight: FontWeight.w600)),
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
