import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/pages/rcmd/feed_engine.dart';
import 'package:PiliPlus/pages/rcmd/feed_history.dart';

enum FeedEmptyReason { none, filteredAll, rateLimited }

enum FeedRequestKind { initial, refresh, loadMore }

class FeedFetchResult {
  final List<BaseRcmdVideoItemModel> items;
  final String? error;
  final bool rateLimited;

  const FeedFetchResult.success(this.items) : error = null, rateLimited = false;

  const FeedFetchResult.failure(this.error, {this.rateLimited = false})
    : items = const [];

  bool get isSuccess => error == null;
}

typedef FeedPageFetcher = Future<FeedFetchResult> Function({
  required RcmdSource source,
  required int page,
  required String accountKey,
  required FeedRequestKind kind,
});

class FeedLoadOutcome {
  final bool applied;
  final bool stale;
  final bool success;
  final String? error;
  final bool rateLimited;
  final int filteredCount;
  final int pagesFetched;
  final bool supplemented;
  final int addedCount;
  final int acceptedCount;
  final List<BaseRcmdVideoItemModel> items;
  final FeedEmptyReason emptyReason;
  final bool isEnd;

  const FeedLoadOutcome({
    required this.applied,
    required this.stale,
    required this.success,
    required this.error,
    required this.rateLimited,
    required this.filteredCount,
    required this.pagesFetched,
    required this.supplemented,
    required this.addedCount,
    required this.acceptedCount,
    required this.items,
    required this.emptyReason,
    required this.isEnd,
  });

  const FeedLoadOutcome.noop({required this.items, required this.isEnd})
    : applied = false,
      stale = false,
      success = true,
      error = null,
      rateLimited = false,
      filteredCount = 0,
      pagesFetched = 0,
      supplemented = false,
      addedCount = 0,
      acceptedCount = 0,
      emptyReason = FeedEmptyReason.none;

  const FeedLoadOutcome.stale()
    : applied = false,
      stale = true,
      success = false,
      error = null,
      rateLimited = false,
      filteredCount = 0,
      pagesFetched = 0,
      supplemented = false,
      addedCount = 0,
      acceptedCount = 0,
      items = const [],
      emptyReason = FeedEmptyReason.none,
      isEnd = false;

  const FeedLoadOutcome.failure({
    required this.error,
    required this.rateLimited,
    required this.filteredCount,
    required this.pagesFetched,
    required this.supplemented,
    required this.items,
    required this.emptyReason,
    required this.isEnd,
  }) : applied = true,
       stale = false,
       success = false,
       addedCount = 0,
       acceptedCount = 0;
}

/// 推荐加载会话的纯 Dart 状态机。
///
/// 负责 generation 丢弃乱序响应、过滤后空页有限补页、限流停止、
/// 来源/账号切换隔离、列表上限与本地记录操作。
class FeedControllerCore {
  FeedControllerCore({
    required this._preferences,
    required this.history,
    required this._accountKey,
    DateTime Function()? now,
    this.maxItems = FeedEngine.maxItems,
  }) : _now = now ?? DateTime.now;

  FeedHistoryRepository history;
  final DateTime Function() _now;
  final int maxItems;

  FeedPreferences _preferences;
  String _accountKey;

  int generation = 0;
  int page = 0;
  bool isEnd = false;
  List<BaseRcmdVideoItemModel> items = <BaseRcmdVideoItemModel>[];
  Set<String> sessionSeen = <String>{};
  Set<String> externalWatchedKeys = <String>{};
  Set<int> watchedCids = <int>{};
  Set<int> globalBlockedMids = <int>{};

  FeedPreferences get preferences => _preferences;
  String get accountKey => _accountKey;
  int get nowMs => _now().millisecondsSinceEpoch;

  /// 更新偏好。默认不重置；调用方在需要重新加载时传 `reset: true`。
  void updatePreferences(FeedPreferences preferences, {bool reset = false}) {
    _preferences = preferences;
    if (reset) {
      generation++;
      page = 0;
      isEnd = false;
      items.clear();
      sessionSeen.clear();
    }
  }

  /// 切换推荐账号：递增 generation 并丢弃旧账号的列表/会话状态。
  void updateAccount(String accountKey) {
    if (accountKey == _accountKey) return;
    _accountKey = accountKey;
    generation++;
    page = 0;
    isEnd = false;
    items.clear();
    sessionSeen.clear();
    externalWatchedKeys.clear();
    watchedCids.clear();
  }

  /// 刷新时保留旧列表（“上次看到这里”）：只追加符合当前明确规则的未重复项。
  int retainOldItems(List<BaseRcmdVideoItemModel> retained) {
    if (retained.isEmpty) return 0;
    var appended = 0;
    final seen = sessionSeen;
    for (final item in retained) {
      if (items.length >= maxItems) {
        isEnd = true;
        break;
      }
      final key = FeedEngine.videoKey(item);
      if (key != null && !seen.add(key)) continue;
      items.add(item);
      appended++;
    }
    return appended;
  }

