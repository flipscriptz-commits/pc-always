// PC Always, Phase 3: setting up a home PC from a USB stick, the recovery
// code, recovering access, and the home PC's stick-only switch.
//
// - "Set up this PC as your home PC" (a stick with no home PC yet): installs
//   PC Always here, sets the PC PIN, pairs this stick and shows the recovery
//   code once (src/pca_stick.rs, src/pc_always.rs).
// - "Recover access" (any stick): the recovery code plus the PC PIN pair this
//   stick and remove every other paired device. The home PC then makes a new
//   code, shown once here (src/server/recovery.rs).
// - "Stick-only mode" (home PC): on by default; turning it off or on needs the
//   PC PIN.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_code_card.dart';
import 'package:flutter_hbb/desktop/widgets/pc_room.dart';
import 'package:flutter_hbb/models/platform_model.dart';

// ---------------------------------------------------------------------------
// Shared pieces.

TextStyle _title() => TextStyle(
    fontFamily: kPcUiFont,
    fontSize: 20,
    fontWeight: FontWeight.w800,
    color: PcColors.strong);

TextStyle _body([Color? c]) => TextStyle(
    fontFamily: kPcUiFont, fontSize: 13, height: 1.45, color: c ?? PcColors.soft);

Widget _mainButton(String label, VoidCallback? onPressed) => SizedBox(
      height: 44,
      child: ElevatedButton(
        onPressed: onPressed,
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
        child: Text(label),
      ),
    );

Widget _textButton(String label, VoidCallback onPressed) => TextButton(
      onPressed: onPressed,
      child: Text(label,
          style: TextStyle(fontFamily: kPcUiFont, color: PcColors.strong)),
    );

