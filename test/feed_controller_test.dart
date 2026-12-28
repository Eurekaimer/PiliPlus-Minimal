import 'dart:async';

import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/pages/rcmd/feed_controller_core.dart';
import 'package:PiliPlus/pages/rcmd/feed_engine.dart';
import 'package:PiliPlus/pages/rcmd/feed_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feed_test_helpers.dart';

typedef FetchCall = ({
  RcmdSource source,
  int page,
  String accountKey,
  FeedRequestKind kind,
});

FeedControllerCore createCore({
  FeedPreferences? preferences,
  int maxItems = FeedEngine.maxItems,
  String accountKey = 'anonymous',
  DateTime Function()? now,
}) {
  return FeedControllerCore(
    preferences: preferences ?? makePrefs(),
    history: FeedHistoryRepository(),
    accountKey: accountKey,
    maxItems: maxItems,
    now: now,
  );
}

void main() {
  group('加载与 generation 保护', () {
    test('空列表、单页加载与仅 reportVisible 记录可见历史', () async {
      final core = createCore();
      final emptyCalls = <FetchCall>[];
      final empty = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        emptyCalls.add((
          source: source,
          page: page,
          accountKey: accountKey,
          kind: kind,
        ));
        return const FeedFetchResult.success([]);
      });
      expect(empty.success, isTrue);
      expect(empty.items, isEmpty);
      expect(emptyCalls.length, 3); // 空页最多补 2 页
      expect(empty.pagesFetched, 3);
      expect(empty.supplemented, isTrue);
      expect(empty.emptyReason, FeedEmptyReason.none);

      final item = webVideo(aid: 1);
      final preferences = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 24),
      );
      final liveCore = createCore(preferences: preferences);
      final result = await liveCore.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(result.items, [item]);
      // 接口返回/渲染不自动等于可见。
      expect(
        liveCore.history.bucket('anonymous').seen,
        isEmpty,
      );
      liveCore.reportVisible(item);
      expect(
        liveCore.history.bucket('anonymous').seen.containsKey('av:1'),
        isTrue,
      );
      final filtered = await liveCore.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(filtered.items, isEmpty);
      expect(filtered.emptyReason, FeedEmptyReason.filteredAll);
      expect(filtered.pagesFetched, 3);
    });

    test('过滤后全空最多额外请求两页，遇限流立即停止', () async {
      final live = webVideo(aid: 1, live: true);
      final calls = <FetchCall>[];
      final core = createCore();
      final outcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        calls.add((
          source: source,
          page: page,
          accountKey: accountKey,
          kind: kind,
        ));
        return FeedFetchResult.success([live]);
      });
      expect(calls.map((e) => e.page).toList(), [0, 1, 2]);
      expect(outcome.pagesFetched, 3);
      expect(outcome.emptyReason, FeedEmptyReason.filteredAll);
      expect(outcome.items, isEmpty);

      final rateCalls = <FetchCall>[];
      final rateCore = createCore();
      final rateOutcome = await rateCore.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        rateCalls.add((
          source: source,
          page: page,
          accountKey: accountKey,
          kind: kind,
        ));
        if (page == 0) return FeedFetchResult.success([live]);
        return const FeedFetchResult.failure(
          '-412 请求过于频繁',
          rateLimited: true,
        );
      });
      expect(rateCalls.map((e) => e.page).toList(), [0, 1]);
      expect(rateOutcome.error, isNotNull);
      expect(rateOutcome.rateLimited, isTrue);
      expect(rateOutcome.emptyReason, FeedEmptyReason.rateLimited);
      expect(rateOutcome.pagesFetched, 2);

      // 首次请求就限流时不补页。
      final firstRateCalls = <int>[];
      final firstRate = await createCore().refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        firstRateCalls.add(page);
        return const FeedFetchResult.failure(
          'rate limit',
          rateLimited: true,
        );
      });
      expect(firstRateCalls, [0]);
      expect(firstRate.error, isNotNull);
      expect(firstRate.rateLimited, isTrue);
    });

    test('Desktop/App 请求类型：首次、刷新、翻页与补充页', () async {
      final preferences = makePrefs();
      final calls = <FetchCall>[];
      final core = createCore(preferences: preferences);
      final item = webVideo(aid: 1);
      final live = webVideo(aid: 2, live: true);

      FeedFetchResult handler(FetchCall call) {
        calls.add(call);
        if (call.kind == FeedRequestKind.initial &&
            call.page == 0 &&
            calls.length == 1) {
          return FeedFetchResult.success([item]);
        }
        if (call.page == 0) return FeedFetchResult.success([item]);
        if (call.page == 1) return FeedFetchResult.success([webVideo(aid: 3)]);
        return FeedFetchResult.success([live]);
      }

      Future<FeedFetchResult> fetch({
        required RcmdSource source,
        required int page,
        required String accountKey,
        required FeedRequestKind kind,
      }) async {
        return handler((
          source: source,
          page: page,
          accountKey: accountKey,
          kind: kind,
        ));
      }

      await core.refresh(fetch, initial: true);
      await core.refresh(fetch);
      await core.loadMore(fetch);
      expect(calls[0].kind, FeedRequestKind.initial);
      expect(calls[0].page, 0);
      expect(calls[1].kind, FeedRequestKind.refresh);
      expect(calls[1].page, 0);
      expect(calls[2].kind, FeedRequestKind.loadMore);
      expect(calls[2].page, 1);

      // 刷新首屏为过滤空时，补充页按翻页类型请求。
      final supplementCalls = <FetchCall>[];
      final supplementCore = createCore();
      await supplementCore.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        supplementCalls.add((
          source: source,
          page: page,
          accountKey: accountKey,
          kind: kind,
        ));
        if (page == 0) return FeedFetchResult.success([live]);
        return FeedFetchResult.success([webVideo(aid: 10 + page)]);
      }, initial: true);
      expect(supplementCalls.first.kind, FeedRequestKind.initial);
      expect(supplementCalls[1].kind, FeedRequestKind.loadMore);
      expect(supplementCalls[1].page, 1);
    });

    test('推荐来源切换与乱序响应：旧请求晚于新请求返回不得覆盖', () async {
      final core = createCore();
      final oldCompleter = Completer<FeedFetchResult>();
      final oldFuture = core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) {
        expect(source, RcmdSource.app);
        return oldCompleter.future;
      }, initial: true);

      final webPrefs = core.preferences.copyWith(source: RcmdSource.web);
      core.updatePreferences(webPrefs, reset: true);
      final newOutcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        expect(source, RcmdSource.web);
        return FeedFetchResult.success([webVideo(aid: 2)]);
      }, initial: true);
      expect(newOutcome.stale, isFalse);
      expect(newOutcome.items.map((e) => e.aid).toList(), [2]);

      oldCompleter.complete(
        FeedFetchResult.success([webVideo(aid: 1)]),
      );
      final oldOutcome = await oldFuture;
      expect(oldOutcome.stale, isTrue);
      expect(oldOutcome.applied, isFalse);
      expect(core.items.map((e) => e.aid).toList(), [2]);
      expect(core.preferences.source, RcmdSource.web);

      // 同一来源下两次刷新，旧请求晚到也不得覆盖新列表。
      final slow = Completer<FeedFetchResult>();
      final slowFuture = core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) {
        return slow.future;
      });
      final fast = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([webVideo(aid: 3)]);
      });
      expect(fast.items.map((e) => e.aid).toList(), [3]);
      slow.complete(FeedFetchResult.success([webVideo(aid: 4)]));
      expect((await slowFuture).stale, isTrue);
      expect(core.items.map((e) => e.aid).toList(), [3]);
    });

    test('账号切换 generation 与可见历史按账号隔离', () async {
      final prefs = makePrefs(
        deduplication: const FeedDeduplicationConfig(historyHours: 24),
      );
      final core = createCore(
        preferences: prefs,
        accountKey: 'anonymous',
      );
      final item = webVideo(aid: 8);
      final oldCompleter = Completer<FeedFetchResult>();
      final oldFuture = core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) {
        expect(accountKey, 'anonymous');
        return oldCompleter.future;
      });
      core.updateAccount('uid:100');
      final switched = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        expect(accountKey, 'uid:100');
        return FeedFetchResult.success([item]);
      });
      expect(switched.items, [item]);
      oldCompleter.complete(FeedFetchResult.success([webVideo(aid: 9)]));
      expect((await oldFuture).stale, isTrue);

      core.reportVisible(item);
      expect(core.history.bucket('uid:100').seen, isNotEmpty);
      expect(core.history.bucket('anonymous').seen, isEmpty);

      // 同一账号有可见历史时按 24h 去重。
      final againUid100 = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(againUid100.items, isEmpty);

      // 切换到另一账号/匿名后互不污染。
      core.updateAccount('uid:200');
      final uid200 = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(uid200.items, [item]);

      core.updateAccount('anonymous');
      final anonymous = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(anonymous.items, [item]);
      expect(core.history.bucket('uid:100').seen.isNotEmpty, isTrue);
    });

    test('列表有界：达到上限后停止翻页', () async {
      final core = createCore(maxItems: 3);
      final items = [
        for (var i = 1; i <= 5; i++) webVideo(aid: i),
      ];
      final outcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success(items);
      });
      expect(outcome.items.length, 3);
      expect(core.items.length, 3);
      expect(core.isEnd, isTrue);
      expect(outcome.isEnd, isTrue);

      var loadMoreCalls = 0;
      final more = await core.loadMore(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        loadMoreCalls++;
        return FeedFetchResult.success([webVideo(aid: 10)]);
      });
      expect(more.applied, isFalse);
      expect(loadMoreCalls, 0);
    });
  });

  group('已观看与本地隐藏记录', () {
    test('hideWatched 使用播放进度 cid、本地观看和远端观看集合', () async {
      final preferences = makePrefs(
        filters: FeedFilterConfig(hideWatched: true),
      );
      final core = createCore(preferences: preferences);
      final byCid = webVideo(aid: 1, cid: 777);
      core.watchedCids = {777};
      final cidOutcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([byCid]);
      });
      expect(cidOutcome.items, isEmpty);
      expect(cidOutcome.emptyReason, FeedEmptyReason.filteredAll);

      core
        ..watchedCids = {}
        ..externalWatchedKeys = {'av:2'};
      final byRemote = webVideo(aid: 2);
      final normal = webVideo(aid: 3);
      final remoteOutcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([byRemote, normal]);
      });
      expect(remoteOutcome.items, [normal]);

      core
        ..externalWatchedKeys = {}
        ..reportWatched(normal);
      final localOutcome = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([normal]);
      });
      expect(localOutcome.items, isEmpty);
      expect(
        core.history.bucket('anonymous').watched.containsKey('av:3'),
        isTrue,
      );
    });

    test('本地隐藏仅作用于当前账号，并支持撤销', () async {
      final core = createCore();
      final item = webVideo(aid: 5);
      core.hideVideo(item);
      final hidden = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(hidden.items, isEmpty);

      core.unhideVideo(item);
      final restored = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(restored.items, [item]);

      core
        ..hideVideo(item)
        ..updateAccount('uid:9');
      final otherAccount = await core.refresh(({
        required source,
        required page,
        required accountKey,
        required kind,
      }) async {
        return FeedFetchResult.success([item]);
      });
      expect(otherAccount.items, [item]);
    });
  });
}
