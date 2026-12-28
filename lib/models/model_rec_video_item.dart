import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/parse_int.dart';

abstract class BaseRcmdVideoItemModel extends BaseVideoItemModel {
  String? goto;
  String? uri;
  String? rcmdReason;

  /// 分区名（可能缺失）
  String? category;

  /// 明确的直播卡片
  bool isLive = false;

  /// 明确的广告/推广卡片
  bool isAd = false;

  /// 无法识别的无效卡片（缺少可定位的视频标识等）
  bool isInvalid = false;

  // app推荐专属
  int? param;
  String? pgcBadge;

  bool get isLiveCard =>
      isLive || goto == 'live' || goto == 'live_room' || goto == 'live_rcmd';

  bool get isAdCard =>
      isAd || (goto != null && goto!.startsWith('ad_')) || goto == 'ad';
}

class RcmdVideoItemModel extends BaseRcmdVideoItemModel {
  RcmdVideoItemModel.fromJson(Map<String, dynamic> json) {
    final ownerJson = _asMap(json['owner']);
    final statJson = _asMap(json['stat']);
    final args = _asMap(json['args']);
    aid = safeToInt(json['id']) ?? safeToInt(json['aid']);
    bvid = _asNonEmptyString(json['bvid']);
    if (bvid == null && aid != null && aid! > 0) {
      bvid = IdUtils.av2bv(aid!);
    }
    cid = safeToInt(json['cid']);
    goto = _asNonEmptyString(json['goto']);
    uri = _asNonEmptyString(json['uri']);
    cover = _asNonEmptyString(json['pic']) ?? _asNonEmptyString(json['cover']);
    title = _asString(json['title']);
    duration = safeToInt(json['duration']) ?? -1;
    pubdate = safeToInt(json['pubdate']);
    param =
        safeToInt(json['param']) ??
        safeToInt(args?['season_id']) ??
        safeToInt(json['season_id']) ??
        safeToInt(json['roomid']);
    owner = ownerJson != null
        ? Owner.fromJson(ownerJson)
        : Owner(mid: safeToInt(json['mid']), name: _asString(json['author']));
    stat = Stat.fromJson({
      'view': safeToInt(statJson?['view']),
      'like': safeToInt(statJson?['like']),
      'danmaku': safeToInt(statJson?['danmaku']),
    });
    isFollowed =
        json['is_followed'] == 1 ||
        json['is_followed'] == true ||
        json['is_followed'] == '1';
    final reason = json['rcmd_reason'];
    if (reason is Map) {
      rcmdReason = _asNonEmptyString(reason['content']);
    } else {
      rcmdReason = _asNonEmptyString(reason);
    }
    category =
        _asNonEmptyString(json['tname']) ??
        _asNonEmptyString(args?['tname']) ??
        _asNonEmptyString(json['category']);
    isLive = _detectLive(json, goto);
    isAd = _detectAd(json, goto);
    isInvalid = _detectInvalid(
      aid: aid,
      bvid: bvid,
      param: param,
      uri: uri,
    );
  }
}

Map<String, dynamic>? _asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

String _asString(dynamic value) => value is String ? value : '';

String? _asNonEmptyString(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

bool _detectLive(Map<String, dynamic> json, String? goto) {
  final cardGoto = _asNonEmptyString(json['card_goto']);
  return goto == 'live' ||
      goto == 'live_room' ||
      goto == 'live_rcmd' ||
      cardGoto == 'live' ||
      cardGoto == 'live_room' ||
      json['live_room'] != null ||
      json['roomid'] != null ||
      json['live_status'] != null;
}

bool _detectAd(Map<String, dynamic> json, String? goto) {
  final cardGoto = _asNonEmptyString(json['card_goto']);
  final cardType = _asNonEmptyString(json['card_type']);
  return goto == 'ad' ||
      (goto != null && goto.startsWith('ad_')) ||
      (cardGoto != null && (cardGoto == 'ad' || cardGoto.startsWith('ad_'))) ||
      cardType == 'ad' ||
      json['ad_info'] != null ||
      json['is_ad'] == true ||
      json['is_ad'] == 1 ||
      json['promotion'] == true;
}

bool _detectInvalid({
  required int? aid,
  required String? bvid,
  required int? param,
  required String? uri,
}) {
  final hasAid = aid != null && aid > 0;
  final hasBvid = bvid != null && bvid.isNotEmpty;
  final hasParam = param != null && param > 0;
  final hasUri = uri != null && uri.isNotEmpty;
  return !hasAid && !hasBvid && !hasParam && !hasUri;
}
