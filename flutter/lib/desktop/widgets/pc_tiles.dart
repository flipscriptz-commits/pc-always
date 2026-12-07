// PC Always home: shortcut tiles (bottom-right) for up to 3 paired PCs, the
// most-used first. Each shows the PC's name (renamable: right-click) and an
// online dot, and connects in one click. "+ Add a PC" is always last: it asks
// for a PC's code and connects; the right PC PIN, with "Remember" ticked
// (the default), pairs that PC here and it gets its own tile.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/utils/pc_auto_resolution.dart' show pcLog;

const kPcMaxTiles = 3;

// Favorites data: use counts, last used and the PCs removed from Favorites.
// Kept sealed in the pairing-key vault (see fav_meta in pca_stick.rs), so on
// a USB stick it is locked by the Passcode like the keys and saved PCs.
// Builds before this kept counts in plain local options: moved in once.

const _kOldUseCountsKey = 'pca-use-counts';
const _kOldLastUsedKey = 'pca-last-used';

class _FavMeta {
  Map<String, int> counts = {};
  Map<String, int> last = {};
  Set<String> removed = {};

  /// Build 54: tiles renamed with Rename (the button or right-click >
  /// Rename, then Save). Their Rename button is gone for good.
  Set<String> renamed = {};

  /// Build 54: tiles whose Rename button has been decided. A Favorite not
  /// listed here when first seen is from before build 54: it keeps the
  /// button only while it is still named by its code or Windows name.
  Set<String> nameChecked = {};

  Map<String, dynamic> toJson() => {
        'counts': counts,
        'last': last,
        'removed': removed.toList(),
        'renamed': renamed.toList(),
        'nameChecked': nameChecked.toList(),
      };
}

Map<String, int> _intMap(dynamic m) => m is Map
    ? m.map((k, v) => MapEntry('$k', int.tryParse('$v') ?? 0))
    : <String, int>{};

Set<String> _idSet(dynamic l) => l is List ? {for (final x in l) '$x'} : {};

/// Where the Favorites data is read and saved (the vault); replaced in
/// tests (they need the Rust side).
@visibleForTesting
String Function() pcFavMetaLoad =
    () => bind.mainGetCommonSync(key: 'pca-fav-meta');
@visibleForTesting
void Function(String json) pcFavMetaSave =
    (v) => bind.mainSetCommon(key: 'pca-fav-meta', value: v);

_FavMeta _meta() {
  final m = _FavMeta();
  try {
    final j = json.decode(pcFavMetaLoad());
    if (j is Map) {
      m.counts = _intMap(j['counts']);
      m.last = _intMap(j['last']);
      m.removed = _idSet(j['removed']);
      m.renamed = _idSet(j['renamed']);
      m.nameChecked = _idSet(j['nameChecked']);
    }
  } catch (_) {}
  _migrateOldCounts(m);
  return m;
}

bool _migrated = false;

/// Once: moves counts kept in plain local options by older builds into the
/// vault, and clears them.
void _migrateOldCounts(_FavMeta m) {
  if (_migrated) return;
  _migrated = true;
  try {
    final old = bind.mainGetLocalOption(key: _kOldUseCountsKey);
    final oldLast = bind.mainGetLocalOption(key: _kOldLastUsedKey);
    if (old.isEmpty && oldLast.isEmpty) return;
    if (old.isNotEmpty) {
      _intMap(json.decode(old))
          .forEach((k, v) => m.counts[k] = (m.counts[k] ?? 0) + v);
    }
    if (oldLast.isNotEmpty) {
      _intMap(json.decode(oldLast)).forEach((k, v) => m.last[k] = v);
    }
    _saveMeta(m);
    bind.mainSetLocalOption(key: _kOldUseCountsKey, value: '');
    bind.mainSetLocalOption(key: _kOldLastUsedKey, value: '');
  } catch (_) {}
}

void _saveMeta(_FavMeta m) {
  pcFavMetaSave(json.encode(m.toJson()));
}

String _plainId(String id) => id.replaceAll(' ', '');

/// Build 54: whether a tile's name is still its PC code or its Windows name
/// ([alias] empty, the code with or without spaces, or the Windows name).
bool pcNamedByCodeOrWindows(String id, String alias, String hostname) {
  final a = alias.trim();
  if (a.isEmpty || _plainId(a) == _plainId(id)) return true;
  final h = hostname.trim();
  return h.isNotEmpty && a.toLowerCase() == h.toLowerCase();
}

