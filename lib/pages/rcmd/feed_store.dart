import 'dart:convert';

import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/pages/rcmd/feed_history.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// 推荐偏好与本地记录的持久化入口。
///
/// 导出 JSON 只包含 [FeedPreferences] 白名单字段，绝不包含 Cookie、Token、
/// accessKey、设备标识或账号 UID 列表。
abstract final class FeedStore {
  static const String preferenceKey = SettingBoxKey.feedPreferences;
  static const String historyKey = LocalCacheKey.feedAccountState;
  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

  static FeedPreferences load() {
    final raw = GStorage.setting.get(preferenceKey);
    FeedPreferences? parsed;
    try {
      if (raw is String && raw.trim().isNotEmpty) {
        parsed = FeedPreferences.decode(raw);
      } else if (raw is Map) {
        parsed = FeedPreferences.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      parsed = null;
    }
    parsed ??= _migrateLegacy();
    // 旧设置页/旧键仍直接写 rcmdSource 时，优先尊重现有来源选择。
    final source = Pref.rcmdSource;
    if (parsed.source != source) {
      parsed = parsed.copyWith(source: source);
    }
    return parsed;
  }

  static Future<void> save(FeedPreferences preferences) {
    preferences.validate();
    return Future.wait([
      GStorage.setting.put(preferenceKey, preferences.encode()),
      GStorage.setting.put(SettingBoxKey.rcmdSource, preferences.source.index),
      GStorage.setting.put(
        SettingBoxKey.appRcmd,
        preferences.source == RcmdSource.app,
      ),
    ]);
  }

  static Future<void> reset() => save(FeedPreferences.defaults());

  /// 严格解析 JSON；只校验不落盘。
  static FeedPreferences importJson(String jsonText) =>
      FeedPreferences.decode(jsonText);

  /// 严格解析并持久化；失败抛出 FormatException，不修改现有配置。
  static Future<FeedPreferences> importAndSave(String jsonText) async {
    final preferences = importJson(jsonText);
    await save(preferences);
    return preferences;
  }

  /// 导出偏好 JSON（不含账号凭证/本地观看记录）。
  static String exportJson([FeedPreferences? preferences]) {
    return _prettyEncoder.convert((preferences ?? load()).toJson());
  }

  static FeedHistoryRepository loadHistory() {
    final raw = GStorage.localCache.get(historyKey);
    if (raw is String) return FeedHistoryRepository.decode(raw);
    if (raw is Map) {
      try {
        return FeedHistoryRepository.fromJson(
          Map<String, dynamic>.from(raw),
        );
      } catch (_) {
        return FeedHistoryRepository();
      }
    }
    return FeedHistoryRepository();
  }

  static Future<void> saveHistory(FeedHistoryRepository history) {
    return GStorage.localCache.put(historyKey, history.toJson());
  }

  static Future<void> clearAccountRecords(String accountKey) async {
    final history = loadHistory()..removeAccount(accountKey);
    await saveHistory(history);
  }

  static Future<void> clearAllRecords() {
    return saveHistory(FeedHistoryRepository());
  }

  static String accountKeyOf(Account account) =>
      account.isLogin ? 'uid:${account.mid}' : 'anonymous';

  static FeedPreferences _migrateLegacy() {
    final defaults = FeedPreferences.defaults();
    final legacyBan = Pref.banWordForRecommend.trim();
    final legacyKeywords = legacyBan.isEmpty
        ? const <String>[]
        : legacyBan
              .split(RegExp(r'[|\n]'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
    final legacyMinDuration = Pref.minDurationForRcmd;
    return defaults.copyWith(
      source: Pref.rcmdSource,
      filters: defaults.filters.copyWith(
        minDuration: legacyMinDuration > 0 ? legacyMinDuration : 0,
        blockedKeywords: legacyKeywords,
        followedExempt: Pref.exemptFilterForFollowed,
      ),
    );
  }
}
