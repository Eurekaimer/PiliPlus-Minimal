import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/models/rcmd/feed_regex.dart';
import 'package:PiliPlus/pages/rcmd/feed_history.dart';
import 'package:PiliPlus/utils/id_utils.dart';

enum FeedRejectReason {
  invalid,
  live,
  ad,
  blockedUploader,
  hiddenVideo,
  keyword,
  keywordRegex,
  category,
  minDuration,
  maxDuration,
  watched,
  duplicateBatch,
  duplicateSession,
  duplicateHistory,
}

class FeedProcessResult {
  final List<BaseRcmdVideoItemModel> accepted;
  final Set<String> acceptedKeys;
  final int rejectedCount;
  final Map<FeedRejectReason, int> rejectedByReason;

  const FeedProcessResult({
    required this.accepted,
    required this.acceptedKeys,
    required this.rejectedCount,
    required this.rejectedByReason,
  });

  bool get isEmpty => accepted.isEmpty;
}

/// 纯 Dart、确定性的推荐过滤/去重/重排引擎。
abstract final class FeedEngine {
  /// 推荐列表在内存中保留的最大条数。
  static const int maxItems = 300;

  /// 过滤后为空时最多额外补充请求的页数（总请求数最多 3）。
  static const int maxSupplementPages = 2;

  static final RegExp _bvPattern = RegExp(
    r'^bv1[0-9a-zA-Z]{9}$',
    caseSensitive: false,
  );

  /// 统一的视频身份键：BVID 与 AID 会映射到同一个 `av:<aid>`。
  static String? videoKey(BaseRcmdVideoItemModel item) {
    return identityKey(
      bvid: item.bvid,
      aid: item.aid,
      param: item.param,
      goto: item.goto,
      uri: item.uri,
    );
  }

  static String? identityKey({
    String? bvid,
    int? aid,
    int? param,
    String? goto,
    String? uri,
  }) {
    final rawBvid = bvid?.trim();
    int? normalizedAid = aid != null && aid > 0 ? aid : null;
    if (rawBvid != null && rawBvid.isNotEmpty) {
      // BVID 的主体字符大小写敏感；仅把前缀统一为 BV1。
      final hasBvPrefix =
          rawBvid.length >= 3 &&
          rawBvid[2] == '1' &&
          rawBvid.substring(0, 2).toLowerCase() == 'bv';
      final normalizedBvid = hasBvPrefix
          ? 'BV${rawBvid.substring(2)}'
          : rawBvid;
      if (_bvPattern.hasMatch(normalizedBvid)) {
        final parsed = _tryBv2av(normalizedBvid);
        if (parsed != null && parsed > 0) normalizedAid = parsed;
      }
      if (normalizedAid == null) {
        return 'bv:$normalizedBvid';
      }
    }
    if (normalizedAid != null && normalizedAid > 0) {
      return 'av:$normalizedAid';
    }
    if (param != null && param > 0) {
      return '${goto ?? 'item'}:$param';
    }
    final normalizedUri = uri?.trim();
    if (normalizedUri != null && normalizedUri.isNotEmpty) {
      return 'uri:$normalizedUri';
    }
    return null;
  }

  static int? _tryBv2av(String bvid) {
    try {
      final aid = IdUtils.bv2av(bvid);
      return aid > 0 ? aid : null;
    } catch (_) {
      return null;
    }
  }

  static List<RegExp> compileRegexes(List<String> patterns) {
    final result = <RegExp>[];
    for (final pattern in patterns) {
      final trimmed = pattern.trim();
      if (trimmed.isEmpty) continue;
      final regex = FeedRegex.tryCompile(trimmed);
      // 非法或不安全正则不能阻塞推荐加载或 UI：运行时直接忽略该条规则。
      if (regex != null) result.add(regex);
    }
    return result;
  }

