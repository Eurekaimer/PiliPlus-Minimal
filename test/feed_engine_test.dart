import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/pages/rcmd/feed_engine.dart';
import 'package:PiliPlus/pages/rcmd/feed_history.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feed_test_helpers.dart';

FeedProcessResult process(
  List<BaseRcmdVideoItemModel> candidates,
  FeedPreferences preferences, {
  Set<String> sessionKeys = const {},
  FeedAccountHistory? accountHistory,
  int nowMs = 1_000_000,
  Set<String> watchedKeys = const {},
  Set<int> watchedCids = const {},
  Set<int> globalBlockedMids = const {},
}) {
  return FeedEngine.filterBatch(
    candidates: candidates,
    preferences: preferences,
    sessionKeys: sessionKeys,
    accountHistory: accountHistory ?? FeedAccountHistory(),
    nowMs: nowMs,
    watchedKeys: watchedKeys,
    watchedCids: watchedCids,
    globalBlockedMids: globalBlockedMids,
  );
}

void main() {
  group('过滤与边界', () {
    test('空列表与单个视频', () {
      final preferences = makePrefs();
      final empty = process(const [], preferences);
      expect(empty.accepted, isEmpty);
      expect(empty.rejectedCount, 0);

      final single = webVideo(aid: 1);
      final result = process([single], preferences);
      expect(result.accepted, [single]);
      expect(result.acceptedKeys, {'av:1'});
    });

    test('默认隐藏直播和广告，关闭开关或已关注也不会绕过明确屏蔽', () {
      final live = webVideo(aid: 1, live: true);
      final ad = webVideo(aid: 2, ad: true);
      final normal = webVideo(aid: 3);
      final defaults = makePrefs();
      final hidden = process([live, ad, normal], defaults);
      expect(hidden.accepted, [normal]);
      expect(hidden.rejectedByReason[FeedRejectReason.live], 1);
      expect(hidden.rejectedByReason[FeedRejectReason.ad], 1);

      final followedLive = webVideo(aid: 4, live: true, followed: true);
      expect(process([followedLive], defaults).accepted, isEmpty);

      final showAll = makePrefs(
        filters: FeedFilterConfig(hideLive: false, hideAds: false),
      );
      final shown = process([live, ad], showAll);
      expect(shown.accepted, [live, ad]);
    });

    test('明确屏蔽 UID 优先于已关注豁免，关注豁免跳过关键词/分区/时长', () {
      final followedBlocked = webVideo(aid: 1, mid: 42, followed: true);
      final followedKeyword = webVideo(
        aid: 2,
        followed: true,
        title: '包含敏感词',
      );
      final followedShort = webVideo(aid: 3, followed: true, duration: 5);
      final preferences = makePrefs(
        filters: FeedFilterConfig(
          blockedUploaders: [42],
          blockedKeywords: ['敏感词'],
          minDuration: 60,
        ),
      );
      final result = process(
        [followedBlocked, followedKeyword, followedShort],
        preferences,
      );
      expect(result.accepted, [followedKeyword, followedShort]);
      expect(result.rejectedByReason[FeedRejectReason.blockedUploader], 1);

      final noExempt = makePrefs(
        filters: FeedFilterConfig(
          blockedUploaders: [42],
          blockedKeywords: ['敏感词'],
          minDuration: 60,
          followedExempt: false,
        ),
      );
      expect(
        process([followedKeyword, followedShort], noExempt).accepted,
        isEmpty,
      );

      // 全局本地拉黑 UID 同样优先于关注豁免。
      expect(
        process(
          [followedBlocked],
          makePrefs(),
          globalBlockedMids: {42},
        ).accepted,
        isEmpty,
      );
    });

    test('关键词字面匹配，不把正则元字符当表达式', () {
      final literal = webVideo(aid: 1, title: '测试 a.b 视频');
      final notLiteral = webVideo(aid: 2, title: '测试 axb 视频');
      final preferences = makePrefs(
        filters: FeedFilterConfig(blockedKeywords: ['A.B']),
      );
      final result = process([literal, notLiteral], preferences);
      expect(result.accepted, [notLiteral]);
      expect(result.rejectedByReason[FeedRejectReason.keyword], 1);
    });

    test('独立正则过滤，运行时非法/不安全正则不会阻塞加载', () {
      final adTitle = webVideo(aid: 1, title: '广告123');
      final normal = webVideo(aid: 2, title: '普通视频');
      final preferences = makePrefs(
        filters: FeedFilterConfig(
          blockedKeywordsRegex: [r'^广告\d+$'],
        ),
      );
      final result = process([adTitle, normal], preferences);
      expect(result.accepted, [normal]);
      expect(result.rejectedByReason[FeedRejectReason.keywordRegex], 1);

      final broken = FeedFilterConfig(
        blockedKeywordsRegex: ['[', '广告', '(a+)+', '(?=回溯)', r'(a)\1'],
      );
      final brokenResult = process(
        [adTitle, normal],
        makePrefs(filters: broken),
      );
      expect(brokenResult.accepted, [normal]);
      expect(FeedEngine.compileRegexes(['(?=x)', '(a+)+', '广告']).length, 1);
    });

    test('分区过滤与时长边界（缺失时长正常降级）', () {
      final game = webVideo(aid: 1, category: '游戏');
      final animation = webVideo(aid: 2, category: '动画');
      final unknownDuration = webVideo(aid: 3, duration: -1, category: '动画');
      final zeroDuration = webVideo(aid: 4, duration: 0, category: '动画');
      final preferences = makePrefs(
        filters: FeedFilterConfig(blockedCategories: ['游戏']),
      );
      final categories = process(
        [game, animation, unknownDuration, zeroDuration],
        preferences,
      );
      expect(categories.accepted, [animation, unknownDuration, zeroDuration]);

      FeedFilterConfig durationFilter({int min = 60, int? max = 600}) =>
          FeedFilterConfig(minDuration: min, maxDuration: max);
      final durations = [
        webVideo(aid: 10, duration: 59),
        webVideo(aid: 11, duration: 60),
        webVideo(aid: 12, duration: 600),
        webVideo(aid: 13, duration: 601),
        webVideo(aid: 14, duration: -1),
        webVideo(aid: 15, duration: 0),
      ];
      final result = process(
        durations,
        makePrefs(filters: durationFilter()),
      );
      expect(
        result.accepted.map((e) => e.aid).toList(),
        [11, 12, 14, 15],
      );
      expect(result.rejectedByReason[FeedRejectReason.minDuration], 1);
      expect(result.rejectedByReason[FeedRejectReason.maxDuration], 1);
    });

    test('已观看过滤使用本地/远端记录和播放进度 cid', () {
      final byId = webVideo(aid: 1);
      final byCid = webVideo(aid: 2, cid: 888);
      final normal = webVideo(aid: 3);
      final preferences = makePrefs(
        filters: FeedFilterConfig(hideWatched: true),
      );
      final result = process(
        [byId, byCid, normal],
        preferences,
        watchedKeys: {'av:1'},
        watchedCids: {888},
      );
      expect(result.accepted, [normal]);
      expect(result.rejectedByReason[FeedRejectReason.watched], 2);

      final history = FeedAccountHistory()..recordWatched('av:3', 1);
      expect(
        process([normal], preferences, accountHistory: history).accepted,
        isEmpty,
      );

      // 原始模式跳过长/已观看等偏好过滤。
      final original = makePrefs(
        mode: RcmdMode.original,
        filters: FeedFilterConfig(
          hideWatched: true,
          minDuration: 60,
        ),
      );
      final short = webVideo(aid: 9, duration: 5);
      expect(
        process(
          [short],
          original,
          watchedKeys: {'av:9'},
        ).accepted,
        [short],
      );
    });

    test('原始模式仍执行明确屏蔽与去重', () {
      final blockedUid = webVideo(aid: 1, mid: 7);
      final blockedKeyword = webVideo(aid: 2, title: '敏感词');
      final duplicate = webVideo(aid: 3, bvid: IdUtils.av2bv(3));
      final duplicateByAid = webVideo(aid: 3);
      final preferences = makePrefs(
        mode: RcmdMode.original,
        filters: FeedFilterConfig(
          blockedUploaders: [7],
          blockedKeywords: ['敏感词'],
        ),
      );
      final result = process(
        [blockedUid, blockedKeyword, duplicate, duplicateByAid],
        preferences,
      );
      expect(result.accepted, [duplicate]);
      expect(result.rejectedByReason[FeedRejectReason.duplicateBatch], 1);
    });

    test('全部视频被过滤时返回空结果并统计过滤数量', () {
      final candidates = [
        webVideo(aid: 1, live: true),
        webVideo(aid: 2, ad: true),
        webVideo(aid: 3, title: '敏感词'),
      ];
      final result = process(
        candidates,
        makePrefs(filters: FeedFilterConfig(blockedKeywords: ['敏感词'])),
      );
      expect(result.accepted, isEmpty);
      expect(result.rejectedCount, 3);
    });
  });

  group('去重与历史记录', () {
    test('同批次重复视频与 BVID/AID 跨标识去重', () {
      const aid = 123456;
      final bvid = IdUtils.av2bv(aid);
      final candidates = [
        webVideo(aid: aid),
        webVideo(bvid: bvid),
        webVideo(aid: aid),
        webVideo(bvid: bvid),
      ];
      final result = process(candidates, makePrefs());
      expect(result.accepted.length, 1);
      expect(result.acceptedKeys, {'av:$aid'});
      expect(result.rejectedByReason[FeedRejectReason.duplicateBatch], 3);

      // 无 aid 时仅凭 bvid（前缀大小写可归一，主体大小写敏感）仍与 aid 归一。
      final fromAid = webVideo(aid: aid);
      final fromBvid = webVideo(bvid: bvid.replaceFirst('BV', 'bv'));
      expect(
        process([fromAid, fromBvid], makePrefs()).accepted.length,
        1,
      );
    });

    test('分页会话去重与刷新历史去重可配置', () {
      final first = webVideo(aid: 1);
      final preferences = makePrefs();
      final page1 = process([first], preferences);
      final page2 = process(
        [first, webVideo(aid: 2)],
        preferences,
        sessionKeys: page1.acceptedKeys,
      );
      expect(page2.accepted.map((e) => e.aid).toList(), [2]);
      expect(page2.rejectedByReason[FeedRejectReason.duplicateSession], 1);

      final history = FeedAccountHistory()
        ..recordSeen('av:1', 1000, maxEntries: 10);
      final historyDisabled = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 0),
      );
      expect(
        process([first], historyDisabled, accountHistory: history).accepted,
        [first],
      );

      final history24 = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 24),
      );
      // 23 小时后仍去重。
      expect(
        process(
          [first],
          history24,
          accountHistory: history,
          nowMs: 1000 + 23 * Duration.millisecondsPerHour,
        ).accepted,
        isEmpty,
      );
      // 25 小时后过期。
      expect(
        process(
          [first],
          history24,
          accountHistory: history,
          nowMs: 1000 + 25 * Duration.millisecondsPerHour,
        ).accepted,
        [first],
      );

      final history168 = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 168),
      );
      expect(
        process(
          [first],
          history168,
          accountHistory: history,
          nowMs: 1000 + 6 * Duration.millisecondsPerDay,
        ).accepted,
        isEmpty,
      );
      expect(
        process(
          [first],
          history168,
          accountHistory: history,
          nowMs: 1000 + 8 * Duration.millisecondsPerDay,
        ).accepted,
        [first],
      );
    });

    test('可见历史容量上限、过期清理与存储往返', () {
      final history = FeedAccountHistory();
      for (var i = 0; i < 5; i++) {
        history.recordSeen('av:$i', 1000 + i, maxEntries: 3);
      }
      expect(history.seen.length, 3);
      expect(history.seen.containsKey('av:0'), isFalse);
      expect(history.seen.containsKey('av:1'), isFalse);
      expect(history.seen.keys, containsAll(['av:2', 'av:3', 'av:4']));

      history.recordSeen(
        'av:9',
        1000 + 169 * Duration.millisecondsPerHour,
        maxEntries: 10,
      );
      expect(history.seen.keys, ['av:9']);

      final repo = FeedHistoryRepository();
      repo.bucket('uid:1').recordSeen('av:1', 1000, maxEntries: 10);
      repo.bucket('uid:1').recordHidden('av:2', 1000);
      final decoded = FeedHistoryRepository.decode(repo.encode());
      expect(decoded.bucket('uid:1').seen['av:1'], 1000);
      expect(decoded.bucket('uid:1').hidden.containsKey('av:2'), isTrue);
      expect(decoded.bucket('uid:2').seen, isEmpty);
    });

    test('账号隔离：匿名与不同登录账号互不污染', () {
      final repo = FeedHistoryRepository();
      repo.bucket('uid:1').recordSeen('av:100', 1000, maxEntries: 10);
      final preferences = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 24),
      );
      final candidate = webVideo(aid: 100);
      expect(
        process(
          [candidate],
          preferences,
          accountHistory: repo.bucket('uid:1'),
          nowMs: 2000,
        ).accepted,
        isEmpty,
      );
      expect(
        process(
          [candidate],
          preferences,
          accountHistory: repo.bucket('uid:2'),
          nowMs: 2000,
        ).accepted,
        [candidate],
      );
      expect(
        process(
          [candidate],
          preferences,
          accountHistory: repo.bucket('anonymous'),
          nowMs: 2000,
        ).accepted,
        [candidate],
      );
      // 账号切换后旧账号记录仍独立保留。
      expect(repo.bucket('uid:1').seen.containsKey('av:100'), isTrue);
      expect(repo.bucket('uid:2').seen, isEmpty);
    });

    test('视频模型字段缺失不抛异常并标记无效卡片', () {
      final missing = RcmdVideoItemModel.fromJson({'title': null});
      expect(missing.title, '');
      expect(missing.owner.mid, isNull);
      expect(missing.stat.view, isNull);
      expect(missing.isInvalid, isTrue);
      expect(FeedEngine.videoKey(missing), isNull);

      final appMissing = appVideo(aid: null, category: null);
      expect(appMissing.title, 'App 视频');
      expect(appMissing.isInvalid, isTrue);

      final parsed = webVideo(aid: 44, category: null);
      expect(parsed.category, isNull);
      final accepted = process([parsed], makePrefs());
      expect(accepted.accepted, [parsed]);
      expect(missing.isInvalid, isTrue);
    });
  });

  group('本地确定性重排', () {
    test('单个视频边界与无兴趣配置保持原始顺序', () {
      final single = webVideo(aid: 1);
      final enhanced = makePrefs(
        mode: RcmdMode.enhanced,
        ranking: FeedRankingConfig(interests: {'动画': 1}),
      );
      expect(FeedEngine.rankCandidates([single], enhanced), [single]);

      final items = [
        webVideo(aid: 1, title: 'A'),
        webVideo(aid: 2, title: 'B'),
        webVideo(aid: 3, title: 'C'),
      ];
      final noInterests = makePrefs(mode: RcmdMode.enhanced);
      expect(
        FeedEngine.rankCandidates(
          items,
          noInterests,
        ).map((e) => e.aid).toList(),
        [1, 2, 3],
      );

      final filteredWithInterests = makePrefs(
        ranking: FeedRankingConfig(interests: {'C': 1}),
      );
      expect(
        FeedEngine.rankCandidates(
          items,
          filteredWithInterests,
        ).map((e) => e.aid).toList(),
        [1, 2, 3],
      );
    });

    test('兴趣词提升、负反馈降低、多样性避免连续同类且结果确定', () {
      final items = [
        webVideo(aid: 1, title: '普通一', mid: 1, category: '游戏'),
        webVideo(aid: 2, title: '普通二', mid: 1, category: '游戏'),
        webVideo(aid: 3, title: '动画精选', mid: 2, category: '动画'),
        webVideo(aid: 4, title: '普通三', mid: 1, category: '游戏'),
        webVideo(aid: 5, title: '音乐现场', mid: 3, category: '音乐'),
      ];
      final enhanced = makePrefs(
        mode: RcmdMode.enhanced,
        ranking: FeedRankingConfig(
          interests: {'动画': 1.0, '音乐': 0.8},
          negativeCategories: {'游戏': 0.3},
          originalRankWeight: 0.3,
          interestWeight: 0.6,
          diversityWeight: 0.1,
        ),
      );
      final first = FeedEngine.rankCandidates(
        items,
        enhanced,
      ).map((e) => e.aid).toList();
      final second = FeedEngine.rankCandidates(
        items,
        enhanced,
      ).map((e) => e.aid).toList();
      expect(first, second);
      expect(first.first, 3); // 兴趣匹配 + 原顺序第一
      expect(first.indexOf(5), lessThan(first.indexOf(1)));

      // 负反馈足以将原本靠前的内容压后。
      final negative = makePrefs(
        mode: RcmdMode.enhanced,
        ranking: FeedRankingConfig(
          negativeCategories: {'游戏': 1.0},
          originalRankWeight: 0.75,
          interestWeight: 0.15,
          diversityWeight: 0.10,
        ),
      );
      final ranked = FeedEngine.rankCandidates(
        [items[0], items[2]],
        negative,
      );
      expect(ranked.map((e) => e.aid).toList(), [3, 1]);
    });

    test('相同分数时保持原始顺序（稳定排序）', () {
      final items = [
        webVideo(aid: 1, title: '同类 1', mid: 1, category: '动画'),
        webVideo(aid: 2, title: '同类 2', mid: 2, category: '动画'),
        webVideo(aid: 3, title: '同类 3', mid: 3, category: '动画'),
      ];
      final enhanced = makePrefs(
        mode: RcmdMode.enhanced,
        ranking: FeedRankingConfig(
          interests: {'同类': 1.0},
          originalRankWeight: 0,
          interestWeight: 1.0,
          diversityWeight: 0,
        ),
      );
      expect(
        FeedEngine.rankCandidates(items, enhanced).map((e) => e.aid).toList(),
        [1, 2, 3],
      );
    });

    test('缺少分区/标题/UP 字段时正常降级', () {
      final missing = RcmdVideoItemModel.fromJson({'id': 1});
      final normal = webVideo(aid: 2, title: '普通', category: null);
      final enhanced = makePrefs(
        mode: RcmdMode.enhanced,
        ranking: FeedRankingConfig(interests: {'普通': 1.0}),
      );
      expect(
        FeedEngine.rankCandidates([missing, normal], enhanced).length,
        2,
      );
    });
  });
}
