// PC Always: Help > "Report a problem". Opt-in: nothing is sent unless the
// user writes a report and presses Send, and the exact text that would be
// sent is shown first. No reply is promised.
//
// Sending goes to the ***REMOVED*** inbox once [kPcReportUrl] is set (see the
// auto-update plan). Until then Send keeps the report on this PC (or stick),
// in the app's own settings folder, and says so.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/pc_build_info.dart';

/// Where reports are sent (HTTPS POST, text/plain). Empty: kept locally.
const kPcReportUrl = '';

Future<void> showPcReportDialog(BuildContext context) => showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(.7),
      builder: (context) => const _PcReportDialog(),
    );

class _PcReportDialog extends StatefulWidget {
  const _PcReportDialog();

  @override
  State<_PcReportDialog> createState() => _PcReportDialogState();
}

class _PcReportDialogState extends State<_PcReportDialog> {
  final _text = TextEditingController();
  bool _details = false;
  String _version = '';
  String? _done;

  @override
  void initState() {
    super.initState();
    bind.mainGetVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Exactly what would be sent: the description, and the technical details
  /// only if ticked. Never this PC's code, names, addresses or logs.
  String _report() {
    final b = StringBuffer()
      ..writeln('PC Always problem report')
      ..writeln()
      ..writeln(_text.text.trim());
    if (_details) {
      b
        ..writeln()
        ..writeln('Version: $_version, build $kPcBuildNumber ($kPcCommit)')
        ..writeln('Windows: ${Platform.operatingSystemVersion}')
        ..writeln('Runs from: ${pcIsPortable() ? 'USB stick' : 'installed'}');
    }
    return b.toString();
  }

  Future<void> _send() async {
    final report = _report();
    try {
      if (kPcReportUrl.isNotEmpty) {
        final c = HttpClient();
        final req = await c.postUrl(Uri.parse(kPcReportUrl));
        req.headers.contentType = ContentType.text;
        req.write(report);
        final res = await req.close();
        c.close();
        if (res.statusCode >= 300) throw 'HTTP ${res.statusCode}';
        setState(() => _done = 'Sent. Thank you.');
        return;
      }
      final dir =
          Directory(await bind.mainGetCommon(key: 'pca-reports-dir'));
      await dir.create(recursive: true);
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final name = 'report-${now.year}${two(now.month)}${two(now.day)}-'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}.txt';
      await File('${dir.path}${Platform.pathSeparator}$name')
          .writeAsString(report);
      setState(() => _done =
          'Saved on this PC. Sending will be switched on in a later update.');
    } catch (e) {
      setState(() => _done = "Couldn't send the report. Please try later.");
    }
  }

  TextStyle get _small =>
      TextStyle(fontFamily: kPcUiFont, fontSize: 12.5, color: PcColors.soft);

  @override
  Widget build(BuildContext context) {
    final canSend = _text.text.trim().isNotEmpty && _done == null;
    return Dialog(
      backgroundColor: PcColors.bg,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Report a problem',
                  style: TextStyle(
                      fontFamily: kPcBrandFont,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const SizedBox(height: 4),
              Text(
                  "Reports help us fix problems. We read them but can't reply.",
                  style: _small),
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                autofocus: true,
                enabled: _done == null,
                minLines: 3,
                maxLines: 5,
                maxLength: 1000,
                style: TextStyle(
                    fontFamily: kPcUiFont, fontSize: 13.5, color: PcColors.text),
                decoration: InputDecoration(
                  hintText: 'What went wrong?',
                  counterText: '',
                  filled: true,
                  fillColor: PcColors.input,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: PcColors.edge)),
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _done == null
                    ? () => setState(() => _details = !_details)
                    : null,
                child: Row(children: [
                  Checkbox(
                      value: _details,
                      visualDensity: VisualDensity.compact,
                      onChanged: _done == null
                          ? (v) => setState(() => _details = v ?? false)
                          : null),
                  Expanded(
                    child: Text(
                        'Include version and Windows details (off by default)',
                        style: _small.copyWith(color: PcColors.text)),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              Text('Exactly what will be sent:', style: _small),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(10),
                constraints: const BoxConstraints(maxHeight: 150),
                decoration: BoxDecoration(
                  color: PcColors.input,
                  border: Border.all(color: PcColors.edge),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(_report(),
                      style: TextStyle(
                          fontFamily: kPcCodeFont,
                          fontSize: 11.5,
                          height: 1.4,
                          color: PcColors.text)),
                ),
              ),
              if (_done != null) ...[
                const SizedBox(height: 10),
                Text(_done!,
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: PcColors.accent)),
              ],
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_done == null ? 'Cancel' : 'Close',
                      style: TextStyle(
                          fontFamily: kPcUiFont, color: PcColors.text)),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 40,
                  child: ElevatedButton(
                    onPressed: canSend ? _send : null,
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
                    child: const Text('Send'),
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
