import 'dart:convert';

import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/rcmd/feed_regex.dart';

/// 推荐过滤配置。
///
/// 关键词按字面匹配；正则表达式放在独立的 [blockedKeywordsRegex] 中。
class FeedFilterConfig {
  final bool hideLive;
  final bool hideAds;
  final int minDuration;
  final int? maxDuration;
  final List<String> blockedKeywords;
  final List<String> blockedKeywordsRegex;
  final List<int> blockedUploaders;
  final List<String> blockedCategories;
  final bool hideWatched;
  final bool followedExempt;

  FeedFilterConfig({
    this.hideLive = true,
    this.hideAds = true,
    this.minDuration = 0,
    this.maxDuration,
    List<String> blockedKeywords = const [],
    List<String> blockedKeywordsRegex = const [],
    List<int> blockedUploaders = const [],
    List<String> blockedCategories = const [],
    this.hideWatched = false,
    this.followedExempt = true,
  }) : blockedKeywords = List.unmodifiable(
         blockedKeywords.map((e) => e.trim()).where((e) => e.isNotEmpty),
       ),
       blockedKeywordsRegex = List.unmodifiable(
         blockedKeywordsRegex.map((e) => e.trim()).where((e) => e.isNotEmpty),
       ),
       blockedUploaders = List.unmodifiable(blockedUploaders),
       blockedCategories = List.unmodifiable(
         blockedCategories.map((e) => e.trim()).where((e) => e.isNotEmpty),
       );

  FeedFilterConfig copyWith({
    bool? hideLive,
    bool? hideAds,
    int? minDuration,
    int? maxDuration,
    bool clearMaxDuration = false,
    List<String>? blockedKeywords,
    List<String>? blockedKeywordsRegex,
    List<int>? blockedUploaders,
    List<String>? blockedCategories,
    bool? hideWatched,
    bool? followedExempt,
  }) {
    return FeedFilterConfig(
      hideLive: hideLive ?? this.hideLive,
      hideAds: hideAds ?? this.hideAds,
      minDuration: minDuration ?? this.minDuration,
      maxDuration: clearMaxDuration ? null : (maxDuration ?? this.maxDuration),
      blockedKeywords: blockedKeywords ?? this.blockedKeywords,
      blockedKeywordsRegex: blockedKeywordsRegex ?? this.blockedKeywordsRegex,
      blockedUploaders: blockedUploaders ?? this.blockedUploaders,
      blockedCategories: blockedCategories ?? this.blockedCategories,
      hideWatched: hideWatched ?? this.hideWatched,
      followedExempt: followedExempt ?? this.followedExempt,
    );
  }

  Map<String, dynamic> toJson() => {
    'hide_live': hideLive,
    'hide_ads': hideAds,
    'min_duration': minDuration,
    'max_duration': maxDuration,
    'blocked_keywords': blockedKeywords,
    'blocked_keywords_regex': blockedKeywordsRegex,
    'blocked_uploaders': blockedUploaders,
    'blocked_categories': blockedCategories,
    'hide_watched': hideWatched,
    'followed_exempt': followedExempt,
  };

  factory FeedFilterConfig.fromJson(Map<String, dynamic> json) {
    final hideLive = _readBool(json, 'hide_live', defaultValue: true);
    final hideAds = _readBool(json, 'hide_ads', defaultValue: true);
    final minDuration = _readInt(json, 'min_duration', defaultValue: 0);
    final maxDuration = _readNullableInt(json, 'max_duration');
    if (minDuration < 0) {
      throw const FormatException('filters.min_duration 不能为负数');
    }
    if (maxDuration != null && maxDuration <= 0) {
      throw const FormatException('filters.max_duration 必须为正整数或 null');
    }
    if (maxDuration != null && maxDuration < minDuration) {
      throw const FormatException('filters.max_duration 不能小于 min_duration');
    }
    final blockedKeywords = _readStringList(json, 'blocked_keywords');
    final blockedKeywordsRegex = _readStringList(
      json,
      'blocked_keywords_regex',
    );
    for (final pattern in blockedKeywordsRegex) {
      final error = FeedRegex.validate(pattern);
      if (error != null) {
        throw FormatException(
          'filters.blocked_keywords_regex 含非法或不安全正则 ($pattern): $error',
        );
      }
    }
    final blockedCategories = _readStringList(
      json,
      'blocked_categories',
    ).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final blockedUploaders = _readUidList(json, 'blocked_uploaders');
    return FeedFilterConfig(
      hideLive: hideLive,
      hideAds: hideAds,
      minDuration: minDuration,
      maxDuration: maxDuration,
      blockedKeywords: blockedKeywords,
      blockedKeywordsRegex: blockedKeywordsRegex,
      blockedUploaders: blockedUploaders,
      blockedCategories: blockedCategories,
      hideWatched: _readBool(json, 'hide_watched', defaultValue: false),
      followedExempt: _readBool(json, 'followed_exempt', defaultValue: true),
    );
  }
}

