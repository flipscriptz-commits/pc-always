// main window right pane

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/widgets/connection_page_title.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_hbb/models/peer_model.dart';

import '../../common.dart';
import '../../common/formatter/id_formatter.dart';
import '../../common/widgets/peer_tab_page.dart';
import '../../common/widgets/autocomplete.dart';
import '../../models/platform_model.dart';
import '../../desktop/widgets/material_mod_popup_menu.dart' as mod_menu;
import '../../desktop/widgets/pc_always_widgets.dart';
import '../../desktop/widgets/pc_skin.dart';

class OnlineStatusWidget extends StatefulWidget {
  const OnlineStatusWidget({Key? key, this.onSvcStatusChanged})
      : super(key: key);

  final VoidCallback? onSvcStatusChanged;

  @override
  State<OnlineStatusWidget> createState() => _OnlineStatusWidgetState();
}

/// State for the connection page.
class _OnlineStatusWidgetState extends State<OnlineStatusWidget> {
  final _svcStopped = Get.find<RxBool>(tag: 'stop-service');
  final _svcIsUsingPublicServer = true.obs;
  Timer? _updateTimer;

  double get em => 14.0;
  double? get height => bind.isIncomingOnly() ? null : em * 3;

  void onUsePublicServerGuide() {
    const url = "https://rustdesk.com/pricing";
    canLaunchUrlString(url).then((can) {
      if (can) {
        launchUrlString(url);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _updateTimer = periodic_immediate(Duration(seconds: 1), () async {
      updateStatus();
    });
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isIncomingOnly = bind.isIncomingOnly();
    startServiceWidget() => Offstage(
          offstage: !_svcStopped.value,
          child: InkWell(
                  onTap: () async {
                    await start_service(true);
                  },
                  child: Text(translate("Start service"),
                      style: TextStyle(
                          decoration: TextDecoration.underline, fontSize: em)))
              .marginOnly(left: em),
        );

    setupServerWidget() => Flexible(
          child: Offstage(
            offstage: !(!_svcStopped.value &&
                stateGlobal.svcStatus.value == SvcStatus.ready &&
                _svcIsUsingPublicServer.value),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(', ', style: TextStyle(fontSize: em)),
                Flexible(
                  child: InkWell(
                    onTap: onUsePublicServerGuide,
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            translate('setup_server_tip'),
                            style: TextStyle(
                                decoration: TextDecoration.underline,
                                fontSize: em),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              ],
            ),
          ),
        );

    basicWidget() => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              height: 8,
              width: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: _svcStopped.value ||
                        stateGlobal.svcStatus.value == SvcStatus.connecting
                    ? kColorWarn
                    : (stateGlobal.svcStatus.value == SvcStatus.ready
                        ? Color.fromARGB(255, 50, 190, 166)
                        : Color.fromARGB(255, 224, 79, 95)),
              ),
            ).marginSymmetric(horizontal: em),
            Container(
              width: isIncomingOnly ? 226 : null,
              child: _buildConnStatusMsg(),
            ),
            // stop
            if (!isIncomingOnly) startServiceWidget(),
            // ready && public
            // No need to show the guide if is custom client.
            if (!isIncomingOnly) setupServerWidget(),
          ],
        );

