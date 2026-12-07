// PC Always build 41: the "Uninstall PC Always" screen. `--uninstall` on an
// EXE install copies the app to the temp folder and opens this screen from
// there (--uninstall-ui), so it can still show the result after the install
// folder is gone. The tick box adds the wipe (see src/pca_uninstall.rs);
// unticked, everything is kept for a reinstall, as before.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/install_page.dart'
    show PcInstallCentred;
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcCaptionHeight;
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

const kPcWipeLabel = 'Remove all settings, start fresh';

/// Build 43: the code is not removed (it comes from the network card, so a
/// reinstall gets the same one); the PIN, pairings and Favorites are.
const kPcWipeTooltip = "Removes this PC's PIN, pairings and all One-Click "
    'Favorites. Cannot be undone.';
const kPcKeepsCode = 'This PC keeps the same code.';

/// Build 44: the cleanup's log, outside the copy (see src/pca_uninstall.rs).
const kPcCleanupLog = 'PCAlways-cleanup.log';

/// Build 44: one line in %TEMP%\PCAlways-cleanup.log; never fails.
void pcCleanupLog(String msg) {
  try {
    File('${Directory.systemTemp.path}${Platform.pathSeparator}$kPcCleanupLog')
        .writeAsStringSync('${DateTime.now()} [flutter] $msg\r\n',
            mode: FileMode.append, flush: true);
  } catch (_) {}
}

/// What the removal reported: whether it ran, and the settings folders
/// still there (only when the box was ticked).
class PcUninstallResult {
  const PcUninstallResult({required this.ok, this.left = const []});
  final bool ok;
  final List<String> left;

  static PcUninstallResult parse(String json) {
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      return PcUninstallResult(
        ok: m['ok'] == true,
        left: [for (final p in (m['left'] as List? ?? [])) p.toString()],
      );
    } catch (_) {
      return const PcUninstallResult(ok: false);
    }
  }
}

/// The window: the installer's title strip over [PcUninstallBody].
class PcUninstallPage extends StatefulWidget {
  const PcUninstallPage({Key? key}) : super(key: key);

  @override
  State<PcUninstallPage> createState() => _PcUninstallPageState();
}

class _PcUninstallPageState extends State<PcUninstallPage> {
  final tabController = DesktopTabController(tabType: DesktopTabType.main);

  /// Build 44: true while Uninstall runs; the title strip's X then does
  /// nothing.
  final _busy = ValueNotifier<bool>(false);

  _PcUninstallPageState() {
    Get.put<DesktopTabController>(tabController);
    const label = 'uninstall';
    tabController.add(TabInfo(
        key: label,
        label: label,
        closable: false,
        page: PcUninstallBody(
          key: const ValueKey(label),
          msi: bind.mainGetCommonSync(key: 'pca-uninstall-msi') == 'true',
          onUninstall: (wipe) async => PcUninstallResult.parse(await bind
              .mainGetCommon(key: 'pca-uninstall:${wipe ? 'Y' : 'N'}')),
          onClose: () => _close('Close button'),
          onWindowClosed: () => _close('window X or Alt+F4'),
          busy: _busy,
        )));
  }

  /// The temp copy removes itself after this exits; `source` (how the
  /// screen was closed) goes in %TEMP%\PCAlways-cleanup.log.
  static Future<void> _close(String source) async {
    try {
      await bind.mainGetCommon(key: 'pca-uninstall-cleanup:$source');
    } catch (e) {
      // Build 44: never silent.
      pcCleanupLog('close from $source: cleanup call failed: $e');
    }
    exit(0);
  }

  @override
  void dispose() {
    super.dispose();
    Get.delete<DesktopTabController>();
  }

  @override
  Widget build(BuildContext context) {
    return DragToResizeArea(
      resizeEdgeSize: stateGlobal.resizeEdgeSize.value,
      enableResizeEdges: windowManagerEnableResizeEdges,
      child: Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: DesktopTab(
              controller: tabController,
              onWindowCloseButton: () async => !_busy.value)),
    );
  }
}

/// The screen's content: options, then the result.
class PcUninstallBody extends StatefulWidget {
  const PcUninstallBody(
      {Key? key,
      required this.onUninstall,
      required this.onClose,
      this.onWindowClosed,
      this.busy,
      this.msi = false})
      : super(key: key);

  final Future<PcUninstallResult> Function(bool wipe) onUninstall;

  /// The Close and Cancel buttons.
  final VoidCallback onClose;

  /// Build 44: the window's X or Alt+F4 (defaults to [onClose]); ignored
  /// while Uninstall runs.
  final VoidCallback? onWindowClosed;

  /// Build 44: kept true while Uninstall runs.
  final ValueNotifier<bool>? busy;