/// 本地推荐去重配置。
class FeedDeduplicationConfig {
  final bool session;
  final int historyHours;
  final int maxEntries;

  const FeedDeduplicationConfig({
    this.session = true,
    this.historyHours = 0,
    this.maxEntries = 2000,
  });

  FeedDeduplicationConfig copyWith({
    bool? session,
    int? historyHours,
    int? maxEntries,
  }) {
    return FeedDeduplicationConfig(
      session: session ?? this.session,
      historyHours: historyHours ?? this.historyHours,
      maxEntries: maxEntries ?? this.maxEntries,
    );
  }

  Map<String, dynamic> toJson() => {
    'session': session,
    'history_hours': historyHours,
    'max_entries': maxEntries,
  };

  factory FeedDeduplicationConfig.fromJson(Map<String, dynamic> json) {
    final session = _readBool(json, 'session', defaultValue: true);
    final historyHours = _readInt(json, 'history_hours', defaultValue: 0);
    if (historyHours < 0 || historyHours > 168) {
      throw const FormatException(
        'deduplication.history_hours 必须在 0..168 之间',
      );
    }
    final maxEntries = _readInt(json, 'max_entries', defaultValue: 2000);
    if (maxEntries < 1 || maxEntries > 100000) {
      throw const FormatException(
        'deduplication.max_entries 必须在 1..100000 之间',
      );
    }
    return FeedDeduplicationConfig(
      session: session,
      historyHours: historyHours,
      maxEntries: maxEntries,
    );
  }
}

/// 本地确定性重排配置。
///
/// [enabled] 与 [FeedPreferences.mode] 保持同步：仅 enhanced 模式生效。
class FeedRankingConfig {
  final bool enabled;
  final Map<String, double> interests;
  final Map<String, double> preferredCategories;
  final Map<int, double> preferredUploaders;
  final Map<String, double> negativeKeywords;
  final Map<String, double> negativeCategories;
  final Map<int, double> negativeUploaders;
  final double originalRankWeight;
  final double interestWeight;
  final double diversityWeight;

  FeedRankingConfig({
    this.enabled = false,
    Map<String, double> interests = const {},
    Map<String, double> preferredCategories = const {},
    Map<int, double> preferredUploaders = const {},
    Map<String, double> negativeKeywords = const {},
    Map<String, double> negativeCategories = const {},
    Map<int, double> negativeUploaders = const {},
    this.originalRankWeight = 0.75,
    this.interestWeight = 0.15,
    this.diversityWeight = 0.10,
  }) : interests = _cleanStringWeightMap(interests),
       preferredCategories = _cleanStringWeightMap(preferredCategories),
       preferredUploaders = Map.unmodifiable({
         for (final e in preferredUploaders.entries)
           if (e.key > 0) e.key: e.value,
       }),
       negativeKeywords = _cleanStringWeightMap(negativeKeywords),
       negativeCategories = _cleanStringWeightMap(negativeCategories),
       negativeUploaders = Map.unmodifiable({
         for (final e in negativeUploaders.entries)
           if (e.key > 0) e.key: e.value,
       });

