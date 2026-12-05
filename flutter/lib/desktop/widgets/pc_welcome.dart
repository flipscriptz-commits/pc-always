// PC Always: a short welcome, shown once: two lines on the PC code and the
// PIN. Got it, Esc or a click outside closes it.
//
// Where "shown once" is kept: the "pca-welcome-shown" local option, in the
// app's own settings. On a USB stick (portable copy) those settings are on
// the stick (PCAlways-app\PCAlways-data\config), so every new stick shows
// it once, whatever PC it runs on. On an installed PC they are in
// %APPDATA%\PCAlways\config, and it shows on that PC's first launch only
// (no saved window yet), so an update does not show it to existing users.
// Debug builds: --show-welcome forces it.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Set at start-up: this PC has no saved home window yet (first launch).
bool pcFirstLaunchNow = false;

/// Debug builds only: started with --show-welcome.
bool pcForceWelcome = false;

const _kShownKey = 'pca-welcome-shown';

/// Shows the welcome if this is the first launch and it was not shown yet.
Future<void> pcMaybeShowWelcome(BuildContext context) async {
  final force = pcForceWelcome;
  pcForceWelcome = false;
  if (!force) {
    if (bind.mainGetLocalOption(key: _kShownKey) == 'Y') return;
    // A stick: once per stick. A PC: on its first launch only.
    if (!pcIsPortable() && !pcFirstLaunchNow) return;
  }
  pcFirstLaunchNow = false;
  await bind.mainSetLocalOption(key: _kShownKey, value: 'Y');
  if (!context.mounted) return;
  await showDialog(
    context: context,
    barrierColor: Colors.black.withOpacity(.6),
    builder: (context) => const _PcWelcome(),
  );
}

class _PcWelcome extends StatelessWidget {
  const _PcWelcome();

  Widget _line(IconData icon, String bold, String text) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 18, color: PcColors.accent),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: '$bold ',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: PcColors.strong)),
            TextSpan(text: text),
          ]),
          style: TextStyle(
              fontFamily: kPcUiFont,
              fontSize: 13.5,
              height: 1.45,
              color: PcColors.text),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 400,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Welcome to PC Always',
                  style: TextStyle(
                      fontFamily: kPcBrandFont,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const SizedBox(height: 14),
              _line(Icons.link_rounded, 'PC code:',
                  'each PC has one. Type the code of the PC you want to reach, then click Connect.'),
              const SizedBox(height: 10),
              _line(Icons.pin_outlined, 'PIN:',
                  'the first time you connect to your PC, enter its PC PIN. Keep it private.'),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  height: 40,
                  child: ElevatedButton(
                    autofocus: true,
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PcColors.accent,
                      foregroundColor: PcColors.ink,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(
                          fontFamily: kPcUiFont, fontWeight: FontWeight.w700),
                    ),
                    child: const Text('Got it'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
