import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/install_directory_confirmation.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:path/path.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_hbb/desktop/widgets/pc_room.dart' show pcMarkFreshInstall;
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart' show kPcCaptionHeight;

/// Build 40: the installer's pages (options and Updating), centred top to
/// bottom in the window below the title strip (the options page sat at the
/// top). When taller than that (More options open in a short window) the
/// page scrolls instead.
class PcInstallCentred extends StatelessWidget {
  const PcInstallCentred({Key? key, this.top = 0, required this.child})
      : super(key: key);

  /// The title strip's height: the page lies under it (see PcCaptionStrip).
  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          padding: EdgeInsets.only(top: top),
          child: ConstrainedBox(
            constraints:
                BoxConstraints(minHeight: (c.maxHeight - top).clamp(0, c.maxHeight)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [child],
            ),
          ),
        ),
      );
}

/// The "Updating PC Always" screen's content (shown over an older install
/// instead of the options page), laid in [PcInstallCentred].
class PcInstallUpdatingBody extends StatelessWidget {
  const PcInstallUpdatingBody({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Updating PC Always',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 22),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: const LinearProgressIndicator(minHeight: 6),
            ),
            const SizedBox(height: 14),
            Text(
                'Your code, PC PIN and favorites stay as they are. PC Always '
                "opens by itself when it's done.",
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ).paddingSymmetric(horizontal: 32),
    );
  }
}

/// The installer's licence link: PC Always is AGPL-3.0 free software.
const kPcLicenceUrl =
    'https://***REMOVED***/blob/master/LICENCE';

class InstallPage extends StatefulWidget {
  const InstallPage({Key? key}) : super(key: key);

  @override
  State<InstallPage> createState() => _InstallPageState();
}

class _InstallPageState extends State<InstallPage> {
  final tabController = DesktopTabController(tabType: DesktopTabType.main);

  _InstallPageState() {
    Get.put<DesktopTabController>(tabController);
    const label = "install";
    tabController.add(TabInfo(
        key: label,
        label: label,
        closable: false,
        page: _InstallPageBody(
          key: const ValueKey(label),
        )));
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
      child: Container(
        child: Scaffold(
            backgroundColor: Theme.of(context).colorScheme.background,
            body: DesktopTab(controller: tabController)),
      ),
    );
  }
}

class _InstallPageBody extends StatefulWidget {
  const _InstallPageBody({Key? key}) : super(key: key);

  @override
  State<_InstallPageBody> createState() => _InstallPageBodyState();
}

