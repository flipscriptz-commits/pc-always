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
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';

const _kUseCountsKey = 'pca-use-counts';
const kPcMaxTiles = 3;

Map<String, int> _useCounts() {
  try {
    final m = json.decode(bind.mainGetLocalOption(key: _kUseCountsKey));
    if (m is Map) {
      return m.map((k, v) => MapEntry('$k', int.tryParse('$v') ?? 0));
    }
  } catch (_) {}
  return {};
}

/// Counts a connection to [id], so the tiles show the most-used PCs. Kept
/// locally (on a stick, on the stick).
Future<void> pcCountUse(String id) async {
  id = id.replaceAll(' ', '');
  if (id.isEmpty) return;
  final m = _useCounts();
  m[id] = (m[id] ?? 0) + 1;
  await bind.mainSetLocalOption(key: _kUseCountsKey, value: json.encode(m));
}

/// The paired PCs for the tiles ([paired]: their ids): most connections
/// first, then most recent.
List<Peer> pcTilePeers(Set<String> paired) {
  final counts = _useCounts();
  final own = gFFI.serverModel.serverId.text.replaceAll(' ', '');
  final peers = gFFI.recentPeersModel.peers
      .where((p) => p.id.isNotEmpty && p.id != own && paired.contains(p.id))
      .toList();
  final order = {for (var i = 0; i < peers.length; i++) peers[i].id: i};
  peers.sort((a, b) {
    final c = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
    return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
  });
  return peers.take(kPcMaxTiles).toList();
}

String pcPeerName(Peer p) {
  if (p.alias.isNotEmpty) return p.alias;
  if (p.hostname.isNotEmpty) return p.hostname;
  return formatID(p.id);
}

class PcQuickTiles extends StatefulWidget {
  const PcQuickTiles({Key? key, this.small = false}) : super(key: key);

  /// Smaller tiles for the compact layout.
  final bool small;

  @override
  State<PcQuickTiles> createState() => _PcQuickTilesState();
}

class _PcQuickTilesState extends State<PcQuickTiles> {
  Timer? _online;

  /// Ids of the recent PCs this copy is paired with (has a key for).
  Set<String> _paired = {};

  @override
  void initState() {
    super.initState();
    gFFI.recentPeersModel.addListener(_changed);
    bind.mainLoadRecentPeers();
    _loadPaired();
    _online =
        Timer.periodic(const Duration(seconds: 30), (_) => _queryOnline());
  }

  @override
  void dispose() {
    _online?.cancel();
    gFFI.recentPeersModel.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // A new list (not only online changes): check pairing, then ask who is
    // online now.
    if (gFFI.recentPeersModel.event == UpdateEvent.load) _loadPaired();
    setState(() {});
  }

  Future<void> _loadPaired() async {
    final paired = <String>{};
    for (final p in gFFI.recentPeersModel.peers) {
      if (p.id.isEmpty) continue;
      try {
        if (await bind.mainGetCommon(key: 'pca-is-paired:${p.id}') == 'true') {
          paired.add(p.id);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _paired = paired);
    _queryOnline();
  }

  void _queryOnline() {
    final ids = pcTilePeers(_paired).map((p) => p.id).toList();
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids);
  }

  /// "+ Add a PC": asks for the PC's code and "Remember", then connects. The
  /// PC PIN prompt that follows starts with that "Remember" choice and pairs
  /// the PC; then the session window asks for its name (see pc_add_pc.dart).
  Future<void> _addPc() async {
    final r = await showDialog<_PcAddResult>(
        context: context, builder: (_) => const _PcAddDialog());
    if (r == null || !mounted) return;
    await pcSetAddPending(r.id, r.remember);
    if (!mounted) return;
    connect(context, r.id);
  }

  Future<void> _rename(Peer p) async {
    final c = TextEditingController(text: pcPeerName(p));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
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
      ),
    );
    c.dispose();
    if (name == null) return;
    await bind.mainSetPeerAlias(id: p.id, alias: name.trim());
    await bind.mainLoadRecentPeers();
  }

  void _connect(Peer p) {
    connect(context, p.id);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      for (final p in pcTilePeers(_paired))
        _PcTile(
          small: widget.small,
          icon: Icons.computer_rounded,
          title: pcPeerName(p),
          subtitle: formatID(p.id),
          online: p.online,
          onTap: () => _connect(p),
          onRename: () => _rename(p),
        ),
      _PcTile(
        small: widget.small,
        icon: Icons.add_rounded,
        title: 'Add a PC',
        subtitle: 'Save a PC here for $kPcOneClick connect',
        onTap: _addPc,
      ),
    ];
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

class _PcTile extends StatefulWidget {
  const _PcTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.online,
    this.onRename,
    this.small = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onRename;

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
      height: small ? 48 : 58,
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
                      fontFamily: kPcUiFont,
                      fontSize: small ? 12 : 13,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const SizedBox(height: 2),
              Text(widget.subtitle,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: small ? 10.5 : 11,
                      color: PcColors.muted)),
            ],
          ),
        ),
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
          : 'Connect to ${widget.title}  ·  right-click to rename',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onSecondaryTap: widget.onRename,
          onLongPress: widget.onRename,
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
      title: Text('Add a PC',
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
                'Enter the code of the PC you want to connect to. Followed by '
                'its PIN. Keep "Remember" checked and it\'s saved here for '
                '$kPcOneClick connect in the future.',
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