/// Build 54: whether [id]'s tile shows the Rename button. Gone once renamed
/// with Rename. A tile seen for the first time without a decision (a
/// Favorite from before build 54) is decided once, from its saved name
/// ([alias], [hostname]): the button only if it is still named by its code
/// or Windows name. While its details are not loaded yet ([known] false) the
/// tile shows its code, so it shows the button and nothing is recorded.
bool pcRenameButtonFor(String id,
    {String alias = '', String hostname = '', bool known = true}) {
  id = _plainId(id);
  final m = _meta();
  if (m.renamed.contains(id)) return false;
  if (m.nameChecked.contains(id) || !known) return true;
  final keep = pcNamedByCodeOrWindows(id, alias, hostname);
  m.nameChecked.add(id);
  if (!keep) m.renamed.add(id);
  _saveMeta(m);
  pcLog('rename: $id decided at first load: ${keep ? 'button (named by '
      'its code or Windows name)' : 'no button (custom name)'}');
  return keep;
}

/// Build 54: [id] was named on "Save as One-Click Favorite?" or in "Name
/// this PC". That is not a rename: its tile keeps the Rename button.
void pcMarkNameChecked(String id) {
  id = _plainId(id);
  final m = _meta();
  if (m.nameChecked.add(id)) {
    _saveMeta(m);
    pcLog('rename: $id named on the card or in Name this PC: button kept');
  }
}

/// Build 54: [id] was renamed with Rename and saved: no Rename button on its
/// tile from now on.
void pcMarkRenamed(String id) {
  id = _plainId(id);
  final m = _meta();
  m.nameChecked.add(id);
  m.renamed.add(id);
  _saveMeta(m);
  pcLog('rename: $id renamed with Rename (Save): button gone');
  pcFavoritesChanged.value++;
}

/// Counts a connection to [id] and when it was, so Favorites show the
/// most-used PCs first and "Last used".
Future<void> pcCountUse(String id) async {
  id = id.replaceAll(' ', '');
  if (id.isEmpty) return;
  final m = _meta();
  m.counts[id] = (m.counts[id] ?? 0) + 1;
  m.last[id] = DateTime.now().millisecondsSinceEpoch;
  _saveMeta(m);
}

Map<String, int> _useCounts() => _meta().counts;
Map<String, int> _lastUsed() => _meta().last;

/// Notifies the tiles and Favorites when one is removed or added back.
final pcFavoritesChanged = ValueNotifier<int>(0);

/// "Remove from favorites": the PC stays paired and in Recent & saved PCs.
/// Build 54: the tile is gone, so its Rename state is cleared; a tile made
/// for it later starts fresh, with the Rename button.
void pcRemoveFavorite(String id) {
  id = _plainId(id);
  final m = _meta();
  m.removed.add(id);
  final hadRename = m.renamed.remove(id) | m.nameChecked.remove(id);
  _saveMeta(m);
  if (hadRename) {
    pcLog('rename: $id removed from Favorites: Rename state cleared');
  }
  pcFavoritesChanged.value++;
}

/// Back in Favorites (e.g. added again with "Add a PC").
void pcRestoreFavorite(String id) {
  final m = _meta();
  if (m.removed.remove(id)) {
    _saveMeta(m);
    pcFavoritesChanged.value++;
  }
}

/// The ids of every PC this copy is paired with (its pairing keys), from
/// the vault: PCs paired with earlier builds are included.
List<String> pcPairedIds() {
  try {
    final j = json.decode(bind.mainGetCommonSync(key: 'pca-paired-ids'));
    if (j is List) return [for (final x in j) '$x'];
  } catch (_) {}
  return [];
}

/// Favorites, in order: the paired PCs except this PC and the removed ones,
/// most connections first, then most recent (their order in [recent]), then
/// the rest.
List<String> pcFavoriteIds({
  required List<String> paired,
  required Set<String> removed,
  required Map<String, int> counts,
  required List<String> recent,
  required String own,
}) {
  final pos = {for (var i = 0; i < recent.length; i++) recent[i]: i};
  final ids = paired
      .where((id) => id.isNotEmpty && id != own && !removed.contains(id))
      .toList();
  ids.sort((a, b) {
    final c = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
    if (c != 0) return c;
    return (pos[a] ?? 1 << 30).compareTo(pos[b] ?? 1 << 30);
  });
  return ids;
}

/// Shown only while the window is on screen: the online check (a query to
/// the server) is skipped while it is hidden or minimized.
Future<bool> pcHomeOnScreen() async {
  try {
    return await windowManager.isVisible() &&
        !await windowManager.isMinimized();
  } catch (_) {
    return true;
  }
}

/// Right-click on a saved PC: Rename, Remove from favorites.
Future<void> pcFavoriteMenu(
    BuildContext context, Offset at, String id, String name) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<String>(
    context: context,
    color: PcColors.bg,
    shape: RoundedRectangleBorder(
        side: BorderSide(color: PcColors.edge),
        borderRadius: BorderRadius.circular(10)),
    position: RelativeRect.fromRect(
        at & const Size(1, 1), Offset.zero & overlay.size),
    items: [
      PopupMenuItem(
          value: 'rename',
          height: 36,
          child: Text('Rename',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 13,
                  color: pcTextOn(PcColors.bg)))),
      PopupMenuItem(
          value: 'remove',
          height: 36,
          child: Text('Remove from favorites',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 13,
                  color: pcTextOn(PcColors.bg)))),
    ],
  );
  if (!context.mounted) return;
  if (choice == 'rename') {
    await pcRenamePeer(context, id, name);
  } else if (choice == 'remove') {
    pcRemoveFavorite(id);
  }
}

