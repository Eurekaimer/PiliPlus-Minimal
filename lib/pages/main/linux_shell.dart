import 'dart:async';

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/pages/dynamics/view.dart';
import 'package:PiliPlus/pages/fav/view.dart';
import 'package:PiliPlus/pages/history/view.dart';
import 'package:PiliPlus/pages/later/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/rcmd/settings.dart';
import 'package:PiliPlus/pages/rcmd/view.dart';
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
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _userInfoSubscription?.cancel();
    for (final scope in _pageScopes) {
      scope.dispose();
    }
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _selectPage(int index) {
    if (index == _pageIndex) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused.nearestScope == _pageScopes[_pageIndex]) {
      _savedPageFocus[_pageIndex] = focused;
    }
    setState(() {
      _pageIndex = index;
      _visitedPages.add(index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final saved = _savedPageFocus[index];
      if (saved != null && saved.context != null) {
        saved.requestFocus();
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
    if (_pageIndex != 0) {
      setState(() {
        _pageIndex = 0;
        _visitedPages.add(0);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _requestSearchFocus();
      });
    } else {
      _requestSearchFocus();
    }
  }

  void _refreshRcmd() {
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

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || SmartDialog.checkExist()) return false;
    if (_isInPopupRoute()) return false;

    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final composing = _isComposing();
    final editable = _focusedEditable();
    final isControl = keyboard.isControlPressed;
    final modifiersAllowed = !keyboard.isAltPressed && !keyboard.isMetaPressed;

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

    return false;
  }

  Future<void> _submitSearch() async {
    final text = _searchController.text.trim();
    if (text.isEmpty) {
      _searchFocusNode.requestFocus();
      return;
    }
    if (await PiliScheme.routePushFromUrl(text, selfHandle: true)) {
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
    Get.toNamed(
      '/searchResult',
      parameters: {'keyword': text},
      arguments: {'fromSearch': false},
    );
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
    final selected = index == _pageIndex;
    final tile = Material(
      color: selected
          ? colorScheme.secondaryContainer.withValues(alpha: 0.7)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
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
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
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
                        ),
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
                  hintText: '搜索视频、UP主或粘贴链接',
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
          IconButton(
            tooltip: '刷新推荐',
            onPressed: _refreshRcmd,
            icon: const Icon(Icons.refresh, size: 20),
          ),
          IconButton(
            tooltip: '推荐设置',
            onPressed: _openRcmdSettings,
            icon: const Icon(Icons.tune, size: 20),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          return Row(
            children: [
              _buildSidebar(collapsed, theme),
              Expanded(
                child: Column(
                  children: [
                    if (_pageIndex == 0) _buildTopBar(theme),
                    Expanded(
                      child: Stack(
                        children: [
                          for (final index in _visitedPages)
                            Positioned.fill(
                              child: Offstage(
                                offstage: index != _pageIndex,
                                child: TickerMode(
                                  enabled: index == _pageIndex,
                                  child: FocusScope(
                                    node: _pageScopes[index],
                                    child: ExcludeFocus(
                                      excluding: index != _pageIndex,
                                      child: KeyedSubtree(
                                        key: ValueKey(index),
                                        child: _destinations[index].page,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
