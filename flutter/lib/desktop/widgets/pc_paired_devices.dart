// PC Always: "Paired devices" on the home PC. Lists every USB stick (or
// computer) paired with this PC. Forget stops that device at once: its key no
// longer works and any session it has open is closed (see src/server/pairing.rs).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Only a home PC (installed, accepts connections) has paired devices.
bool pcHasPairedDevices() =>
    !pcIsPortable() && bind.mainIsInstalled() && !bind.isOutgoingOnly();

void showPcPairedDevices(BuildContext context) {
  showDialog(context: context, builder: (_) => const _PcPairedDevices());
}

class _Device {
  final String id, name;
  final int pairedAt, lastUsed;
  _Device(this.id, this.name, this.pairedAt, this.lastUsed);
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

String _date(int secs) {
  if (secs <= 0) return '-';
  final d = DateTime.fromMillisecondsSinceEpoch(secs * 1000);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

class _PcPairedDevices extends StatefulWidget {
  const _PcPairedDevices();

  @override
  State<_PcPairedDevices> createState() => _PcPairedDevicesState();
}

class _PcPairedDevicesState extends State<_PcPairedDevices> {
  List<_Device>? _list;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await bind.mainGetCommon(key: 'pca-paired-devices');
      final list = (json.decode(raw) as List)
          .map((e) => _Device(
                '${e['id']}',
                '${e['name']}',
                int.tryParse('${e['paired_at']}') ?? 0,
                int.tryParse('${e['last_used']}') ?? 0,
              ))
          .toList()
        ..sort((a, b) => b.lastUsed.compareTo(a.lastUsed));
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) {
        setState(() {
          _list = [];
          _error = "Couldn't read the list. Check that PC Always is running.";
        });
      }
    }
  }

  Future<void> _remove(String id, String what) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PcColors.bg,
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: PcColors.edge),
            borderRadius: BorderRadius.circular(16)),
        title: Text('Forget $what?',
            style: const TextStyle(
                fontFamily: kPcUiFont,
                fontWeight: FontWeight.w800,
                color: Colors.white)),
        content: const SizedBox(
          width: 320,
          child: Text(
              'It stops working right away, and any session it has open ends. '
              "To use it again, enter this PC's PC PIN on it once.",
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 13,
                  height: 1.45,
                  color: Color(0xFFC8C8C8))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel',
                style: TextStyle(fontFamily: kPcUiFont, color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Forget',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontWeight: FontWeight.w700,
                    color: kColorWarn)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final r = await bind.mainGetCommon(key: 'pca-paired-remove:$id');
    if (!mounted) return;
    if (r != 'ok') {
      setState(() => _error = "Couldn't forget it. Try again.");
    }
    _load();
  }

  Widget _row(_Device d) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
          color: PcColors.input, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.usb_rounded, size: 20, color: PcColors.yellow),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
              const SizedBox(height: 2),
              Text(
                  'Paired ${_date(d.pairedAt)} · Last used ${_date(d.lastUsed)}',
                  style: const TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 12,
                      color: PcColors.muted)),
            ],
          ),
        ),
        TextButton(
          onPressed: () => _remove(d.id, d.name),
          style: TextButton.styleFrom(foregroundColor: kColorWarn),
          child: const Text('Forget',
              style: TextStyle(
                  fontFamily: kPcUiFont, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Dialog(
      backgroundColor: PcColors.bg,
      elevation: 0,
      shape: RoundedRectangleBorder(
          side: const BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 420,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Paired devices',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
              const SizedBox(height: 4),
              const Text(
                  'These connect to this PC without the PC PIN. '
                  'Forget one if it is lost or you no longer use it.',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 13,
                      height: 1.4,
                      color: PcColors.muted)),
              const SizedBox(height: 16),
              if (list == null)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                      child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: PcColors.yellow))),
                )
              else if (list.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: PcColors.input,
                      borderRadius: BorderRadius.circular(12)),
                  child: const Text(
                      'No paired devices yet. A USB stick is paired the first '
                      "time it connects with this PC's PC PIN.",
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 13,
                          height: 1.4,
                          color: PcColors.text)),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: SingleChildScrollView(
                    child: Column(children: list.map(_row).toList()),
                  ),
                ),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error,
                      style: const TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 12.5,
                          color: kColorWarn)),
                ),
              const SizedBox(height: 12),
              Row(children: [
                if (list != null && list.length > 1)
                  TextButton(
                    onPressed: () => _remove('*', 'all paired devices'),
                    style: TextButton.styleFrom(foregroundColor: kColorWarn),
                    child: const Text('Forget all',
                        style: TextStyle(fontFamily: kPcUiFont)),
                  ),
                const Spacer(),
                SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: PcColors.edge),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Done',
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
