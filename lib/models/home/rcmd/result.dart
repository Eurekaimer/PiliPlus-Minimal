import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/parse_int.dart';

class RcmdVideoItemAppModel extends BaseRcmdVideoItemModel {
  int? get id => aid;
  String? talkBack;

  String? cardType;
  ThreePoint? threePoint;

  RcmdVideoItemAppModel.fromJson(Map<String, dynamic> json) {
    final playerArgs = _asMap(json['player_args']);
    final args = _asMap(json['args']);
    final statJson = _asMap(json['stat']);
    final cardGoto = _asNonEmptyString(json['card_goto']);
    final gotoValue = cardGoto ?? _asNonEmptyString(json['goto']);

    aid =
        safeToInt(playerArgs?['aid']) ??
        safeToInt(json['param']) ??
        safeToInt(args?['aid']) ??
        safeToInt(json['aid']);
    bvid = _asNonEmptyString(json['bvid']);
    if (bvid == null && aid != null && aid! > 0) {
      bvid = IdUtils.av2bv(aid!);
    }
    cid = safeToInt(playerArgs?['cid']) ?? safeToInt(json['cid']);
    cover = _asNonEmptyString(json['cover']) ?? _asNonEmptyString(json['pic']);
    stat = RcmdStat.fromJson(json);
    if (stat.view == null || (stat.view == 0 && statJson?['view'] != null)) {
      stat.view = safeToInt(statJson?['view']);
    }
    if (stat.like == null || (stat.like == 0 && statJson?['like'] != null)) {
      stat.like = safeToInt(statJson?['like']);
    }
    // 改用player_args中的duration作为原始数据（秒数）
    duration =
        safeToInt(playerArgs?['duration']) ?? safeToInt(json['duration']) ?? -1;
    title = _asString(json['title']);
    goto = gotoValue;
    owner = RcmdOwner.fromJson(json, goto);
    rcmdReason = _asNonEmptyString(json['rcmd_reason']);
    if (rcmdReason == '竖屏') rcmdReason = null;
    if (rcmdReason != null && rcmdReason!.contains('赞')) {
      // 有时能在推荐原因里获得点赞数
      (stat as RcmdStat).like = NumUtils.parseNum(rcmdReason!);
    }
    // 由于app端api并不会直接返回与owner的关注状态
    // 所以借用推荐原因是否为“已关注”、“新关注”判别关注状态，从而与web端接口等效
    final reasonFollowed = const {'已关注', '新关注'}.contains(rcmdReason);
    final argFollowed = args?['is_followed'];
    isFollowed =
        reasonFollowed ||
        json['is_followed'] == 1 ||
        json['is_followed'] == true ||
        json['is_followed'] == '1' ||
        argFollowed == 1 ||
        argFollowed == true ||
        argFollowed == '1';
    // 如果是，就无需再显示推荐原因，交由view统一处理即可
    if (reasonFollowed) rcmdReason = null;

    param = safeToInt(json['param']) ?? safeToInt(args?['season_id']);
    uri = _asNonEmptyString(json['uri']);
    talkBack = _asNonEmptyString(json['talk_back']);

    if (goto == 'bangumi') {
      pgcBadge = _asNonEmptyString(json['cover_right_text']);
    }

    cardType = _asNonEmptyString(json['card_type']);
    threePoint = json['three_point_v2'] != null
        ? ThreePoint.fromJson(json['three_point_v2'])
        : null;
    desc = _asNonEmptyString(json['desc']) ?? _asNonEmptyString(args?['desc']);
    category =
        _asNonEmptyString(args?['tname']) ??
        _asNonEmptyString(json['tname']) ??
        _asNonEmptyString(playerArgs?['tname']) ??
        _asNonEmptyString(json['category']);
    isLive = _detectAppLive(json, goto);
    isAd = _detectAppAd(json, goto);
    isInvalid = _detectAppInvalid(
      aid: aid,
      bvid: bvid,
      param: param,
      uri: uri,
    );
  }
}

class RcmdStat extends BaseStat {
  RcmdStat.fromJson(Map<String, dynamic> json) {
    view = NumUtils.parseNum((json["cover_left_text_1"] ?? '').toString());
    danmu = NumUtils.parseNum((json["cover_left_text_2"] ?? '').toString());
    final stat = json['stat'];
    if (stat is Map) {
      like = safeToInt(stat['like']);
    }
  }
}

class RcmdOwner extends BaseOwner {
  RcmdOwner.fromJson(Map<String, dynamic> json, String? goto) {
    final args = _asMap(json['args']);
    final descButton = _asMap(json['desc_button']);
    final owner = _asMap(json['owner']);
    final ownerName =
        _asNonEmptyString(args?['up_name']) ??
        _asNonEmptyString(descButton?['text']) ??
        _asNonEmptyString(owner?['name']) ??
        _asNonEmptyString(json['up_name']) ??
        _asNonEmptyString(json['author']);
    name = goto == 'av'
        ? (_asNonEmptyString(args?['up_name']) ?? ownerName ?? '')
        : (_asNonEmptyString(descButton?['text']) ?? ownerName ?? '');
    mid =
        safeToInt(args?['up_id']) ??
        safeToInt(owner?['mid']) ??
        safeToInt(json['mid']) ??
        0;
  }
}

class ThreePoint {
  List<Reason>? dislikeReasons;
  List<Reason>? feedbacks;
  // int? watchLater;

  ThreePoint.fromJson(List json) {
    for (final elem in json) {
      if (elem is! Map) continue;
      switch (elem['type']) {
        // case 'watch_later':
        //   watchLater = 1;
        //   break;
        case 'feedback':
          feedbacks = (elem['reasons'] as List?)
              ?.whereType<Map>()
              .map((i) => Reason.fromJson(Map<String, dynamic>.from(i)))
              .toList();
          break;
        case 'dislike':
          dislikeReasons = (elem['reasons'] as List?)
              ?.whereType<Map>()
              .map((i) => Reason.fromJson(Map<String, dynamic>.from(i)))
              .toList();
          break;
      }
    }
  }
}

class Reason {
  int? id;
  String? name;
  String? toast;

  Reason.fromJson(Map<String, dynamic> json) {
    id = safeToInt(json['id']);
    name = json['name'] as String?;
    toast = json['toast'] as String?;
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

bool _detectAppLive(Map<String, dynamic> json, String? goto) {
  final cardGoto = _asNonEmptyString(json['card_goto']);
  final args = _asMap(json['args']);
  return goto == 'live' ||
      goto == 'live_room' ||
      goto == 'live_rcmd' ||
      cardGoto == 'live' ||
      cardGoto == 'live_room' ||
      args?['live_room'] != null ||
      json['live_room'] != null ||
      json['roomid'] != null;
}

bool _detectAppAd(Map<String, dynamic> json, String? goto) {
  final cardGoto = _asNonEmptyString(json['card_goto']);
  return goto == 'ad' ||
      (goto != null && goto.startsWith('ad_')) ||
      (cardGoto != null && (cardGoto == 'ad' || cardGoto.startsWith('ad_'))) ||
      json['ad_info'] != null ||
      json['is_ad'] == true ||
      json['is_ad'] == 1 ||
      json['promotion'] == true;
}

bool _detectAppInvalid({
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