/// "Last used …" for a Favorites tile.
/// With [short] (a narrow column): "Today", "Yesterday", "3 days ago"…
String pcLastUsedText(DateTime? when, DateTime now, {bool short = false}) {
  if (when == null) return 'Not used yet';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(when.year, when.month, when.day);
  final days = today.difference(day).inDays;
  final String t;
  if (days <= 0) {
    t = 'today';
  } else if (days == 1) {
    t = 'yesterday';
  } else if (days < 7) {
    t = '$days days ago';
  } else if (days < 14) {
    t = '1 week ago';
  } else if (days < 60) {
    t = '${days ~/ 7} weeks ago';
  } else {
    t = '${days ~/ 30} months ago';
  }
  if (!short) return 'Last used $t';
  return t[0].toUpperCase() + t.substring(1);
}

/// Below this column width the "last used" line uses the short form.
const kPcFavoritesShortBelow = 225.0;

/// Started with --demo-favorites (marketing screenshots): fake Favorites.
bool pcDemoFavorites() {
  try {
    return bind.mainGetCommonSync(key: 'pca-demo-favorites') == 'true';
  } catch (_) {
    return false;
  }
}

/// The favorite PCs that are also in Recent & saved PCs (for the compact
/// tiles), in Favorites order.
List<Peer> pcTilePeers() {
  final peers = {for (final p in gFFI.recentPeersModel.peers) p.id: p};
  return [
    for (final id in _favoriteIds())
      if (peers[id] != null) peers[id]!
  ].take(kPcMaxTiles).toList();
}

/// The favorite ids right now (build 40: to know whether an add is new).
List<String> pcFavoriteIdsNow() => _favoriteIds(held: false);

List<String> _favoriteIds({bool held = true}) {
  final m = _meta();
  // Build 40: a PC being added stays out until its name step is done.
  final h = held ? pcHeldId() : null;
  return pcFavoriteIds(
    paired: pcPairedIds(),
    removed: m.removed,
    counts: m.counts,
    recent: [for (final p in gFFI.recentPeersModel.peers) p.id],
    own: gFFI.serverModel.serverId.text.replaceAll(' ', ''),
  ).where((id) => id != h).toList();
}

/// Build 43: text that is a PC code (digits and spaces only) is shown in the
/// code font, whose plain narrow zero can't be taken for an eight.
bool pcIsCodeText(String s) => RegExp(r'^[0-9 ]+$').hasMatch(s.trim());

/// The font for [s]: the code font for a PC code, else the UI font.
String pcFontFor(String s) => pcIsCodeText(s) ? kPcCodeFont : kPcUiFont;

String pcPeerName(Peer p) {
  if (p.alias.isNotEmpty) return p.alias;
  if (p.hostname.isNotEmpty) return p.hostname;
  return formatID(p.id);
}

/// Which tiles [PcQuickTiles] shows.
enum PcTilesShow {
  /// Saved PCs and "Add a PC" in one row (compact layout).
  all,

  /// Only the saved PCs, one under the other (full layout: under the gear).
  savedColumn,

  /// Only "Add a PC (favorites)" (full layout: bottom-right).
  addOnly,
}

class PcQuickTiles extends StatefulWidget {
  const PcQuickTiles(
      {Key? key, this.small = false, this.show = PcTilesShow.all})
      : super(key: key);

