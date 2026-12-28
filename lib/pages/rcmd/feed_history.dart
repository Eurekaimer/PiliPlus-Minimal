import 'dart:convert';

/// 单个推荐账号的本地推荐记录（可见/点击/已观看/本地隐藏）。
///
/// 只有真正展示给用户的视频才会写入 [seen]；接口返回或渲染中的候选
/// 不会被视为可见。
class FeedAccountHistory {
  FeedAccountHistory();

  static const int visibleRetentionHours = 168; // 7 天硬上限
  static const int auxiliaryRetentionHours = 720; // 隐藏/点击/观看 30 天
  static const int maxHidden = 500;
  static const int maxWatched = 1000;
  static const int maxClicked = 1000;

  final Map<String, int> seen = {};
  final Map<String, int> hidden = {};
  final Map<String, int> watched = {};
  final Map<String, int> clicked = {};

  Set<String> get hiddenKeys => hidden.keys.toSet();
  Set<String> get watchedKeys => watched.keys.toSet();

  void recordSeen(
    String key,
    int nowMs, {
    required int maxEntries,
  }) {
    seen.remove(key);
    seen[key] = nowMs;
    pruneSeen(nowMs: nowMs, maxEntries: maxEntries);
  }

  bool seenWithin(String key, int nowMs, int hours) {
    if (hours <= 0) return false;
    final timestamp = seen[key];
    if (timestamp == null) return false;
    if (timestamp > nowMs) return false;
    return nowMs - timestamp < hours * Duration.millisecondsPerHour;
  }

  void pruneSeen({
    required int nowMs,
    required int maxEntries,
    int retentionHours = visibleRetentionHours,
  }) {
    _pruneMap(
      seen,
      nowMs: nowMs,
      retentionHours: retentionHours,
      maxEntries: maxEntries,
    );
  }

  void recordHidden(String key, int nowMs) {
    hidden.remove(key);
    hidden[key] = nowMs;
    _pruneMap(
      hidden,
      nowMs: nowMs,
      retentionHours: auxiliaryRetentionHours,
      maxEntries: maxHidden,
    );
  }

  void removeHidden(String key) => hidden.remove(key);

  void recordWatched(String key, int nowMs) {
    watched.remove(key);
    watched[key] = nowMs;
    _pruneMap(
      watched,
      nowMs: nowMs,
      retentionHours: auxiliaryRetentionHours,
      maxEntries: maxWatched,
    );
  }

  void recordClicked(String key, int nowMs) {
    clicked.remove(key);
    clicked[key] = nowMs;
    _pruneMap(
      clicked,
      nowMs: nowMs,
      retentionHours: auxiliaryRetentionHours,
      maxEntries: maxClicked,
    );
  }

  void clearAll() {
    seen.clear();
    hidden.clear();
    watched.clear();
    clicked.clear();
  }

  Map<String, dynamic> toJson() => {
    'seen': seen,
    'hidden': hidden,
    'watched': watched,
    'clicked': clicked,
  };

  factory FeedAccountHistory.fromJson(Map<String, dynamic> json) {
    final history = FeedAccountHistory();
    _readTimestampMap(json['seen'], history.seen);
    _readTimestampMap(json['hidden'], history.hidden);
    _readTimestampMap(json['watched'], history.watched);
    _readTimestampMap(json['clicked'], history.clicked);
    return history;
  }
}

void _pruneMap(
  Map<String, int> map, {
  required int nowMs,
  required int retentionHours,
  required int maxEntries,
}) {
  final retentionMs = retentionHours * Duration.millisecondsPerHour;
  map.removeWhere((_, ts) => ts > nowMs || nowMs - ts >= retentionMs);
  if (map.length <= maxEntries) return;
  final entries = map.entries.toList()
    ..sort((a, b) {
      final byTime = b.value.compareTo(a.value);
      if (byTime != 0) return byTime;
      return a.key.compareTo(b.key);
    });
  final keep = entries.take(maxEntries).map((e) => e.key).toSet();
  map.removeWhere((key, _) => !keep.contains(key));
}

void _readTimestampMap(dynamic value, Map<String, int> target) {
  if (value is! Map) return;
  for (final entry in value.entries) {
    final key = entry.key;
    final timestamp = entry.value;
    if (key is String && key.isNotEmpty && timestamp is int) {
      target[key] = timestamp;
    }
  }
}

/// 多账号隔离的推荐本地记录仓库（不包含任何凭证）。
class FeedHistoryRepository {
  FeedHistoryRepository();

  static const int currentVersion = 1;

  final Map<String, FeedAccountHistory> accounts = {};

  FeedAccountHistory bucket(String accountKey) =>
      accounts.putIfAbsent(accountKey, FeedAccountHistory.new);

  FeedAccountHistory? peek(String accountKey) => accounts[accountKey];

  void removeAccount(String accountKey) => accounts.remove(accountKey);

  void clear() => accounts.clear();

  void clearAccountRecords(String accountKey) => accounts.remove(accountKey);

  Map<String, dynamic> toJson() => {
    'version': currentVersion,
    'accounts': {
      for (final entry in accounts.entries)
        if (_hasData(entry.value)) entry.key: entry.value.toJson(),
    },
  };

  String encode() => jsonEncode(toJson());

  static FeedHistoryRepository decode(String? raw) {
    if (raw == null || raw.isEmpty) return FeedHistoryRepository();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return FeedHistoryRepository();
      return FeedHistoryRepository.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } on FormatException {
      return FeedHistoryRepository();
    }
  }

  factory FeedHistoryRepository.fromJson(Map<String, dynamic> json) {
    final repo = FeedHistoryRepository();
    final accounts = json['accounts'];
    if (accounts is Map) {
      for (final entry in accounts.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || key.isEmpty || value is! Map) continue;
        repo.accounts[key] = FeedAccountHistory.fromJson(
          Map<String, dynamic>.from(value),
        );
      }
    }
    return repo;
  }

  static bool _hasData(FeedAccountHistory history) =>
      history.seen.isNotEmpty ||
      history.hidden.isNotEmpty ||
      history.watched.isNotEmpty ||
      history.clicked.isNotEmpty;
}