  static FeedRejectReason? evaluate(
    BaseRcmdVideoItemModel item,
    FeedPreferences preferences, {
    required FeedAccountHistory history,
    required int nowMs,
    Set<String> watchedKeys = const {},
    Set<int> watchedCids = const {},
    Set<int> globalBlockedMids = const {},
    List<RegExp>? compiledRegex,
  }) {
    final filters = preferences.filters;
    if (item.isInvalid) return FeedRejectReason.invalid;
    if (filters.hideLive && item.isLiveCard) return FeedRejectReason.live;
    if (filters.hideAds && item.isAdCard) return FeedRejectReason.ad;

    final mid = item.owner.mid;
    if (mid != null &&
        mid > 0 &&
        (filters.blockedUploaders.contains(mid) ||
            globalBlockedMids.contains(mid))) {
      // 明确屏蔽的 UID 永远优先于已关注豁免。
      return FeedRejectReason.blockedUploader;
    }

    final key = videoKey(item);
    if (key != null && history.hidden.containsKey(key)) {
      return FeedRejectReason.hiddenVideo;
    }

    if (item.isFollowed && filters.followedExempt) {
      return null;
    }

    final title = item.title.toLowerCase();
    for (final keyword in filters.blockedKeywords) {
      if (keyword.isNotEmpty && title.contains(keyword.toLowerCase())) {
        return FeedRejectReason.keyword;
      }
    }
    final regexes =
        compiledRegex ?? compileRegexes(filters.blockedKeywordsRegex);
    for (final regex in regexes) {
      try {
        if (regex.hasMatch(item.title)) return FeedRejectReason.keywordRegex;
      } catch (_) {
        // 防御性兜底：正则执行异常时跳过该规则。
      }
    }

    final category = item.category?.trim().toLowerCase();
    if (category != null && category.isNotEmpty) {
      for (final blocked in filters.blockedCategories) {
        if (blocked.trim().toLowerCase() == category) {
          return FeedRejectReason.category;
        }
      }
    }

    // 原始推荐跳过时长/已观看等偏好过滤；明确屏蔽规则仍然生效。
    if (preferences.mode == RcmdMode.original) return null;

    final duration = item.duration;
    if (duration > 0) {
      if (filters.minDuration > 0 && duration < filters.minDuration) {
        return FeedRejectReason.minDuration;
      }
      final maxDuration = filters.maxDuration;
      if (maxDuration != null && duration > maxDuration) {
        return FeedRejectReason.maxDuration;
      }
    }

    if (filters.hideWatched) {
      final cid = item.cid;
      if (cid != null && watchedCids.contains(cid)) {
        return FeedRejectReason.watched;
      }
      if (key != null &&
          (watchedKeys.contains(key) || history.watched.containsKey(key))) {
        return FeedRejectReason.watched;
      }
    }
    return null;
  }

  static FeedProcessResult filterBatch({
    required List<BaseRcmdVideoItemModel> candidates,
    required FeedPreferences preferences,
    required Set<String> sessionKeys,
    required FeedAccountHistory accountHistory,
    required int nowMs,
    Set<String> watchedKeys = const {},
    Set<int> watchedCids = const {},
    Set<int> globalBlockedMids = const {},
    bool applySessionDedupe = true,
    bool applyHistoryDedupe = true,
  }) {
    final compiledRegex = compileRegexes(
      preferences.filters.blockedKeywordsRegex,
    );
    final batchSeen = <String>{};
    final accepted = <BaseRcmdVideoItemModel>[];
    final acceptedKeys = <String>{};
    final rejectedByReason = <FeedRejectReason, int>{};

    void reject(FeedRejectReason reason) {
      rejectedByReason[reason] = (rejectedByReason[reason] ?? 0) + 1;
    }

    for (final item in candidates) {
      final reason = evaluate(
        item,
        preferences,
        history: accountHistory,
        nowMs: nowMs,
        watchedKeys: watchedKeys,
        watchedCids: watchedCids,
        globalBlockedMids: globalBlockedMids,
        compiledRegex: compiledRegex,
      );
      if (reason != null) {
        reject(reason);
        continue;
      }
      final key = videoKey(item);
      if (key != null) {
        // 同一批次内始终去重。
        if (!batchSeen.add(key)) {
          reject(FeedRejectReason.duplicateBatch);
          continue;
        }
        if (applySessionDedupe &&
            preferences.deduplication.session &&
            sessionKeys.contains(key)) {
          reject(FeedRejectReason.duplicateSession);
          continue;
        }
        if (applyHistoryDedupe &&
            preferences.deduplication.historyHours > 0 &&
            accountHistory.seenWithin(
              key,
              nowMs,
              preferences.deduplication.historyHours,
            )) {
          reject(FeedRejectReason.duplicateHistory);
          continue;
        }
      }
      accepted.add(item);
      if (key != null) acceptedKeys.add(key);
    }

    var rejectedCount = 0;
    for (final count in rejectedByReason.values) {
      rejectedCount += count;
    }
    return FeedProcessResult(
      accepted: accepted,
      acceptedKeys: acceptedKeys,
      rejectedCount: rejectedCount,
      rejectedByReason: rejectedByReason,
    );
  }

