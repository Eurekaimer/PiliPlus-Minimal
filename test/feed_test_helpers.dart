import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';

RcmdVideoItemModel webVideo({
  int? aid,
  String? bvid,
  String title = '测试视频',
  int duration = 120,
  int? mid = 100,
  String? category = '动画',
  bool followed = false,
  bool live = false,
  bool ad = false,
  int? cid,
  String goto = 'av',
}) {
  return RcmdVideoItemModel.fromJson({
    'id': ?aid,
    'bvid': ?bvid,
    'title': title,
    'duration': duration,
    'goto': live ? 'live' : goto,
    'owner': {'mid': mid, 'name': 'UP'},
    'stat': {'view': 1000, 'like': 100},
    'tname': ?category,
    if (followed) 'is_followed': 1,
    if (ad) 'ad_info': {'creative_id': 9},
    'cid': ?cid,
  });
}

RcmdVideoItemAppModel appVideo({
  int? aid = 1001,
  String? bvid,
  String title = 'App 视频',
  int duration = 120,
  int? mid = 100,
  String? category = '动画',
  bool followed = false,
  bool live = false,
  bool ad = false,
  int? cid,
}) {
  return RcmdVideoItemAppModel.fromJson({
    if (aid != null) 'param': aid.toString(),
    'bvid': ?bvid,
    if (aid != null)
      'player_args': {'aid': aid, 'cid': cid, 'duration': duration},
    'title': title,
    'card_goto': live ? 'live' : 'av',
    'args': {
      'up_id': mid,
      'up_name': 'UP',
      'tname': category,
      if (followed) 'is_followed': 1,
    },
    'cover_left_text_1': '1000',
    'cover_left_text_2': '20',
    'stat': {'view': 1000, 'like': 100},
    if (followed) 'rcmd_reason': '已关注',
    if (ad) 'ad_info': {'creative_id': 9},
    'cid': ?cid,
  });
}

FeedPreferences makePrefs({
  FeedFilterConfig? filters,
  FeedDeduplicationConfig? deduplication,
  FeedRankingConfig? ranking,
  RcmdMode mode = RcmdMode.filtered,
}) {
  return FeedPreferences(
    mode: mode,
    filters: filters,
    deduplication: deduplication,
    ranking: ranking,
  );
}