    return Container(
      height: height,
      child: Obx(() => isIncomingOnly
          ? Column(
              children: [
                basicWidget(),
                Align(
                        child: startServiceWidget(),
                        alignment: Alignment.centerLeft)
                    .marginOnly(top: 2.0, left: 22.0),
              ],
            )
          : basicWidget()),
    ).paddingOnly(right: isIncomingOnly ? 8 : 0);
  }

  _buildConnStatusMsg() {
    widget.onSvcStatusChanged?.call();
    return Text(
      _svcStopped.value
          ? translate("Service is not running")
          : stateGlobal.svcStatus.value == SvcStatus.connecting
              ? translate("connecting_status")
              : stateGlobal.svcStatus.value == SvcStatus.notReady
                  ? translate("not_ready_status")
                  : translate('Ready'),
      style: TextStyle(fontSize: em),
    );
  }

  updateStatus() async {
    final status =
        jsonDecode(await bind.mainGetConnectStatus()) as Map<String, dynamic>;
    final statusNum = status['status_num'] as int;
    if (statusNum == 0) {
      stateGlobal.svcStatus.value = SvcStatus.connecting;
    } else if (statusNum == -1) {
      stateGlobal.svcStatus.value = SvcStatus.notReady;
    } else if (statusNum == 1) {
      stateGlobal.svcStatus.value = SvcStatus.ready;
    } else {
      stateGlobal.svcStatus.value = SvcStatus.notReady;
    }
    _svcIsUsingPublicServer.value = await bind.mainIsUsingPublicServer();
    try {
      stateGlobal.videoConnCount.value = status['video_conn_count'] as int;
    } catch (_) {}
    try {
      stateGlobal.unencryptedVideoConnCount.value =
          status['unencrypted_video_conn_count'] as int;
    } catch (_) {}
  }
}

/// Connection page for connecting to a remote peer.
class ConnectionPage extends StatefulWidget {
  const ConnectionPage(
      {Key? key,
      this.belowConnect,
      this.showPeers,
      this.peersTopInset = 0,
      this.pcTitleBarHeight = kPcCaptionHeight,
      this.onHelp})
      : super(key: key);

  /// The "?" in the code field opens Help.
  final VoidCallback? onHelp;

  /// PC Always layout: the title bar's height in this page's (scaled) pixels;
  /// the prompt cards sit in the gap between it and the code field.
  final double pcTitleBarHeight;

  /// When set, the PC Always home layout is used and this widget (help cards)
  /// is shown near the bottom. When null, the original layout is used.
  final Widget? belowConnect;

  /// PC Always layout: true shows "Recent & saved PCs" instead of the code field.
  final RxBool? showPeers;

