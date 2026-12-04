// main window right pane

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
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
      this.compact = false,
      this.bar = false,
      this.barLeftInset = 0,
      this.onHelp})
      : super(key: key);

  /// The "?" in the code field opens Help.
  final VoidCallback? onHelp;

  /// Compact and short: code field and Connect side by side in one row.
  final bool bar;

  /// Bar layout: the field row starts at least this far from the left (room
  /// for the key art).
  final double barLeftInset;

  /// PC Always layout in a small window: only the code field and Connect.
  final bool compact;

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
                Expanded(
                    child: _buildIdAutocomplete(context)),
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
                      String textWithoutSpaces =
                          textEditingValue.text.replaceAll(" ", "");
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
                              peer.username
                                  .toLowerCase()
                                  .contains(textToFind) ||
                              peer.hostname
                                  .toLowerCase()
                                  .contains(textToFind) ||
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
                                  fontSize: widget.compact ? 24 : 30,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing:
                                      (widget.compact ? 24 : 30) * .14,
                                  color: PcColors.strong,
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
                                  contentPadding: EdgeInsets.symmetric(
                                      // Room for a 10-digit code within the 360px column.
                                      horizontal: widget.compact ? 8 : 34,
                                      vertical: widget.compact ? 9 : 12))
                              : InputDecoration(
                                  filled: false,
                                  counterText: '',
                                  hintText: _idInputFocused.value
                                      ? null
                                      : translate('Enter Remote ID'),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 15, vertical: 13)),
                          controller: fieldTextEditingController,
                          inputFormatters: [IDTextInputFormatter()],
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
                      AutocompleteOnSelected<Peer> onSelected,
                      Iterable<Peer> options) {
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
                                          padding:
                                              const EdgeInsets.only(top: 5),
                                          child: ListView(
                                            children: options
                                                .map((peer) =>
                                                    AutocompletePeerTile(
                                                        onSelect: () =>
                                                            onSelected(peer),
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
                                    (
                                      'View camera',
                                      () => onConnect(isViewCamera: true)
                                    ),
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
                                            childBuilder: (TextStyle? style) =>
                                                Text(
                                              translate(e.$1),
                                              style: style,
                                            ),
                                            proc: () => e.$2(),
                                            padding: EdgeInsets.symmetric(
                                                horizontal:
                                                    kDesktopMenuPadding.left),
                                            dismissOnClicked: true,
                                          ))
                                      .followedBy([
                                        MenuEntryDivider<String>(),
                                        _requestApprovalMenu(context),
                                      ])
                                      .map((e) => e.build(
                                          context,
                                          MenuConfig(
                                              commonColor: CustomPopupMenuTheme
                                                  .commonColor,
                                              height:
                                                  CustomPopupMenuTheme.height,
                                              dividerHeight:
                                                  CustomPopupMenuTheme
                                                      .dividerHeight)))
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
    final home = widget.compact
        ? _buildPcCompactHome(context, isOutgoingOnly)
        : Stack(
      children: [
        // Field and Connect centred in the window (the home screen has no
        // title bar, so its body is the whole window).
        Center(
          child: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Same height as the code line below, so the field and the
                // Connect button stay exactly centred.
                const SizedBox(height: 10 + PcOwnCode.height),
                _buildPcCodeField(context, hint: true),
                const SizedBox(height: 8),
                PcConnectButton(onPressed: () => onConnect()),
                const SizedBox(height: 10),
                const PcOwnCode(),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 8,
          child: Center(
            child: SizedBox(width: 420, child: widget.belowConnect!),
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

  /// Small window: code field and Connect centred above the bottom bar.
  Widget _buildPcCompactHome(BuildContext context, bool isOutgoingOnly) {
    if (widget.bar) {
      return Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                widget.barLeftInset > 20 ? widget.barLeftInset : 20,
                0,
                20,
                kPcCompactBottomBar),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // "(remote computer)" under the field only when the bar
                    // window is tall and wide enough for it.
                    Expanded(
                      child: LayoutBuilder(builder: (context, c) {
                        final roomy = c.maxWidth >= 170 &&
                            MediaQuery.of(context).size.height -
                                    kPcCompactBottomBar >=
                                112;
                        return roomy
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Balances the hint, so the field stays
                                  // level with Connect.
                                  const SizedBox(height: _kPcRemoteHintHeight),
                                  _buildPcCodeField(context, hint: true),
                                ],
                              )
                            : _buildPcCodeField(context);
                      }),
                    ),
                    const SizedBox(width: 16),
                    PcConnectButton(onPressed: () => onConnect(), compact: true),
                  ],
                ),
              ),
            ),
          ),
          if (!isOutgoingOnly) Offstage(child: OnlineStatusWidget()),
        ],
      );
    }
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: kPcCompactBottomBar),
          child: Center(
            child: SizedBox(
              width: 290,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Same height as this PC's code below, so the field and
                  // Connect stay centred.
                  const SizedBox(height: 8 + PcOwnCode.height),
                  _buildPcCodeField(context, hint: true),
                  const SizedBox(height: 12),
                  PcConnectButton(onPressed: () => onConnect(), compact: true),
                  const SizedBox(height: 8),
                  const PcOwnCode(),
                ],
              ),
            ),
          ),
        ),
        if (!isOutgoingOnly) Offstage(child: OnlineStatusWidget()),
      ],
    );
  }

  /// "(remote computer)" right under the code digits, above the line: the
  /// code to type is the other PC's.
  Widget _buildPcRemoteHint() {
    return SizedBox(
      height: _kPcRemoteHintHeight,
      child: Align(
        alignment: Alignment.topCenter,
        child: Text('(remote computer)',
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: widget.compact ? 12.5 : 14,
                fontWeight: FontWeight.w500,
                color: PcColors.soft)),
      ),
    );
  }

  /// The code field: the digits, "(remote computer)" if [hint], the line.
  /// A click anywhere in the box, hint and line included, focuses the field.
  Widget _buildPcCodeField(BuildContext context, {bool hint = false}) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _idFocusNode.requestFocus(),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: _buildPcCodeFieldBox(context, hint: hint),
      ),
    );
  }

  Widget _buildPcCodeFieldBox(BuildContext context, {bool hint = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // How to get the code: only the ways this build really offers.
        Tooltip(
          message: kPcCodeHelp,
          waitDuration: const Duration(milliseconds: 500),
          preferBelow: true,
          textStyle: TextStyle(
              fontFamily: kPcUiFont,
              fontSize: 12.5,
              height: 1.45,
              color: PcColors.text),
          decoration: BoxDecoration(
            color: PcSkin.current.bar,
            border: Border.all(color: PcColors.accent.withOpacity(.5)),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Stack(
            children: [
              _buildIdAutocomplete(context),
              Positioned.fill(child: _buildPcFieldOverlay()),
            ],
          ),
        ),
        if (hint)
          // Pulled up under the digits (the field has its own padding).
          // Clicks go through it to the field: it used to swallow them, so
          // the lower part of the box did nothing.
          IgnorePointer(
            child: Transform.translate(
                offset: Offset(0, widget.compact ? -6 : -9),
                child: _buildPcRemoteHint()),
          )
        else
          const SizedBox(height: 2),
        Obx(() => PcTaperedLine(
              focused: _idInputFocused.value,
              shimmer: !widget.compact,
            )),
      ],
    );
  }

  /// The field's own icons: a link icon on the left and a "?" on the right
  /// that opens Help; "Enter PC code" centred while the field is empty.
  Widget _buildPcFieldOverlay() {
    final compact = widget.compact;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _idEditingController,
      builder: (context, value, _) => Obx(() {
        final focused = _idInputFocused.value;
        return Stack(children: [
          if (value.text.isEmpty)
            // Kept between the two icons; shrinks in a narrow field.
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 26 : 30),
              child: Center(
                child: IgnorePointer(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Enter PC code',
                        style: TextStyle(
                          fontFamily: kPcCodeFont,
                          fontSize: compact ? 16 : 20,
                          fontWeight: FontWeight.w600,
                          letterSpacing: (compact ? 16 : 20) * .02,
                          color: focused ? PcColors.grey : PcColors.soft,
                        )),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 2,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Center(
                child: Icon(Icons.link_rounded,
                    size: compact ? 18 : 21,
                    color: PcColors.accent.withOpacity(focused ? 1 : .8)),
              ),
            ),
          ),
          if (widget.onHelp != null)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: Center(child: _buildPcHelpIcon()),
            ),
        ]);
      }),
    );
  }

  Widget _buildPcHelpIcon() {
    return Tooltip(
      message: 'Help',
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: widget.onHelp,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: PcHoverIcon(
                icon: Icons.help_outline_rounded,
                size: widget.compact ? 18 : 20,
                color: PcColors.soft),
          ),
        ),
      ),
    );
  }
}

/// Height of the "(remote computer)" line under the code field.
const double _kPcRemoteHintHeight = 20;

/// Hover help on "Enter PC code".
const kPcCodeHelp = 'Where to find the PC code:\n'
    '•  On that PC, PC Always shows it as "Your code" under Connect.\n'
    '   The person there can read it out, or copy it and send it to you.\n'
    '•  Or there: gear menu > "Share this PC" (when Stick-only mode is off).\n'
    '•  Your home PC: its code is the start of your recovery code.\n'
    '•  Saved PCs: click one under Favorites, no code needed.\n'
    'PC Always must be installed on that PC (a USB stick has no code).';
