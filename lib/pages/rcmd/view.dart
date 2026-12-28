import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/main/linux_split_controller.dart';
import 'package:PiliPlus/pages/rcmd/card.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/rcmd/settings.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const double _kCardMaxExtent = 340;
const double _kGridSpacing = 16;
const double _kAspectRatio = 16 / 9;
const double _kGridTopPadding = Style.cardSpace;

double _infoExtentFor(TextScaler scaler) => scaler.scale(58) + 18;

final Expando<_RcmdUiState> _uiStates = Expando<_RcmdUiState>('rcmdUiState');

class _RcmdUiState {
  int selectedIndex = 0;
}

class RcmdVimBridge {
  final VoidCallback selectFirstVisible;
  final void Function(int dx, int dy) moveSelection;
  final VoidCallback openSelected;
  final VoidCallback watchLaterSelected;

  const RcmdVimBridge({
    required this.selectFirstVisible,
    required this.moveSelection,
    required this.openSelected,
    required this.watchLaterSelected,
  });
}

class RcmdPage extends StatefulWidget {
  const RcmdPage({super.key});

  static RcmdVimBridge? activeVimBridge;

  @override
  State<RcmdPage> createState() => _RcmdPageState();
}

class _RcmdPageState extends State<RcmdPage>
    with AutomaticKeepAliveClientMixin {
  late final RcmdController controller = Get.putOrFind(RcmdController.new);
  late final _RcmdUiState _uiState = _initUiState();
  final FocusNode _focusNode = FocusNode(debugLabel: 'RcmdPage');
  final Expando<bool> _reportedVisible = Expando<bool>();

  bool _visibilityScheduled = false;
  int _columns = 1;
  double _tileHeight = 0;
  double _tileStride = 0;
  int _lastGAt = 0;

  @override
  bool get wantKeepAlive => true;

  _RcmdUiState _initUiState() {
    final existing = _uiStates[controller];
    if (existing != null) return existing;
    final state = _RcmdUiState();
    _uiStates[controller] = state;
    return state;
  }

  RcmdVimBridge? _vimBridge;

  @override
  void initState() {
    super.initState();
    _vimBridge = RcmdVimBridge(
      selectFirstVisible: _selectFirstVisible,
      moveSelection: _moveSelection,
      openSelected: _openSelected,
      watchLaterSelected: _watchLaterSelected,
    );
    RcmdPage.activeVimBridge = _vimBridge;
  }

  @override
  void dispose() {
    if (identical(RcmdPage.activeVimBridge, _vimBridge)) {
      RcmdPage.activeVimBridge = null;
    }
    _focusNode.dispose();
    super.dispose();
  }

  void _selectFirstVisible() {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final scroll = controller.scrollController;
    int target = 0;
    if (scroll.hasClients && _columns > 0 && _tileStride > 0) {
      final top = scroll.position.pixels;
      final firstRow = math.max<int>(
        0,
        ((top - _kGridTopPadding) / _tileStride).floor(),
      );
      var slot = firstRow * _columns;
      final divider = _dividerIndex;
      if (divider != null && slot == divider) slot++;
      target = divider != null && slot > divider ? slot - 1 : slot;
      target = target.clamp(0, items.length - 1).toInt();
    }
    _select(target);
  }

  void _moveSelection(int dx, int dy) {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final current = _clampedSelected(items.length);
    final step = dx + dy * math.max<int>(1, _columns);
    _select(current + step);
  }

  void _watchLaterSelected() {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final current = _clampedSelected(items.length);
    unawaited(_watchLater(items[current]));
  }

  List<BaseRcmdVideoItemModel>? get _items {
    final response = controller.loadingState.value.dataOrNull;
    if (response is List) {
      return response.cast<BaseRcmdVideoItemModel>();
    }
    return null;
  }

  int _clampedSelected(int length) {
    if (length <= 0) return 0;
    final selected = _uiState.selectedIndex;
    if (selected < 0) return 0;
    if (selected >= length) return length - 1;
    return selected;
  }

  void _normalizeSelection(int length) {
    if (length <= 0) return;
    final clamped = _clampedSelected(length);
    if (clamped != _uiState.selectedIndex) {
      _uiState.selectedIndex = clamped;
    }
  }

  int? get _dividerIndex {
    final divider = controller.lastRefreshAt;
    return divider != null && divider >= 0 ? divider : null;
  }

  int _slotOfItem(int itemIndex) {
    final divider = _dividerIndex;
    return divider != null && itemIndex >= divider ? itemIndex + 1 : itemIndex;
  }

  int _slotCount(int itemCount) =>
      _dividerIndex != null ? itemCount + 1 : itemCount;

  void _updateMetrics(double width, double infoExtent) {
    final columns = math.max(
      1,
      (width / (_kCardMaxExtent + _kGridSpacing)).ceil(),
    );
    final childWidth = math.max(
      0.0,
      (width - _kGridSpacing * (columns - 1)) / columns,
    );
    _columns = columns;
    _tileHeight = childWidth / _kAspectRatio + infoExtent;
    _tileStride = _tileHeight + _kGridSpacing;
  }

  void _scheduleVisibilityCheck() {
    if (_visibilityScheduled) return;
    _visibilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityScheduled = false;
      if (!mounted) return;
      _reportVisible();
    });
  }

  void _reportVisible() {
    if (!mounted) return;
    if (ModalRoute.isCurrentOf(context) == false) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    final offstage = context.findAncestorWidgetOfExactType<Offstage>();
    if (offstage?.offstage ?? false) return;
    if (_columns <= 0 || _tileStride <= 0) return;

    final response = controller.loadingState.value.dataOrNull;
    if (response == null || response.isEmpty) return;
    final scroll = controller.scrollController;
    if (!scroll.hasClients) return;
    final pos = scroll.position;
    if (pos.viewportDimension <= 0) return;

    final contentTop = pos.pixels - _kGridTopPadding;
    final contentBottom = pos.pixels + pos.viewportDimension - _kGridTopPadding;
    if (contentBottom <= 0) return;
    final firstRow = math.max(0, (contentTop / _tileStride).floor());
    final lastRow = (contentBottom / _tileStride).ceil() - 1;
    if (lastRow < firstRow) return;

    final totalSlots = _slotCount(response.length);
    final firstSlot = firstRow * _columns;
    final lastSlot = math.min(totalSlots - 1, (lastRow + 1) * _columns - 1);
    if (lastSlot < firstSlot) return;

    final divider = _dividerIndex;
    for (var slot = firstSlot; slot <= lastSlot; slot++) {
      if (divider != null && slot == divider) continue;
      final itemIndex = divider != null && slot > divider ? slot - 1 : slot;
      if (itemIndex < 0 || itemIndex >= response.length) continue;
      final item = response[itemIndex] as BaseRcmdVideoItemModel;
      if (_reportedVisible[item] ?? false) continue;
      _reportedVisible[item] = true;
      controller.reportVisible(item);
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification ||
        notification is OverscrollNotification ||
        notification is UserScrollNotification) {
      _scheduleVisibilityCheck();
    }
    return false;
  }

  void _requestFocus() {
    if (!mounted) return;
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
  }

  bool _isEditingText() {
    final primary = FocusManager.instance.primaryFocus;
    final context = primary?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return true;
    }
    if (context.findAncestorStateOfType<EditableTextState>() != null) {
      return true;
    }
    return false;
  }

  void _select(int index) {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final target = index.clamp(0, items.length - 1).toInt();
    if (_uiState.selectedIndex != target) {
      setState(() => _uiState.selectedIndex = target);
    }
    _ensureVisible(target);
  }

  void _ensureVisible(int itemIndex) {
    final scroll = controller.scrollController;
    if (!scroll.hasClients || _columns <= 0 || _tileStride <= 0) return;
    final slot = _slotOfItem(itemIndex);
    final row = slot ~/ _columns;
    final top = _kGridTopPadding + row * _tileStride;
    final bottom = top + _tileHeight;
    final pos = scroll.position;
    double? target;
    if (top < pos.pixels) {
      target = top;
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      target = bottom - pos.viewportDimension;
    }
    if (target == null) return;
    final clamped = target
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    if ((clamped - pos.pixels).abs() < 0.5) return;
    pos.animateTo(
      clamped,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  void _goToTop() {
    final items = _items;
    if (items != null && items.isNotEmpty && _uiState.selectedIndex != 0) {
      setState(() => _uiState.selectedIndex = 0);
    }
    final scroll = controller.scrollController;
    if (scroll.hasClients) {
      scroll.position.jumpTo(scroll.position.minScrollExtent);
    }
    _scheduleVisibilityCheck();
  }

  void _goToBottom() {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final last = items.length - 1;
    if (_uiState.selectedIndex != last) {
      setState(() => _uiState.selectedIndex = last);
    }
    final scroll = controller.scrollController;
    if (scroll.hasClients) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
    }
    _scheduleVisibilityCheck();
  }

  void _openItem(BaseRcmdVideoItemModel item) {
    controller.reportClicked(item);
    unawaited(openVideoDetail(item));
  }

  void _openSelected() {
    final items = _items;
    if (items == null || items.isEmpty) return;
    final index = _clampedSelected(items.length);
    _openItem(items[index]);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // Linux keyboard flow is unified in LinuxShell (scroll + Tab select mode).
    if (Platform.isLinux) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isEditingText()) return KeyEventResult.ignored;

    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final shift = keyboard.isShiftPressed;
    final items = _items;

    if (key != LogicalKeyboardKey.keyG) {
      _lastGAt = 0;
    }

    if (key == LogicalKeyboardKey.keyR && !shift) {
      controller.toTopAndRefresh();
      return KeyEventResult.handled;
    }

    if (items == null || items.isEmpty) {
      return KeyEventResult.ignored;
    }

    final current = _clampedSelected(items.length);
    switch (key) {
      case LogicalKeyboardKey.keyH:
      case LogicalKeyboardKey.arrowLeft:
        if (shift) return KeyEventResult.ignored;
        _select(current - 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyL:
      case LogicalKeyboardKey.arrowRight:
        if (shift) return KeyEventResult.ignored;
        _select(current + 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyK:
      case LogicalKeyboardKey.arrowUp:
        if (shift) return KeyEventResult.ignored;
        _select(current - math.max(1, _columns));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyJ:
      case LogicalKeyboardKey.arrowDown:
        if (shift) return KeyEventResult.ignored;
        _select(current + math.max(1, _columns));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _openSelected();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyW:
        if (shift) return KeyEventResult.ignored;
        unawaited(_watchLater(items[current]));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyG:
        if (shift) {
          _goToBottom();
          return KeyEventResult.handled;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastGAt <= 700) {
          _lastGAt = 0;
          _goToTop();
        } else {
          _lastGAt = now;
        }
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  Future<void> _openSettings() async {
    await Get.to(() => const RcmdSettingsPage());
    if (!mounted) return;
    _requestFocus();
  }

  RcmdCardActions _actionsFor(BaseRcmdVideoItemModel item, int index) {
    return RcmdCardActions(
      watchLater: _watchLater,
      notInterestedLocal: _notInterestedLocal,
      notInterestedServer: _notInterestedServer,
      hideLocal: _hideLocal,
      boostSimilar: _boostSimilar,
      reduceSimilar: _reduceSimilar,
      blockUploader: _blockUploader,
      onOpen: () {
        _uiState.selectedIndex = index;
        _openItem(item);
      },
    );
  }

  Future<void> _watchLater(BaseRcmdVideoItemModel item) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    final bvid = item.bvid;
    final aid = item.aid;
    if (bvid == null && aid == null) {
      SmartDialog.showToast('无法加入稍后再看');
      return;
    }
    final useBvid = bvid?.isNotEmpty == true;
    await UserHttp.toViewLater(
      bvid: useBvid ? bvid : null,
      aid: useBvid ? null : aid,
    );
  }

  Future<void> _notInterestedLocal(BaseRcmdVideoItemModel item) {
    controller.notInterestedLocal(item);
    return Future.value();
  }

  Future<void> _notInterestedServer(BaseRcmdVideoItemModel item) async {
    if (!controller.preferences.useLoginAccount ||
        !Accounts.get(.recommend).isLogin) {
      SmartDialog.showToast('游客推荐不提交反馈，请使用本地隐藏');
      return;
    }
    if (item.goto != 'av') {
      SmartDialog.showToast('该内容暂不支持服务端不感兴趣');
      return;
    }
    final appItem = item is RcmdVideoItemAppModel ? item : null;
    final threePoint = appItem?.threePoint;
    final reasons = <(String, (int?, int?))>[];
    if (threePoint != null) {
      for (final reason in threePoint.dislikeReasons ?? const <Reason>[]) {
        if (reason.id != null) {
          reasons.add((reason.name ?? '不感兴趣', (reason.id, null)));
        }
      }
      for (final feedback in threePoint.feedbacks ?? const <Reason>[]) {
        if (feedback.id != null) {
          reasons.add((feedback.name ?? '反馈', (null, feedback.id)));
        }
      }
    }
    if (reasons.isNotEmpty && appItem != null && appItem.param != null) {
      final picked = await showDialog<(int?, int?)>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('提交到服务端的不感兴趣'),
          contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: reasons
                    .map(
                      (r) => OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(r.$2),
                        child: Text(r.$1),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
          ],
        ),
      );
      if (picked == null) return;
      final (reasonId, feedbackId) = picked;
      if (reasonId == null && feedbackId == null) {
        SmartDialog.showToast('该选项未提供可提交的反馈 ID');
        return;
      }
      SmartDialog.showLoading(msg: '正在提交');
      final res = await VideoHttp.feedDislike(
        reasonId: reasonId,
        feedbackId: feedbackId,
        id: appItem.param!,
        goto: 'av',
      );
      SmartDialog.dismiss();
      if (res.isSuccess) {
        SmartDialog.showToast('已提交不感兴趣');
        controller.removeFromFeed(item);
      } else {
        res.toast();
      }
      return;
    }

    final bvid = item.bvid;
    if (bvid == null || bvid.isEmpty) {
      SmartDialog.showToast('缺少视频标识，无法提交服务端反馈');
      return;
    }
    if (Accounts.get(.recommend).mid != Accounts.main.mid) {
      SmartDialog.showToast('当前来源不支持向此推荐账号提交反馈');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('使用主账号给视频点踩？'),
        content: const Text('该卡片没有推荐反馈接口。点踩会改变视频的评价，仅想减少推荐请取消并使用本地隐藏。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('提交'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    SmartDialog.showLoading(msg: '正在提交');
    final res = await VideoHttp.dislikeVideo(bvid: bvid, type: true);
    SmartDialog.dismiss();
    if (res.isSuccess) {
      SmartDialog.showToast('已点踩');
      controller.removeFromFeed(item);
    } else {
      res.toast();
    }
  }

  Future<void> _hideLocal(BaseRcmdVideoItemModel item) {
    controller.hideVideoLocal(item);
    return Future.value();
  }

  Future<void> _boostSimilar(BaseRcmdVideoItemModel item) {
    controller.increaseSimilar(item);
    return Future.value();
  }

  Future<void> _reduceSimilar(BaseRcmdVideoItemModel item) {
    controller.reduceSimilar(item);
    return Future.value();
  }

  Future<void> _blockUploader(BaseRcmdVideoItemModel item) {
    controller.blockUploader(item.owner.mid);
    return Future.value();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final infoExtent = _infoExtentFor(scaler);
    final gridDelegate = SliverGridDelegateWithExtentAndRatio(
      mainAxisSpacing: _kGridSpacing,
      crossAxisSpacing: _kGridSpacing,
      maxCrossAxisExtent: _kCardMaxExtent,
      childAspectRatio: _kAspectRatio,
      mainAxisExtent: infoExtent,
    );

    return Focus(
      focusNode: _focusNode,
      autofocus: PlatformUtils.isDesktop,
      onKeyEvent: _handleKeyEvent,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _requestFocus(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _updateMetrics(constraints.maxWidth, infoExtent);
              _scheduleVisibilityCheck();
              return refreshIndicator(
                key: controller.refreshKey,
                onRefresh: controller.onRefresh,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNotification,
                  child: CustomScrollView(
                    controller: controller.scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.only(
                          top: Style.cardSpace,
                        ),
                        sliver: Obx(
                          () => _buildBody(
                            colorScheme,
                            controller.loadingState.value,
                            gridDelegate,
                          ),
                        ),
                      ),
                      Obx(() {
                        final err = controller.loadMoreError.value;
                        if (err.isEmpty) {
                          return const SliverToBoxAdapter(
                            child: SizedBox(height: 100),
                          );
                        }
                        return SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    '加载更多失败：$err',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colorScheme.error,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: controller.onLoadMore,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    ColorScheme colorScheme,
    LoadingState<List<dynamic>?> loadingState,
    SliverGridDelegate gridDelegate,
  ) {
    return switch (loadingState) {
      Loading() => SliverGrid(
        gridDelegate: gridDelegate,
        delegate: const SliverSingleChildDelegate(
          count: 10,
          child: RcmdCardSkeleton(),
        ),
      ),
      Success(:final response) => _buildSuccess(
        colorScheme,
        response,
        gridDelegate,
      ),
      Error(:final errMsg) => _buildError(errMsg),
    };
  }

  Widget _buildSuccess(
    ColorScheme colorScheme,
    List<dynamic>? response,
    SliverGridDelegate gridDelegate,
  ) {
    if (response == null || response.isEmpty) {
      return _buildEmptyState(colorScheme);
    }
    _scheduleVisibilityCheck();
    final length = response.length;
    _normalizeSelection(length);
    final dividerIndex = _dividerIndex;
    final slotCount = dividerIndex != null ? length + 1 : length;
    return SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemCount: slotCount,
      itemBuilder: (context, slotIndex) {
        if (!controller.isEnd &&
            controller.loadMoreError.value.isEmpty &&
            slotIndex >= slotCount - 1) {
          controller.onLoadMore();
        }
        if (dividerIndex != null && slotIndex == dividerIndex) {
          return _LastSeenCard(
            colorScheme: colorScheme,
            onTap: () {
              controller
                ..animateToTop()
                ..showRefresh();
            },
          );
        }
        final itemIndex = dividerIndex != null && slotIndex > dividerIndex
            ? slotIndex - 1
            : slotIndex;
        final item = response[itemIndex] as BaseRcmdVideoItemModel;
        final split = LinuxSplitController.maybeInstance;
        if (split != null) {
          return Obx(
            () => RcmdCard(
              key: ObjectKey(item),
              item: item,
              selected:
                  split.vimZone.value == LinuxVimZone.cards &&
                  itemIndex == _clampedSelected(length),
              actions: _actionsFor(item, itemIndex),
            ),
          );
        }
        return RcmdCard(
          key: ObjectKey(item),
          item: item,
          selected: itemIndex == _clampedSelected(length),
          actions: _actionsFor(item, itemIndex),
        );
      },
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    final filteredEmpty = controller.isFilteredEmpty;
    final rateLimited = controller.emptyReason.value.name == 'rateLimited';
    final filteredCount = controller.filteredOutCount;
    final title = filteredEmpty
        ? '推荐内容已全部被过滤或去重'
        : rateLimited
        ? '推荐请求已被限流'
        : '暂无可显示的推荐内容';
    final subtitle = filteredEmpty
        ? (filteredCount > 0
              ? '当前设置过滤了 $filteredCount 条内容，可调整推荐设置或重试'
              : '可调整推荐设置或重试')
        : rateLimited
        ? '请稍后再试，或切换推荐来源'
        : '可能被过滤规则全部过滤，或当前推荐来源暂时不可用';
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.explore_off,
              size: 56,
              color: colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colorScheme.outline),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _openSettings,
                  icon: const Icon(Icons.tune, size: 17),
                  label: const Text('推荐设置'),
                ),
                FilledButton.tonalIcon(
                  onPressed: controller.onReload,
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('重新加载'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(String? errMsg) {
    return SliverToBoxAdapter(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HttpError(
            isSliver: false,
            errMsg: errMsg,
            onReload: controller.onReload,
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 40),
            child: OutlinedButton.icon(
              onPressed: _openSettings,
              icon: const Icon(Icons.tune, size: 17),
              label: const Text('推荐设置'),
            ),
          ),
        ],
      ),
    );
  }
}

class _LastSeenCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  const _LastSeenCard({
    required this.colorScheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: const BorderRadius.all(Radius.circular(6)),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        onTap: onTap,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '上次看到这里\n点击刷新',
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}