  /// PC Always layout: space left at the top of the peers view for the header.
  final double peersTopInset;

  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

/// State for the connection page.
class _ConnectionPageState extends State<ConnectionPage>
    with SingleTickerProviderStateMixin, WindowListener {
  /// Controller for the id input bar.
  final _idController = IDTextEditingController();

  final RxBool _idInputFocused = false.obs;
  final FocusNode _idFocusNode = FocusNode();
  final TextEditingController _idEditingController = TextEditingController();

  String selectedConnectionType = 'Connect';

  bool isWindowMinimized = false;

  final AllPeersLoader _allPeersLoader = AllPeersLoader();

  // https://github.com/flutter/flutter/issues/157244
  Iterable<Peer> _autocompleteOpts = [];

  final _menuOpen = false.obs;

  /// PC Always layout: false = Home, true = recent & saved PCs.
  final RxBool _showPeers = false.obs;

  @override
  void initState() {
    super.initState();
    _allPeersLoader.init(setState);
    _idFocusNode.addListener(onFocusChanged);
    // PC Always layout: the field starts empty showing "Enter PC code" and is never
    // filled in automatically (no last-ID restore, nothing written on connect).
    if (widget.belowConnect != null) pcKeepCodeFieldEmpty = true;
    if (_idController.text.isEmpty && widget.belowConnect == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final lastRemoteId = await bind.mainGetLastRemoteId();
        if (lastRemoteId != _idController.id) {
          setState(() {
            _idController.id = lastRemoteId;
          });
        }
      });
    }
    Get.put<TextEditingController>(_idEditingController);
    Get.put<IDTextEditingController>(_idController);
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    _idController.dispose();
    windowManager.removeListener(this);
    _allPeersLoader.clear();
    _idFocusNode.removeListener(onFocusChanged);
    _idFocusNode.dispose();
    _idEditingController.dispose();
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.delete<IDTextEditingController>();
    }
    if (Get.isRegistered<TextEditingController>()) {
      Get.delete<TextEditingController>();
    }
    super.dispose();
  }

  /// PC Always: the code field starts empty every time the window opens
  /// (shown from the tray or closed to it); it never keeps the last code.
  void _pcClearCodeField() {
    if (widget.belowConnect == null || !mounted) return;
    _idController.clear();
    _idEditingController.clear();
  }

  @override
  void onWindowEvent(String eventName) {
    super.onWindowEvent(eventName);
    if (eventName == 'show' || eventName == 'hide' || eventName == 'close') {
      _pcClearCodeField();
    }
    if (eventName == 'minimize') {
      isWindowMinimized = true;
    } else if (eventName == 'maximize' || eventName == 'restore') {
      if (isWindowMinimized && isWindows) {
        // windows can't update when minimized.
        Get.forceAppUpdate();
      }
      isWindowMinimized = false;
    }
  }

  @override
  void onWindowEnterFullScreen() {
    // Remove edge border by setting the value to zero.
    stateGlobal.resizeEdgeSize.value = 0;
  }

  @override
  void onWindowLeaveFullScreen() {
    // Restore edge border to default edge size.
    stateGlobal.resizeEdgeSize.value = stateGlobal.isMaximized.isTrue
        ? kMaximizeEdgeSize
        : windowResizeEdgeSize;
  }

  @override
  void onWindowClose() {
    super.onWindowClose();
    bind.mainOnMainWindowClose();
  }

  void onFocusChanged() {
    _idInputFocused.value = _idFocusNode.hasFocus;
    if (_idFocusNode.hasFocus) {
      if (_allPeersLoader.needLoad) {
        _allPeersLoader.getAllPeers();
      }

      final textLength = _idEditingController.value.text.length;
      // Select all to facilitate removing text, just following the behavior of address input of chrome.
      _idEditingController.selection =
          TextSelection(baseOffset: 0, extentOffset: textLength);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOutgoingOnly = bind.isOutgoingOnly();
    if (widget.belowConnect != null) {
      return _buildPcAlwaysLayout(context, isOutgoingOnly);
    }
    return Column(
      children: [
        Expanded(
            child: Column(
          children: [
            Row(
              children: [
                Flexible(child: _buildRemoteIDTextField(context)),
              ],
            ).marginOnly(top: 22),
            SizedBox(height: 12),
            Divider().paddingOnly(right: 12),
            Expanded(child: PeerTabPage()),
          ],
        ).paddingOnly(left: 12.0)),
        if (!isOutgoingOnly) const Divider(height: 1),
        if (!isOutgoingOnly) OnlineStatusWidget()
      ],
    );
  }

  /// Callback for the connect button.
  /// Connects to the selected peer.
  void onConnect(
      {bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTerminal = false,
      bool isTcpTunneling = false}) {
    var id = _idController.id;
    // Connecting to itself never works: say so instead.
    if (pcIsOwnCode(id)) {
      pcShowNotice(kPcOwnCodeMessage);
      return;
    }
    connect(context, id,
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal,
        isTcpTunneling: isTcpTunneling);
  }

  MenuEntrySubMenu<String> _requestApprovalMenu(BuildContext context) {
    MenuEntryButton<String> action(String title,
            {bool isFileTransfer = false,
            bool isViewCamera = false,
            bool isTerminal = false,
            bool isTcpTunneling = false}) =>
        MenuEntryButton<String>(
          childBuilder: (style) => Text(translate(title), style: style),
          proc: () => pcIsOwnCode(_idController.id)
              ? pcShowNotice(kPcOwnCodeMessage)
              : connect(context, _idController.id,
                  loginMethod: 'request-approval',
                  isFileTransfer: isFileTransfer,
                  isViewCamera: isViewCamera,
                  isTerminal: isTerminal,
                  isTcpTunneling: isTcpTunneling),
          padding: EdgeInsets.symmetric(horizontal: kDesktopMenuPadding.left),
          dismissOnClicked: true,
        );

    return MenuEntrySubMenu<String>(
      text: translate('Request approval'),
      dismissParentOnCanceled: true,
      padding: EdgeInsets.symmetric(horizontal: kDesktopMenuPadding.left),
      arrowScale: MenuConfig.iconScale,
      entries: [
        action('Connect'),
        action('Transfer file', isFileTransfer: true),
        action('View camera', isViewCamera: true),
        action('${translate('Terminal')} (beta)', isTerminal: true),
        if (isDesktop) action('TCP tunneling', isTcpTunneling: true),
      ],
    );
  }

  /// UI for the remote ID TextField.
  /// Search for a peer.
  Widget _buildRemoteIDTextField(BuildContext context) {
    var w = Container(
      width: 320 + 20 * 2,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(13)),
          border: Border.all(color: Theme.of(context).colorScheme.background)),
      child: Ink(
        child: Column(
          children: [
            getConnectionPageTitle(context, false).marginOnly(bottom: 15),
            Row(
              children: [
                Expanded(child: _buildIdAutocomplete(context)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 13.0),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                SizedBox(
                  height: 28.0,
                  child: ElevatedButton(
                    onPressed: () {
                      onConnect();
                    },
                    child: Text(translate("Connect")),
                  ),
                ),
                const SizedBox(width: 8),
                _buildMoreMenuButton(context),
              ]),
            ),
          ],
        ),
      ),
    );
    return Container(
        constraints: const BoxConstraints(maxWidth: 600), child: w);
  }

  Widget _buildIdAutocomplete(BuildContext context) {
    return RawAutocomplete<Peer>(
      optionsBuilder: (TextEditingValue textEditingValue) {
        // PC Always: no suggestion dropdown under the code field; recent
        // PCs are in the gear panel's "Recent & saved PCs".
        if (widget.belowConnect != null) {
          _autocompleteOpts = const Iterable<Peer>.empty();
        } else if (textEditingValue.text == '') {
          _autocompleteOpts = const Iterable<Peer>.empty();
        } else if (_allPeersLoader.peers.isEmpty &&
            !_allPeersLoader.isPeersLoaded) {
          Peer emptyPeer = Peer(
            id: '',
            username: '',
            hostname: '',
            alias: '',
            platform: '',
            tags: [],
            hash: '',
            password: '',
            forceAlwaysRelay: false,
            rdpPort: '',
            rdpUsername: '',
            loginName: '',
            device_group_name: '',
            note: '',
          );
          _autocompleteOpts = [emptyPeer];
        } else {
          String textWithoutSpaces = textEditingValue.text.replaceAll(" ", "");
          if (int.tryParse(textWithoutSpaces) != null) {
            textEditingValue = TextEditingValue(
              text: textWithoutSpaces,
              selection: textEditingValue.selection,
            );
          }
          String textToFind = textEditingValue.text.toLowerCase();
          _autocompleteOpts = _allPeersLoader.peers
              .where((peer) =>
                  peer.id.toLowerCase().contains(textToFind) ||
                  peer.username.toLowerCase().contains(textToFind) ||
                  peer.hostname.toLowerCase().contains(textToFind) ||
                  peer.alias.toLowerCase().contains(textToFind))
              .toList();
          _allPeersLoader.queryOnlines(_autocompleteOpts);
        }
        return _autocompleteOpts;
      },
      focusNode: _idFocusNode,
      textEditingController: _idEditingController,
      fieldViewBuilder: (
        BuildContext context,
        TextEditingController fieldTextEditingController,
        FocusNode fieldFocusNode,
        VoidCallback onFieldSubmitted,
      ) {
        updateTextAndPreserveSelection(
            fieldTextEditingController, _idController.text);
        final pc = widget.belowConnect != null;
        // Only the original layout's field reads _idInputFocused (its
        // hint). An Obx that reads no observable throws, so the PC Always
        // field is built without one.
        Widget buildField({bool hideCaret = false}) => TextField(
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.visiblePassword,
              focusNode: fieldFocusNode,
              autofocus: pc,
              textAlign: pc ? TextAlign.center : TextAlign.start,
              style: pc
                  ? TextStyle(
                      fontFamily: kPcCodeFont,
                      fontFamilyFallback: kPcCodeFallback,
                      fontSize: 30 * kPcFieldScale,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 30 * kPcFieldScale * .14,
                      color: PcColors.strong,
                      // Build 38: a faint lift in the skin's colour.
                      shadows: [
                        Shadow(
                            color: PcColors.accent.withOpacity(.35),
                            blurRadius: 10),
                      ],
                    )
                  : const TextStyle(
                      fontFamily: 'WorkSans',
                      fontSize: 22,
                      height: 1.4,
                    ),
              maxLines: 1,
              cursorColor: pc
                  ? (hideCaret ? Colors.transparent : PcColors.accent)
                  : Theme.of(context).textTheme.titleLarge?.color,
              decoration: pc
                  ? InputDecoration(
                      filled: false,
                      counterText: '',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      // "Enter PC code" is drawn by _buildPcCodeField.
                      // Room for a 10-digit code within the 364px
                      // column; little below, so the digits and
                      // "Enter PC code" sit just above the line.
                      contentPadding: const EdgeInsets.fromLTRB(
                          34 * kPcFieldScale,
                          12 * kPcFieldScale,
                          34 * kPcFieldScale,
                          kPcFieldBottomPad))
                  : InputDecoration(
                      filled: false,
                      counterText: '',
                      hintText: _idInputFocused.value
                          ? null
                          : translate('Enter Remote ID'),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 13)),
              controller: fieldTextEditingController,
              inputFormatters: [
                if (pc) const _PcPastedCode(),
                IDTextInputFormatter()
              ],
              onChanged: (v) {
                _idController.id = v;
              },
              onSubmitted: (_) {
                onConnect();
              },
            ).workaroundFreezeLinuxMint();
        return pc
            ? ValueListenableBuilder<TextEditingValue>(
                valueListenable: fieldTextEditingController,
                builder: (context, value, _) =>
                    buildField(hideCaret: value.text.isEmpty))
            : Obx(buildField);
      },
      onSelected: (option) {
        setState(() {
          _idController.id = option.id;
          FocusScope.of(context).unfocus();
        });
      },
      optionsViewBuilder: (BuildContext context,
          AutocompleteOnSelected<Peer> onSelected, Iterable<Peer> options) {
        options = _autocompleteOpts;
        double maxHeight = options.length * 50;
        if (options.length == 1) {
          maxHeight = 52;
        } else if (options.length == 3) {
          maxHeight = 146;
        } else if (options.length == 4) {
          maxHeight = 193;
        }
        maxHeight = maxHeight.clamp(0, 200);

        return Align(
          alignment: Alignment.topLeft,
          child: Container(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 5,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Material(
                    elevation: 4,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: maxHeight,
                        maxWidth: 319,
                      ),
                      child: _allPeersLoader.peers.isEmpty &&
                              !_allPeersLoader.isPeersLoaded
                          ? Container(
                              height: 80,
                              child: Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ))
                          : Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: ListView(
                                children: options
                                    .map((peer) => AutocompletePeerTile(
                                        onSelect: () => onSelected(peer),
                                        peer: peer))
                                    .toList(),
                              ),
                            ),
                    ),
                  ))),
        );
      },
    );
  }

  Widget _buildMoreMenuButton(BuildContext context, {double size = 28.0}) {
    return Container(
      height: size,
      width: size,
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: StatefulBuilder(
          builder: (context, setState) {
            var offset = Offset(0, 0);
            return Obx(() => InkWell(
                  child: _menuOpen.value
                      ? Transform.rotate(
                          angle: pi,
                          child: Icon(IconFont.more, size: 14),
                        )
                      : Icon(IconFont.more, size: 14),
                  onTapDown: (e) {
                    offset = e.globalPosition;
                  },
                  onTap: () async {
                    _menuOpen.value = true;
                    final x = offset.dx;
                    final y = offset.dy;
                    await mod_menu
                        .showMenu(
                      context: context,
                      position: RelativeRect.fromLTRB(x, y, x, y),
                      items: [
                        (
                          'Transfer file',
                          () => onConnect(isFileTransfer: true)
                        ),
                        ('View camera', () => onConnect(isViewCamera: true)),
                        (
                          '${translate('Terminal')} (beta)',
                          () => onConnect(isTerminal: true)
                        ),
                        // `connect` routes this through the
                        // desktop path only; the peer card gates
                        // it the same way.
                        if (isDesktop)
                          (
                            'TCP tunneling',
                            () => onConnect(isTcpTunneling: true)
                          ),
                      ]
                          .map<MenuEntryBase<String>>(
                              (e) => MenuEntryButton<String>(
                                    childBuilder: (TextStyle? style) => Text(
                                      translate(e.$1),
                                      style: style,
                                    ),
                                    proc: () => e.$2(),
                                    padding: EdgeInsets.symmetric(
                                        horizontal: kDesktopMenuPadding.left),
                                    dismissOnClicked: true,
                                  ))
                          .followedBy([
                            MenuEntryDivider<String>(),
                            _requestApprovalMenu(context),
                          ])
                          .map((e) => e.build(
                              context,
                              MenuConfig(
                                  commonColor: CustomPopupMenuTheme.commonColor,
                                  height: CustomPopupMenuTheme.height,
                                  dividerHeight:
                                      CustomPopupMenuTheme.dividerHeight)))
                          .expand((i) => i)
                          .toList(),
                      elevation: 8,
                    )
                        .then((_) {
                      _menuOpen.value = false;
                    });
                  },
                ));
          },
        ),
      ),
    );
  }

  RxBool get _peersView => widget.showPeers ?? _showPeers;

  Widget _buildPcAlwaysLayout(BuildContext context, bool isOutgoingOnly) {
    // Code field + Connect, centred; help cards (install, update, permissions) near the bottom.
    final home = Stack(
      children: [
        // Field and Connect centred in the window (the home screen has no
        // title bar, so its body is the whole window).
        // Build 38: the block sits lower, its centre 10% of the window's
        // height below the middle, filling the empty lower middle.
        LayoutBuilder(
          builder: (context, c) => Padding(
            padding: EdgeInsets.only(
                top: max(0.0, c.maxHeight * kPcColumnDrop * 2 - 2 * kPcColumnLift)),
            child: Center(
              // Scaled down evenly in small windows (see pcHomeBlockScale).
              child: Transform.scale(
                scale: pcHomeBlockScale(c.biggest),
                child: SizedBox(
                  // Wide enough for the Connect key (wider than the field)
                  // with the "?" right of it.
                  width: kPcHomeBlockWidth,
                  child: Column(
                    key: pcHomeColumnKey,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: SizedBox(
                            width: kPcHomeColumnWidth,
                            child: _buildPcCodeField(context)),
                      ),
                      const SizedBox(height: 8),
                      // The Connect row: Connect centred and "?" at the right end,
                      // just past the key.
                      // Not clipped: the key's glow and shadow fade out past it.
                      Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            PcConnectButton(onPressed: () => onConnect()),
                            if (widget.onHelp != null)
                              Positioned(
                                right: 0,
                                top: 0,
                                bottom: 0,
                                child: Center(child: _buildPcHelpIcon()),
                              ),
                          ]),
                      // "Your code" is in the bottom-right corner (build 38).
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        // The prompt cards (install, update, permissions): centred in the
        // gap between the title bar and the code field, over the page, so
        // nothing moves when one shows or goes.
        Positioned.fill(
          child: PcCardsSlot(
            top: widget.pcTitleBarHeight,
            child: SizedBox(
                key: pcHomeCardsKey, width: 420, child: widget.belowConnect!),
          ),
        ),
        // Keeps the service status polling running; the visible status is drawn by the home page.
        if (!isOutgoingOnly) Offstage(child: OnlineStatusWidget()),
      ],
    );
    final peers = Padding(
      padding: EdgeInsets.only(top: widget.peersTopInset, left: 12, right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            TextButton.icon(
              onPressed: () => _peersView.value = false,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(translate('Back')),
              style: TextButton.styleFrom(foregroundColor: PcColors.text),
            ),
            const SizedBox(width: 8),
            Text('Recent & saved PCs',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: PcColors.strong)),
          ]),
          const SizedBox(height: 6),
          Expanded(child: PeerTabPage()),
        ],
      ),
    );
    return Obx(() => IndexedStack(
          index: _peersView.value ? 1 : 0,
          children: [home, peers],
        ));
  }

  /// The code field: the digits and the line under them. A click anywhere
  /// in the box, line included, focuses the field.
  Widget _buildPcCodeField(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _idFocusNode.requestFocus(),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: _buildPcCodeFieldBox(context),
      ),
    );
  }

  Widget _buildPcCodeFieldBox(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            _buildIdAutocomplete(context),
            Positioned.fill(child: _buildPcFieldOverlay()),
          ],
        ),
        const SizedBox(height: 2),
        Obx(() => PcTaperedLine(
              focused: _idInputFocused.value,
              shimmer: true,
            )),
      ],
    );
  }

  /// The field's own icons: a link icon on the left and a "?" on the right
  /// that opens Help; "Enter PC code" centred while the field is empty.
  Widget _buildPcFieldOverlay() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _idEditingController,
      builder: (context, value, _) => Obx(() {
        final focused = _idInputFocused.value;
        return Stack(children: [
          if (value.text.isEmpty)
            // Just above the line, level with the digits; shrinks in a
            // narrow field. Hovering it says "Remote computer" (below it,
            // past the line); clicks still go through to the field.
            Positioned(
              left: 30 * kPcFieldScale + kPcHintNudge,
              right: 30 * kPcFieldScale - kPcHintNudge,
              bottom: kPcTitleBottom,
              height: kPcTitleRowHeight,
              child: Center(
                child: PcSideTooltip(
                  message: kPcRemoteTip,
                  opaque: false,
                  targetAnchor: Alignment.bottomCenter,
                  followerAnchor: Alignment.topCenter,
                  offset: const Offset(0, kPcRemoteTipGap),
                  fontSize: 14,
                  child: IgnorePointer(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      // While focused: a blinking cursor just before it (the
                      // field's own cursor shows once typing starts).
                      child: Stack(clipBehavior: Clip.none, children: [
                        // Build 38: in the Connect label's Michroma, in
                        // capitals, silver-white with a soft glow in the
                        // skin's colour (the typed digits keep their font).
                        Text(kPcHintText,
                            style: pcHintStyle().copyWith(
                              shadows: [
                                Shadow(
                                    color: PcColors.accent.withOpacity(.45),
                                    blurRadius: 10),
                              ],
                            )),
                        if (focused)
                          const Positioned(
                              left: -9,
                              top: 1,
                              bottom: 1,
                              child: _PcBlinkCaret()),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          // The link icon (same size and colour), just left of "Enter PC
          // code" (build 38; it was at the left end of the line), 9 px from
          // the text, level with it; once digits are typed, just left of
          // them. Its hover line and click (cursor in the box) are kept. Not
          // under IgnorePointer, so hover reaches it; the rest of the box
          // keeps its clicks.
          LayoutBuilder(builder: (context, box) {
            // While the blinking cursor shows just before "Enter PC code"
            // (focused, nothing typed), the gap is kept from the cursor.
            final caret = focused && value.text.isEmpty ? 9.0 : 0.0;
            final left = _pcTextLeft(box.maxWidth, value.text) -
                caret -
                kPcLinkGap -
                kPcLinkIconSize;
            return Stack(children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 120),
                left: max(0.0, left),
                bottom: kPcTitleBottom,
                height: kPcTitleRowHeight,
                width: kPcLinkIconSize,
                child: Center(
                    child: PcLinkIcon(
                        focused: focused,
                        onTap: () => _idFocusNode.requestFocus())),
              ),
            ]);
          }),
        ]);
      }),
    );
  }

  /// Where the centred text in the code box starts, in a box [width] wide:
  /// "Enter PC code" while [typed] is empty (shrunk to fit, as drawn),
  /// otherwise the typed digits.
  double _pcTextLeft(double width, String typed) {
    final empty = typed.isEmpty;
    final p = TextPainter(
        text: TextSpan(
            text: empty ? kPcHintText : typed,
            style: empty
                ? pcHintStyle()
                : const TextStyle(
                    fontFamily: kPcCodeFont,
                    fontFamilyFallback: kPcCodeFallback,
                    fontSize: 30 * kPcFieldScale,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 30 * kPcFieldScale * .14)),
        textDirection: TextDirection.ltr,
        maxLines: 1)
      ..layout();
    final room = width - (empty ? 2 * 30 * kPcFieldScale : 2 * 34 * kPcFieldScale);
    final w = min(p.width, max(0.0, room));
    return (width - w) / 2 + (empty ? kPcHintNudge : 0);
  }

  Widget _buildPcHelpIcon() {
    // One short line on hover; a click opens the full Help page.
    return Tooltip(
      message: 'Where do I find the PC code? Click for help.',
      waitDuration: const Duration(milliseconds: 400),
      textStyle: TextStyle(
          fontFamily: kPcUiFont, fontSize: 12.5, color: PcColors.text),
      decoration: BoxDecoration(
        color: PcSkin.current.bar,
        border: Border.all(color: PcColors.accent.withOpacity(.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: widget.onHelp,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: PcHoverIcon(
                icon: Icons.help_outline_rounded,
                size: 20,
                color: PcColors.soft),
          ),
        ),
      ),
    );
  }
}

