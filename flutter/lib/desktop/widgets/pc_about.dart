// Gear menu > About: product name, version and build number, commit.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/pc_build_info.dart';

Future<void> showPcAboutDialog(BuildContext context) {
  return showDialog(
    context: context,
    barrierColor: Colors.black.withOpacity(.85),
    builder: (context) => const PcRoomy(child: _PcAboutDialog()),
  );
}

class _PcAboutDialog extends StatelessWidget {
  const _PcAboutDialog();

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Text(label,
                style: TextStyle(
                    fontFamily: kPcUiFont, fontSize: 13, color: PcColors.muted)),
          ),
          Expanded(
            child: SelectableText(value,
                style: TextStyle(
                    fontFamily: kPcCodeFont,
                    fontSize: 13,
                    color: PcColors.strong)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 340,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('PC Always',
                  style: TextStyle(
                      fontFamily: kPcBrandFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const SizedBox(height: 4),
              Text('Connect to your PC from anywhere.',
                  style: TextStyle(
                      fontFamily: kPcUiFont, fontSize: 13, color: PcColors.soft)),
              const SizedBox(height: 16),
              FutureBuilder<String>(
                future: bind.mainGetVersion(),
                // The version, build and commit together, so two builds of
                // the same version can be told apart at a glance.
                builder: (context, v) => _row('Version',
                    '${v.data ?? '…'} · build $kPcBuildNumber · $kPcCommit'),
              ),
              _row('Build', kPcBuildNumber),
              _row('Commit', kPcCommit),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  height: 40,
                  child: ElevatedButton(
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
                    child: const Text('OK'),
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
