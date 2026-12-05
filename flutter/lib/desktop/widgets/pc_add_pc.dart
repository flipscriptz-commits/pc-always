// PC Always: the "+ Add a PC" flow across windows. The home window notes the
// PC being added (its code and the "Remember" choice) as a local option, then
// connects. The remote session window reads it: the PC PIN prompt starts with
// "Remember" as chosen, and once the login succeeds it asks for a name for
// the PC ("Name this PC"), pre-filled with the PC's Windows name. That name is
// what the PC's tile shows.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const _kPendingKey = 'pca-add-pending';

/// An add older than this is ignored (the user went another way).
const _kPendingMaxAge = Duration(minutes: 15);

/// "one-click" that never breaks across lines (word joiners around the
/// hyphen).
const kPcOneClick = 'one⁠-⁠click';

/// The button (and dialog) that saves a PC to Favorites; was "Add a PC",
/// then "Create One-Click Favorite".
const kPcCreateConnection = 'Create One-Click Connection';

/// What that button is for: its hover tooltip (beside the tile).
const kPcCreateConnectionHint =
    'If you connect to a specific computer often, you can create a '
    '$kPcOneClick icon for easy access. No PIN or code required.';

/// Notes that [id] is being added, with "Remember" [remember].
Future<void> pcSetAddPending(String id, bool remember) async {
  // Added again on purpose: back in Favorites if it was removed.
  pcRestoreFavorite(id);
  await bind.mainSetLocalOption(
      key: _kPendingKey,
      value: json.encode({
        'id': id,
        'remember': remember,
        't': DateTime.now().millisecondsSinceEpoch,
      }));
}

Map<String, dynamic>? _pending(String id) {
  try {
    final m = json.decode(bind.mainGetLocalOption(key: _kPendingKey));
    if (m is! Map || '${m['id']}' != id.replaceAll(' ', '')) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(
        int.tryParse('${m['t']}') ?? 0);
    if (DateTime.now().difference(t) > _kPendingMaxAge) return null;
    return Map<String, dynamic>.from(m);
  } catch (_) {
    return null;
  }
}

Future<void> _clearPending() =>
    bind.mainSetLocalOption(key: _kPendingKey, value: '');

/// The PC PIN prompt's starting "Remember" state for [id]: as chosen in
/// "Add a PC", otherwise ticked.
bool pcAddRememberDefault(String id) {
  final p = _pending(id);
  return p == null ? true : p['remember'] != false;
}

/// Called in the session window when the login to [id] succeeded. If [id] was
/// being added (and remembered), asks for its name.
void pcAfterLogin(String id, String hostname, OverlayDialogManager dm) {
  final p = _pending(id);
  if (p == null) return;
  _clearPending();
  if (p['remember'] == false) return;
  // After the session's own dialogs have been cleared.
  Future.delayed(const Duration(milliseconds: 400), () {
    dm.show((setState, close, context) => _PcDialogHost(_PcNameDialog(
          hostname: hostname,
          onDone: (name) async {
            close();
            if (name != null && name.trim().isNotEmpty) {
              await bind.mainSetPeerAlias(id: id, alias: name.trim());
            }
            // Refreshes the home window's list and its tiles.
            await bind.mainLoadRecentPeers();
          },
        )));
  });
}

class _PcNameDialog extends StatefulWidget {
  const _PcNameDialog({required this.hostname, required this.onDone});
  final String hostname;

  /// The name, or null for Skip.
  final ValueChanged<String?> onDone;

  @override
  State<_PcNameDialog> createState() => _PcNameDialogState();
}

class _PcNameDialogState extends State<_PcNameDialog> {
  late final _name = TextEditingController(text: widget.hostname);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _name.text.trim().isNotEmpty;
    return AlertDialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      title: Text('Name this PC',
          style: TextStyle(
              fontFamily: kPcUiFont,
              fontWeight: FontWeight.w800,
              color: PcColors.strong)),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'This PC is saved for $kPcOneClick connect. Give it a name '
                'you will recognise on its tile.',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 13,
                    height: 1.4,
                    color: PcColors.soft)),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 30,
              cursorColor: PcColors.accent,
              inputFormatters: [LengthLimitingTextInputFormatter(30)],
              style: TextStyle(fontFamily: kPcUiFont, color: PcColors.strong),
              decoration: InputDecoration(
                hintText: 'e.g. Home PC, Office PC',
                hintStyle: TextStyle(color: PcColors.muted),
                counterText: '',
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: PcColors.accent)),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) widget.onDone(v);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => widget.onDone(null),
          child: Text('Skip',
              style: TextStyle(fontFamily: kPcUiFont, color: PcColors.soft)),
        ),
        TextButton(
          onPressed: canSave ? () => widget.onDone(_name.text) : null,
          child: Text('Save',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontWeight: FontWeight.w700,
                  color: canSave ? PcColors.accent : PcColors.muted)),
        ),
      ],
    );
  }
}

/// The overlay dialog manager only takes a CustomAlertDialog; this one just
/// shows our own widget in its place.
class _PcDialogHost extends CustomAlertDialog {
  _PcDialogHost(this.child) : super(content: child);
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