/// The hint in the empty code box (build 38: capitals, in the Connect
/// label's font; sized so it and the link icon stay within the key's width).
const kPcHintText = 'ENTER PC CODE';
const double kPcHintSize = 17;

/// The hint sits this far right of the box's centre (build 38: 8 px); the
/// link icon keeps its gap to it.
const double kPcHintNudge = 8;
TextStyle pcHintStyle() => TextStyle(
      fontFamily: kPcConnectFont,
      fontSize: kPcHintSize,
      fontWeight: FontWeight.w400,
      letterSpacing: kPcHintSize * .08,
      color: Color.lerp(const Color(0xFFD9DEE6), Colors.white, .35),
    );

/// The link icon beside "Enter PC code": its width and its gap to the text.
const double kPcLinkIconSize = 21 * kPcFieldScale;
const double kPcLinkGap = 9;

/// Space under the digits inside the field.
const double kPcFieldBottomPad = 2;

/// "Enter PC code" and the link icon: their row's height and its distance
/// from the bottom of the field, so the title sits just above the line,
/// level with the digits.
const double kPcTitleRowHeight = 28 * kPcFieldScale;
const double kPcTitleBottom = 1;

/// Hover line under "Enter PC code", and how far below the title it starts
/// (past the line under the field, never over the box).
const kPcRemoteTip = 'Remote computer';
const double kPcRemoteTipGap = 14;