  /// Smaller tiles for the compact layout.
  final bool small;
  final PcTilesShow show;

  @override
  State<PcQuickTiles> createState() => _PcQuickTilesState();
}

class _PcQuickTilesState extends State<PcQuickTiles> {
  Timer? _online;

  @override
  void initState() {
    super.initState();
    gFFI.recentPeersModel.addListener(_changed);
    pcFavoritesChanged.addListener(_changed);
    bind.mainLoadRecentPeers();
    _queryOnline();
    _online =
        Timer.periodic(const Duration(seconds: 30), (_) => _queryOnline());
  }

  @override
  void dispose() {
    _online?.cancel();
    gFFI.recentPeersModel.removeListener(_changed);
    pcFavoritesChanged.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
  }

  /// The same online check as Recent & saved PCs (a query to the server),
  /// only while the window is on screen.
  Future<void> _queryOnline() async {
    if (widget.show == PcTilesShow.addOnly) return;
    final ids = pcTilePeers().map((p) => p.id).toList();
    if (ids.isEmpty || !await pcHomeOnScreen()) return;
    bind.queryOnlines(ids: ids);
  }

  Future<void> _addPc() => pcAddPc(context);

  Future<void> _rename(Peer p) => pcRenamePeer(context, p.id, pcPeerName(p));

  void _connect(Peer p) {
    connect(context, p.id);
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.show;
    final tiles = [
      if (show != PcTilesShow.addOnly)
        for (final p in pcTilePeers())
          _PcTile(
            small: widget.small,
            icon: Icons.computer_rounded,
            title: pcPeerName(p),
            subtitle: formatID(p.id),
            online: p.online,
            onTap: () => _connect(p),
            onRename: () => _rename(p),
            onMenu: (at) => pcFavoriteMenu(context, at, p.id, pcPeerName(p)),
          ),
      if (show != PcTilesShow.savedColumn)
        _PcTile(
          small: widget.small,
          icon: Icons.add_rounded,
          title: kPcCreateConnection,
          subtitle: '',
          onTap: _addPc,
        ),
    ];
    if (show == PcTilesShow.savedColumn) {
      // First under the gear, then down; all the same width.
      return IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              tiles[i],
            ],
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) SizedBox(width: widget.small ? 6 : 8),
          tiles[i],
        ],
      ],
    );
  }
}

/// "+ Add a PC": asks for the PC's code and "Remember", then connects. The
/// PC PIN prompt that follows starts with that "Remember" choice and pairs
/// the PC; then the session window asks for its name (see pc_add_pc.dart).
Future<void> pcAddPc(BuildContext context) async {
  // Scaled with the home page (larger in a large window, see
  // [PcScaledLayout]) and centred in the window, so it covers the code
  // column evenly instead of a small box cutting through "Your code".
  final r = await showDialog<_PcAddResult>(
      context: context,
      builder: (ctx) => Transform.scale(
          scale: PcScaledLayout.scaleFor(MediaQuery.sizeOf(ctx)),
          child: const _PcAddDialog()));
  if (r == null || !context.mounted) return;
  await pcSetAddPending(r.id, r.remember);
  if (!context.mounted) return;
  connect(context, r.id);
}

/// "Rename this PC" for a saved PC (tile or Favorites).
Future<void> pcRenamePeer(
    BuildContext context, String id, String current) async {
  final name = await showDialog<String>(
      context: context, builder: (ctx) => _PcRenameDialog(current: current));
  if (name == null) return;
  // Build 54: Save (not Cancel) removes the tile's Rename button for good.
  pcMarkRenamed(id);
  await pcSaveRename(id, name.trim());
}

/// "Rename this PC". It owns its text box, which lives until the dialog has
/// finished closing (build 54: it was disposed while the closing dialog was
/// still drawn).
class _PcRenameDialog extends StatefulWidget {
  const _PcRenameDialog({required this.current});
  final String current;

  @override
  State<_PcRenameDialog> createState() => _PcRenameDialogState();
}