  /// 本地确定性重排。[candidates] 仅包含当前尚未展示的新候选。
  static List<BaseRcmdVideoItemModel> rankCandidates(
    List<BaseRcmdVideoItemModel> candidates,
    FeedPreferences preferences,
  ) {
    if (candidates.isEmpty) return <BaseRcmdVideoItemModel>[];
    if (preferences.mode != RcmdMode.enhanced || !preferences.ranking.enabled) {
      return List<BaseRcmdVideoItemModel>.of(candidates);
    }
    final ranking = preferences.ranking;
    final hasPreference =
        ranking.interests.isNotEmpty ||
        ranking.preferredCategories.isNotEmpty ||
        ranking.preferredUploaders.isNotEmpty ||
        ranking.negativeKeywords.isNotEmpty ||
        ranking.negativeCategories.isNotEmpty ||
        ranking.negativeUploaders.isNotEmpty;
    // 用户未配置任何兴趣/负反馈时保持原始顺序。
    if (!hasPreference) return List<BaseRcmdVideoItemModel>.of(candidates);

    final n = candidates.length;
    final baseScores = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final item = candidates[i];
      final originalRank = n == 1 ? 1.0 : (n - 1 - i) / (n - 1);
      final interestScore = _interestScore(item, ranking);
      final negativePenalty = _negativePenalty(item, ranking);
      baseScores[i] =
          ranking.originalRankWeight * originalRank +
          ranking.interestWeight * interestScore -
          negativePenalty;
    }

    final remaining = List<int>.generate(n, (i) => i);
    final selected = <BaseRcmdVideoItemModel>[];
    final uploaderCounts = <int, int>{};
    final categoryCounts = <String, int>{};
    while (remaining.isNotEmpty) {
      var bestPos = 0;
      var bestScore = double.negativeInfinity;
      for (var pos = 0; pos < remaining.length; pos++) {
        final idx = remaining[pos];
        final item = candidates[idx];
        final diversity = _diversityScore(
          item,
          selectedCount: selected.length,
          uploaderCounts: uploaderCounts,
          categoryCounts: categoryCounts,
        );
        final score = baseScores[idx] + ranking.diversityWeight * diversity;
        if (score > bestScore) {
          bestScore = score;
          bestPos = pos;
        }
      }
      final chosenIndex = remaining.removeAt(bestPos);
      final chosen = candidates[chosenIndex];
      selected.add(chosen);
      final uid = chosen.owner.mid;
      if (uid != null && uid > 0) {
        uploaderCounts[uid] = (uploaderCounts[uid] ?? 0) + 1;
      }
      final category = chosen.category?.trim().toLowerCase();
      if (category != null && category.isNotEmpty) {
        categoryCounts[category] = (categoryCounts[category] ?? 0) + 1;
      }
    }
    return selected;
  }

  static double _interestScore(
    BaseRcmdVideoItemModel item,
    FeedRankingConfig ranking,
  ) {
    var score = 0.0;
    final title = item.title.toLowerCase();
    if (title.isNotEmpty) {
      for (final entry in ranking.interests.entries) {
        final keyword = entry.key.trim().toLowerCase();
        if (keyword.isNotEmpty && title.contains(keyword)) {
          score += entry.value;
        }
      }
    }
    final category = item.category?.trim().toLowerCase();
    if (category != null && category.isNotEmpty) {
      for (final entry in ranking.preferredCategories.entries) {
        if (entry.key.trim().toLowerCase() == category) {
          score += entry.value;
        }
      }
    }
    final uid = item.owner.mid;
    if (uid != null && uid > 0) {
      score += ranking.preferredUploaders[uid] ?? 0;
    }
    return score.clamp(0.0, 1.0).toDouble();
  }

  static double _negativePenalty(
    BaseRcmdVideoItemModel item,
    FeedRankingConfig ranking,
  ) {
    var penalty = 0.0;
    final title = item.title.toLowerCase();
    if (title.isNotEmpty) {
      for (final entry in ranking.negativeKeywords.entries) {
        final keyword = entry.key.trim().toLowerCase();
        if (keyword.isNotEmpty && title.contains(keyword)) {
          penalty += entry.value;
        }
      }
    }
    final category = item.category?.trim().toLowerCase();
    if (category != null && category.isNotEmpty) {
      for (final entry in ranking.negativeCategories.entries) {
        if (entry.key.trim().toLowerCase() == category) {
          penalty += entry.value;
        }
      }
    }
    final uid = item.owner.mid;
    if (uid != null && uid > 0) {
      penalty += ranking.negativeUploaders[uid] ?? 0;
    }
    return penalty.clamp(0.0, 1.0).toDouble();
  }

  static double _diversityScore(
    BaseRcmdVideoItemModel item, {
    required int selectedCount,
    required Map<int, int> uploaderCounts,
    required Map<String, int> categoryCounts,
  }) {
    if (selectedCount == 0) return 1.0;
    final scores = <double>[];
    final uid = item.owner.mid;
    if (uid != null && uid > 0) {
      final same = uploaderCounts[uid] ?? 0;
      scores.add(1.0 - same / (same + 1));
    }
    final category = item.category?.trim().toLowerCase();
    if (category != null && category.isNotEmpty) {
      final same = categoryCounts[category] ?? 0;
      scores.add(1.0 - same / (same + 1));
    }
    if (scores.isEmpty) return 1.0;
    var sum = 0.0;
    for (final score in scores) {
      sum += score;
    }
    return sum / scores.length;
  }
}