  FeedRankingConfig copyWith({
    bool? enabled,
    Map<String, double>? interests,
    Map<String, double>? preferredCategories,
    Map<int, double>? preferredUploaders,
    Map<String, double>? negativeKeywords,
    Map<String, double>? negativeCategories,
    Map<int, double>? negativeUploaders,
    double? originalRankWeight,
    double? interestWeight,
    double? diversityWeight,
  }) {
    return FeedRankingConfig(
      enabled: enabled ?? this.enabled,
      interests: interests ?? this.interests,
      preferredCategories: preferredCategories ?? this.preferredCategories,
      preferredUploaders: preferredUploaders ?? this.preferredUploaders,
      negativeKeywords: negativeKeywords ?? this.negativeKeywords,
      negativeCategories: negativeCategories ?? this.negativeCategories,
      negativeUploaders: negativeUploaders ?? this.negativeUploaders,
      originalRankWeight: originalRankWeight ?? this.originalRankWeight,
      interestWeight: interestWeight ?? this.interestWeight,
      diversityWeight: diversityWeight ?? this.diversityWeight,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'interests': interests,
    'preferred_categories': preferredCategories,
    'preferred_uploaders': {
      for (final e in preferredUploaders.entries) e.key.toString(): e.value,
    },
    'negative_keywords': negativeKeywords,
    'negative_categories': negativeCategories,
    'negative_uploaders': {
      for (final e in negativeUploaders.entries) e.key.toString(): e.value,
    },
    'original_rank_weight': originalRankWeight,
    'interest_weight': interestWeight,
    'diversity_weight': diversityWeight,
  };

  factory FeedRankingConfig.fromJson(Map<String, dynamic> json) {
    final originalRankWeight = _readWeight(
      json,
      'original_rank_weight',
      defaultValue: 0.75,
    );
    final interestWeight = _readWeight(
      json,
      'interest_weight',
      defaultValue: 0.15,
    );
    final diversityWeight = _readWeight(
      json,
      'diversity_weight',
      defaultValue: 0.10,
    );
    if (originalRankWeight + interestWeight + diversityWeight <= 0) {
      throw const FormatException('ranking 权重和必须大于 0');
    }
    return FeedRankingConfig(
      enabled: _readBool(json, 'enabled', defaultValue: false),
      interests: _readWeightMap(json, 'interests'),
      preferredCategories: _readWeightMap(json, 'preferred_categories'),
      preferredUploaders: _readUploaderWeightMap(
        json,
        'preferred_uploaders',
      ),
      negativeKeywords: _readWeightMap(json, 'negative_keywords'),
      negativeCategories: _readWeightMap(json, 'negative_categories'),
      negativeUploaders: _readUploaderWeightMap(
        json,
        'negative_uploaders',
      ),
      originalRankWeight: originalRankWeight,
      interestWeight: interestWeight,
      diversityWeight: diversityWeight,
    );
  }
}

/// 首页推荐用户偏好（不含任何账号凭证）。
class FeedPreferences {
  static const int currentVersion = 1;

  final int version;
  final RcmdSource source;
  final RcmdMode mode;

  /// 是否使用已登录的推荐账号；false 时推荐请求与本地记录均使用匿名身份。
  final bool useLoginAccount;
  final FeedFilterConfig filters;
  final FeedDeduplicationConfig deduplication;
  final FeedRankingConfig ranking;

  factory FeedPreferences({
    int version = currentVersion,
    RcmdSource source = RcmdSource.app,
    RcmdMode mode = RcmdMode.filtered,
    bool useLoginAccount = true,
    FeedFilterConfig? filters,
    FeedDeduplicationConfig? deduplication,
    FeedRankingConfig? ranking,
  }) {
    final normalizedRanking = (ranking ?? FeedRankingConfig()).copyWith(
      enabled: mode == RcmdMode.enhanced,
    );
    return FeedPreferences._(
      version: version,
      source: source,
      mode: mode,
      useLoginAccount: useLoginAccount,
      filters: filters ?? FeedFilterConfig(),
      deduplication: deduplication ?? const FeedDeduplicationConfig(),
      ranking: normalizedRanking,
    );
  }