class _PcRenameDialogState extends State<_PcRenameDialog> {
  late final c = TextEditingController(text: widget.current);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) => AlertDialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      title: Text('Rename this PC',
          style: TextStyle(
              fontFamily: kPcUiFont,
              fontWeight: FontWeight.w800,
              color: PcColors.strong)),
      content: SizedBox(
        width: 300,
        child: TextField(
          controller: c,
          autofocus: true,
          maxLength: 30,
          cursorColor: PcColors.accent,
          style: TextStyle(fontFamily: kPcUiFont, color: PcColors.strong),
          decoration: InputDecoration(
            hintText: 'e.g. Home PC',
            counterText: '',
            focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: PcColors.accent)),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text('Cancel',
              style: TextStyle(fontFamily: kPcUiFont, color: PcColors.soft)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(c.text),
          child: Text('Save',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontWeight: FontWeight.w700,
                  color: PcColors.accent)),
        ),
      ],
    );
}

/// Saves a name typed in "Rename this PC"; replaced in tests.
@visibleForTesting
Future<void> Function(String id, String name) pcSaveRename =
    (id, name) async {
  await bind.mainSetPeerAlias(id: id, alias: name);
  await bind.mainLoadRecentPeers();
};

class _PcTile extends StatefulWidget {
  const _PcTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.online,
    this.onRename,
    this.onMenu,
    this.small = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onRename;

  /// Right-click at a position: Rename, Remove from favorites.
  final void Function(Offset at)? onMenu;

  /// Null: no dot (the "Add a PC" tile).
  final bool? online;
  final bool small;

  @override
  State<_PcTile> createState() => _PcTileState();
}

class _PcTileState extends State<_PcTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final small = widget.small;
    final online = widget.online;
    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      constraints: BoxConstraints(minWidth: small ? 112 : 132),
      height: small ? 50 : 60,
      padding: EdgeInsets.symmetric(horizontal: small ? 9 : 11),
      decoration: BoxDecoration(
        color: _hover ? PcSkin.lift(.10) : PcSkin.lift(.05).withOpacity(.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: _hover ? PcColors.accent.withOpacity(.8) : PcColors.edge),
        boxShadow: _hover
            ? [
                BoxShadow(
                    color: PcColors.accent.withOpacity(.25), blurRadius: 14)
              ]
            : const [],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(widget.icon, size: small ? 17 : 20, color: PcColors.accent),
        SizedBox(width: small ? 7 : 9),
        // Sized to the text, so names are never cut off.
        Padding(
          padding: const EdgeInsets.only(right: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                      fontFamily: pcFontFor(widget.title),
                      fontFamilyFallback: kPcCodeFallback,
                      fontSize: small ? 13 : 14.5,
                      fontWeight: FontWeight.w700,
                      color: pcTextOn(PcColors.bg))),
              if (widget.subtitle.isNotEmpty) const SizedBox(height: 2),
              if (widget.subtitle.isNotEmpty)
                Text(widget.subtitle,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                        fontFamily: pcFontFor(widget.subtitle),
                        fontFamilyFallback: kPcCodeFallback,
                        fontSize: small ? 11.5 : 12.5,
                        color: PcColors.soft)),
            ],
          ),
        ),
        // Rename: a pencil on the tile (also right-click).
        if (widget.onRename != null) ...[
          const SizedBox(width: 4),
          Tooltip(
            message: 'Rename',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: widget.onRename,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(Icons.edit_outlined,
                    size: small ? 13 : 15,
                    color: _hover ? PcColors.accent : PcColors.muted),
              ),
            ),
          ),
        ],
        if (online != null) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: online ? 'Online' : 'Offline',
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: online ? PcColors.green : PcColors.grey.withOpacity(.6),
                shape: BoxShape.circle,
                boxShadow: online
                    ? [
                        BoxShadow(
                            color: PcColors.green.withOpacity(.6),
                            blurRadius: 6)
                      ]
                    : null,
              ),
            ),
          ),
        ],
      ]),
    );
    return Tooltip(
      message: widget.onRename == null
          ? 'Pair a PC with its code and PC PIN'
          : 'Connect to ${widget.title}',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onSecondaryTapDown: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: tile,
        ),
      ),
    );
  }
}

class _PcAddResult {
  const _PcAddResult(this.id, this.remember);
  final String id;
  final bool remember;
}

/// "+ Add a PC": the PC's code and "Remember". Continue (enabled once a code
/// is entered) returns them, the code without spaces.
class _PcAddDialog extends StatefulWidget {
  const _PcAddDialog();

  @override
  State<_PcAddDialog> createState() => _PcAddDialogState();
}

class _PcAddDialogState extends State<_PcAddDialog> {
  final _code = TextEditingController();
  String _error = '';
  bool _remember = true;

