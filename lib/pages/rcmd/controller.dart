import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/rcmd/feed_controller_core.dart';
import 'package:PiliPlus/pages/rcmd/feed_engine.dart';
import 'package:PiliPlus/pages/rcmd/feed_store.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  int? lastRefreshAt;

  final Rx<FeedEmptyReason> emptyReason = FeedEmptyReason.none.obs;
  final RxString loadMoreError = ''.obs;

  late FeedPreferences _preferences;
  late FeedControllerCore _core;
  late String _accountKey;
  String? _lastLoadedAccount;
  RcmdSource? _lastLoadedSource;
  int _filteredOutCount = 0;
  int _operationId = 0;
  bool _pendingInitial = true;
  bool _historyDirty = false;
  Timer? _persistTimer;
  DateTime? _lastWatchedSync;
  StreamSubscription<void>? _accountSubscription;

  FeedPreferences get preferences => _preferences;
  int get filteredOutCount => _filteredOutCount;
  bool get isFilteredEmpty => emptyReason.value == FeedEmptyReason.filteredAll;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource get rcmdSource => _preferences.source;

  set rcmdSource(RcmdSource value) {
    if (_preferences.source == value) return;
    _pendingInitial = true;
    _preferences = _preferences.copyWith(source: value);
    _core.updatePreferences(_preferences);
    unawaited(FeedStore.save(_preferences));
    unawaited(
      Future.wait([
        GStorage.setting.put(SettingBoxKey.rcmdSource, value.index),
        GStorage.setting.put(
          SettingBoxKey.appRcmd,
          value == RcmdSource.app,
        ),
      ]),
    );
  }

  @override
  void onInit() {
    super.onInit();
    _preferences = FeedStore.load();
    _accountKey = _accountKeyFor(_preferences);
    _core = FeedControllerCore(
      preferences: _preferences,
      history: FeedStore.loadHistory(),
      accountKey: _accountKey,
    )..globalBlockedMids = GlobalData().blackMids;
    _lastLoadedAccount = _accountKey;
    _lastLoadedSource = _preferences.source;
    _accountSubscription = Accounts.accountChanges.listen(
      (_) => _onAccountMaybeChanged(),
    );
    _pendingInitial = true;
    queryData();
  }

  @override
  void onClose() {
    _persistTimer?.cancel();
    _persistTimer = null;
    _accountSubscription?.cancel();
    _accountSubscription = null;
    if (_historyDirty) unawaited(_flushHistory());
    super.onClose();
  }

  String _accountKeyFor(FeedPreferences preferences) {
    if (!preferences.useLoginAccount) return 'anonymous';
    return FeedStore.accountKeyOf(Accounts.get(AccountType.recommend));
  }

  void _syncCoreEnvironment() {
    _core.globalBlockedMids = GlobalData().blackMids;
    final watched = _core.watchedCids..clear();
    if (_preferences.filters.hideWatched &&
        !Accounts.history.isLogin &&
        _accountKey == 'anonymous') {
      final box = GStorage.watchProgress;
      for (final key in box.keys) {
        final cid = int.tryParse('$key');
        if (cid != null && cid > 0 && (box.get(key) ?? 0) > 0) {
          watched.add(cid);
        }
      }
    }
  }

  Future<FeedFetchResult> _fetchPage({
    required RcmdSource source,
    required int page,
    required String accountKey,
    required FeedRequestKind kind,
  }) async {
    final useLogin = accountKey != 'anonymous';
    try {
      final LoadingState<List<BaseRcmdVideoItemModel>> res;
      switch (source) {
        case RcmdSource.app:
          res = await VideoHttp.rcmdVideoListApp(
            freshIdx: page,
            useLoginAccount: useLogin,
          );
          break;
        case RcmdSource.web:
          res = await VideoHttp.rcmdVideoList(
            freshIdx: page,
            ps: 20,
            useLoginAccount: useLogin,
          );
          break;
        case RcmdSource.desktop:
          res = await VideoHttp.rcmdVideoList(
            freshIdx: page,
            ps: 30,
            desktop: true,
            useLoginAccount: useLogin,
            freshType: _freshType(kind),
          );
          break;
      }
      if (res case Success(:final response)) {
        return FeedFetchResult.success(response);
      }
      if (res case Error(:final errMsg, :final code)) {
        return FeedFetchResult.failure(
          errMsg ?? '加载失败',
          rateLimited: _looksRateLimited(errMsg, code),
        );
      }
      return const FeedFetchResult.failure('推荐状态异常');
    } catch (e) {
      return FeedFetchResult.failure(
        e.toString(),
        rateLimited: _looksRateLimited(e.toString(), null),
      );
    }
  }

  static int _freshType(FeedRequestKind kind) {
    return switch (kind) {
      FeedRequestKind.initial => 0,
      FeedRequestKind.refresh => 3,
      FeedRequestKind.loadMore => 4,
    };
  }

  static bool _looksRateLimited(String? message, int? code) {
    if (code == -412 || code == 412 || code == 429) return true;
    final text = (message ?? '').toLowerCase();
    return text.contains('-412') ||
        text.contains('412') ||
        text.contains('频控') ||
        text.contains('频繁') ||
        text.contains('限流') ||
        text.contains('rate limit') ||
        text.contains('too many');
  }

  @override
  Future<LoadingState> customGetData() async {
    final res = await _fetchPage(
      source: _preferences.source,
      page: _core.page,
      accountKey: _accountKey,
      kind: FeedRequestKind.initial,
    );
    if (res.isSuccess) return Success(res.items);
    return Error(res.error);
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (!isRefresh) return onLoadMore();
    return _loadRefresh();
  }

  @override
  Future<void> onRefresh() => _loadRefresh();

  @override
  Future<void> onReload() {
    lastRefreshAt = null;
    loadingState.value = LoadingState<List<dynamic>?>.loading();
    return _loadRefresh();
  }

  Future<void> _loadRefresh() async {
    if (_preferences.filters.hideWatched) {
      await _ensureWatchedHistory();
    }
    final currentAccount = _accountKeyFor(_preferences);
    if (currentAccount != _accountKey) {
      _onAccountMaybeChanged();
      return;
    }
    _syncCoreEnvironment();
    final operationId = ++_operationId;
    isLoading = true;
    final initial = _pendingInitial;
    final oldList = loadingState.value.dataOrNull
        ?.whereType<BaseRcmdVideoItemModel>()
        .toList(growable: false);
    final oldMarker = lastRefreshAt;
    final oldSource = _lastLoadedSource;
    final oldAccount = _lastLoadedAccount;
    lastRefreshAt = null;

    final outcome = await _core.refresh(_fetchPage, initial: initial);
    if (operationId != _operationId) return;
    isLoading = false;
    if (outcome.stale || !outcome.applied) return;

    if (outcome.error != null) {
      emptyReason.value = outcome.emptyReason;
      if (enableSaveLastData && oldList != null && oldList.isNotEmpty) {
        lastRefreshAt = oldMarker;
        return;
      }
      loadingState.value = Error(
        outcome.error,
        code: outcome.rateLimited ? -412 : null,
      );
      return;
    }

    _pendingInitial = false;
    _filteredOutCount = outcome.filteredCount;
    _lastLoadedSource = _preferences.source;
    _lastLoadedAccount = _accountKey;
    isEnd = _core.isEnd;

    if (!initial &&
        enableSaveLastData &&
        oldList != null &&
        oldList.isNotEmpty &&
        oldSource == _preferences.source &&
        oldAccount == _accountKey &&
        _core.items.isNotEmpty) {
      _mergeRetained(oldList);
    }

    emptyReason.value = _core.items.isEmpty
        ? outcome.emptyReason
        : FeedEmptyReason.none;
    loadMoreError.value = '';
    loadingState.value = Success(_core.items);
  }

  void _mergeRetained(List<BaseRcmdVideoItemModel> oldList) {
    final maxOld = oldList.length > 200 ? 50 : oldList.length;
    final newKeys = _core.items
        .map(FeedEngine.videoKey)
        .whereType<String>()
        .toSet();
    // 旧列表也必须经过当前过滤、会话/历史去重，且只允许来自同一账号/来源。
    final filtered = FeedEngine.filterBatch(
      candidates: oldList.take(maxOld).toList(growable: false),
      preferences: _preferences,
      sessionKeys: newKeys,
      accountHistory: _core.history.bucket(_accountKey),
      nowMs: _core.nowMs,
      watchedKeys: _core.externalWatchedKeys,
      watchedCids: _core.watchedCids,
      globalBlockedMids: GlobalData().blackMids,
    );
    final retained = <BaseRcmdVideoItemModel>[];
    final seenKeys = <String>{...newKeys};
    for (final item in filtered.accepted) {
      final key = FeedEngine.videoKey(item);
      if (key != null && !seenKeys.add(key)) continue;
      retained.add(item);
    }
    if (retained.isEmpty) return;
    final capacity = FeedEngine.maxItems - _core.items.length;
    if (capacity <= 0) return;
    final toRetain = retained.length > capacity
        ? retained.sublist(0, capacity)
        : retained;
    final appended = _core.retainOldItems(toRetain);
    if (appended > 0 && savedRcmdTip) {
      lastRefreshAt = _core.items.length - appended;
    }
  }

  @override
  Future<void> onLoadMore() async {
    if (isLoading || isEnd || _core.items.length >= FeedEngine.maxItems) return;
    final currentAccount = _accountKeyFor(_preferences);
    if (currentAccount != _accountKey) {
      _onAccountMaybeChanged();
      return;
    }
    _syncCoreEnvironment();
    final operationId = ++_operationId;
    isLoading = true;
    final outcome = await _core.loadMore(_fetchPage);
    if (operationId != _operationId) return;
    isLoading = false;
    if (outcome.stale || !outcome.applied) {
      if (!outcome.stale) {
        isEnd = _core.isEnd;
      }
      return;
    }
    isEnd = _core.isEnd;
    if (outcome.error != null) {
      loadMoreError.value = outcome.error!;
      if (_core.items.isEmpty && outcome.rateLimited) {
        emptyReason.value = FeedEmptyReason.rateLimited;
      }
      return;
    }
    loadMoreError.value = '';
    _filteredOutCount += outcome.filteredCount;
    if (outcome.addedCount > 0) {
      emptyReason.value = FeedEmptyReason.none;
      loadingState.refresh();
    } else if (_core.items.isEmpty) {
      emptyReason.value = outcome.emptyReason;
      loadingState.refresh();
    }
  }

  void _onAccountMaybeChanged() {
    final newAccount = _accountKeyFor(_preferences);
    _lastWatchedSync = null;
    _core.externalWatchedKeys.clear();
    if (newAccount == _accountKey) {
      if (_preferences.filters.hideWatched) {
        unawaited(_ensureWatchedHistory());
      }
      return;
    }
    unawaited(_flushHistory());
    _accountKey = newAccount;
    _core.updateAccount(newAccount);
    _pendingInitial = true;
    _lastLoadedAccount = newAccount;
    _lastLoadedSource = null;
    lastRefreshAt = null;
    _filteredOutCount = 0;
    emptyReason.value = FeedEmptyReason.none;
    loadMoreError.value = '';
    _operationId++;
    isLoading = false;
    loadingState.value = LoadingState<List<dynamic>?>.loading();
    unawaited(queryData());
  }

  // ---------------------------------------------------------------------------
  // 推荐设置
  // ---------------------------------------------------------------------------

  Future<void> applyPreferences(
    FeedPreferences preferences, {
    bool reload = true,
  }) async {
    final oldSource = _preferences.source;
    final oldAccount = _accountKey;
    await FeedStore.save(preferences);
    _preferences = preferences;
    final newAccount = _accountKeyFor(preferences);
    if (newAccount != oldAccount) {
      unawaited(_flushHistory());
      _accountKey = newAccount;
      _core.updateAccount(newAccount);
      _lastWatchedSync = null;
      _lastLoadedAccount = null;
      _lastLoadedSource = null;
      _pendingInitial = true;
    } else if (preferences.source != oldSource) {
      _lastLoadedSource = null;
      _pendingInitial = true;
    }
    _core.updatePreferences(preferences, reset: reload);
    if (!reload) return;
    if (preferences.source != oldSource) _pendingInitial = true;
    lastRefreshAt = null;
    loadingState.value = LoadingState<List<dynamic>?>.loading();
    await _loadRefresh();
  }

  Future<void> resetPreferences() => applyPreferences(
    FeedPreferences.defaults(),
    reload: true,
  );

  Future<void> switchSource(RcmdSource source) {
    if (_preferences.source == source) return Future.value();
    _pendingInitial = true;
    return applyPreferences(
      _preferences.copyWith(source: source),
      reload: true,
    );
  }

  Future<FeedPreferences> importPreferences(String jsonText) async {
    final preferences = FeedStore.importJson(jsonText);
    await applyPreferences(preferences, reload: true);
    return preferences;
  }

  String exportPreferences() => FeedStore.exportJson(_preferences);

  Future<void> clearRecommendationRecords({bool allAccounts = false}) async {
    _persistTimer?.cancel();
    _persistTimer = null;
    _historyDirty = false;
    _core.sessionSeen.clear();
    _core.externalWatchedKeys.clear();
    _core.watchedCids.clear();
    _lastWatchedSync = null;
    if (allAccounts) {
      _core.history.clear();
      await FeedStore.clearAllRecords();
    } else {
      _core.history.removeAccount(_accountKey);
      await FeedStore.clearAccountRecords(_accountKey);
    }
  }

  Future<void> clearHiddenVideos() async {
    _core.history.bucket(_accountKey).hidden.clear();
    _historyDirty = true;
    await _flushHistory();
  }

  Future<void> clearNegativeFeedback() {
    final ranking = _preferences.ranking.copyWith(
      negativeKeywords: const {},
      negativeCategories: const {},
      negativeUploaders: const {},
    );
    return _updateRanking(ranking);
  }

  Future<void> clearInterests() {
    final ranking = _preferences.ranking.copyWith(
      interests: const {},
      preferredCategories: const {},
      preferredUploaders: const {},
    );
    return _updateRanking(ranking);
  }

  Future<void> clearBlockedRules() {
    final filters = _preferences.filters.copyWith(
      blockedKeywords: const [],
      blockedKeywordsRegex: const [],
      blockedUploaders: const [],
      blockedCategories: const [],
    );
    return applyPreferences(
      _preferences.copyWith(filters: filters),
      reload: false,
    );
  }

  // ---------------------------------------------------------------------------
  // 卡片生命周期
  // ---------------------------------------------------------------------------

  void reportVisible(BaseRcmdVideoItemModel item) {
    _core.reportVisible(item);
    _schedulePersistHistory();
  }

  void reportClicked(BaseRcmdVideoItemModel item) {
    _core.reportClicked(item);
    _schedulePersistHistory();
  }

  Future<void> syncWatchedHistory() async {
    // 使用实际观看历史账号（主账号或记录观看账号），而非仅推荐请求账号。
    final account = Accounts.history;
    if (!account.isLogin || FeedStore.accountKeyOf(account) != _accountKey) {
      return;
    }
    final recommendedAccountAtStart = _accountKey;
    try {
      final res = await UserHttp.historyList(
        type: 'all',
        ps: 50,
        account: account,
      );
      if (res case Success(:final response)) {
        final keys = <String>{};
        for (final item in response.list ?? const []) {
          final history = item.history;
          final key = FeedEngine.identityKey(
            bvid: history.bvid,
            aid: history.oid,
          );
          if (key != null) keys.add(key);
        }
        if (_accountKey == recommendedAccountAtStart) {
          _core.externalWatchedKeys = keys;
        }
      }
    } catch (_) {
      // 历史同步失败不影响推荐主流程。
    }
  }

  Future<void> _ensureWatchedHistory() async {
    final now = DateTime.now();
    if (_lastWatchedSync != null &&
        now.difference(_lastWatchedSync!) < const Duration(minutes: 5)) {
      return;
    }
    _lastWatchedSync = now;
    await syncWatchedHistory();
  }

  // ---------------------------------------------------------------------------
  // 卡片本地操作
  // ---------------------------------------------------------------------------

  void removeFromFeed(BaseRcmdVideoItemModel item) {
    final list = loadingState.value.dataOrNull;
    if (list == null) return;
    final index = list.indexOf(item);
    if (index < 0) return;
    list.removeAt(index);
    if (lastRefreshAt != null && index < lastRefreshAt!) {
      lastRefreshAt = lastRefreshAt! - 1;
    }
    loadingState.refresh();
  }

  void hideVideoLocal(BaseRcmdVideoItemModel item) {
    _core.hideVideo(item);
    removeFromFeed(item);
    _schedulePersistHistory();
  }

  void notInterestedLocal(BaseRcmdVideoItemModel item) {
    _addSimilarFeedback(item, positive: false);
    removeFromFeed(item);
  }

  void reduceSimilar(BaseRcmdVideoItemModel item) {
    _addSimilarFeedback(item, positive: false);
    removeFromFeed(item);
  }

  void increaseSimilar(BaseRcmdVideoItemModel item) {
    _addSimilarFeedback(item, positive: true);
  }

  void _addSimilarFeedback(
    BaseRcmdVideoItemModel item, {
    required bool positive,
  }) {
    const delta = 0.5;
    final ranking = _preferences.ranking;
    final category = item.category?.trim();
    final mid = item.owner.mid;
    final hasCategory = category != null && category.isNotEmpty;
    final hasUploader = mid != null && mid > 0;
    if (!hasCategory && !hasUploader) return;

    if (positive) {
      final categories = {...ranking.preferredCategories};
      final uploaders = {...ranking.preferredUploaders};
      if (hasCategory) {
        final current = categories[category] ?? 0;
        categories[category] = (current + delta).clamp(0.0, 10.0).toDouble();
      } else if (hasUploader) {
        final current = uploaders[mid] ?? 0;
        uploaders[mid] = (current + delta).clamp(0.0, 10.0).toDouble();
      }
      _setRanking(
        ranking.copyWith(
          preferredCategories: categories,
          preferredUploaders: uploaders,
        ),
      );
    } else {
      final categories = {...ranking.negativeCategories};
      final uploaders = {...ranking.negativeUploaders};
      if (hasCategory) {
        final current = categories[category] ?? 0;
        categories[category] = (current + delta).clamp(0.0, 1.0).toDouble();
      } else if (hasUploader) {
        final current = uploaders[mid] ?? 0;
        uploaders[mid] = (current + delta).clamp(0.0, 1.0).toDouble();
      }
      _setRanking(
        ranking.copyWith(
          negativeCategories: categories,
          negativeUploaders: uploaders,
        ),
      );
    }
  }

  void blockUploader(int? mid) {
    if (mid == null || mid <= 0) return;
    if (_preferences.filters.blockedUploaders.contains(mid)) {
      _removeUploaderItems(mid);
      return;
    }
    final filters = _preferences.filters.copyWith(
      blockedUploaders: [..._preferences.filters.blockedUploaders, mid],
    );
    _preferences = _preferences.copyWith(filters: filters);
    _core.updatePreferences(_preferences);
    unawaited(FeedStore.save(_preferences));
    _removeUploaderItems(mid);
  }

  void _removeUploaderItems(int mid) {
    final list = loadingState.value.dataOrNull;
    if (list == null) return;
    var changed = false;
    for (var i = list.length - 1; i >= 0; i--) {
      final item = list[i];
      if (item is BaseRcmdVideoItemModel && item.owner.mid == mid) {
        list.removeAt(i);
        if (lastRefreshAt != null && i < lastRefreshAt!) {
          lastRefreshAt = lastRefreshAt! - 1;
        }
        changed = true;
      }
    }
    if (changed) loadingState.refresh();
  }

  void _setRanking(FeedRankingConfig ranking) {
    _preferences = _preferences.copyWith(ranking: ranking);
    _core.updatePreferences(_preferences);
    unawaited(FeedStore.save(_preferences));
  }

  Future<void> _updateRanking(FeedRankingConfig ranking) async {
    _setRanking(ranking);
    await FeedStore.save(_preferences);
  }

  // ---------------------------------------------------------------------------
  // 本地记录持久化（合并写入，避免每次可见全量落盘）
  // ---------------------------------------------------------------------------

  void _schedulePersistHistory() {
    _historyDirty = true;
    if (_persistTimer?.isActive == true) return;
    _persistTimer = Timer(const Duration(milliseconds: 1500), () {
      _persistTimer = null;
      unawaited(_flushHistory());
    });
  }

  Future<void> _flushHistory() async {
    if (!_historyDirty) return;
    _historyDirty = false;
    try {
      await FeedStore.saveHistory(_core.history);
    } catch (_) {
      _historyDirty = true;
    }
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