  /// An MSI install: no tick box (its removal never wipes).
  final bool msi;

  @override
  State<PcUninstallBody> createState() => _PcUninstallBodyState();
}

class _PcUninstallBodyState extends State<PcUninstallBody> with WindowListener {
  bool _wipe = false;
  bool _busy = false;
  bool _failed = false;
  PcUninstallResult? _result;

  static final _buttonStyle = OutlinedButton.styleFrom(
    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
    padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
  );

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() {
    if (_busy) {
      // Build 44: Alt+F4 while Uninstall runs: the tab bar hides the window
      // on any close; show it again, the screen stays.
      Future.delayed(const Duration(milliseconds: 300), _showAgain);
      return;
    }
    (widget.onWindowClosed ?? widget.onClose)();
  }

  static Future<void> _showAgain() async {
    try {
      await windowManager.show();
    } catch (_) {}
  }

  void _setBusy(bool v) {
    _busy = v;
    widget.busy?.value = v;
  }

  Future<void> _uninstall() async {
    setState(() {
      _setBusy(true);
      _failed = false;
    });
    final r = await widget.onUninstall(_wipe && !widget.msi);
    if (!mounted) return;
    setState(() {
      _setBusy(false);
      if (r.ok) {
        _result = r;
      } else {
        _failed = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const em = 13.0;
    final r = _result;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: PcInstallCentred(
        top: kPcCaptionHeight,
        child: (r == null ? _options(context) : _done(context, r))
            .paddingSymmetric(horizontal: 4 * em, vertical: 3 * em),
      ),
    );
  }

  Widget _options(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Uninstall PC Always',
            style: Theme.of(context).textTheme.headlineMedium),
        Text('PC Always will be removed from this PC.',
                style: Theme.of(context).textTheme.bodyMedium)
            .marginOnly(top: 8),
        if (!widget.msi)
          Tooltip(
            message: kPcWipeTooltip,
            child: InkWell(
              key: const ValueKey('pc-wipe'),
              borderRadius: BorderRadius.circular(6),
              onTap: _busy ? null : () => setState(() => _wipe = !_wipe),
              child: Row(children: [
                Checkbox(
                  visualDensity:
                      const VisualDensity(horizontal: -4, vertical: -4),
                  value: _wipe,
                  onChanged:
                      _busy ? null : (v) => setState(() => _wipe = v == true),
                ).marginOnly(right: 8),
                const Expanded(child: Text(kPcWipeLabel)),
              ]).paddingSymmetric(vertical: 4),
            ),
          ).marginOnly(top: 22),
        if (_failed)
          Text("Uninstall didn't run. Try again.",
                  style: TextStyle(color: Theme.of(context).colorScheme.error))
              .marginOnly(top: 14),
        Row(children: [
          Expanded(
              child: _busy
                  ? const LinearProgressIndicator().marginOnly(right: 10)
                  : const SizedBox.shrink()),
          OutlinedButton.icon(
            icon: const Icon(Icons.close_rounded, size: 16),
            label: const Text('Cancel'),
            onPressed: _busy ? null : widget.onClose,
            style: _buttonStyle,
          ).marginOnly(right: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Uninstall'),
            onPressed: _busy ? null : _uninstall,
            style: _buttonStyle,
          ),
        ]).marginOnly(top: 44),
      ],
    );
  }

  Widget _done(BuildContext context, PcUninstallResult r) {
    final partial = r.left.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('PC Always was uninstalled',
            style: Theme.of(context).textTheme.headlineMedium),
        if (partial) ...[
          Row(children: [
            const Icon(Icons.warning_amber_rounded,
                size: 16, color: Color(0xFFFFB347)),
            const Text('Some files could not be removed:',
                    style: TextStyle(color: Color(0xFFFFB347)))
                .marginOnly(left: 6),
          ]).marginOnly(top: 10),
          for (final p in r.left)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SelectableText(p,
                  style: const TextStyle(fontFamily: 'Consolas', fontSize: 13)),
            ).marginOnly(top: 8),
          const Text('Restart this PC, then delete this folder, or install PC '
                  'Always again and uninstall with "$kPcWipeLabel" ticked.')
              .marginOnly(top: 14),
        ] else
          Text(_wipe
                  ? 'All settings were removed. A new install starts fresh.'
                  : 'Your settings were kept for a reinstall.')
              .marginOnly(top: 10),
        if (_wipe) const Text(kPcKeepsCode).marginOnly(top: 6),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          ElevatedButton(
            onPressed: widget.onClose,
            style: _buttonStyle,
            child: const Text('Close'),
          ),
        ]).marginOnly(top: 44),
      ],
    );
  }
}