  bool get _hasCode => _code.text.replaceAll(RegExp(r'\s'), '').isNotEmpty;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final id = _code.text.replaceAll(RegExp(r'\s'), '');
    if (id.isEmpty) return;
    if (pcIsOwnCode(id)) {
      setState(() => _error = kPcOwnCodeMessage);
      return;
    }
    Navigator.of(context).pop(_PcAddResult(id, _remember));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      // Centred at every size (it sat to one side when the dialog scaled).
      title: Text(kPcCreateConnection,
          textAlign: TextAlign.center,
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
                'Enter the code of the PC you want to connect to. Then enter '
                'that PC\'s PIN. Keep "Remember on this computer" checked and '
                'it\'s saved here for $kPcOneClick access the next time you '
                'use PC Always.',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 13,
                    height: 1.4,
                    color: PcColors.soft)),
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              autofocus: true,
              cursorColor: PcColors.accent,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')),
                LengthLimitingTextInputFormatter(16),
              ],
              style: TextStyle(
                  fontFamily: kPcCodeFont,
                  fontFamilyFallback: kPcCodeFallback,
                  fontSize: 18,
                  letterSpacing: 1.5,
                  color: PcColors.strong),
              decoration: InputDecoration(
                hintText: 'Enter PC code',
                hintStyle: TextStyle(color: PcColors.muted),
                errorText: _error.isEmpty ? null : _error,
                errorMaxLines: 3,
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: PcColors.accent)),
              ),
              onChanged: (_) => setState(() => _error = ''),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 10),
            // Same wording as the PC PIN prompt's tickbox.
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => setState(() => _remember = !_remember),
              child: Row(children: [
                Checkbox(
                  value: _remember,
                  activeColor: PcColors.accent,
                  checkColor: PcColors.ink,
                  side: BorderSide(color: PcColors.soft),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) => setState(() => _remember = v ?? true),
                ),
                const SizedBox(width: 4),
                Text(
                    pcIsPortable()
                        ? 'Remember on this USB stick'
                        : 'Remember on this computer',
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 13,
                        color: PcColors.text)),
              ]),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel',
              style: TextStyle(fontFamily: kPcUiFont, color: PcColors.soft)),
        ),
        TextButton(
          onPressed: _hasCode ? _submit : null,
          child: Text('Continue',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontWeight: FontWeight.w700,
                  color: _hasCode ? PcColors.accent : PcColors.muted)),
        ),
      ],
    );
  }
}
// ---------------------------------------------------------------------------
// Home screen "★ Favorites": a 240px column on the right, always shown in
// full (the window's minimum size leaves room for it), with the saved PCs as
// compact tiles. The code field stays the main
// element. Colours come from the active skin (accent, background, text).

/// Most tiles the Favorites column shows.
const kPcMaxFavorites = 5;

class _PcFav {
  const _PcFav(this.id, this.name, this.lastUsed, this.online,
      {this.demo = false, this.rename = false});
  final String id;
  final String name;
  final String lastUsed;
  final bool online;

  /// Build 54: shows the Rename button (see [pcRenameButtonFor]).
  final bool rename;

  /// A --demo-favorites entry: not clickable.
  final bool demo;
}

/// The fake entries shown with --demo-favorites (debug builds only).
List<_PcFav> _pcDemoFavorites(bool short) {
  final now = DateTime.now();
  String t(int days) =>
      pcLastUsedText(now.subtract(Duration(days: days)), now, short: short);
  return [
    _PcFav('', 'Office', t(0), true, demo: true),
    _PcFav('', 'Home', t(1), true, demo: true),
    _PcFav('', 'Julie', t(3), true, demo: true),
    _PcFav('', 'John', t(8), false, demo: true),
  ];
}

class PcFavoritesColumn extends StatefulWidget {
  const PcFavoritesColumn({Key? key, required this.width}) : super(key: key);
  final double width;

  @override
  State<PcFavoritesColumn> createState() => _PcFavoritesColumnState();
}

class _PcFavoritesColumnState extends State<PcFavoritesColumn> {
  Timer? _online;
  final bool _demo = pcDemoFavorites();

  @override
  void initState() {
    super.initState();
    if (_demo) return;
    gFFI.recentPeersModel.addListener(_changed);
    pcFavoritesChanged.addListener(_changed);
    bind.mainLoadRecentPeers();
    _queryOnline();
    // The same online check as Recent & saved PCs, every 30 seconds, only
    // while the home screen is showing (this column is not built under the
    // gear panel or Recent & saved PCs) and the window is on screen.
    _online =
        Timer.periodic(const Duration(seconds: 30), (_) => _queryOnline());
  }