  const FeedPreferences._({
    required this.version,
    required this.source,
    required this.mode,
    required this.useLoginAccount,
    required this.filters,
    required this.deduplication,
    required this.ranking,
  });

  factory FeedPreferences.defaults() => FeedPreferences();

  FeedPreferences copyWith({
    RcmdSource? source,
    RcmdMode? mode,
    bool? useLoginAccount,
    FeedFilterConfig? filters,
    FeedDeduplicationConfig? deduplication,
    FeedRankingConfig? ranking,
  }) {
    var newMode = mode ?? this.mode;
    var newRanking = ranking ?? this.ranking;
    if (mode != null) {
      newRanking = newRanking.copyWith(enabled: newMode == RcmdMode.enhanced);
    } else if (ranking != null) {
      newMode = newRanking.enabled
          ? RcmdMode.enhanced
          : (this.mode == RcmdMode.enhanced ? RcmdMode.filtered : this.mode);
      newRanking = newRanking.copyWith(enabled: newMode == RcmdMode.enhanced);
    }
    return FeedPreferences._(
      version: version,
      source: source ?? this.source,
      mode: newMode,
      useLoginAccount: useLoginAccount ?? this.useLoginAccount,
      filters: filters ?? this.filters,
      deduplication: deduplication ?? this.deduplication,
      ranking: newRanking,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': currentVersion,
    'source': source.name,
    'mode': mode.name,
    'use_login_account': useLoginAccount,
    'filters': filters.toJson(),
    'deduplication': deduplication.toJson(),
    'ranking': ranking.toJson(),
  };

  String encode() => jsonEncode(toJson());

  /// 校验当前配置（含正则安全子集、数值范围）；失败抛 [FormatException]。
  void validate() {
    FeedPreferences.fromJson(toJson());
  }

  static FeedPreferences decode(String jsonText) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } on FormatException catch (e) {
      throw FormatException('推荐配置不是合法 JSON: ${e.message}');
    }
    if (decoded is! Map) {
      throw const FormatException('推荐配置根节点必须是 JSON 对象');
    }
    return FeedPreferences.fromJson(Map<String, dynamic>.from(decoded));
  }

  factory FeedPreferences.fromJson(Map<String, dynamic> json) {
    final versionValue = json['version'];
    if (versionValue is! int) {
      throw const FormatException('配置缺少整数 version');
    }
    if (versionValue != currentVersion) {
      throw FormatException('不支持的推荐配置版本: $versionValue');
    }
    final sourceValue = json['source'];
    if (sourceValue is! String) {
      throw const FormatException('source 必须是字符串');
    }
    RcmdSource? source;
    final normalizedSource = sourceValue.trim().toLowerCase();
    for (final candidate in RcmdSource.values) {
      if (candidate.name == normalizedSource) {
        source = candidate;
        break;
      }
    }
    if (source == null) {
      throw FormatException('未知推荐来源: $sourceValue');
    }
    final modeValue = json['mode'];
    final hasMode = json.containsKey('mode');
    if (hasMode && modeValue is! String) {
      throw const FormatException('mode 必须是字符串');
    }
    final parsedMode = hasMode ? RcmdMode.tryParse(modeValue) : null;
    if (hasMode && parsedMode == null) {
      throw FormatException('未知推荐模式: $modeValue');
    }
    final filters = _readSection(
      json,
      'filters',
      FeedFilterConfig.new,
      FeedFilterConfig.fromJson,
    );
    final deduplication = _readSection(
      json,
      'deduplication',
      () => const FeedDeduplicationConfig(),
      FeedDeduplicationConfig.fromJson,
    );
    final ranking = _readSection(
      json,
      'ranking',
      FeedRankingConfig.new,
      FeedRankingConfig.fromJson,
    );
    final mode =
        parsedMode ?? (ranking.enabled ? RcmdMode.enhanced : RcmdMode.filtered);
    final useLoginAccount = _readBool(
      json,
      'use_login_account',
      defaultValue: true,
    );
    return FeedPreferences(
      version: currentVersion,
      source: source,
      mode: mode,
      useLoginAccount: useLoginAccount,
      filters: filters,
      deduplication: deduplication,
      ranking: ranking,
    );
  }

