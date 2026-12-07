// PC Always (build 45): "Save as One-Click Favorite?". After a session to a
// PC logs in, if that PC was not a Favorite when the session window opened
// and it is now paired (the PC PIN was accepted with "Remember"), a small
// card in the session window's bottom-right corner asks to save it, with a
// name field pre-filled with its code. The remote screen stays visible and
// usable. This is where the PC gets its name.
//
// - Save: the name becomes the PC's tile name and the tile appears.
// - Not now: no tile; asked again on the next connection.
// - Don't ask again for this PC: no tile; never asked again for this PC.
//
// Until Save, the PC is kept out of Favorites ("removed", as by Remove from
// favorites). Only a click on one of the three buttons records an answer
// (build 46): the card being rebuilt (the session's content is rebuilt when
// the first picture arrives) shows the same question again at once, and a
// session closed with the card open records nothing (the PC is simply not a
// Favorite, so the next connection asks again). A PC being added with
// "+ Add a PC" has its own name step and is never asked here.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show SessionID;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/pc_auto_resolution.dart' show pcLog;

/// The card's title.
const kPcFavAskTitle = 'Save as One-Click Favorite?';

/// Local option: the PCs (codes, JSON list) never to ask about again.
const _kNoAskKey = 'pca-fav-no-ask';

/// Whether to ask after a login to a PC: not while it is being added with
/// "+ Add a PC", only when it is paired (so it can have a tile), was not a
/// Favorite when the session opened, and is not on the "Don't ask again"
/// list.
bool pcShouldAskFavorite({
  required String id,
  required bool adding,
  required bool paired,
  required bool wasFavorite,
  required Set<String> noAsk,
}) =>
    !adding && paired && !wasFavorite && !noAsk.contains(id);

String _plain(String id) => id.replaceAll(' ', '');

/// The "Don't ask again" list.
Set<String> pcFavNoAsk() {
  try {
    final j = json.decode(bind.mainGetLocalOption(key: _kNoAskKey));
    if (j is List) return {for (final x in j) '$x'};
  } catch (_) {}
  return {};
}

Future<void> _addNoAsk(String id) async {
  final s = pcFavNoAsk()..add(id);
  await bind.mainSetLocalOption(
      key: _kNoAskKey, value: json.encode(s.toList()..sort()));
}

/// The PCs (by code) whose card shows in this session window, with the name
/// to pre-fill.
final pcFavAsk = ValueNotifier<Map<String, String>>({});

/// Where the Favorites, pairings and "keep out of Favorites" come from;
/// replaced in tests (they need the Rust side).
@visibleForTesting
List<String> Function() pcFavFavoriteIds = pcFavoriteIdsNow;
@visibleForTesting
List<String> Function() pcFavPairedIds = pcPairedIds;
@visibleForTesting
Set<String> Function() pcFavNoAskIds = pcFavNoAsk;
@visibleForTesting
void Function(String id) pcFavHoldOut = (id) {
  pcRemoveFavorite(id);
  bind.mainLoadRecentPeers();
};

/// Whether each PC was a Favorite when its session started.
final _wasFavorite = <String, bool>{};

/// Asked once per session (a reconnect within it does not ask again).
final _asked = <String>{};

/// A session to [id] starts (its page opens). Decided fresh every session:
/// a session window is hidden and reused for later sessions, so nothing is
/// kept from an earlier one.
void pcFavAskSessionStart(String id) {
  id = _plain(id);
  _asked.remove(id);
  if (pcFavAsk.value.containsKey(id)) {
    pcFavAsk.value = {...pcFavAsk.value}..remove(id);
  }
  try {
    _wasFavorite[id] = pcFavFavoriteIds().contains(id);
  } catch (_) {
    // Unknown: never ask rather than ask about a Favorite.
    _wasFavorite[id] = true;
  }
}

/// The session to [id] really ends (its tab or window closes). An open
/// question is dropped unanswered: nothing is recorded.
void pcFavAskSessionEnd(String id) {
  id = _plain(id);
  if (pcFavAsk.value.containsKey(id)) {
    pcLog('fav-ask: session closed without answer for $id');
    pcFavAsk.value = {...pcFavAsk.value}..remove(id);
  }
  _asked.remove(id);
  _wasFavorite.remove(id);
}

/// The card for [id] left the screen without an answer (rebuilt, e.g. when
/// the first picture arrives): logged, nothing recorded, the question stays
/// so the card shows again.
void pcFavAskCardRemoved(String id) {
  id = _plain(id);
  if (pcFavAsk.value.containsKey(id)) {
    pcLog('fav-ask: card removed without answer for $id');
  }
}

/// The login to [id] succeeded (not an "+ Add a PC" add): shows the card if
/// [pcShouldAskFavorite] says so.
void pcFavAskAfterLogin(String id) {
  id = _plain(id);
  if (_asked.contains(id)) return;
  final paired = pcFavPairedIds().contains(id);
  final was = _wasFavorite[id] ?? true;
  final noAsk = pcFavNoAskIds();
  if (!pcShouldAskFavorite(
      id: id, adding: false, paired: paired, wasFavorite: was, noAsk: noAsk)) {
    pcLog('fav-ask: not asked for $id (paired $paired, was favorite $was, '
        "don't ask ${noAsk.contains(id)})");
    return;
  }
  _asked.add(id);
  // Kept out of Favorites until Save.
  pcFavHoldOut(id);
  pcLog('fav-ask: asked for $id');
  pcFavAsk.value = {...pcFavAsk.value, id: formatID(id)};
}

enum PcFavAnswer { save, notNow, never }

