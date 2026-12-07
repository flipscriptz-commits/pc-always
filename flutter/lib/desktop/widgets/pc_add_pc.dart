// PC Always: the "+ Add a PC" flow across windows. The home window notes the
// PC being added (its code and the "Remember" choice) as a local option, then
// connects. The remote session window reads it: the PC PIN prompt starts with
// "Remember" as chosen, and once the PC PIN is accepted it covers the remote
// screen and asks for a name for the PC ("Name this PC"), pre-filled with
// the PC's Windows name (its code if none). That name is what the PC's tile
// shows; the tile appears only after Save or Skip (build 40).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_fav_ask.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/pc_auto_resolution.dart' show pcLog;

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
  // Build 40: a PC not already in Favorites is held back from them until
  // its name step (Save or Skip); with "Remember" unticked it never pairs,
  // so it never gets a tile.
  id = id.replaceAll(' ', '');
  final hold = remember && !pcFavoriteIdsNow().contains(id);
  pcLog('add-pc: pending $id (remember $remember, hold $hold)');
  await bind.mainSetLocalOption(
      key: _kPendingKey,
      value: json.encode({
        'id': id,
        'remember': remember,
        'hold': hold,
        't': DateTime.now().millisecondsSinceEpoch,
      }));
}

Map<String, dynamic>? _pending(String id, {bool log = false}) {
  try {
    final raw = bind.mainGetLocalOption(key: _kPendingKey);
    if (raw.isEmpty) {
      if (log) pcLog('add-pc: name step skipped for $id: nothing pending');
      return null;
    }
    final m = json.decode(raw);
    if (m is! Map || '${m['id']}' != id.replaceAll(' ', '')) {
      if (log) {
        pcLog('add-pc: name step skipped for $id: pending is for '
            '${m is Map ? m['id'] : '?'}');
      }
      return null;
    }
    final t = DateTime.fromMillisecondsSinceEpoch(
        int.tryParse('${m['t']}') ?? 0);
    if (DateTime.now().difference(t) > _kPendingMaxAge) {
      if (log) pcLog('add-pc: name step skipped for $id: pending too old');
      return null;
    }
    return Map<String, dynamic>.from(m);
  } catch (e) {
    if (log) pcLog('add-pc: name step skipped for $id: $e');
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

/// Build 40: the PCs (by code) whose name step shows in this session window,
/// with the name to pre-fill. [PcNameCover] shows it.
final pcNameAsk = ValueNotifier<Map<String, String>>({});

/// Build 40: the PCs (by code) being added with "Remember" in this session
/// window: their session is covered by the dark panel from the moment the
/// window opens, so the remote desktop can never show before Save or Skip.
final pcAddCover = ValueNotifier<Set<String>>({});

void _pcUncover(String id) {
  if (pcAddCover.value.contains(id)) {
    pcAddCover.value = {...pcAddCover.value}..remove(id);
  }
}

/// The PC PIN prompt's "Remember" as finally chosen for [id] (it can be
/// changed there): an add with it unticked gets no panel and no name step.
Future<void> pcNoteRemember(String id, bool remember) async {
  final p = _pending(id);
  if (p == null || p['remember'] == remember) return;
  pcLog('add-pc: Remember for $id changed to $remember in the PC PIN prompt');
  p['remember'] = remember;
  if (!remember) {
    p['hold'] = false;
    _pcUncover(id);
  }
  await bind.mainSetLocalOption(key: _kPendingKey, value: json.encode(p));
}

/// Build 40: the PC being added, while its tile is held back from Favorites
/// (until Save or Skip). Null when none. Only a PC that was not already a
/// favorite is held.
String? pcHeldId() {
  try {
    final raw = bind.mainGetLocalOption(key: _kPendingKey);
    if (raw.isEmpty) return null;
    final m = json.decode(raw);
    if (m is! Map || m['hold'] != true) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(
        int.tryParse('${m['t']}') ?? 0);
    if (DateTime.now().difference(t) > _kPendingMaxAge) return null;
    return '${m['id']}';
  } catch (_) {
    return null;
  }
}

/// Called in the session window when the login to [id] succeeded (the PC PIN
/// was accepted). If [id] is being added with "Remember", the session window
/// covers the remote screen and asks for its name (build 40); with
/// "Remember" unticked there is no tile, so no name step.
void pcAfterLogin(String id, String hostname, OverlayDialogManager dm) {
  final p = _pending(id, log: true);
  if (p == null) {
    // Build 45: not an add: maybe "Save as One-Click Favorite?".
    pcFavAskAfterLogin(id);
    return;
  }
  if (p['remember'] == false) {
    pcLog('add-pc: login to $id ok, Remember unticked: no name step');
    _pcUncover(id);
    _clearPending();
    return;
  }
  if (pcNameAsk.value.containsKey(id)) return;
  final name = hostname.trim().isNotEmpty ? hostname.trim() : formatID(id);
  pcLog('add-pc: login to $id ok: name step shown in the session window');
  pcNameAsk.value = {...pcNameAsk.value, id: name};
}

/// Save ([name]) or Skip (null): the alias is set, the tile is let into
/// Favorites, and the home window's list is refreshed.
Future<void> _pcNameDone(String id, String? name,
    {SessionID? sessionId}) async {
  pcLog('add-pc: name step for $id: ${name == null ? 'skipped' : 'saved'}');
  pcNameAsk.value = {...pcNameAsk.value}..remove(id);
  _pcUncover(id);
  if (name != null && name.trim().isNotEmpty) {
    await pcSavePcName(id, name.trim(), sessionId: sessionId);
  }
  await _clearPending();
  // Back in Favorites if it was removed earlier.
  pcRestoreFavorite(id);
  await bind.mainLoadRecentPeers();
}

/// The session to [id] really ends (its tab or window closes): Skip if the
/// name step was open; otherwise an add still waiting for the PC PIN is
/// dropped and nothing is saved.
void pcAddSessionEnd(String id) {
  _pcUncover(id);
  if (pcNameAsk.value.containsKey(id)) {
    pcLog('add-pc: session to $id closed with the name step open');
    _pcNameDone(id, null);
  } else if (_pending(id) != null) {
    pcLog('add-pc: session to $id closed before the PC PIN was accepted');
    _clearPending();
  }
}

/// Build 40: over the session window's body. For a PC being added with
/// "Remember": a plain dark panel hides the remote screen and takes every
/// click (nothing reaches the remote PC) from the moment the window opens.
/// It is plain during the PC PIN step (the PIN prompt shows over it; a wrong
/// PIN keeps it), and "Name this PC" appears on it once the PIN is accepted.
/// Save or Skip lifts it; Esc counts as Skip. Closing the session window
/// (cancel, timeout, close): Skip if the name step was open; otherwise the
/// add is dropped and nothing is saved.
class PcNameCover extends StatefulWidget {
  const PcNameCover(
      {Key? key, required this.peerId, this.sessionId, this.onClosed})
      : super(key: key);
  final String peerId;

  /// The session to [peerId]: Save also gives it the name (build 47).
  final SessionID? sessionId;

  /// After Save or Skip (e.g. to give the keyboard back to the session).
  final VoidCallback? onClosed;

  @override
  State<PcNameCover> createState() => _PcNameCoverState();
}

class _PcNameCoverState extends State<PcNameCover> {
  @override
  void initState() {
    super.initState();
    final p = _pending(widget.peerId);
    if (p != null && p['remember'] != false) {
      pcLog('add-pc: session window for ${widget.peerId} covered');
      pcAddCover.value = {...pcAddCover.value, widget.peerId};
    }
  }

  @override
  void dispose() {
    // Build 46: the session's content is rebuilt when the first picture
    // arrives; that removes this widget without the session ending. Never an
    // answer: the cover and the name step stay and show again at once. The
    // session really ending is [pcAddSessionEnd].
    if (pcNameAsk.value.containsKey(widget.peerId)) {
      pcLog('add-pc: name step removed without answer for ${widget.peerId}');
    }
    super.dispose();
  }

  Future<void> _done(String? n) async {
    await _pcNameDone(widget.peerId, n, sessionId: widget.sessionId);
    widget.onClosed?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([pcNameAsk, pcAddCover]),
      builder: (context, _) {
        final name = pcNameAsk.value[widget.peerId];
        final covered = pcAddCover.value.contains(widget.peerId);
        // Positioned either way, so the Stack's own size never changes.
        if (name == null && !covered) {
          return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
        }
        return Positioned.fill(
          child: CallbackShortcuts(
            bindings: {
              if (name != null)
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    _done(null),
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Container(
                color: PcColors.bg,
                alignment: Alignment.center,
                // Plain during the PC PIN step.
                child: name == null
                    ? null
                    : _PcNameDialog(hostname: name, onDone: _done),
              ),
            ),
          ),
        );
      },
    );
  }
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
                'you will recognize on its tile.',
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

/// Tests and previews: the "Name this PC" dialog on its own.
@visibleForTesting
Widget pcNameDialogForTest(String hostname) =>
    _PcNameDialog(hostname: hostname, onDone: (_) {});
