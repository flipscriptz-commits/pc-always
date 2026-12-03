// PC Always home: up to 3 shortcut tiles for the most-used PCs (bottom-right).
// Each shows the PC's name (renamable: right-click) and an online dot, and
// connects in one click. With no PCs yet, one tile, "Set up your Home PC",
// opens the installer download page.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Where "Set up your Home PC" goes, until the website exists.
const kPcDownloadUrl =
    'https://github.com/flipscriptz-commits/pc-always/releases';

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

/// The PCs for the tiles: most connections first, then most recent.
List<Peer> pcTilePeers() {
  final counts = _useCounts();
  final own = gFFI.serverModel.serverId.text.replaceAll(' ', '');
  final peers = gFFI.recentPeersModel.peers
      .where((p) => p.id.isNotEmpty && p.id != own)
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

  @override
  void initState() {
    super.initState();
    gFFI.recentPeersModel.addListener(_changed);
    bind.mainLoadRecentPeers();
    _queryOnline();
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
    // A new list (not only online changes): ask who is online now.
    if (gFFI.recentPeersModel.event == UpdateEvent.load) _queryOnline();
    setState(() {});
  }

  void _queryOnline() {
    final ids = pcTilePeers().map((p) => p.id).toList();
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids);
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
    final peers = pcTilePeers();
    final tiles = peers.isEmpty
        ? [
            _PcTile(
              small: widget.small,
              icon: Icons.add_rounded,
              title: 'Set up your Home PC',
              subtitle: 'Get PC Always',
              onTap: () => launchUrlString(kPcDownloadUrl),
            )
          ]
        : peers
            .map((p) => _PcTile(
                  small: widget.small,
                  icon: Icons.computer_rounded,
                  title: pcPeerName(p),
                  subtitle: formatID(p.id),
                  online: p.online,
                  onTap: () => _connect(p),
                  onRename: () => _rename(p),
                ))
            .toList();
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

  /// Null: no dot (the set-up tile).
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
      width: small ? 112 : 132,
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
      child: Row(children: [
        Icon(widget.icon, size: small ? 17 : 20, color: PcColors.accent),
        SizedBox(width: small ? 7 : 9),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: small ? 12 : 13,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const SizedBox(height: 2),
              Text(widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          ? 'Download PC Always for the PC you want to reach'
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