  static T _readSection<T>(
    Map<String, dynamic> json,
    String key,
    T Function() defaultValue,
    T Function(Map<String, dynamic>) parser,
  ) {
    final value = json[key];
    if (value == null) return defaultValue();
    if (value is! Map) {
      throw FormatException('$key 必须是对象');
    }
    return parser(Map<String, dynamic>.from(value));
  }
}

Map<String, double> _cleanStringWeightMap(Map<String, double> input) {
  final result = <String, double>{};
  for (final entry in input.entries) {
    final key = entry.key.trim();
    if (key.isNotEmpty) result[key] = entry.value;
  }
  return Map.unmodifiable(result);
}

bool _readBool(
  Map<String, dynamic> json,
  String key, {
  required bool defaultValue,
}) {
  final value = json[key];
  if (value == null) return defaultValue;
  if (value is! bool) {
    throw FormatException('$key 必须是布尔值');
  }
  return value;
}

int _readInt(
  Map<String, dynamic> json,
  String key, {
  required int defaultValue,
}) {
  final value = json[key];
  if (value == null) return defaultValue;
  if (value is! int) {
    throw FormatException('$key 必须是整数');
  }
  return value;
}

int? _readNullableInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! int) {
    throw FormatException('$key 必须为整数或 null');
  }
  return value;
}

double _readWeight(
  Map<String, dynamic> json,
  String key, {
  required double defaultValue,
}) {
  final value = json[key];
  if (value == null) return defaultValue;
  if (value is! num) {
    throw FormatException('$key 必须是数值');
  }
  final weight = value.toDouble();
  if (!weight.isFinite || weight < 0 || weight > 1) {
    throw FormatException('$key 必须在 0..1 之间');
  }
  return weight;
}

List<String> _readStringList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('$key 必须是字符串数组');
  }
  final result = <String>[];
  for (final item in value) {
    if (item is! String) {
      throw FormatException('$key 只能包含字符串');
    }
    final trimmed = item.trim();
    if (trimmed.isNotEmpty) result.add(trimmed);
  }
  return result;
}

List<int> _readUidList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('$key 必须是 UID 数组');
  }
  final result = <int>[];
  for (final item in value) {
    int? uid;
    if (item is int) {
      uid = item;
    } else if (item is String) {
      uid = int.tryParse(item.trim());
    }
    if (uid == null || uid <= 0) {
      throw FormatException('$key 只能包含正整数 UID');
    }
    if (!result.contains(uid)) result.add(uid);
  }
  return result;
}

Map<String, double> _readWeightMap(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];
  if (value == null) return const {};
  if (value is! Map) {
    throw FormatException('$key 必须是对象');
  }
  final result = <String, double>{};
  for (final entry in value.entries) {
    final name = entry.key;
    if (name is! String || name.trim().isEmpty) {
      throw FormatException('$key 的键必须是非空字符串');
    }
    if (entry.value is! num) {
      throw FormatException('$key.$name 必须是数值');
    }
    final weight = (entry.value as num).toDouble();
    if (!weight.isFinite || weight < 0 || weight > 10) {
      throw FormatException('$key.$name 必须在 0..10 之间');
    }
    if (weight > 0) result[name.trim()] = weight;
  }
  return result;
}

Map<int, double> _readUploaderWeightMap(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];
  if (value == null) return const {};
  if (value is! Map) {
    throw FormatException('$key 必须是对象');
  }
  final result = <int, double>{};
  for (final entry in value.entries) {
    final uid = int.tryParse(entry.key.toString());
    if (uid == null || uid <= 0) {
      throw FormatException('$key 的键必须是正整数 UID');
    }
    if (entry.value is! num) {
      throw FormatException('$key.${entry.key} 必须是数值');
    }
    final weight = (entry.value as num).toDouble();
    if (!weight.isFinite || weight < 0 || weight > 10) {
      throw FormatException('$key.${entry.key} 必须在 0..10 之间');
    }
    if (weight > 0) result[uid] = weight;
  }
  return result;
}
