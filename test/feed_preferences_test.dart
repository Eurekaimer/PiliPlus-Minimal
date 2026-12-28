import 'dart:convert';

import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/models/rcmd/feed_regex.dart';
import 'package:PiliPlus/pages/rcmd/feed_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FeedPreferences 默认值与模式同步', () {
    test('默认来源 App、默认模式 filtered、默认过滤配置', () {
      final prefs = FeedPreferences.defaults();
      expect(prefs.version, 1);
      expect(prefs.source, RcmdSource.app);
      expect(prefs.mode, RcmdMode.filtered);
      expect(prefs.useLoginAccount, isTrue);
      expect(prefs.filters.hideLive, isTrue);
      expect(prefs.filters.hideAds, isTrue);
      expect(prefs.filters.minDuration, 0);
      expect(prefs.filters.maxDuration, isNull);
      expect(prefs.filters.blockedKeywords, isEmpty);
      expect(prefs.filters.blockedKeywordsRegex, isEmpty);
      expect(prefs.filters.blockedUploaders, isEmpty);
      expect(prefs.filters.blockedCategories, isEmpty);
      expect(prefs.filters.hideWatched, isFalse);
      expect(prefs.filters.followedExempt, isTrue);
      expect(prefs.deduplication.session, isTrue);
      expect(prefs.deduplication.historyHours, 0);
      expect(prefs.deduplication.maxEntries, 2000);
      expect(prefs.ranking.enabled, isFalse);
      expect(prefs.ranking.interests, isEmpty);
      expect(prefs.ranking.originalRankWeight, 0.75);
      expect(prefs.ranking.interestWeight, 0.15);
      expect(prefs.ranking.diversityWeight, 0.10);
    });

    test('mode 与 ranking.enabled 自动同步', () {
      final base = FeedPreferences.defaults();
      final enhanced = base.copyWith(mode: RcmdMode.enhanced);
      expect(enhanced.ranking.enabled, isTrue);
      expect(
        enhanced.copyWith(mode: RcmdMode.original).ranking.enabled,
        isFalse,
      );
      expect(
        enhanced.copyWith(mode: RcmdMode.filtered).ranking.enabled,
        isFalse,
      );

      final viaRanking = base.copyWith(
        ranking: base.ranking.copyWith(enabled: true),
      );
      expect(viaRanking.mode, RcmdMode.enhanced);

      final parsed = FeedPreferences.fromJson({
        ...base.toJson(),
        'mode': 'enhanced',
        'ranking': {
          ...base.ranking.toJson(),
          'enabled': false,
        },
      });
      expect(parsed.mode, RcmdMode.enhanced);
      expect(parsed.ranking.enabled, isTrue);

      final fromEnabledJson = Map<String, dynamic>.from(base.toJson())
        ..remove('mode')
        ..['ranking'] = {
          ...base.ranking.toJson(),
          'enabled': true,
        };
      final parsedFromEnabled = FeedPreferences.fromJson(fromEnabledJson);
      expect(parsedFromEnabled.mode, RcmdMode.enhanced);
    });
  });

  group('JSON 导入导出与严格校验', () {
    test('完整往返且不包含账号凭证/设备标识', () {
      final prefs = FeedPreferences(
        source: RcmdSource.desktop,
        mode: RcmdMode.enhanced,
        useLoginAccount: false,
        filters: FeedFilterConfig(
          hideLive: false,
          hideAds: true,
          minDuration: 30,
          maxDuration: 3600,
          blockedKeywords: ['广告', ' 推广 '],
          blockedKeywordsRegex: [r'^标题\d+$'],
          blockedUploaders: [123, 456],
          blockedCategories: ['游戏', ' 生活 '],
          hideWatched: true,
          followedExempt: false,
        ),
        deduplication: const FeedDeduplicationConfig(
          session: false,
          historyHours: 168,
          maxEntries: 321,
        ),
        ranking: FeedRankingConfig(
          enabled: true,
          interests: {'动画': 1.5},
          preferredCategories: {'音乐': 0.8},
          preferredUploaders: {789: 0.6},
          negativeKeywords: {'标题党': 0.5},
          negativeCategories: {'游戏': 0.4},
          negativeUploaders: {321: 0.3},
          originalRankWeight: 0.7,
          interestWeight: 0.2,
          diversityWeight: 0.1,
        ),
      );
      final json = prefs.encode();
      final decoded = FeedPreferences.decode(json);
      expect(decoded.source, RcmdSource.desktop);
      expect(decoded.mode, RcmdMode.enhanced);
      expect(decoded.useLoginAccount, isFalse);
      expect(decoded.filters.hideLive, isFalse);
      expect(decoded.filters.minDuration, 30);
      expect(decoded.filters.maxDuration, 3600);
      expect(decoded.filters.blockedKeywords, ['广告', '推广']);
      expect(decoded.filters.blockedUploaders, [123, 456]);
      expect(decoded.filters.blockedCategories, ['游戏', '生活']);
      expect(decoded.filters.hideWatched, isTrue);
      expect(decoded.filters.followedExempt, isFalse);
      expect(decoded.deduplication.session, isFalse);
      expect(decoded.deduplication.historyHours, 168);
      expect(decoded.deduplication.maxEntries, 321);
      expect(decoded.ranking.enabled, isTrue);
      expect(decoded.ranking.interests, {'动画': 1.5});
      expect(decoded.ranking.preferredCategories, {'音乐': 0.8});
      expect(decoded.ranking.preferredUploaders, {789: 0.6});
      expect(decoded.ranking.negativeKeywords, {'标题党': 0.5});
      expect(decoded.ranking.negativeCategories, {'游戏': 0.4});
      expect(decoded.ranking.negativeUploaders, {321: 0.3});

      final exported = FeedStore.exportJson(prefs);
      final lower = exported.toLowerCase();
      for (final sensitive in [
        'cookie',
        'token',
        'accesskey',
        'sessdata',
        'refresh',
        'buvid',
        'device_id',
        'fingerprint',
      ]) {
        expect(lower.contains(sensitive), isFalse, reason: sensitive);
      }
      expect(
        FeedStore.importJson(json).toJson(),
        prefs.toJson(),
      );
    });

    test('拒绝非法 JSON、版本、类型、范围和非法规则', () {
      final base = FeedPreferences.defaults().toJson();
      Map<String, dynamic> withFilter(String key, Object? value) {
        final map = Map<String, dynamic>.from(base);
        map['filters'] = {
          ...Map<String, dynamic>.from(base['filters'] as Map),
          key: value,
        };
        return map;
      }

      expect(() => FeedPreferences.decode('{'), throwsFormatException);
      expect(() => FeedPreferences.decode('[]'), throwsFormatException);
      expect(
        () => FeedPreferences.fromJson({...base, 'version': 2}),
        throwsFormatException,
      );
      final noVersion = Map<String, dynamic>.from(base)..remove('version');
      expect(
        () => FeedPreferences.fromJson(noVersion),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({...base, 'source': 'unknown'}),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({...base, 'mode': 'unknown'}),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({...base, 'mode': 1}),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({...base, 'use_login_account': 'yes'}),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('hide_live', 'yes')),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('min_duration', -1)),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('min_duration', 1.5)),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('max_duration', 0)),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'filters': {
            ...Map<String, dynamic>.from(base['filters'] as Map),
            'min_duration': 100,
            'max_duration': 10,
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('blocked_keywords', [1])),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('blocked_keywords', 'abc')),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson(withFilter('blocked_uploaders', [0])),
        throwsFormatException,
      );
      expect(
        () =>
            FeedPreferences.fromJson(withFilter('blocked_uploaders', ['abc'])),
        throwsFormatException,
      );
      for (final unsafe in [
        '[',
        '(a+)+',
        '(a|aa)+',
        '(?:a+)*',
        '(?=assert)',
        '(?!assert)',
        '(?<=lookbehind)',
        r'(a)\1',
        'a++',
        'a*+',
        'a{2}{3}',
        'a{1001}',
        'a{5,2}',
      ]) {
        expect(
          () => FeedPreferences.fromJson(
            withFilter('blocked_keywords_regex', [unsafe]),
          ),
          throwsFormatException,
          reason: unsafe,
        );
      }
      for (final safe in [
        r'^广告\d+$',
        r'^标题.{0,10}$',
        '(?:foo|bar)',
        'a{1,3}',
        r'[a-z]+',
      ]) {
        expect(FeedRegex.isSafe(safe), isTrue, reason: safe);
      }
      expect(FeedRegex.validate(''), isNotNull);
      expect(FeedRegex.isSafe('a+?'), isTrue);
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'deduplication': {
            ...Map<String, dynamic>.from(base['deduplication'] as Map),
            'history_hours': 999,
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'deduplication': {
            ...Map<String, dynamic>.from(base['deduplication'] as Map),
            'max_entries': 0,
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'ranking': {
            ...Map<String, dynamic>.from(base['ranking'] as Map),
            'original_rank_weight': 1.5,
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'ranking': {
            ...Map<String, dynamic>.from(base['ranking'] as Map),
            'interests': {'x': -1},
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'ranking': {
            ...Map<String, dynamic>.from(base['ranking'] as Map),
            'preferred_uploaders': {'abc': 1},
          },
        }),
        throwsFormatException,
      );
      expect(
        () => FeedPreferences.fromJson({
          ...base,
          'filters': [],
        }),
        throwsFormatException,
      );
      // 示例结构可以导入。
      final sample = jsonEncode({
        'version': 1,
        'source': 'app',
        'mode': 'filtered',
        'filters': {
          'hide_live': true,
          'hide_ads': true,
          'min_duration': 0,
          'max_duration': null,
          'blocked_keywords': [],
          'blocked_uploaders': [],
          'blocked_categories': [],
        },
        'deduplication': {'session': true, 'history_hours': 0},
        'ranking': {
          'enabled': false,
          'interests': {},
          'original_rank_weight': 0.75,
          'interest_weight': 0.15,
          'diversity_weight': 0.10,
        },
      });
      final samplePrefs = FeedPreferences.decode(sample);
      expect(samplePrefs.mode, RcmdMode.filtered);
      expect(samplePrefs.filters.followedExempt, isTrue);
      expect(samplePrefs.filters.blockedKeywordsRegex, isEmpty);
      expect(samplePrefs.deduplication.maxEntries, 2000);
    });
  });
}