/// A card in the PC Always style: icon, title, then [children].
Widget _card(IconData icon, String title, List<Widget> children,
    {double width = 380}) {
  return Dialog(
    backgroundColor: PcColors.bg,
    shape: RoundedRectangleBorder(
        side: BorderSide(color: PcColors.edge),
        borderRadius: BorderRadius.circular(16)),
    child: SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(icon, size: 30, color: PcColors.accent),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: _title()),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// The recovery code, shown once, with Copy and "I've written it down".
class PcRecoveryCodeView extends StatefulWidget {
  const PcRecoveryCodeView(
      {Key? key, required this.code, required this.recovered, required this.onDone})
      : super(key: key);
  final String code;

  /// After a recovery (rather than first setup).
  final bool recovered;
  final VoidCallback onDone;

  @override
  State<PcRecoveryCodeView> createState() => _PcRecoveryCodeViewState();
}

class _PcRecoveryCodeViewState extends State<PcRecoveryCodeView> {
  bool _copied = false;
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    return _card(Icons.key_rounded,
        widget.recovered ? "You're back in" : 'Your recovery code', [
      if (widget.recovered)
        Text(
            'Every other USB stick has been removed from this home PC. '
            'Your old recovery code no longer works. Here is the new one.',
            textAlign: TextAlign.center,
            style: _body()),
      if (widget.recovered) const SizedBox(height: 8),
      Text(
          'Write it down and keep it somewhere safe, away from this stick. '
          "It is shown only once. If you lose every stick, it and the PC PIN "
          'get you back in.',
          textAlign: TextAlign.center,
          style: _body()),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
            color: PcColors.input, borderRadius: BorderRadius.circular(12)),
        child: SelectableText(widget.code,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: .5,
                color: PcColors.strong)),
      ),
      const SizedBox(height: 6),
      Align(
        child: _textButton(_copied ? 'Copied' : 'Copy', () {
          Clipboard.setData(ClipboardData(text: widget.code));
          setState(() => _copied = true);
        }),
      ),
      Row(children: [
        Checkbox(
          value: _confirmed,
          activeColor: PcColors.accent,
          onChanged: (v) => setState(() => _confirmed = v ?? false),
        ),
        Expanded(
            child: Text("I've written it down", style: _body(PcColors.text))),
      ]),
      const SizedBox(height: 8),
      _mainButton('Done', _confirmed ? widget.onDone : null),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Session messages (from src/client.rs and src/client/io_loop.rs).

class _Host extends CustomAlertDialog {
  _Host(this.child) : super(content: child);
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// After a recovery: the home PC's new recovery code, shown once.
void pcRecoveryCodePrompt(
    SessionID sessionId, OverlayDialogManager dm, String text) {
  var code = '';
  var recovered = true;
  try {
    final m = json.decode(text);
    code = '${m['code'] ?? ''}';
    recovered = m['recovered'] == true;
  } catch (_) {}
  if (code.isEmpty) return;
  dm.show((setState, close, context) => _Host(PcRecoveryCodeView(
      code: code, recovered: recovered, onDone: close)));
}

/// A recovery was refused: wrong code or PIN (tries left), or no code set.
void pcRecoveryFailedPrompt(
    SessionID sessionId, OverlayDialogManager dm, String text) {
  var msg = 'The recovery code or the PC PIN is wrong.';
  try {
    final m = json.decode(text);
    if (m['none'] == true) {
      msg = 'This home PC has no recovery code. Set it up again from a USB '
          'stick, or use a stick that is still paired.';
    } else {
      final left = int.tryParse('${m['left']}') ?? 0;
      if (left == 1) msg += ' 1 try left before a lock.';
      if (left > 1 && left < 5) msg += ' $left tries left before a lock.';
    }
  } catch (_) {}
  dm.dismissAll();
  dm.show((setState, close, context) => _Host(_card(
          Icons.lock_outline_rounded, "Couldn't recover access", [
        Text(msg, textAlign: TextAlign.center, style: _body()),
        const SizedBox(height: 16),
        _mainButton('OK', () {
          close();
          closeConnection();
        }),
      ])));
}

/// The home PC only lets paired USB sticks in.
void pcStickOnlyPrompt(SessionID sessionId, OverlayDialogManager dm) {
  dm.dismissAll();
  dm.show((setState, close, context) => _Host(_card(
          Icons.usb_rounded, 'Only paired USB sticks', [
        Text(
            'This home PC only accepts its paired PC Always USB sticks. '
            'If you lost your stick, use "Recover access" on a new stick '
            'with your recovery code and PC PIN.',
            textAlign: TextAlign.center,
            style: _body()),
        const SizedBox(height: 16),
        _mainButton('OK', () {
          close();
          closeConnection();
        }),
      ])));
}

// ---------------------------------------------------------------------------
// Stick: "Set up this PC as your home PC".

void showPcHomeSetup(BuildContext context) {
  showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PcRoomy(child: _PcHomeSetup()));
}

/// After the stick is unlocked: if the home PC's "Finish setup" started this
/// copy, finish it now (pair, show the recovery code once).
Future<void> pcMaybeFinishSetup(BuildContext context) async {
  try {
    if (await bind.mainGetCommon(key: 'pca-finish-pending') != 'true') return;
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PcRoomy(child: _PcHomeSetup(finish: true)));
}

class _PcHomeSetup extends StatefulWidget {
  const _PcHomeSetup({this.finish = false});

  /// "Finish setup" from the home PC: no PIN here, it was typed there.
  final bool finish;

  @override
  State<_PcHomeSetup> createState() => _PcHomeSetupState();
}

class _PcHomeSetupState extends State<_PcHomeSetup> {
  String _step = 'pin'; // pin, confirm, working, done, failed
  String _pin = '';
  String _error = '';
  String _status = '';
  String _code = '';
  Timer? _poll;

  /// PC Always is already installed here (e.g. from the MSI): the PC PIN is
  /// this PC's existing one (if it has one), typed once.
  bool _installed = false;

  @override
  void initState() {
    super.initState();
    if (widget.finish) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startFinish());
    } else {
      bind.mainGetCommon(key: 'pca-home-installed').then((v) {
        if (mounted) setState(() => _installed = v == 'true');
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  static String _failText(String e) {
    if (e.startsWith('wrong-pin:')) {
      return '${pcWrongCodeText('PC PIN', int.tryParse(e.substring(10)) ?? 99)}. '
          'Use the PC PIN this PC already has.';
    }
    if (e.startsWith('locked:')) {
      return 'Too many wrong PC PINs. Try again in '
          '${pcLockTime(int.tryParse(e.substring(7)) ?? 60)}.';
    }
    switch (e) {
      case 'finish-expired':
        return 'Finish setup timed out. On the home PC, choose Finish setup '
            'again.';
      case 'cancelled':
        return 'Windows did not get permission to install. Try again and '
            'choose Yes.';
      case 'already-set-up':
        return 'This PC is already set up as a home PC. Use a paired stick, '
            'or "Recover access".';
      case 'install-timeout':
        return 'Installing took too long. Try again.';
      case 'no-service':
        return 'PC Always was installed but is not running yet. Restart this '
            'PC, then try again.';
      default:
        return "Setup didn't finish ($e). Try again.";
    }
  }

  Future<void> _start() async {
    setState(() {
      _step = 'working';
      _status = 'Installing PC Always on this PC…';
    });
    final r = await bind.mainGetCommon(key: 'pca-home-setup:$_pin');
    _afterStart(r);
  }

  Future<void> _startFinish() async {
    setState(() {
      _step = 'working';
      _status = 'Pairing this USB stick…';
    });
    _afterStart(await bind.mainGetCommon(key: 'pca-finish-start'));
  }

  void _afterStart(String r) {
    if (!mounted) return;
    if (r != 'ok') {
      setState(() {
        _step = 'failed';
        _error = r == 'has-home-pc'
            ? 'This stick already has a home PC.'
            : _failText(r);
      });
      return;
    }
    _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
      final m = json.decode(await bind.mainGetCommon(key: 'pca-home-setup-state'));
      if (!mounted) return;
      switch (m['state']) {
        case 'installing':
          setState(() => _status = 'Installing PC Always on this PC…');
          break;
        case 'pairing':
          setState(() => _status = 'Pairing this USB stick…');
          break;
        case 'done':
          _poll?.cancel();
          setState(() {
            _code = '${m['code'] ?? ''}';
            _step = 'done';
          });
          break;
        case 'failed':
          _poll?.cancel();
          setState(() {
            _step = 'failed';
            _error = _failText('${m['error']}');
          });
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    switch (_step) {
      case 'pin':
        return PcCodeCard(
          key: const ValueKey('pin'),
          icon: Icons.home_outlined,
          title: 'Set up this PC as your home PC',
          subtitle: _installed
              ? "PC Always is already installed here. Enter this PC's PC PIN "
                  '(or choose one if it has none yet). Windows will ask for '
                  'permission.'
              : 'Choose a 6-digit PC PIN. This stick connects to this PC '
                  'from anywhere. Windows will ask for permission to install.',
          button: _installed ? 'Set up' : 'Next',
          onSubmit: (pin) {
            if (_installed) {
              _pin = pin;
              _start();
              return;
            }
            setState(() {
              _pin = pin;
              _error = '';
              _step = 'confirm';
            });
          },
          onCancel: () => Navigator.of(context).pop(),
        );
      case 'confirm':
        return PcCodeCard(
          key: const ValueKey('confirm'),
          icon: Icons.home_outlined,
          title: 'Enter the PC PIN again',
          subtitle: 'The same 6 digits.',
          button: 'Set up',
          error: _error,
          onSubmit: (pin) {
            if (pin != _pin) {
              setState(() {
                _step = 'pin';
                _pin = '';
              });
              return;
            }
            _start();
          },
          onCancel: () => Navigator.of(context).pop(),
        );
      case 'working':
        return _card(Icons.home_outlined, 'Setting up your home PC', [
          const SizedBox(height: 8),
          Center(
              child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                      strokeWidth: 3, color: PcColors.accent))),
          const SizedBox(height: 14),
          Text(_status, textAlign: TextAlign.center, style: _body()),
        ]);
      case 'done':
        if (_code.isEmpty) {
          return _card(Icons.check_circle_outline, 'Home PC ready', [
            Text('This stick is paired with this PC.',
                textAlign: TextAlign.center, style: _body()),
            const SizedBox(height: 16),
            _mainButton('Done', () => Navigator.of(context).pop()),
          ]);
        }
        return PcRecoveryCodeView(
            code: _code,
            recovered: false,
            onDone: () => Navigator.of(context).pop());
      default:
        return _card(Icons.error_outline, "Setup didn't finish", [
          Text(_error, textAlign: TextAlign.center, style: _body()),
          const SizedBox(height: 16),
          _mainButton('Close', () => Navigator.of(context).pop()),
        ]);
    }
  }
}

// ---------------------------------------------------------------------------
// Stick: "Recover access".

void showPcRecover(BuildContext context) {
  showDialog(
      context: context, builder: (_) => const PcRoomy(child: _PcRecover()));
}

class _PcRecover extends StatefulWidget {
  const _PcRecover();

  @override
  State<_PcRecover> createState() => _PcRecoverState();
}

class _PcRecoverState extends State<_PcRecover> {
  final _code = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final r = await bind.mainGetCommon(key: 'pca-recover:|${_code.text.trim()}');
    if (!r.startsWith('ok:')) {
      setState(() => _error = 'That does not look like a recovery code. It '
          'starts with your home PC\'s code, then 5 groups of 4 letters.');
      return;
    }
    final id = r.substring(3);
    if (!mounted) return;
    Navigator.of(context).pop();
    connect(context, id);
  }

  @override
  Widget build(BuildContext context) {
    return _card(Icons.key_rounded, 'Recover access', [
      Text(
          'Lost your USB stick? Enter the recovery code from when you set up '
          'your home PC. Next you enter the PC PIN. This stick is then '
          'paired, and every other stick stops working.',
          textAlign: TextAlign.center,
          style: _body()),
      const SizedBox(height: 14),
      TextField(
        controller: _code,
        autofocus: true,
        cursorColor: PcColors.accent,
        textAlign: TextAlign.center,
        style: TextStyle(
            fontFamily: 'JetBrains Mono', fontSize: 14, color: PcColors.strong),
        decoration: InputDecoration(
          hintText: '123456789-XXXX-XXXX-XXXX-XXXX-XXXX',
          hintStyle: TextStyle(color: PcColors.muted),
          filled: true,
          fillColor: PcColors.input,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
        ),
        onSubmitted: (_) => _go(),
      ),
      if (_error.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(_error, textAlign: TextAlign.center, style: _body(kColorWarn)),
      ],
      const SizedBox(height: 16),
      _mainButton('Next', _go),
      const SizedBox(height: 4),
      Align(child: _textButton('Cancel', () => Navigator.of(context).pop())),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Home PC: "Stick-only mode".

void showPcStickOnly(BuildContext context) {
  showDialog(
      context: context, builder: (_) => const PcRoomy(child: _PcStickOnly()));
}

class _PcStickOnly extends StatefulWidget {
  const _PcStickOnly();

  @override
  State<_PcStickOnly> createState() => _PcStickOnlyState();
}

class _PcStickOnlyState extends State<_PcStickOnly> {
  /// "on", "off", "needs-setup" (no recovery code yet), or null while loading.
  String? _state;
  String _error = '';
  bool _waitingForStick = false;

  @override
  void initState() {
    super.initState();
    bind.mainGetCommon(key: 'pca-stick-only').then((v) {
      if (mounted) setState(() => _state = v);
    });
  }

  String _pinError(String r) {
    if (r.startsWith('PCA_PIN_WRONG:')) {
      return pcWrongCodeText(
          'PC PIN', int.tryParse(r.substring('PCA_PIN_WRONG:'.length)) ?? 99);
    }
    if (r.startsWith('PCA_PIN_LOCKED:')) return 'Too many tries. Try again later.';
    if (r == 'no-stick') {
      return 'Plug in your PC Always USB stick, then try again.';
    }
    if (r == 'already-set-up') return 'Setup is already finished.';
    return "Couldn't do it. Check that PC Always is running.";
  }

  Future<void> _toggle(String pin) async {
    final want = _state != 'on';
    final r = await bind.mainGetCommon(
        key: 'pca-stick-only-set:${want ? 'on' : 'off'}|$pin');
    if (!mounted) return;
    if (r == 'ok') {
      pcSetStickOnlyState(want ? 'on' : 'off');
      Navigator.of(context).pop();
      pcShowNotice(want ? 'Stick-only mode is on' : 'Stick-only mode is off');
      return;
    }
    setState(() => _error = _pinError(r));
  }

  Future<void> _finish(String pin) async {
    final r = await bind.mainGetCommon(key: 'pca-finish-setup:$pin');
    if (!mounted) return;
    if (r == 'ok') {
      setState(() => _waitingForStick = true);
      return;
    }
    setState(() => _error = _pinError(r));
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) {
      return _card(Icons.usb_rounded, 'Stick-only mode', [
        Center(
            child: CircularProgressIndicator(
                strokeWidth: 3, color: PcColors.accent)),
      ]);
    }
    if (_waitingForStick) {
      return _card(Icons.usb_rounded, 'Finish on your USB stick', [
        Text(
            'PC Always is opening from your USB stick. Unlock it there: it pairs '
            'the stick, shows your recovery code once, and turns on Stick-only '
            'mode.\n\nIf PC Always was already open from the stick, close it and '
            'choose Finish setup again.',
            textAlign: TextAlign.center,
            style: _body()),
        const SizedBox(height: 16),
        _mainButton('OK', () => Navigator.of(context).pop()),
      ]);
    }
    if (state == 'needs-setup') {
      return PcCodeCard(
        icon: Icons.usb_rounded,
        title: 'Finish setup',
        subtitle: 'Finish setup to turn on Stick-only mode. Plug in your PC '
            'Always USB stick and enter this PC\'s PC PIN. The stick is paired, '
            'you get a recovery code, and only paired sticks can connect.',
        button: 'Finish setup',
        error: _error,
        onSubmit: _finish,
        onCancel: () => Navigator.of(context).pop(),
      );
    }
    final on = state == 'on';
    return PcCodeCard(
      icon: Icons.usb_rounded,
      title: on ? 'Stick-only mode is on' : 'Stick-only mode is off',
      subtitle: on
          ? 'Only paired PC Always USB sticks can connect. Enter the PC PIN '
              'to turn it off and also allow the PC PIN and paired computers.'
          : 'The PC PIN and paired computers can also connect. Enter the PC '
              'PIN to turn it on.',
      button: on ? 'Turn off' : 'Turn on',
      error: _error,
      onSubmit: _toggle,
      onCancel: () => Navigator.of(context).pop(),
    );
  }
}