class _InstallPageBodyState extends State<_InstallPageBody>
    with WindowListener {
  static const _printerStatusTimeout = Duration(seconds: 5);

  late final TextEditingController controller;
  final RxBool startmenu = true.obs;
  final RxBool desktopicon = true.obs;
  final RxBool printer = false.obs;
  final RxBool launchApp = true.obs;

  /// PC Always: the four checkboxes sit under a collapsed "More options".
  final RxBool showMore = false.obs;
  final RxBool showProgress = false.obs;
  final RxBool btnEnabled = true.obs;
  final RxBool cancelEnabled = true.obs;

  /// PC Always: an older PC Always is installed here. No options page: it
  /// shows "Updating PC Always" with a progress bar and updates at once, in
  /// the same folder with the same options (the code, PIN, favorites and
  /// pairings are kept by the install), then opens the home window.
  final bool upgrade =
      bind.mainIsInstalled() && bind.mainIsInstalledLowerVersion();

  // todo move to theme.
  final buttonStyle = OutlinedButton.styleFrom(
    textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
    padding: EdgeInsets.symmetric(vertical: 15, horizontal: 12),
  );

  _InstallPageBodyState() {
    controller = TextEditingController(text: bind.installInstallPath());
    final installOptions = jsonDecode(bind.installInstallOptions());
    startmenu.value = installOptions['STARTMENUSHORTCUTS'] != '0';
    desktopicon.value = installOptions['DESKTOPSHORTCUTS'] != '0';
    printer.value = installOptions['PRINTER'] == '1';
  }

  Future<void> _loadPrinterStatus() async {
    btnEnabled.value = false;
    showProgress.value = true;
    try {
      final status = await bind
          .mainGetCommon(key: 'is-printer-installed')
          .timeout(_printerStatusTimeout);
      printer.value = status == 'true';
      if (status != 'true' && status != 'false') {
        debugPrint('Failed to check printer installation status: $status');
      }
    } catch (e) {
      printer.value = false;
      debugPrint('Failed to check printer installation status: $e');
    } finally {
      showProgress.value = false;
      btnEnabled.value = true;
    }
  }

  @override
  void initState() {
    windowManager.addListener(this);
    super.initState();
    if (upgrade) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _update());
      return;
    }
    if (printer.value) {
      _loadPrinterStatus();
    }
  }

  Future<void> _update() async {
    if (printer.value) await _loadPrinterStatus();
    if (!mounted) return;
    launchApp.value = true;
    _doInstall(controller.text);
  }

  Widget _buildUpdating(BuildContext context) {
    // Build 40: centred below the 46 px title strip that lies over the page.
    return const Scaffold(
      body: PcInstallCentred(
          top: kPcCaptionHeight, child: PcInstallUpdatingBody()),
    );
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() {
    gFFI.close();
    super.onWindowClose();
    windowManager.setPreventClose(false);
    windowManager.close();
  }

  InkWell Option(RxBool option, {String label = ''}) {
    return InkWell(
      // todo mouseCursor: "SystemMouseCursors.forbidden" or no cursor on btnEnabled == false
      borderRadius: BorderRadius.circular(6),
      onTap: () => btnEnabled.value ? option.value = !option.value : null,
      child: Row(
        children: [
          Obx(
            () => Checkbox(
              visualDensity: VisualDensity(horizontal: -4, vertical: -4),
              value: option.value,
              onChanged: (v) =>
                  btnEnabled.value ? option.value = !option.value : null,
            ).marginOnly(right: 8),
          ),
          Expanded(
            child: Text(translate(label)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (upgrade) return _buildUpdating(context);
    final double em = 13;
    return Scaffold(
        backgroundColor: null,
        body: PcInstallCentred(
          top: kPcCaptionHeight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Install PC Always',
                  style: Theme.of(context).textTheme.headlineMedium),
              Text('Install PC Always here so you can reach this PC from '
                      'anywhere.',
                      style: Theme.of(context).textTheme.bodyMedium)
                  .marginOnly(top: 8),
              Table(
                columnWidths: const {
                  0: IntrinsicColumnWidth(),
                  2: IntrinsicColumnWidth(),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      Text('Folder:').marginOnly(right: 10),
                      TextField(
                        controller: controller,
                        readOnly: true,
                        decoration: InputDecoration(
                          contentPadding: EdgeInsets.all(0.75 * em),
                        ),
                      ).workaroundFreezeLinuxMint().marginOnly(right: 10),
                      Obx(
                        () => OutlinedButton.icon(
                          icon: Icon(Icons.folder_outlined, size: 16),
                          onPressed:
                              btnEnabled.value ? selectInstallPath : null,
                          style: buttonStyle,
                          label: Text('Change folder'),
                        ),
                      ),
                    ],
                  ),
                  TableRow(
                    children: [
                      const SizedBox.shrink(),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: controller,
                        builder: (context, value, child) =>
                            InstallDirectoryWarning(directoryPath: value.text),
                      ).marginOnly(right: 10),
                      const SizedBox.shrink(),
                    ],
                  ),
                ],
              ).marginSymmetric(vertical: 2 * em),
              // PC Always: the options, folded away (defaults unchanged).
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => showMore.value = !showMore.value,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Obx(() => Icon(
                        showMore.value
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        size: 20)),
                    Text('More options').marginOnly(left: 4, right: 8),
                  ],
                ).paddingSymmetric(vertical: 4),
              ),
              Obx(() => showMore.value
                  ? Column(
                      children: [
                        Option(startmenu, label: 'Add to the Start menu')
                            .marginOnly(bottom: 7),
                        Option(desktopicon, label: 'Add a desktop icon')
                            .marginOnly(bottom: 7),
                        Option(printer, label: 'Add the PC Always printer')
                            .marginOnly(bottom: 7),
                        Option(launchApp, label: 'Open PC Always when done'),
                      ],
                    ).marginOnly(left: 24, top: 6)
                  : const SizedBox.shrink()),
              // PC Always: one short licence line.
              Row(
                children: [
                  Text('By installing, you accept the '),
                  InkWell(
                    hoverColor: Colors.transparent,
                    onTap: () => launchUrlString(kPcLicenceUrl),
                    child: Tooltip(
                      message: kPcLicenceUrl,
                      child: Text(
                        'license (AGPL-3.0)',
                        style: const TextStyle(
                            decoration: TextDecoration.underline),
                      ),
                    ),
                  ),
                  Text('.'),
                ],
              ).marginSymmetric(vertical: 2 * em),
              Row(
                children: [
                  Expanded(
                    // NOT use Offstage to wrap LinearProgressIndicator
                    child: Obx(() => showProgress.value
                        ? LinearProgressIndicator().marginOnly(right: 10)
                        : Offstage()),
                  ),
                  Obx(
                    () => OutlinedButton.icon(
                      icon: Icon(Icons.close_rounded, size: 16),
                      label: Text(translate('Cancel')),
                      onPressed: cancelEnabled.value
                          ? () => windowManager.close()
                          : null,
                      style: buttonStyle,
                    ).marginOnly(right: 10),
                  ),
                  Obx(
                    () => ElevatedButton.icon(
                      icon: Icon(Icons.done_rounded, size: 16),
                      label: Text('Install'),
                      onPressed: btnEnabled.value ? install : null,
                      style: buttonStyle,
                    ),
                  ),
                  Offstage(
                    offstage: bind.installShowRunWithoutInstall(),
                    child: Obx(
                      () => OutlinedButton.icon(
                        icon: Icon(Icons.screen_share_outlined, size: 16),
                        label: Text("Just run it, don't install"),
                        onPressed: btnEnabled.value
                            ? () => bind.installRunWithoutInstall()
                            : null,
                        style: buttonStyle,
                      ).marginOnly(left: 10),
                    ),
                  ),
                ],
              )
            ],
          ).paddingSymmetric(horizontal: 4 * em, vertical: 3 * em),
        ));
  }

  Future<void> install() async {
    if (!btnEnabled.value) return;
    final installPath = controller.text;
    do_install() => _doInstall(installPath);

    btnEnabled.value = false;
    try {
      final confirmed =
          await confirmInstallDirectory(this.context, targetPath: installPath);
      if (!mounted || !confirmed) return;
      do_install();
    } finally {
      if (mounted && !showProgress.value) btnEnabled.value = true;
    }
  }

  void _doInstall(String installPath) {
    btnEnabled.value = false;
    cancelEnabled.value = false;
    showProgress.value = true;
    String args = '';
    if (startmenu.value) args += ' startmenu';
    if (desktopicon.value) args += ' desktopicon';
    if (printer.value) args += ' printer';
    if (!launchApp.value) args += ' nolaunch';
    // A fresh install (not an update): the installed app's home window
    // opens compact the first time, whatever an earlier install left saved.
    if (!upgrade) pcMarkFreshInstall();
    bind.installInstallMe(options: args, path: installPath);
  }

  void selectInstallPath() async {
    String? install_path = await FilePicker.platform
        .getDirectoryPath(initialDirectory: controller.text);
    if (install_path != null) {
      controller.text = join(install_path, await bind.mainGetAppName());
    }
  }
}
