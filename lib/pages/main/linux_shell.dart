import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/pages/dynamics/view.dart';
import 'package:PiliPlus/pages/fav/view.dart';
import 'package:PiliPlus/pages/history/view.dart';
import 'package:PiliPlus/pages/later/view.dart';
import 'package:PiliPlus/pages/live/controller.dart';
import 'package:PiliPlus/pages/live/view.dart';
import 'package:PiliPlus/pages/live_room/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/linux_split_controller.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/rcmd/settings.dart';
import 'package:PiliPlus/pages/rcmd/view.dart';
import 'package:PiliPlus/pages/search_result/view.dart';
import 'package:PiliPlus/pages/video/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const String _sidebarCollapsedKey = 'linuxSidebarCollapsed';

enum _AccountAction { profile, switchAccount, logout }

class _LinuxDestination {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;

  const _LinuxDestination(this.label, this.icon, this.selectedIcon, this.page);
}

const List<_LinuxDestination> _destinations = [
  _LinuxDestination(
    '推荐',
    Icons.explore_outlined,
    Icons.explore,
    RcmdPage(),
  ),
  _LinuxDestination(
    '直播',
    Icons.live_tv_outlined,
    Icons.live_tv,
    LivePage(),
  ),
  _LinuxDestination(
    '关注动态',
    CustomIcons.motion_photos_on_outlined,
    CustomIcons.motion_photos_on,
    DynamicsPage(),
  ),
  _LinuxDestination(
    '稍后再看',
    Icons.watch_later_outlined,
    Icons.watch_later,
    LaterPage(),
  ),
  _LinuxDestination(
    '收藏',
    Icons.star_border,
    Icons.star,
    FavPage(),
  ),
  _LinuxDestination(
    '历史',
    Icons.history,
    Icons.history,
    HistoryPage(),
  ),
];

class LinuxShell extends StatefulWidget {
  const LinuxShell({
    super.key,
    required this.mainController,
  });

  final MainController mainController;

  @override
  State<LinuxShell> createState() => _LinuxShellState();
}

class _LinuxShellState extends State<LinuxShell> {
  static const double _compactBreakpoint = 840;
  static const double _expandedWidth = 208;
  static const double _collapsedWidth = 64;

  var _pageIndex = 0;
  final _visitedPages = <int>{0};

  late bool _collapsedPref;
  bool _narrow = false;
  bool? _narrowExpanded;

  late final LinuxSplitController _splitController;
  final GlobalKey _leftContentKey = GlobalKey(debugLabel: 'linux-left-content');
  final FocusScopeNode _rightPaneScope = FocusScopeNode(
    debugLabel: 'linux-right-pane',
  );
  int _sidebarCursor = 0;
  int _lastGAt = 0;

  final _searchFocusNode = FocusNode(debugLabel: 'linux-shell-search');
  final _searchController = TextEditingController();
  StreamSubscription? _userInfoSubscription;
  late final List<FocusScopeNode> _pageScopes = List.generate(
    _destinations.length,
    (index) => FocusScopeNode(debugLabel: 'linux-page-$index'),
  );
  final List<FocusNode?> _savedPageFocus = List.filled(
    _destinations.length,
    null,
  );

  AccountService get _accountService => widget.mainController.accountService;