/// A blinking text cursor (the field's own one is hidden while it is empty).
class _PcBlinkCaret extends StatefulWidget {
  const _PcBlinkCaret();

  @override
  State<_PcBlinkCaret> createState() => _PcBlinkCaretState();
}

class _PcBlinkCaretState extends State<_PcBlinkCaret> {
  bool _on = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 530),
        (_) => mounted ? setState(() => _on = !_on) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Opacity(
      opacity: _on ? 1 : 0, child: Container(width: 2, color: PcColors.accent));
}

/// A pasted PC code keeps only its digits when it was copied with dashes,
/// dots or a label (e.g. "***REMOVED***", "Your code: ***REMOVED***"), so it
/// connects as typed. Typing is not changed.
class _PcPastedCode extends TextInputFormatter {
  const _PcPastedCode();

  static final _nonDigit = RegExp(r'[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final added = newValue.text.length - oldValue.text.length;
    if (added < 2) return newValue;
    final digits = newValue.text.replaceAll(_nonDigit, '');
    if (digits == newValue.text.replaceAll(RegExp(r'\s'), '') ||
        digits.length < 9 ||
        digits.length > 10) {
      return newValue;
    }
    return TextEditingValue(
        text: digits,
        selection: TextSelection.collapsed(offset: digits.length));
  }
}