  @override
  void dispose() {
    _online?.cancel();
    if (!_demo) {
      gFFI.recentPeersModel.removeListener(_changed);
      pcFavoritesChanged.removeListener(_changed);
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<String> _ids() => _favoriteIds().take(kPcMaxFavorites).toList();

  Future<void> _queryOnline() async {
    final ids = _ids();
    if (ids.isEmpty || !await pcHomeOnScreen()) return;
    bind.queryOnlines(ids: ids);
  }

  @override
  Widget build(BuildContext context) {
    final short = widget.width < kPcFavoritesShortBelow;
    final List<_PcFav> favs;
    if (_demo) {
      favs = _pcDemoFavorites(short);
    } else {
      final last = _lastUsed();
      final now = DateTime.now();
      final peers = {for (final p in gFFI.recentPeersModel.peers) p.id: p};
      favs = [
        for (final id in _ids())
          _PcFav(
              id,
              peers[id] == null ? formatID(id) : pcPeerName(peers[id]!),
              pcLastUsedText(
                  last[id] == null
                      ? null
                      : DateTime.fromMillisecondsSinceEpoch(last[id]!),
                  now,
                  short: short),
              peers[id]?.online ?? false,
              rename: pcRenameButtonFor(id,
                  alias: peers[id]?.alias ?? '',
                  hostname: peers[id]?.hostname ?? '',
                  known: peers[id] != null)),
      ];
    }
    // "Create One-Click Connection" directly under the last tile, as wide as the
    // tiles (on its own when there are none yet).
    // What the button is for: a hover tooltip beside it (no line under it).
    final add = _PcAddFavTile(onTap: () => pcAddPc(context));
    if (favs.isEmpty) return SizedBox(width: widget.width, child: add);
    return SizedBox(
      width: widget.width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Row(children: [
              Icon(Icons.star_rounded,
                  size: kPcFavoritesHeadingSize * 1.25,
                  color: PcColors.accent),
              const SizedBox(width: 5),
              // Bold capitals, slightly spaced, bright in the skin's colour
              // (build 38; was small and dimmed).
              Flexible(
                child: Text(kPcFavoritesHeading,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: kPcFavoritesHeadingSize,
                        fontWeight: FontWeight.w700,
                        letterSpacing: kPcFavoritesHeadingSpacing,
                        color: pcFavoritesHeadingColour())),
              ),
            ]),
          ),
          for (var i = 0; i < favs.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _PcFavTile(
              fav: favs[i],
              first: i == 0,
              onTap: favs[i].demo ? null : () => connect(context, favs[i].id),
              onRename: favs[i].demo || !favs[i].rename
                  ? null
                  : () => pcRenamePeer(context, favs[i].id, favs[i].name),
              onMenu: favs[i].demo
                  ? null
                  : (at) =>
                      pcFavoriteMenu(context, at, favs[i].id, favs[i].name),
            ),
          ],
          const SizedBox(height: 6),
          add,
        ],
      ),
    );
  }
}

/// The tile that starts "Create One-Click Connection": the favourites' size and
/// shape, with an accent outline, so it reads as part of the column.
class _PcAddFavTile extends StatefulWidget {
  const _PcAddFavTile({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_PcAddFavTile> createState() => _PcAddFavTileState();
}

class _PcAddFavTileState extends State<_PcAddFavTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = PcColors.bg;
    final light = bg.computeLuminance() > .45;
    final accent = PcColors.accent;
    final fill = Color.lerp(
        bg, light ? Colors.black : Colors.white, _hover ? .09 : .02)!;
    return PcSideTooltip(
      message: kPcCreateConnectionHint,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              gradient: pcGlass(fill, light: light),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                  color: accent.withOpacity(_hover ? .8 : .45), width: 1),
              boxShadow: pcTileGlow(accent, hover: _hover),
            ),
            child: Row(children: [
              Icon(Icons.add_rounded, size: 16, color: accent),
              const SizedBox(width: 7),
              Expanded(child: PcCreateConnectionLabel(color: accent)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Size of the "Create One-Click Connection" label (was 12.5).
const double kPcCreateConnectionSize = 14.5;

/// The "Create One-Click Connection" label: one line at
/// [kPcCreateConnectionSize], scaled down only as far as needed when the tile
/// is too narrow for it (home column, gear menu), so it is never cut off.
class PcCreateConnectionLabel extends StatelessWidget {
  const PcCreateConnectionLabel({Key? key, required this.color})
      : super(key: key);
  final Color color;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(kPcCreateConnection,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: kPcCreateConnectionSize,
                fontWeight: FontWeight.w600,
                color: color)),
      );
}

/// Build 38: the tiles' subtle glass look: a faint sheen from the top,
/// over the tile's own fill.
Gradient pcGlass(Color fill, {required bool light}) {
  final sheen = light ? Colors.black : Colors.white;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color.alphaBlend(sheen.withOpacity(.07), fill),
      Color.alphaBlend(sheen.withOpacity(.015), fill),
      fill,
    ],
    stops: const [0, .5, 1],
  );
}