  void reportVisible(
    BaseRcmdVideoItemModel item, {
    int? maxEntries,
  }) {
    final key = FeedEngine.videoKey(item);
    if (key == null) return;
    history
        .bucket(_accountKey)
        .recordSeen(
          key,
          nowMs,
          maxEntries: maxEntries ?? _preferences.deduplication.maxEntries,
        );
  }

  void reportClicked(BaseRcmdVideoItemModel item) {
    final key = FeedEngine.videoKey(item);
    if (key == null) return;
    history.bucket(_accountKey).recordClicked(key, nowMs);
  }

  void reportWatched(BaseRcmdVideoItemModel item) {
    final key = FeedEngine.videoKey(item);
    if (key == null) return;
    history.bucket(_accountKey).recordWatched(key, nowMs);
  }

  void hideVideo(BaseRcmdVideoItemModel item) {
    final key = FeedEngine.videoKey(item);
    if (key == null) return;
    history.bucket(_accountKey).recordHidden(key, nowMs);
  }

  void unhideVideo(BaseRcmdVideoItemModel item) {
    final key = FeedEngine.videoKey(item);
    if (key == null) return;
    history.bucket(_accountKey).removeHidden(key);
  }

  bool _isStale(int gen, String accountKey, FeedPreferences preferences) {
    return gen != generation ||
        accountKey != _accountKey ||
        !identical(preferences, _preferences);
  }

  Future<FeedLoadOutcome> refresh(
    FeedPageFetcher fetch, {
    bool initial = false,
  }) =>
      _load(fetch, initial ? FeedRequestKind.initial : FeedRequestKind.refresh);

  Future<FeedLoadOutcome> loadMore(FeedPageFetcher fetch) =>
      _load(fetch, FeedRequestKind.loadMore);

  // Commit a page only after it passes the generation check. A failed refresh
  // leaves the previous visible list and cursor intact.
  Future<FeedLoadOutcome> _load(
    FeedPageFetcher fetch,
    FeedRequestKind kind,
  ) async {
    final append = kind == FeedRequestKind.loadMore;
    if (append && (isEnd || items.length >= maxItems)) {
      return FeedLoadOutcome.noop(items: items, isEnd: isEnd);
    }
    final gen = ++generation;
    final preferences = _preferences;
    final accountKey = _accountKey;
    final records = history.bucket(accountKey);
    final now = nowMs;
    records.pruneSeen(
      nowMs: now,
      maxEntries: preferences.deduplication.maxEntries,
    );
    var cursor = append ? page : 0;
    var filtered = 0;
    var requests = 0;
    late FeedProcessResult result;
    do {
      final response = await fetch(
        source: preferences.source,
        page: cursor,
        accountKey: accountKey,
        kind: requests == 0 ? kind : FeedRequestKind.loadMore,
      );
      if (_isStale(gen, accountKey, preferences)) {
        return const FeedLoadOutcome.stale();
      }
      requests++;
      if (!response.isSuccess) {
        return FeedLoadOutcome.failure(
          error: response.error,
          rateLimited: response.rateLimited,
          filteredCount: filtered,
          pagesFetched: requests,
          supplemented: requests > 1,
          items: items,
          emptyReason: response.rateLimited
              ? FeedEmptyReason.rateLimited
              : FeedEmptyReason.none,
          isEnd: isEnd,
        );
      }
      result = FeedEngine.filterBatch(
        candidates: response.items,
        preferences: preferences,
        sessionKeys: append ? sessionSeen : const {},
        accountHistory: records,
        nowMs: now,
        watchedKeys: externalWatchedKeys,
        watchedCids: watchedCids,
        globalBlockedMids: globalBlockedMids,
      );
      filtered += result.rejectedCount;
      cursor++;
    } while (result.isEmpty && requests <= FeedEngine.maxSupplementPages);

    if (!append) {
      items = [];
      sessionSeen.clear();
    }
    final ranked = FeedEngine.rankCandidates(result.accepted, preferences);
    final before = items.length;
    items.addAll(ranked.take(maxItems - before));
    sessionSeen.addAll(result.acceptedKeys);
    page = cursor;
    isEnd = result.isEmpty || items.length >= maxItems;
    return FeedLoadOutcome(
      applied: true,
      stale: false,
      success: true,
      error: null,
      rateLimited: false,
      filteredCount: filtered,
      pagesFetched: requests,
      supplemented: requests > 1,
      addedCount: items.length - before,
      acceptedCount: result.accepted.length,
      items: items,
      emptyReason: items.isEmpty && filtered > 0
          ? FeedEmptyReason.filteredAll
          : FeedEmptyReason.none,
      isEnd: isEnd,
    );
  }
}