  @override
  void initState() {
    super.initState();
    _splitController = Get.putOrFind(LinuxSplitController.new);
    _collapsedPref = GStorage.setting.get(
      _sidebarCollapsedKey,
      defaultValue: false,
    );
    _userInfoSubscription = GStorage.userInfo
        .watch(key: 'userInfoCache')
        .listen((_) {
          if (mounted) setState(() {});
        });
    for (var i = 0; i < _pageScopes.length; i++) {
      final scope = _pageScopes[i];
      scope.addListener(() {
        final focused = FocusManager.instance.primaryFocus;
        if (focused != null && focused.nearestScope == scope) {
          _savedPageFocus[i] = focused;
        }
      });
    }
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _pageScopes[0].requestFocus();
      }
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _userInfoSubscription?.cancel();
    for (final scope in _pageScopes) {
      scope.dispose();
    }
    _rightPaneScope.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _selectPage(int index) {
    final hadSearch = _splitController.activeSearchKeyword.value != null;
    if (hadSearch) {
      _splitController.closeSearchInLeftPane();
    }
    if (index == _pageIndex && !hadSearch) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused.nearestScope == _pageScopes[_pageIndex]) {
      _savedPageFocus[_pageIndex] = focused;
    }
    setState(() {
      _pageIndex = index;
      _sidebarCursor = index;
      _visitedPages.add(index);
    });
    _splitController.setVimZone(LinuxVimZone.scroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final saved = _savedPageFocus[index];
      if (saved != null && saved.context != null) {
        saved.requestFocus();
      } else {
        _pageScopes[index].requestFocus();
      }
    });
  }

  void _toggleSidebar() {
    if (_narrow) {
      setState(() => _narrowExpanded = !(_narrowExpanded ?? false));
    } else {
      setState(() => _collapsedPref = !_collapsedPref);
      GStorage.setting.put(_sidebarCollapsedKey, _collapsedPref);
    }
  }

  void _requestSearchFocus() {
    _searchFocusNode.requestFocus();
    if (_searchController.text.isNotEmpty) {
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    }
  }

  void _focusSearch() {
    _splitController.setVimZone(LinuxVimZone.scroll);
    _requestSearchFocus();
  }

  void _refreshCurrentFeed() {
    if (_pageIndex == 1 && _splitController.activeSearchKeyword.value == null) {
      Get.safeFind<LiveController>()
        ?..animateToTop()
        ..onRefresh();
      return;
    }
    if (_pageIndex != 0) {
      _selectPage(0);
    }
    Get.safeFind<RcmdController>()?.toTopAndRefresh();
  }

  void _openRcmdSettings() {
    Get.to(() => const RcmdSettingsPage());
  }

  void _openSettings() {
    if (Get.currentRoute != '/setting') {
      Get.toNamed('/setting');
    }
  }

  EditableTextState? _focusedEditable() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return null;
    if (context is StatefulElement && context.state is EditableTextState) {
      return context.state as EditableTextState;
    }
    return context.findAncestorStateOfType<EditableTextState>();
  }

  bool _isComposing() {
    final composing = _focusedEditable()?.textEditingValue.composing;
    return composing != null && composing.isValid && !composing.isCollapsed;
  }

  bool _isInPopupRoute() {
    if (Get.routing.route is PopupRoute) return true;
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return ModalRoute.of(context) is PopupRoute;
  }

  void _triggerGlobalSearch() {
    if (Get.currentRoute == '/') {
      _focusSearch();
    } else if (Get.currentRoute != '/search') {
      Get.toNamed('/search');
    }
  }

  ScrollPosition? _findActiveScrollPosition() {
    final root = _leftContentKey.currentContext;
    if (root == null) return null;
    ScrollPosition? best;
    double bestExtent = -1;

    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if (widget is TickerMode && !widget.enabled) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        final dir = scrollable.axisDirection;
        if (dir == AxisDirection.down || dir == AxisDirection.up) {
          final pos = scrollable.position;
          if (pos.hasContentDimensions && pos.maxScrollExtent > 0) {
            final score = pos.viewportDimension;
            if (score > bestExtent) {
              bestExtent = score;
              best = pos;
            }
          }
        }
      }
      element.visitChildren(visit);
    }

    root.visitChildElements(visit);
    return best;
  }

  void _scrollBy(double delta, {required bool isRepeat}) {
    final pos = _findActiveScrollPosition();
    if (pos == null) return;
    final target = (pos.pixels + delta)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    if ((target - pos.pixels).abs() < 0.5) return;
    if (isRepeat) {
      pos.jumpTo(target);
    } else {
      pos.animateTo(
        target,
        duration: const Duration(milliseconds: 95),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _scrollHalfPage(double sign) {
    final pos = _findActiveScrollPosition();
    if (pos == null) return;
    final step = math.max(180.0, pos.viewportDimension * 0.5) * sign;
    final target = (pos.pixels + step)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    pos.animateTo(
      target,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  void _scrollToEdge({required bool top}) {
    final pos = _findActiveScrollPosition();
    if (pos == null) return;
    final target = top ? pos.minScrollExtent : pos.maxScrollExtent;
    pos.animateTo(
      target,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
    );
  }

  List<LinuxVimZone> _availableVimZones() {
    final canSelectCards =
        _pageIndex == 0 &&
        _splitController.activeSearchKeyword.value == null &&
        RcmdPage.activeVimBridge != null;
    return [
      LinuxVimZone.scroll,
      if (canSelectCards) LinuxVimZone.cards,
      LinuxVimZone.sidebar,
      if (_splitController.isSplitVisible) LinuxVimZone.player,
    ];
  }

  void _cycleVimZone({bool reverse = false}) {
    final zones = _availableVimZones();
    final current = _splitController.vimZone.value;
    final idx = zones.indexOf(current);
    final nextIdx = idx == -1
        ? 0
        : (idx + (reverse ? -1 : 1) + zones.length) % zones.length;
    final next = zones[nextIdx];
    _enterVimZone(next);
  }

  void _enterVimZone(LinuxVimZone zone) {
    _splitController.setVimZone(zone);
    switch (zone) {
      case LinuxVimZone.scroll:
        _pageScopes[_pageIndex].requestFocus();
      case LinuxVimZone.cards:
        _pageScopes[0].requestFocus();
        RcmdPage.activeVimBridge?.selectFirstVisible();
      case LinuxVimZone.sidebar:
        setState(() => _sidebarCursor = _pageIndex);
      case LinuxVimZone.player:
        _rightPaneScope.requestFocus();
    }
  }

  void _toggleSplitPlayerFullscreen() {
    final player = PlPlayerController.instance;
    if (player == null) return;
    final isFs = player.isFullScreen.value;
    if (isFs && player.controlsLock.value) {
      player
        ..controlsLock.value = false
        ..showControls.value = false;
    }
    player.triggerFullScreen(status: !isFs);
    if (!isFs) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _rightPaneScope.requestFocus();
      });
    }
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    final isDown = event is KeyDownEvent;
    final isRepeat = event is KeyRepeatEvent;
    if ((!isDown && !isRepeat) || SmartDialog.checkExist()) return false;
    if (_isInPopupRoute()) return false;

    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final composing = _isComposing();
    final editable = _focusedEditable();
    final isControl = keyboard.isControlPressed;
    final isShift = keyboard.isShiftPressed;
    final modifiersAllowed = !keyboard.isAltPressed && !keyboard.isMetaPressed;

    if (isDown) {
      final isCtrlK =
          isControl && modifiersAllowed && key == LogicalKeyboardKey.keyK;
      if (isCtrlK) {
        if (composing || editable != null) return false;
        _triggerGlobalSearch();
        return true;
      }

      final isCtrlComma =
          isControl &&
          modifiersAllowed &&
          (key == LogicalKeyboardKey.comma || event.character == ',');
      if (isCtrlComma) {
        if (composing) return false;
        _openSettings();
        return true;
      }

      final isCtrlBackslash =
          isControl &&
          modifiersAllowed &&
          (key == LogicalKeyboardKey.backslash || event.character == '\\');
      if (isCtrlBackslash) {
        if (composing || editable != null) return false;
        _splitController.toggleSplitEnabled();
        return true;
      }

      final isPlainSlash =
          !isControl &&
          !keyboard.isAltPressed &&
          !keyboard.isMetaPressed &&
          (key == LogicalKeyboardKey.slash ||
              key == LogicalKeyboardKey.numpadDivide ||
              event.character == '/');
      if (isPlainSlash) {
        if (composing || editable != null) return false;
        _triggerGlobalSearch();
        return true;
      }
    }

    // Remaining Vim keys only apply on LinuxShell root route when not typing.
    if (Get.currentRoute != '/' || composing || editable != null) {
      return false;
    }

    // Quick fullscreen toggle for active split player from anywhere in shell
    // (works both to enter AND exit fullscreen).
    if (isDown &&
        _splitController.isSplitVisible &&
        !isControl &&
        modifiersAllowed &&
        (key == LogicalKeyboardKey.f12 ||
            (key == LogicalKeyboardKey.keyW && isShift))) {
      _toggleSplitPlayerFullscreen();
      return true;
    }

    // While split player is fullscreen, let PlayerFocus handle other playback keys
    // (f / Space / m / d / arrows / Esc etc.).
    if (_splitController.playerFullScreen.value) {
      return false;
    }

    // Tab / Shift+Tab switches Vim mode/pane (scroll <-> cards <-> sidebar <-> player).
    if (isDown &&
        !isControl &&
        modifiersAllowed &&
        key == LogicalKeyboardKey.tab) {
      _cycleVimZone(reverse: isShift);
      return true;
    }

    final zone = _splitController.vimZone.value;
    if (zone == LinuxVimZone.player) {
      return false;
    }

    // Ctrl+D / Ctrl+U half-page scroll in scroll mode.
    if (isControl && modifiersAllowed && zone == LinuxVimZone.scroll) {
      if (key == LogicalKeyboardKey.keyD) {
        _scrollHalfPage(1);
        return true;
      }
      if (key == LogicalKeyboardKey.keyU) {
        _scrollHalfPage(-1);
        return true;
      }
      return false;
    }

    if (isControl || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return false;
    }

    if (key != LogicalKeyboardKey.keyG) {
      _lastGAt = 0;
    }

    switch (zone) {
      case LinuxVimZone.scroll:
        switch (key) {
          case LogicalKeyboardKey.keyJ:
          case LogicalKeyboardKey.arrowDown:
            if (isShift) return false;
            _scrollBy(isRepeat ? 80 : 160, isRepeat: isRepeat);
            return true;
          case LogicalKeyboardKey.keyK:
          case LogicalKeyboardKey.arrowUp:
            if (isShift) return false;
            _scrollBy(isRepeat ? -80 : -160, isRepeat: isRepeat);
            return true;
          case LogicalKeyboardKey.keyG:
            if (!isDown) return true;
            if (isShift) {
              _scrollToEdge(top: false);
              return true;
            }
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - _lastGAt <= 700) {
              _lastGAt = 0;
              _scrollToEdge(top: true);
            } else {
              _lastGAt = now;
            }
            return true;
          case LogicalKeyboardKey.keyR:
            if (isDown && !isShift) {
              _refreshCurrentFeed();
              return true;
            }
            return false;
          default:
            return false;
        }

      case LinuxVimZone.sidebar:
        final totalEntries = _destinations.length + 1;
        switch (key) {
          case LogicalKeyboardKey.keyJ:
          case LogicalKeyboardKey.arrowDown:
            if (isShift) return false;
            setState(
              () => _sidebarCursor = (_sidebarCursor + 1) % totalEntries,
            );
            return true;
          case LogicalKeyboardKey.keyK:
          case LogicalKeyboardKey.arrowUp:
            if (isShift) return false;
            setState(
              () => _sidebarCursor =
                  (_sidebarCursor - 1 + totalEntries) % totalEntries,
            );
            return true;
          case LogicalKeyboardKey.enter:
          case LogicalKeyboardKey.numpadEnter:
          case LogicalKeyboardKey.keyL:
          case LogicalKeyboardKey.arrowRight:
            if (!isDown) return true;
            if (_sidebarCursor < _destinations.length) {
              _selectPage(_sidebarCursor);
            } else {
              _splitController.setVimZone(LinuxVimZone.scroll);
              _openSettings();
            }
            return true;
          default:
            return false;
        }

      case LinuxVimZone.cards:
        final bridge = RcmdPage.activeVimBridge;
        if (bridge == null) {
          _splitController.setVimZone(LinuxVimZone.scroll);
          return false;
        }
        switch (key) {
          case LogicalKeyboardKey.keyH:
          case LogicalKeyboardKey.arrowLeft:
            if (isShift) return false;
            bridge.moveSelection(-1, 0);
            return true;
          case LogicalKeyboardKey.keyL:
          case LogicalKeyboardKey.arrowRight:
            if (isShift) return false;
            bridge.moveSelection(1, 0);
            return true;
          case LogicalKeyboardKey.keyK:
          case LogicalKeyboardKey.arrowUp:
            if (isShift) return false;
            bridge.moveSelection(0, -1);
            return true;
          case LogicalKeyboardKey.keyJ:
          case LogicalKeyboardKey.arrowDown:
            if (isShift) return false;
            bridge.moveSelection(0, 1);
            return true;
          case LogicalKeyboardKey.enter:
          case LogicalKeyboardKey.numpadEnter:
            if (!isDown) return true;
            bridge.openSelected();
            return true;
          case LogicalKeyboardKey.keyW:
            if (isDown && !isShift) {
              bridge.watchLaterSelected();
              return true;
            }
            return false;
          case LogicalKeyboardKey.keyR:
            if (isDown && !isShift) {
              _refreshCurrentFeed();
              return true;
            }
            return false;
          case LogicalKeyboardKey.keyG:
            if (!isDown) return true;
            if (isShift) {
              _scrollToEdge(top: false);
            } else {
              final now = DateTime.now().millisecondsSinceEpoch;
              if (now - _lastGAt <= 700) {
                _lastGAt = 0;
                _scrollToEdge(top: true);
              } else {
                _lastGAt = now;
              }
            }
            return true;
          default:
            return false;
        }

      case LinuxVimZone.player:
        return false;
    }
  }

  Future<void> _submitSearch() async {
    final text = _searchController.text.trim();
    if (text.isEmpty) {
      _searchFocusNode.requestFocus();
      return;
    }
    if (await PiliScheme.routePushFromUrl(text, selfHandle: true)) {
      _searchFocusNode.unfocus();
      return;
    }
    if (Pref.recordSearchHistory) {
      final history = List<String>.from(
        GStorage.historyWord.get('cacheList') ?? const <String>[],
      );
      final index = history.indexOf(text);
      if (index != 0) {
        if (index != -1) history.removeAt(index);
        history.insert(0, text);
        GStorage.historyWord.put('cacheList', history);
      }
    }
    _searchFocusNode.unfocus();
    _splitController.openSearchInLeftPane(text);
  }

  Future<void> _onAccountTap() async {
    if (!_accountService.isLogin.value) {
      Get.toNamed('/loginPage');
      return;
    }
    final userInfo = Pref.userInfoCache;
    final action = await showDialog<_AccountAction>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colorScheme = theme.colorScheme;
        final mid = userInfo?.mid;
        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 16, 0),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          title: Row(
            children: [
              _buildAvatar(colorScheme, 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      userInfo?.uname ?? '已登录账号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (mid != null)
                      Text(
                        'UID $mid',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                dense: true,
                enabled: mid != null,
                leading: const Icon(Icons.account_circle_outlined),
                title: const Text('个人主页'),
                onTap: () =>
                    Navigator.of(dialogContext).pop(_AccountAction.profile),
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.switch_account_outlined),
                title: const Text('切换账号'),
                onTap: () => Navigator.of(
                  dialogContext,
                ).pop(_AccountAction.switchAccount),
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.logout_outlined, color: colorScheme.error),
                title: Text(
                  '退出登录',
                  style: TextStyle(color: colorScheme.error),
                ),
                onTap: () =>
                    Navigator.of(dialogContext).pop(_AccountAction.logout),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == _AccountAction.profile) {
      final mid = Pref.userInfoCache?.mid;
      if (mid != null) Get.toNamed('/member?mid=$mid');
      return;
    }
    if (action == _AccountAction.switchAccount) {
      LoginPageController.switchAccountDialog(context);
      return;
    }
    if (action == _AccountAction.logout) {
      await _confirmLogout();
    }
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = ColorScheme.of(dialogContext);
        return AlertDialog(
          title: const Text('退出登录'),
          content: const Text('确认退出当前账号吗？本地登录凭证将被清除。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                '退出',
                style: TextStyle(color: colorScheme.error),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final account = Accounts.main;
    SmartDialog.showLoading(msg: '正在退出...');
    String? error;
    try {
      if (account is LoginAccount) {
        try {
          await LoginHttp.logout(account);
        } catch (_) {}
      }
      await Accounts.deleteAll({account});
    } catch (e) {
      error = e.toString();
    } finally {
      SmartDialog.dismiss();
    }
    if (error != null && mounted) {
      SmartDialog.showToast('退出失败：$error');
    }
  }

  Widget _buildAvatar(ColorScheme colorScheme, double size) {
    final isLogin = _accountService.isLogin.value;
    final face = _accountService.face.value;
    if (isLogin && face.isNotEmpty) {
      return ClipOval(
        child: NetworkImgLayer(
          type: .avatar,
          width: size,
          height: size,
          src: face,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colorScheme.onInverseSurface,
      ),
      child: Icon(
        Icons.person_outline,
        size: size * 0.62,
        color: colorScheme.primary,
      ),
    );
  }

  Widget _buildAccountButton(bool collapsed, ColorScheme colorScheme) {
    return Obx(() {
      final isLogin = _accountService.isLogin.value;
      final uname = Pref.userInfoCache?.uname;
      final title = isLogin
          ? (uname?.isNotEmpty == true ? uname! : '已登录')
          : '登录';
      final child = collapsed
          ? Tooltip(
              message: title,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _onAccountTap,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(child: _buildAvatar(colorScheme, 30)),
                ),
              ),
            )
          : InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _onAccountTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    _buildAvatar(colorScheme, 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          Text(
                            isLogin ? '点击管理账号' : '点击扫码登录',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colorScheme.outline),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: child,
      );
    });
  }

  Widget _buildSidebarTile(
    int index,
    bool collapsed,
    ColorScheme colorScheme,
  ) {
    final destination = _destinations[index];
    final selected =
        index == _pageIndex &&
        _splitController.activeSearchKeyword.value == null;
    final vimFocused =
        _splitController.vimZone.value == LinuxVimZone.sidebar &&
        _sidebarCursor == index;
    final tile = Material(
      color: selected
          ? colorScheme.secondaryContainer.withValues(alpha: 0.7)
          : vimFocused
          ? colorScheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: vimFocused
            ? BorderSide(color: colorScheme.primary, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _selectPage(index),
        child: Container(
          height: 40,
          padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 20,
                color: selected
                    ? colorScheme.onSecondaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
              if (!collapsed) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : null,
                      color: selected
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: collapsed
          ? Tooltip(message: destination.label, child: tile)
          : tile,
    );
  }

  Widget _buildSidebar(bool collapsed, ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: collapsed ? _collapsedWidth : _expandedWidth,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(
          right: BorderSide(
            color: colorScheme.outline.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 52,
            child: Row(
              mainAxisAlignment: collapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (!collapsed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: Text(
                        'PiliPlus',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: collapsed ? '展开侧边栏' : '收起侧边栏',
                  onPressed: _toggleSidebar,
                  icon: Icon(
                    collapsed ? Icons.menu : Icons.menu_open,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              children: [
                for (var i = 0; i < _destinations.length; i++)
                  _buildSidebarTile(i, collapsed, colorScheme),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colorScheme.outline.withValues(alpha: 0.08),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: collapsed
                ? Column(
                    children: [
                      _buildAccountButton(true, colorScheme),
                      const SizedBox(height: 2),
                      Tooltip(
                        message: '设置',
                        child: IconButton(
                          tooltip: '设置',
                          onPressed: _openSettings,
                          icon: const Icon(Icons.settings_outlined, size: 20),
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                  )
                : Column(
                    children: [
                      _buildAccountButton(false, colorScheme),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Obx(() {
                          final vimFocused =
                              _splitController.vimZone.value ==
                                  LinuxVimZone.sidebar &&
                              _sidebarCursor == _destinations.length;
                          return Material(
                            color: vimFocused
                                ? colorScheme.primary.withValues(alpha: 0.12)
                                : Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: vimFocused
                                  ? BorderSide(
                                      color: colorScheme.primary,
                                      width: 1.5,
                                    )
                                  : BorderSide.none,
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _openSettings,
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.settings_outlined,
                                      size: 20,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      '设置',
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outline.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          Obx(() {
            if (_splitController.activeSearchKeyword.value == null) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(right: 4),
              child: IconButton(
                tooltip: '退出搜索 (Esc)',
                onPressed: _splitController.closeSearchInLeftPane,
                icon: const Icon(Icons.arrow_back, size: 18),
              ),
            );
          }),
          Expanded(
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _submitSearch(),
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: '搜索视频、直播、UP主或粘贴链接 (/)',
                  isDense: true,
                  filled: true,
                  fillColor: colorScheme.onSurface.withValues(alpha: 0.05),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  prefixIconConstraints: const BoxConstraints(minWidth: 36),
                  suffixIcon: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _searchController,
                    builder: (context, value, _) {
                      if (value.text.isEmpty) return const SizedBox.shrink();
                      return IconButton(
                        tooltip: '清空',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _searchController.clear();
                          _searchFocusNode.requestFocus();
                        },
                        icon: const Icon(Icons.close, size: 16),
                      );
                    },
                  ),
                  suffixIconConstraints: const BoxConstraints(minWidth: 36),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: colorScheme.primary.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Obx(() {
            final zone = _splitController.vimZone.value;
            final active = zone != LinuxVimZone.scroll;
            return Tooltip(
              message: 'Vim 模式：j/k 滚屏 · Ctrl+D/U 半页 · Tab 切换选择（选卡/侧栏/播放）· Shift+W/F12 全屏 · Esc 回到滚屏',
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _cycleVimZone,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active
                        ? colorScheme.primary.withValues(alpha: 0.14)
                        : colorScheme.onSurface.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: active
                          ? colorScheme.primary.withValues(alpha: 0.45)
                          : colorScheme.outline.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Text(
                    'VIM·${zone.label}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: active
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(width: 4),
          Obx(() {
            final enabled = _splitController.splitEnabled.value;
            return IconButton(
              tooltip: enabled
                  ? '关闭左右分屏模式 (Ctrl+\\)'
                  : '开启左右分屏：右侧播放视频/直播，左侧继续搜索浏览 (Ctrl+\\)',
              onPressed: _splitController.toggleSplitEnabled,
              icon: Icon(
                enabled ? Icons.vertical_split : Icons.vertical_split_outlined,
                size: 20,
                color: enabled ? colorScheme.primary : null,
              ),
            );
          }),
          if (_pageIndex == 0 || _pageIndex == 1)
            IconButton(
              tooltip: _pageIndex == 1 ? '刷新直播 (r)' : '刷新推荐 (r)',
              onPressed: _refreshCurrentFeed,
              icon: const Icon(Icons.refresh, size: 20),
            ),
          if (_pageIndex == 0)
            IconButton(
              tooltip: '推荐设置',
              onPressed: _openRcmdSettings,
              icon: const Icon(Icons.tune, size: 20),
            ),
        ],
      ),
    );
  }

  Widget _buildRightSplitPane(ThemeData theme, bool isPlayerFullScreen) {
    final colorScheme = theme.colorScheme;
    final entry = _splitController.activeMedia.value;
    if (entry == null) return const SizedBox.shrink();
    final isLive = entry is SplitLiveEntry;
    final isFocused = _splitController.vimZone.value == LinuxVimZone.player;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (_splitController.vimZone.value != LinuxVimZone.player) {
          _splitController.setVimZone(LinuxVimZone.player);
        }
        _rightPaneScope.requestFocus();
      },
      child: FocusScope(
        node: _rightPaneScope,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isPlayerFullScreen)
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainer,
                  border: Border(
                    bottom: BorderSide(
                      color: isFocused
                          ? colorScheme.primary.withValues(alpha: 0.4)
                          : colorScheme.outline.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isLive
                          ? Icons.live_tv_outlined
                          : Icons.play_circle_outline,
                      size: 16,
                      color: isFocused
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isLive ? '直播分屏' : '视频分屏',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isFocused
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Shift+W / F12 全屏 · Tab 切回左侧',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '展开为全页',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      onPressed: _splitController.expandToFullPage,
                      icon: const Icon(Icons.open_in_full, size: 15),
                    ),
                    IconButton(
                      tooltip: '关闭右侧播放',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      onPressed: _splitController.closeMedia,
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey(entry.heroTag),
                child: switch (entry) {
                  SplitVideoEntry(:final arguments) => VideoDetailPageV(
                    embeddedArguments: arguments,
                    onCloseEmbedded: _splitController.closeMedia,
                  ),
                  SplitLiveEntry(:final roomId) => LiveRoomPage(
                    embeddedRoomId: roomId,
                    onCloseEmbedded: _splitController.closeMedia,
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeftPane(ThemeData theme) {
    final searchKeyword = _splitController.activeSearchKeyword.value;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (_splitController.vimZone.value == LinuxVimZone.player) {
          _splitController.setVimZone(LinuxVimZone.scroll);
        }
      },
      child: Column(
        children: [
          _buildTopBar(theme),
          Expanded(
            key: _leftContentKey,
            child: Stack(
              children: [
                for (final index in _visitedPages)
                  Positioned.fill(
                    child: Offstage(
                      offstage: index != _pageIndex || searchKeyword != null,
                      child: TickerMode(
                        enabled: index == _pageIndex && searchKeyword == null,
                        child: FocusScope(
                          node: _pageScopes[index],
                          child: ExcludeFocus(
                            excluding:
                                index != _pageIndex || searchKeyword != null,
                            child: KeyedSubtree(
                              key: ValueKey(index),
                              child: _destinations[index].page,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (searchKeyword != null)
                  Positioned.fill(
                    child: KeyedSubtree(
                      key: ValueKey(
                        'search_${_splitController.searchNonce}_$searchKeyword',
                      ),
                      child: SearchResultPage(
                        embeddedKeyword: searchKeyword,
                        onCloseEmbedded: _splitController.closeSearchInLeftPane,
                        onEditEmbeddedQuery: (kw) {
                          _searchController.text = kw;
                          _requestSearchFocus();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < _compactBreakpoint;
          if (narrow != _narrow) {
            _narrow = narrow;
            _narrowExpanded = null;
          }
          final collapsed = narrow
              ? !(_narrowExpanded ?? false)
              : _collapsedPref;
          return Obx(() {
            final splitVisible = _splitController.isSplitVisible;
            final isPlayerFullScreen =
                splitVisible && _splitController.playerFullScreen.value;
            final sidebarWidth = collapsed ? _collapsedWidth : _expandedWidth;
            final contentWidth = math.max(
              0.0,
              constraints.maxWidth - (isPlayerFullScreen ? 0.0 : sidebarWidth),
            );
            final double leftWidth = splitVisible && !isPlayerFullScreen
                ? (contentWidth * _splitController.splitRatio.value)
                      .clamp(
                        math.min(320.0, contentWidth * 0.4),
                        math.max(320.0, contentWidth - 360.0),
                      )
                      .toDouble()
                : contentWidth;

            return Row(
              children: [
                Offstage(
                  offstage: isPlayerFullScreen,
                  child: _buildSidebar(collapsed, theme),
                ),
                SizedBox(
                  width: isPlayerFullScreen ? 0 : leftWidth,
                  child: Offstage(
                    offstage: isPlayerFullScreen,
                    child: TickerMode(
                      enabled: !isPlayerFullScreen,
                      child: _buildLeftPane(theme),
                    ),
                  ),
                ),
                if (splitVisible) ...[
                  Offstage(
                    offstage: isPlayerFullScreen,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeColumn,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) {
                          if (contentWidth <= 0) return;
                          final nextRatio =
                              _splitController.splitRatio.value +
                              details.delta.dx / contentWidth;
                          _splitController.updateSplitRatio(nextRatio);
                        },
                        onHorizontalDragEnd: (_) {
                          _splitController.updateSplitRatio(
                            _splitController.splitRatio.value,
                            persist: true,
                          );
                        },
                        child: Container(
                          width: 6,
                          color: Colors.transparent,
                          alignment: Alignment.center,
                          child: Container(
                            width: 1,
                            color: colorScheme.outline.withValues(alpha: 0.16),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _buildRightSplitPane(theme, isPlayerFullScreen),
                  ),
                ],
              ],
            );
          });
        },
      ),
    );
  }
}