/// Build 38: a soft glow in the skin's colour around a tile (hover, or the
/// selected tile), like the Connect key's halo.
List<BoxShadow> pcTileGlow(Color accent, {required bool hover, bool selected = false}) =>
    hover || selected
        ? [
            BoxShadow(
                color: accent.withOpacity(hover ? .42 : .22),
                blurRadius: hover ? 12 : 9),
          ]
        : const [];

/// Text colour that reads on [bg] (dark text on a light skin).
Color pcTextOn(Color bg) =>
    bg.computeLuminance() > .45 ? const Color(0xFF16181D) : Colors.white;

/// Height of a favourite (one-click) tile.
const double kPcFavTileHeight = 52;

/// A favourite tile on its own, for tests.
@visibleForTesting
Widget pcFavTileForTest(
        {required String name,
        String lastUsed = 'Last used today',
        bool online = true,
        VoidCallback? onTap,
        VoidCallback? onRename}) =>
    _PcFavTile(
        fav: _PcFav('123456789', name, lastUsed, online,
            rename: onRename != null),
        first: false,
        onTap: onTap ?? () {},
        onRename: onRename);

class _PcFavTile extends StatefulWidget {
  const _PcFavTile(
      {required this.fav,
      required this.first,
      this.onTap,
      this.onMenu,
      this.onRename});
  final _PcFav fav;
  final bool first;
  final VoidCallback? onTap;
  final void Function(Offset at)? onMenu;

  /// Build 54: the Rename button (null: no button).
  final VoidCallback? onRename;

  @override
  State<_PcFavTile> createState() => _PcFavTileState();
}

class _PcFavTileState extends State<_PcFavTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final f = widget.fav;
    final bg = PcColors.bg;
    final light = bg.computeLuminance() > .45;
    final fg = pcTextOn(bg);
    final accent = PcColors.accent;
    // Offline: greyed out.
    final dim = f.online ? 1.0 : .5;
    final selected = widget.first || _hover;
    final fill = Color.lerp(
        bg, light ? Colors.black : Colors.white, _hover ? .09 : .045)!;
    // A fixed height (not squeezed as the list grows): room for the name
    // and the "last used" line.
    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      height: kPcFavTileHeight,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        gradient: pcGlass(fill, light: light),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
            color: selected
                ? accent.withOpacity(widget.first ? .9 : .6)
                : Color.lerp(bg, fg, .16)!,
            width: widget.first ? 1.4 : 1),
        boxShadow: pcTileGlow(accent, hover: _hover, selected: widget.first),
      ),
      child: Opacity(
        opacity: dim,
        child: Row(children: [
          Icon(Icons.desktop_windows_outlined, size: 17, color: accent),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: pcFontFor(f.name),
                        fontFamilyFallback: kPcCodeFallback,
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: fg)),
                const SizedBox(height: 2),
                Text(f.lastUsed,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 11,
                        height: 1.15,
                        color: fg.withOpacity(.6))),
              ],
            ),
          ),
          // Build 54: Rename, between the name and Online/Offline, until the
          // tile is renamed with it.
          if (widget.onRename != null) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: 'Rename',
              // The whole padded box takes the click, never the tile's
              // Connect.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onRename,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.edit_outlined,
                      size: 15,
                      color: _hover ? accent : fg.withOpacity(.6)),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: f.online ? PcColors.green : fg.withOpacity(.35),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(f.online ? 'Online' : 'Offline',
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 11,
                  color: f.online ? fg.withOpacity(.85) : fg.withOpacity(.55))),
        ]),
      ),
    );
    return Tooltip(
      message: widget.onTap == null
          ? f.name
          : 'Connect to ${f.name}  ·  right-click for more',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: widget.onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onSecondaryTapDown: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: tile,
        ),
      ),
    );
  }
}