/// Build 47: saves [name] as [id]'s name, in its settings file and, while a
/// session to it is open ([sessionId]), in that session's own copy of the
/// settings too, so the session never writes an older copy back over it.
Future<void> pcSavePcName(String id, String name,
    {SessionID? sessionId}) async {
  // Build 54: naming here is not a rename; the tile keeps its Rename button.
  pcMarkNameChecked(id);
  await bind.mainSetPeerAlias(id: id, alias: name);
  if (sessionId != null) {
    try {
      await bind.sessionPeerOption(
          sessionId: sessionId, name: 'alias', value: name);
    } catch (e) {
      pcLog('could not give the session the name of $id: $e');
    }
  }
}

Future<void> _answer(String id, PcFavAnswer a, String name,
    {SessionID? sessionId}) async {
  pcFavAsk.value = {...pcFavAsk.value}..remove(id);
  pcLog('fav-ask: $id: ${a.name}');
  switch (a) {
    case PcFavAnswer.save:
      final n = name.trim();
      if (n.isNotEmpty) await pcSavePcName(id, n, sessionId: sessionId);
      pcRestoreFavorite(id);
      break;
    case PcFavAnswer.notNow:
      break;
    case PcFavAnswer.never:
      await _addNoAsk(id);
      break;
  }
  await bind.mainLoadRecentPeers();
}

/// The card over the session window (inside its Stack). Nothing while there
/// is no question for [peerId].
class PcFavAskCard extends StatefulWidget {
  const PcFavAskCard(
      {Key? key, required this.peerId, this.sessionId, this.onClosed})
      : super(key: key);
  final String peerId;

  /// The session to [peerId]: Save also gives it the name.
  final SessionID? sessionId;

  /// After an answer (e.g. to give the keyboard back to the session).
  final VoidCallback? onClosed;

  @override
  State<PcFavAskCard> createState() => _PcFavAskCardState();
}

class _PcFavAskCardState extends State<PcFavAskCard> {
  String get _id => _plain(widget.peerId);

  @override
  void dispose() {
    // Never an answer: only a button click records one.
    pcFavAskCardRemoved(_id);
    super.dispose();
  }

  Future<void> _done(PcFavAnswer a, String name) async {
    await _answer(_id, a, name, sessionId: widget.sessionId);
    widget.onClosed?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: pcFavAsk,
      builder: (context, ask, _) {
        final name = ask[_id];
        // Positioned either way, so the Stack's own size never changes.
        if (name == null) {
          return const Positioned(right: 0, bottom: 0, child: SizedBox.shrink());
        }
        return Positioned(
          right: 24,
          bottom: 24,
          child: PcFavAskBox(
            key: ValueKey(_id),
            initialName: name,
            onAnswer: _done,
          ),
        );
      },
    );
  }
}

/// The card itself.
class PcFavAskBox extends StatefulWidget {
  const PcFavAskBox(
      {Key? key, required this.initialName, required this.onAnswer})
      : super(key: key);
  final String initialName;
  final void Function(PcFavAnswer answer, String name) onAnswer;

  @override
  State<PcFavAskBox> createState() => _PcFavAskBoxState();
}

class _PcFavAskBoxState extends State<PcFavAskBox> {
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Widget _text(String s, VoidCallback onTap, Color color,
          {FontWeight weight = FontWeight.w500}) =>
      TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          minimumSize: const Size(0, 36),
        ),
        child: Text(s,
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: 13,
                fontWeight: weight,
                color: color)),
      );

  @override
  Widget build(BuildContext context) {
    final canSave = _name.text.trim().isNotEmpty;
    final font = pcFontFor(_name.text);
    // Never takes clicks through to the remote PC.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 400,
          padding: const EdgeInsets.fromLTRB(20, 16, 14, 10),
          decoration: BoxDecoration(
            color: PcColors.bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PcColors.edge),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 24,
                  offset: Offset(0, 8)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.star_rounded, size: 20, color: PcColors.accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(kPcFavAskTitle,
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: PcColors.strong)),
                ),
              ]),
              const SizedBox(height: 6),
              Text('Give this PC a name for its tile on the home screen.',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 12.5,
                      height: 1.4,
                      color: PcColors.soft)),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: TextField(
                  controller: _name,
                  maxLength: 30,
                  cursorColor: PcColors.accent,
                  inputFormatters: [LengthLimitingTextInputFormatter(30)],
                  style: TextStyle(
                      fontFamily: font,
                      fontFamilyFallback: kPcCodeFallback,
                      fontSize: 15,
                      color: PcColors.strong),
                  decoration: InputDecoration(
                    hintText: 'e.g. Home PC, Office PC',
                    hintStyle: TextStyle(color: PcColors.muted),
                    counterText: '',
                    enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: PcColors.border)),
                    focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: PcColors.accent)),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) {
                      widget.onAnswer(PcFavAnswer.save, v);
                    }
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                // Its text lines up with the text above.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                      offset: const Offset(-10, 0),
                      child: _text("Don't ask again for this PC",
                          () => widget.onAnswer(PcFavAnswer.never, ''),
                          PcColors.muted),
                    ),
                  ),
                ),
                _text('Not now', () => widget.onAnswer(PcFavAnswer.notNow, ''),
                    PcColors.soft),
                const SizedBox(width: 4),
                TextButton(
                  onPressed: canSave
                      ? () => widget.onAnswer(PcFavAnswer.save, _name.text)
                      : null,
                  style: TextButton.styleFrom(
                    backgroundColor:
                        canSave ? PcColors.accent : PcColors.hover,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    minimumSize: const Size(0, 36),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text('Save',
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: canSave ? PcColors.ink : PcColors.muted)),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
