import 'package:PiliPlus/common/skeleton/skeleton.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 推荐卡片的操作集合。
///
/// 卡片只负责展示与触发，具体是本地操作还是服务端反馈由 controller 决定。
class RcmdCardActions {
  final Future<void> Function(BaseRcmdVideoItemModel item)? watchLater;
  final Future<void> Function(BaseRcmdVideoItemModel item)? notInterestedLocal;
  final Future<void> Function(BaseRcmdVideoItemModel item)? notInterestedServer;
  final Future<void> Function(BaseRcmdVideoItemModel item)? hideLocal;
  final Future<void> Function(BaseRcmdVideoItemModel item)? boostSimilar;
  final Future<void> Function(BaseRcmdVideoItemModel item)? reduceSimilar;
  final Future<void> Function(BaseRcmdVideoItemModel item)? blockUploader;
  final VoidCallback? onOpen;

  const RcmdCardActions({
    this.watchLater,
    this.notInterestedLocal,
    this.notInterestedServer,
    this.hideLocal,
    this.boostSimilar,
    this.reduceSimilar,
    this.blockUploader,
    this.onOpen,
  });
}

class RcmdCard extends StatefulWidget {
  final BaseRcmdVideoItemModel item;
  final RcmdCardActions actions;
  final bool selected;
  final VoidCallback? onHoverEnter;

  const RcmdCard({
    super.key,
    required this.item,
    required this.actions,
    this.selected = false,
    this.onHoverEnter,
  });

  @override
  State<RcmdCard> createState() => _RcmdCardState();
}

class _RcmdCardState extends State<RcmdCard> {
  bool _hovered = false;

  BaseRcmdVideoItemModel get item => widget.item;
  RcmdCardActions get actions => widget.actions;

  String? get _bvid => item.bvid?.isNotEmpty == true ? item.bvid : null;

  String? get _link {
    if (_bvid case final bvid?) {
      return 'https://www.bilibili.com/video/$bvid';
    }
    if (item.uri?.isNotEmpty == true) {
      return item.uri;
    }
    if (item.goto == 'bangumi' && item.param != null) {
      return 'https://www.bilibili.com/bangumi/play/ep${item.param}';
    }
    return null;
  }

  bool get _canWatchLater =>
      actions.watchLater != null && (_bvid != null || item.aid != null);
  bool get _canCopyLink => _link != null;
  bool get _canNotInterestedLocal => actions.notInterestedLocal != null;
  bool get _canNotInterestedServer =>
      actions.notInterestedServer != null && item.goto == 'av';
  bool get _canBlockUploader =>
      actions.blockUploader != null &&
      item.owner.mid != null &&
      item.owner.mid != 0;

  Future<void> _invoke(
    Future<void> Function(BaseRcmdVideoItemModel item)? action,
  ) async {
    if (action == null) return;
    try {
      await action(item);
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _open() async {
    final onOpen = actions.onOpen;
    if (onOpen != null) {
      onOpen();
      return;
    }
    await openVideoDetail(item);
  }

  Future<void> _copyLink() async {
    final link = _link;
    if (link == null) {
      SmartDialog.showToast('没有可复制的链接');
      return;
    }
    await Utils.copyText(link);
  }

  Future<void> _showContextMenuFromButton(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject();
    if (box is RenderBox) {
      await _showContextMenu(
        box.localToGlobal(box.size.bottomRight(Offset.zero)),
      );
    } else {
      await _showContextMenu(Offset.zero);
    }
  }

  Future<void> _showContextMenu(Offset globalPosition) async {
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final pos = overlay.globalToLocal(globalPosition);
    final actions = <_RcmdMenuAction>[
      if (_canWatchLater)
        _RcmdMenuAction(
          label: '稍后再看',
          icon: Icons.schedule,
          onTap: () => _invoke(widget.actions.watchLater),
        ),
      if (_canCopyLink)
        _RcmdMenuAction(
          label: '复制链接',
          icon: Icons.link,
          onTap: _copyLink,
        ),
      if (_canNotInterestedLocal)
        _RcmdMenuAction(
          label: '不感兴趣（本地）',
          icon: Icons.thumb_down_outlined,
          onTap: () => _invoke(widget.actions.notInterestedLocal),
        ),
      if (_canNotInterestedServer)
        _RcmdMenuAction(
          label: '不感兴趣（提交服务端）',
          icon: Icons.thumb_down_outlined,
          onTap: () => _invoke(widget.actions.notInterestedServer),
        ),
      if (widget.actions.hideLocal != null)
        _RcmdMenuAction(
          label: '本地隐藏此视频',
          icon: Icons.visibility_off_outlined,
          onTap: () => _invoke(widget.actions.hideLocal),
        ),
      if (widget.actions.boostSimilar != null)
        _RcmdMenuAction(
          label: '增加此类推荐',
          icon: Icons.add_circle_outline,
          onTap: () => _invoke(widget.actions.boostSimilar),
        ),
      if (widget.actions.reduceSimilar != null)
        _RcmdMenuAction(
          label: '减少此类推荐',
          icon: Icons.remove_circle_outline,
          onTap: () => _invoke(widget.actions.reduceSimilar),
        ),
      if (_canBlockUploader)
        _RcmdMenuAction(
          label: '屏蔽此 UP',
          icon: Icons.block,
          onTap: () => _invoke(widget.actions.blockUploader),
        ),
    ];
    if (actions.isEmpty) return;
    final selected = await showMenu<_RcmdMenuAction>(
      context: context,
      position: RelativeRect.fromLTRB(
        pos.dx,
        pos.dy,
        overlay.size.width - pos.dx,
        overlay.size.height - pos.dy,
      ),
      items: actions
          .map(
            (action) => PopupMenuItem<_RcmdMenuAction>(
              value: action,
              height: 38,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(action.icon, size: 16),
                  const SizedBox(width: 8),
                  Text(action.label, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          )
          .toList(),
    );
    if (selected != null) {
      await selected.onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final title = item.title;
    final ownerName = item.owner.name ?? '';
    final duration = item.duration;
    final viewCount = item.stat.view;
    final pubdate = item.pubdate;
    final selected = widget.selected;

    final borderColor = selected
        ? colorScheme.primary
        : _hovered
        ? colorScheme.outline.withValues(alpha: 0.5)
        : colorScheme.outlineVariant.withValues(alpha: 0.45);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) {
          setState(() => _hovered = true);
          widget.onHoverEnter?.call();
        }
      },
      onExit: (_) {
        if (_hovered) {
          setState(() => _hovered = false);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapUp: PlatformUtils.isMobile
            ? null
            : (details) => _showContextMenu(details.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(6)),
            border: Border.all(
              color: borderColor,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: _open,
              onLongPress: PlatformUtils.isMobile
                  ? () => imageSaveDialog(
                      title: title,
                      cover: item.cover,
                      bvid: _bvid,
                    )
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        NetworkImgLayer.adaptive(
                          src: item.cover,
                          borderRadius: BorderRadius.zero,
                        ),
                        if (duration > 0)
                          PBadge(
                            bottom: 6,
                            right: 6,
                            size: .small,
                            type: .gray,
                            text: DurationUtils.formatDuration(duration),
                          ),
                        if (item.goto == 'bangumi' && item.pgcBadge != null)
                          PBadge(
                            top: 6,
                            left: 6,
                            size: .small,
                            type: .primary,
                            text: item.pgcBadge,
                          ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: !_hovered,
                            child: AnimatedOpacity(
                              opacity: _hovered ? 1 : 0,
                              duration: const Duration(milliseconds: 120),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_canWatchLater)
                                      _HoverAction(
                                        tooltip: '稍后再看',
                                        icon: Icons.schedule,
                                        onTap: () =>
                                            _invoke(actions.watchLater),
                                      ),
                                    if (_canNotInterestedLocal)
                                      _HoverAction(
                                        tooltip: '不感兴趣（本地）',
                                        icon: Icons.thumb_down_outlined,
                                        onTap: () => _invoke(
                                          actions.notInterestedLocal,
                                        ),
                                      ),
                                    if (_canBlockUploader)
                                      _HoverAction(
                                        tooltip: '屏蔽此 UP',
                                        icon: Icons.block,
                                        onTap: () =>
                                            _invoke(actions.blockUploader),
                                      ),
                                    if (_canCopyLink)
                                      _HoverAction(
                                        tooltip: '复制链接',
                                        icon: Icons.link,
                                        onTap: _copyLink,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (PlatformUtils.isMobile)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Builder(
                              builder: (buttonContext) => Material(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () =>
                                      _showContextMenuFromButton(buttonContext),
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.more_vert,
                                      size: 18,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.35,
                                fontWeight: FontWeight.w500,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ownerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  semanticsLabel: 'UP：$ownerName',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.outline,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              StatWidget(
                                type: .play,
                                value: viewCount,
                                iconSize: 12,
                              ),
                              if (pubdate != null && pubdate > 0) ...[
                                const SizedBox(width: 6),
                                Text(
                                  DateFormatUtils.dateFormat(pubdate),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.outline,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RcmdMenuAction {
  final String label;
  final IconData icon;
  final Future<void> Function() onTap;

  const _RcmdMenuAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });
}

class _HoverAction extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  const _HoverAction({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Material(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            onTap: onTap,
            child: SizedBox(
              width: 28,
              height: 28,
              child: Icon(icon, size: 16, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class RcmdCardSkeleton extends StatelessWidget {
  const RcmdCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final color = ColorScheme.of(context).onInverseSurface;
    return Skeleton(
      child: Container(
        decoration: BoxDecoration(
          color: ColorScheme.of(context).surface,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(color: color),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(width: 180, height: 13, color: color),
                    Container(width: 120, height: 13, color: color),
                    Row(
                      children: [
                        Container(width: 60, height: 11, color: color),
                        const Spacer(),
                        Container(width: 36, height: 11, color: color),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 保留上游 VideoCardV 的视频/番剧/PGC/动态打开逻辑。
Future<void> openVideoDetail(BaseRcmdVideoItemModel videoItem) async {
  switch (videoItem.goto) {
    case 'bangumi':
      final epId = videoItem.param;
      if (epId != null) {
        await PageUtils.viewPgc(epId: epId);
      } else if (videoItem.uri?.isNotEmpty == true) {
        PiliScheme.routePushFromUrl(videoItem.uri!);
      }
      return;
    case 'av':
      final aid = videoItem.aid;
      final bvid = videoItem.bvid ?? (aid != null ? IdUtils.av2bv(aid) : null);
      if (bvid == null) {
        if (videoItem.uri?.isNotEmpty == true) {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        }
        return;
      }
      var cid = videoItem.cid;
      Dimension? dimension;
      if (videoItem is RcmdVideoItemAppModel) {
        dimension = videoItem.uri?.dimension;
      }
      if (cid == null) {
        if (await SearchHttp.ab2cWithDimension(aid: aid, bvid: bvid)
            case final res?) {
          cid = res.cid;
          dimension ??= res.dimension;
        }
      }
      if (cid != null) {
        PageUtils.toVideoPage(
          aid: aid,
          bvid: bvid,
          cid: cid,
          cover: videoItem.cover,
          title: videoItem.title,
          dimension: dimension,
        );
      } else if (videoItem.uri?.isNotEmpty == true) {
        PiliScheme.routePushFromUrl(videoItem.uri!);
      }
      return;
    case 'picture':
      try {
        if (videoItem.uri?.isNotEmpty == true) {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        }
      } catch (err) {
        SmartDialog.showToast(err.toString());
      }
      return;
    default:
      if (videoItem.uri?.isNotEmpty == true) {
        PiliScheme.routePushFromUrl(videoItem.uri!);
      }
      return;
  }
}
