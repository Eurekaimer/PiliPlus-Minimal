import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/rcmd_mode.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/rcmd/feed_preferences.dart';
import 'package:PiliPlus/models/rcmd/feed_regex.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/rcmd/feed_store.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/storage_utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class RcmdSettingsPage extends StatefulWidget {
  const RcmdSettingsPage({super.key});

  @override
  State<RcmdSettingsPage> createState() => _RcmdSettingsPageState();
}

class _RcmdSettingsPageState extends State<RcmdSettingsPage> {
  late FeedPreferences _prefs;
  RcmdController? _controller;

  @override
  void initState() {
    super.initState();
    _controller = Get.isRegistered<RcmdController>()
        ? Get.find<RcmdController>()
        : null;
    _prefs = _controller?.preferences ?? FeedStore.load();
  }

  FeedPreferences _loadCurrent() =>
      _controller?.preferences ?? FeedStore.load();

  Future<void> _apply(FeedPreferences prefs, {String? toast}) async {
    if (!mounted) return;
    setState(() => _prefs = prefs);
    try {
      if (_controller case final controller?) {
        await controller.applyPreferences(prefs);
      } else {
        await FeedStore.save(prefs);
      }
      if (toast != null && mounted) {
        SmartDialog.showToast(toast);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _prefs = _loadCurrent());
      SmartDialog.showToast('保存推荐设置失败：$e');
    }
  }

  Future<void> _updateFilters(FeedFilterConfig filters) =>
      _apply(_prefs.copyWith(filters: filters));

  Future<void> _updateRanking(FeedRankingConfig ranking) =>
      _apply(_prefs.copyWith(ranking: ranking));

  Future<void> _editSource() async {
    final res = await showDialog<RcmdSource>(
      context: context,
      builder: (context) => SelectDialog<RcmdSource>(
        title: '推荐来源',
        value: _prefs.source,
        values: RcmdSource.values.map((e) => (e, e.label)).toList(),
        subtitleBuilder: (context, index, type) => switch (type) {
          RcmdSource.app => const Text('官方 App 个性化推荐接口'),
          RcmdSource.web => const Text('网页端推荐接口'),
          RcmdSource.desktop => const Text(
            '沿用公开网页接口，按官方 Windows 客户端首页参数组合请求，不涉及私有接口与设备指纹',
          ),
        },
      ),
    );
    if (res == null || res == _prefs.source) return;
    await _apply(_prefs.copyWith(source: res), toast: '已切换为${res.label}');
  }

  Future<void> _editMode() async {
    final res = await showDialog<RcmdMode>(
      context: context,
      builder: (context) => SelectDialog<RcmdMode>(
        title: '推荐模式',
        value: _prefs.mode,
        values: RcmdMode.values.map((e) => (e, e.label)).toList(),
        subtitleBuilder: (context, index, mode) => switch (mode) {
          RcmdMode.original => const Text('保留原始顺序，仍执行明确屏蔽与去重'),
          RcmdMode.filtered => const Text('应用全部过滤与去重（默认）'),
          RcmdMode.enhanced => const Text('在过滤基础上按本地兴趣进行轻量重排'),
        },
      ),
    );
    if (res == null || res == _prefs.mode) return;
    await _apply(_prefs.copyWith(mode: res), toast: '已切换为${res.label}');
  }

  Future<void> _editAccount() async {
    final current = Accounts.get(AccountType.recommend);
    final accounts = Accounts.account.values.toList();
    final pick = await showDialog<_AccountPick>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = ColorScheme.of(dialogContext);
        Widget option({
          required bool selected,
          required IconData icon,
          required String title,
          String? subtitle,
          required VoidCallback onTap,
        }) {
          return SimpleDialogOption(
            onPressed: onTap,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                  color: selected ? colorScheme.primary : colorScheme.outline,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 16, color: colorScheme.outline),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, left: 22),
                          child: Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.outline,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return SimpleDialog(
          title: const Text('推荐账号'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                '推荐请求和本地推荐记录按账号隔离；匿名账号不会污染登录账号的记录。切换后自动重新加载推荐。',
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.outline,
                ),
              ),
            ),
            option(
              selected: current is AnonymousAccount,
              icon: Icons.person_off_outlined,
              title: '匿名（不使用登录账号推荐）',
              subtitle: '游客推荐，本地记录存入匿名桶',
              onTap: () => Navigator.of(
                dialogContext,
              ).pop(_AccountPick.account(AnonymousAccount())),
            ),
            for (final account in accounts)
              option(
                selected: current is LoginAccount && current.mid == account.mid,
                icon: Icons.person_outline,
                title:
                    'UID ${account.mid}'
                    '${Accounts.main.isLogin && Accounts.main.mid == account.mid ? '（主账号）' : ''}',
                subtitle: '使用该账号的推荐画像',
                onTap: () => Navigator.of(
                  dialogContext,
                ).pop(_AccountPick.account(account)),
              ),
            const Divider(height: 12),
            option(
              selected: false,
              icon: Icons.manage_accounts_outlined,
              title: '管理账号 / 登录…',
              subtitle: '打开账号切换面板，可分别设置各用途账号',
              onTap: () =>
                  Navigator.of(dialogContext).pop(const _AccountPick.manage()),
            ),
          ],
        );
      },
    );
    if (pick == null || !mounted) return;
    if (pick.manage) {
      await LoginPageController.switchAccountDialog(context);
      if (mounted) setState(() {});
      return;
    }
    final account = pick.account!;
    if (account == current && account.isLogin == _prefs.useLoginAccount) return;
    try {
      await Accounts.set(AccountType.recommend, account);
      if (account.isLogin != _prefs.useLoginAccount) {
        await _apply(_prefs.copyWith(useLoginAccount: account.isLogin));
      }
      if (!mounted) return;
      setState(() {});
      SmartDialog.showToast(
        account.isLogin ? '已切换推荐账号' : '已切换为匿名推荐',
      );
    } catch (e) {
      SmartDialog.showToast('切换账号失败：$e');
    }
  }

  Future<void> _editMinDuration() async {
    final res = await _showIntEditor(
      context,
      title: '最短视频时长（秒）',
      initial: _filters.minDuration,
      min: 0,
      hintText: '0 表示不限制',
    );
    if (res == null) return;
    final value = res.value ?? 0;
    final max = _filters.maxDuration;
    if (max != null && value > max) {
      SmartDialog.showToast('最短时长不能大于最长时长');
      return;
    }
    await _updateFilters(_filters.copyWith(minDuration: value));
  }

  Future<void> _editMaxDuration() async {
    final res = await _showIntEditor(
      context,
      title: '最长视频时长（秒）',
      initial: _filters.maxDuration,
      allowEmpty: true,
      min: 1,
      hintText: '留空表示不限制',
    );
    if (res == null) return;
    final value = res.value;
    if (value != null && value < _filters.minDuration) {
      SmartDialog.showToast('最长时长不能小于最短时长');
      return;
    }
    await _updateFilters(
      value == null
          ? _filters.copyWith(clearMaxDuration: true)
          : _filters.copyWith(maxDuration: value),
    );
  }

  Future<void> _editKeywords() async {
    final res = await _showStringListEditor(
      context,
      title: '标题关键词黑名单',
      description: '按字面包含匹配标题，不区分大小写；不默认启用。',
      hintText: '输入关键词',
      initial: _filters.blockedKeywords,
    );
    if (res == null) return;
    await _updateFilters(_filters.copyWith(blockedKeywords: res));
  }

  Future<void> _editRegex() async {
    final res = await _showStringListEditor(
      context,
      title: '高级正则黑名单',
      description: '独立于普通关键词的高级选项；非法正则不会被添加或阻塞推荐加载。',
      hintText: '输入正则表达式',
      initial: _filters.blockedKeywordsRegex,
      validator: FeedRegex.validate,
    );
    if (res == null) return;
    await _updateFilters(_filters.copyWith(blockedKeywordsRegex: res));
  }

  Future<void> _editCategories() async {
    final res = await _showStringListEditor(
      context,
      title: '屏蔽分区',
      description: '按分区名精确匹配（忽略大小写和首尾空白），例如：生活、游戏。',
      hintText: '输入分区名',
      initial: _filters.blockedCategories,
    );
    if (res == null) return;
    await _updateFilters(_filters.copyWith(blockedCategories: res));
  }

  Future<void> _editUploaders() async {
    final res = await _showStringListEditor(
      context,
      title: '屏蔽 UP 主 UID',
      description: '显式屏蔽的 UID 优先于已关注豁免；每个 UID 一个正整数。',
      hintText: '输入 UID',
      initial: _filters.blockedUploaders.map((e) => e.toString()).toList(),
      validator: _validateUid,
      numericKeyboard: true,
    );
    if (res == null) return;
    final uids = res.map(int.parse).toList();
    await _updateFilters(_filters.copyWith(blockedUploaders: uids));
  }

  Future<void> _editInterests() async {
    final res = await _showWeightMapEditor<String>(
      context,
      title: '兴趣关键词及权重',
      description: '仅个性化增强模式生效：标题包含兴趣关键词时提升排序；留空不改变原始排序。',
      hintText: '输入兴趣关键词',
      initial: _prefs.ranking.interests,
      parseKey: (value) {
        final key = value.trim();
        return key.isEmpty ? null : key;
      },
      formatKey: (key) => key,
      keyError: '关键词不能为空',
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(interests: res));
  }

  Future<void> _editPreferredCategories() async {
    final res = await _showWeightMapEditor<String>(
      context,
      title: '偏好分区及权重',
      description: '仅个性化增强模式生效：提高偏好分区候选的排序。',
      hintText: '输入分区名',
      initial: _prefs.ranking.preferredCategories,
      parseKey: (value) {
        final key = value.trim();
        return key.isEmpty ? null : key;
      },
      formatKey: (key) => key,
      keyError: '分区名不能为空',
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(preferredCategories: res));
  }

  Future<void> _editPreferredUploaders() async {
    final res = await _showWeightMapEditor<int>(
      context,
      title: '偏好 UP 主及权重',
      description: '仅个性化增强模式生效：提高偏好 UP 主候选的排序。',
      hintText: '输入 UP 主 UID',
      initial: _prefs.ranking.preferredUploaders,
      parseKey: _parsePositiveUid,
      formatKey: (key) => 'UID $key',
      keyError: '请输入正整数 UID',
      numericKeyboard: true,
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(preferredUploaders: res));
  }

  Future<void> _editNegativeKeywords() async {
    final res = await _showWeightMapEditor<String>(
      context,
      title: '负反馈关键词及权重',
      description: '本地负反馈：在个性化增强模式中降低包含这些关键词的候选排序。',
      hintText: '输入负反馈关键词',
      initial: _prefs.ranking.negativeKeywords,
      parseKey: (value) {
        final key = value.trim();
        return key.isEmpty ? null : key;
      },
      formatKey: (key) => key,
      keyError: '关键词不能为空',
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(negativeKeywords: res));
  }

  Future<void> _editNegativeCategories() async {
    final res = await _showWeightMapEditor<String>(
      context,
      title: '负反馈分区及权重',
      description: '本地负反馈：在个性化增强模式中降低这些分区候选的排序。',
      hintText: '输入分区名',
      initial: _prefs.ranking.negativeCategories,
      parseKey: (value) {
        final key = value.trim();
        return key.isEmpty ? null : key;
      },
      formatKey: (key) => key,
      keyError: '分区名不能为空',
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(negativeCategories: res));
  }

  Future<void> _editNegativeUploaders() async {
    final res = await _showWeightMapEditor<int>(
      context,
      title: '负反馈 UP 主及权重',
      description: '本地负反馈：在个性化增强模式中降低这些 UP 主候选的排序。',
      hintText: '输入 UP 主 UID',
      initial: _prefs.ranking.negativeUploaders,
      parseKey: _parsePositiveUid,
      formatKey: (key) => 'UID $key',
      keyError: '请输入正整数 UID',
      numericKeyboard: true,
    );
    if (res == null) return;
    await _updateRanking(_prefs.ranking.copyWith(negativeUploaders: res));
  }

  Future<void> _editRankingWeights() async {
    final res = await _showRankingWeightsEditor(context, _prefs.ranking);
    if (res == null) return;
    await _updateRanking(
      _prefs.ranking.copyWith(
        originalRankWeight: res.original,
        interestWeight: res.interest,
        diversityWeight: res.diversity,
      ),
    );
  }

  Future<void> _editHistoryWindow() async {
    final current = _prefs.deduplication.historyHours;
    final values = <(int, String)>[
      (0, '关闭'),
      (24, '最近 24 小时'),
      (168, '最近 7 天'),
    ];
    if (!values.any((e) => e.$1 == current)) {
      values.add((current, '自定义（$current 小时）'));
    }
    final res = await showDialog<int>(
      context: context,
      builder: (context) => SelectDialog<int>(
        title: '历史去重窗口',
        value: current,
        values: values,
      ),
    );
    if (res == null || res == current) return;
    await _apply(
      _prefs.copyWith(
        deduplication: _prefs.deduplication.copyWith(historyHours: res),
      ),
    );
  }

  Future<void> _editMaxEntries() async {
    final res = await _showIntEditor(
      context,
      title: '可见历史容量上限',
      initial: _prefs.deduplication.maxEntries,
      min: 1,
      max: 100000,
      hintText: '1 - 100000',
    );
    if (res == null || res.value == null) return;
    await _apply(
      _prefs.copyWith(
        deduplication: _prefs.deduplication.copyWith(
          maxEntries: res.value,
        ),
      ),
    );
  }

  Future<void> _clearRecommendationRecords() async {
    final scope = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空本地推荐记录'),
        content: const Text(
          '清空可见、点击、已观看和本地隐藏记录。不会影响账号登录、收藏或服务端推荐。\n\n默认只清空当前推荐账号，也可以选择清空所有账号。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(2),
            child: const Text('清空全部账号'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(1),
            child: const Text('清空当前账号'),
          ),
        ],
      ),
    );
    if (scope == null) return;
    try {
      if (_controller case final controller?) {
        await controller.clearRecommendationRecords(allAccounts: scope == 2);
      } else if (scope == 2) {
        await FeedStore.clearAllRecords();
      } else {
        await FeedStore.clearAccountRecords(_currentAccountKey);
      }
      if (mounted) SmartDialog.showToast('已清空本地推荐记录');
    } catch (e) {
      SmartDialog.showToast('清空失败：$e');
    }
  }

  Future<void> _clearHiddenVideos() async {
    try {
      if (_controller case final controller?) {
        await controller.clearHiddenVideos();
      } else {
        final history = FeedStore.loadHistory();
        history.peek(_currentAccountKey)?.hidden.clear();
        await FeedStore.saveHistory(history);
      }
      if (mounted) SmartDialog.showToast('已清空本地隐藏视频');
    } catch (e) {
      SmartDialog.showToast('清空失败：$e');
    }
  }

  Future<void> _clearNegativeFeedback() async {
    try {
      if (_controller case final controller?) {
        await controller.clearNegativeFeedback();
        if (mounted) setState(() => _prefs = _loadCurrent());
      } else {
        final ranking = _prefs.ranking.copyWith(
          negativeKeywords: const {},
          negativeCategories: const {},
          negativeUploaders: const {},
        );
        await _updateRanking(ranking);
      }
      if (mounted) SmartDialog.showToast('已清空本地负反馈');
    } catch (e) {
      SmartDialog.showToast('清空失败：$e');
    }
  }

  Future<void> _clearInterests() async {
    try {
      if (_controller case final controller?) {
        await controller.clearInterests();
        if (mounted) setState(() => _prefs = _loadCurrent());
      } else {
        final ranking = _prefs.ranking.copyWith(
          interests: const {},
          preferredCategories: const {},
          preferredUploaders: const {},
        );
        await _updateRanking(ranking);
      }
      if (mounted) SmartDialog.showToast('已清空兴趣偏好');
    } catch (e) {
      SmartDialog.showToast('清空失败：$e');
    }
  }

  Future<void> _clearBlockedRules() async {
    final ok = await _confirm(
      context,
      title: '清空屏蔽规则？',
      content: '将清空标题关键词、正则、屏蔽分区和屏蔽 UP 主 UID。本地记录和兴趣偏好不受影响。',
    );
    if (!(ok ?? false)) return;
    try {
      if (_controller case final controller?) {
        await controller.clearBlockedRules();
        if (mounted) setState(() => _prefs = _loadCurrent());
      } else {
        final filters = _filters.copyWith(
          blockedKeywords: const [],
          blockedKeywordsRegex: const [],
          blockedUploaders: const [],
          blockedCategories: const [],
        );
        await _updateFilters(filters);
      }
      if (mounted) SmartDialog.showToast('已清空屏蔽规则');
    } catch (e) {
      SmartDialog.showToast('清空失败：$e');
    }
  }

  Future<void> _resetDefaults() async {
    final ok = await _confirm(
      context,
      title: '恢复默认配置？',
      content: '将推荐来源恢复为 App、模式恢复为过滤推荐，并清空过滤器、兴趣权重、负反馈和去重设置。本地推荐记录不会被清除。',
    );
    if (!(ok ?? false)) return;
    try {
      if (_controller case final controller?) {
        await controller.resetPreferences();
      } else {
        await FeedStore.reset();
      }
      if (!mounted) return;
      setState(() => _prefs = _loadCurrent());
      SmartDialog.showToast('已恢复默认配置');
    } catch (e) {
      SmartDialog.showToast('恢复默认失败：$e');
    }
  }

  Future<void> _exportToFile() async {
    final json =
        _controller?.exportPreferences() ?? FeedStore.exportJson(_prefs);
    final name =
        'piliplus_rcmd_settings_'
        '${DateFormatUtils.only0_9.format(DateTime.now())}.json';
    await StorageUtils.saveBytes2File(
      name: name,
      bytes: Uint8List.fromList(utf8.encode(json)),
    );
  }

  Future<void> _importFromFile() async {
    final result = await FilePicker.pickFile(
      type: .custom,
      allowedExtensions: const ['json', 'txt'],
    );
    if (result == null) return;
    final String text;
    try {
      text = await result.xFile.readAsString();
    } catch (e) {
      SmartDialog.showToast('读取文件失败：$e');
      return;
    }
    if (!mounted) return;
    final ok = await _confirm(
      context,
      title: '导入推荐设置？',
      content: '将用文件中的推荐偏好覆盖当前推荐设置（不含账号凭证、Cookie 和本地记录）。文件会经过严格校验。',
    );
    if (!(ok ?? false)) return;
    try {
      final prefs = _controller != null
          ? await _controller!.importPreferences(text)
          : await FeedStore.importAndSave(text);
      if (!mounted) return;
      setState(() => _prefs = prefs);
      SmartDialog.showToast('导入成功');
    } on FormatException catch (e) {
      SmartDialog.showToast('导入失败：${e.message}');
    } catch (e) {
      SmartDialog.showToast('导入失败：$e');
    }
  }

  FeedFilterConfig get _filters => _prefs.filters;

  String get _currentAccountKey => _prefs.useLoginAccount
      ? FeedStore.accountKeyOf(Accounts.get(AccountType.recommend))
      : 'anonymous';

  String get _accountSubtitle {
    final account = Accounts.get(AccountType.recommend);
    final label = account.isLogin
        ? 'UID ${account.mid}${Accounts.main.isLogin && Accounts.main.mid == account.mid ? '（主账号）' : ''}'
        : '未选择登录账号';
    if (!_prefs.useLoginAccount) {
      return '当前使用匿名/游客推荐 · 已选账号：$label';
    }
    return account.isLogin ? '使用登录账号 $label' : '尚未登录推荐账号，当前按匿名推荐';
  }

  String _durationLabel(int seconds) {
    if (seconds <= 0) return '不限制';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    final parts = <String>[];
    if (h > 0) parts.add('$h 小时');
    if (m > 0) parts.add('$m 分钟');
    if (s > 0) parts.add('$s 秒');
    return parts.join(' ');
  }

  String _listSubtitle(List<String> list) {
    if (list.isEmpty) return '未设置';
    final preview = list.take(3).join('、');
    return '${list.length} 项：$preview${list.length > 3 ? ' …' : ''}';
  }

  String _uidListSubtitle(List<int> list) {
    if (list.isEmpty) return '未设置';
    final preview = list.take(3).join('、');
    return '${list.length} 项：UID $preview${list.length > 3 ? ' …' : ''}';
  }

  String _stringWeightSubtitle(Map<String, double> map) {
    if (map.isEmpty) return '未设置';
    final entries = map.entries
        .take(2)
        .map(
          (e) => '${e.key}(${e.value.toStringAsFixed(1)})',
        );
    return '${map.length} 项：${entries.join('、')}${map.length > 2 ? ' …' : ''}';
  }

  String _intWeightSubtitle(Map<int, double> map) {
    if (map.isEmpty) return '未设置';
    final entries = map.entries
        .take(2)
        .map(
          (e) => 'UID ${e.key}(${e.value.toStringAsFixed(1)})',
        );
    return '${map.length} 项：${entries.join('、')}${map.length > 2 ? ' …' : ''}';
  }

  String get _historyWindowSubtitle {
    return switch (_prefs.deduplication.historyHours) {
      0 => '关闭',
      24 => '最近 24 小时',
      168 => '最近 7 天',
      final hours => '$hours 小时',
    };
  }

  String get _rankingWeightsSubtitle {
    final r = _prefs.ranking;
    return '原始 ${r.originalRankWeight.toStringAsFixed(2)} · '
        '兴趣 ${r.interestWeight.toStringAsFixed(2)} · '
        '多样性 ${r.diversityWeight.toStringAsFixed(2)}'
        '${_prefs.mode == RcmdMode.enhanced ? '' : '（仅个性化增强模式生效）'}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('推荐设置'),
      ),
      body: CustomScrollView(
        slivers: [
          ViewSliverSafeArea.bottom(
            sliver: SliverList.list(
              children: [
                _sectionHeader(context, '推荐来源与账号'),
                _tile(
                  icon: Icons.swap_horiz_outlined,
                  title: '推荐来源',
                  subtitle: _prefs.source.label,
                  onTap: _editSource,
                ),
                _switchTile(
                  icon: Icons.person_outline,
                  title: '使用登录账号推荐',
                  subtitle: _prefs.useLoginAccount
                      ? '使用推荐账号的登录画像；关闭后切换为匿名/游客推荐'
                      : '当前使用匿名/游客推荐，不携带登录账号身份',
                  value: _prefs.useLoginAccount,
                  onChanged: (value) => _apply(
                    _prefs.copyWith(useLoginAccount: value),
                    toast: value ? '已开启登录账号推荐' : '已切换为匿名推荐',
                  ),
                ),
                _tile(
                  icon: Icons.badge_outlined,
                  title: '推荐账号',
                  subtitle: _accountSubtitle,
                  onTap: _editAccount,
                ),
                _tile(
                  icon: Icons.explore_outlined,
                  title: '推荐模式',
                  subtitle: _modeDescription(_prefs.mode),
                  onTap: _editMode,
                ),
                _sectionHeader(context, '过滤'),
                _switchTile(
                  icon: Icons.live_tv_outlined,
                  title: '隐藏直播推荐',
                  value: _filters.hideLive,
                  onChanged: (value) =>
                      _updateFilters(_filters.copyWith(hideLive: value)),
                ),
                _switchTile(
                  icon: Icons.campaign_outlined,
                  title: '隐藏广告和推广卡片',
                  subtitle: '隐藏明确识别的广告/推广内容',
                  value: _filters.hideAds,
                  onChanged: (value) =>
                      _updateFilters(_filters.copyWith(hideAds: value)),
                ),
                _switchTile(
                  icon: Icons.history_toggle_off,
                  title: '隐藏已观看内容',
                  subtitle: '结合本地记录与已同步的观看历史过滤',
                  value: _filters.hideWatched,
                  onChanged: (value) =>
                      _updateFilters(_filters.copyWith(hideWatched: value)),
                ),
                _switchTile(
                  icon: Icons.favorite_border_outlined,
                  title: '已关注 UP 豁免过滤',
                  subtitle: '豁免关键词、分区、时长和已观看过滤；明确屏蔽的 UID 仍优先',
                  value: _filters.followedExempt,
                  onChanged: (value) =>
                      _updateFilters(_filters.copyWith(followedExempt: value)),
                ),
                _tile(
                  icon: Icons.south_outlined,
                  title: '最短视频时长',
                  subtitle: _filters.minDuration <= 0
                      ? '不限制'
                      : _durationLabel(_filters.minDuration),
                  onTap: _editMinDuration,
                ),
                _tile(
                  icon: Icons.north_outlined,
                  title: '最长视频时长',
                  subtitle: _filters.maxDuration == null
                      ? '不限制'
                      : _durationLabel(_filters.maxDuration!),
                  onTap: _editMaxDuration,
                ),
                _tile(
                  icon: Icons.filter_alt_outlined,
                  title: '标题关键词黑名单',
                  subtitle: _listSubtitle(_filters.blockedKeywords),
                  onTap: _editKeywords,
                ),
                _tile(
                  icon: Icons.code_outlined,
                  title: '高级正则黑名单',
                  subtitle: _listSubtitle(_filters.blockedKeywordsRegex),
                  onTap: _editRegex,
                ),
                _tile(
                  icon: Icons.category_outlined,
                  title: '屏蔽分区',
                  subtitle: _listSubtitle(_filters.blockedCategories),
                  onTap: _editCategories,
                ),
                _tile(
                  icon: Icons.person_remove_outlined,
                  title: '屏蔽 UP 主 UID',
                  subtitle: _uidListSubtitle(_filters.blockedUploaders),
                  onTap: _editUploaders,
                ),
                _sectionHeader(context, '个性化增强与兴趣权重'),
                _tile(
                  icon: Icons.tune_outlined,
                  title: '排序权重',
                  subtitle: _rankingWeightsSubtitle,
                  onTap: _editRankingWeights,
                ),
                _tile(
                  icon: Icons.interests_outlined,
                  title: '兴趣关键词及权重',
                  subtitle: _stringWeightSubtitle(_prefs.ranking.interests),
                  onTap: _editInterests,
                ),
                _tile(
                  icon: Icons.category_outlined,
                  title: '偏好分区及权重',
                  subtitle: _stringWeightSubtitle(
                    _prefs.ranking.preferredCategories,
                  ),
                  onTap: _editPreferredCategories,
                ),
                _tile(
                  icon: Icons.account_circle_outlined,
                  title: '偏好 UP 主及权重',
                  subtitle: _intWeightSubtitle(
                    _prefs.ranking.preferredUploaders,
                  ),
                  onTap: _editPreferredUploaders,
                ),
                _sectionHeader(context, '本地负反馈'),
                _tile(
                  icon: Icons.thumb_down_outlined,
                  title: '负反馈关键词及权重',
                  subtitle: _stringWeightSubtitle(
                    _prefs.ranking.negativeKeywords,
                  ),
                  onTap: _editNegativeKeywords,
                ),
                _tile(
                  icon: Icons.thumb_down_alt_outlined,
                  title: '负反馈分区及权重',
                  subtitle: _stringWeightSubtitle(
                    _prefs.ranking.negativeCategories,
                  ),
                  onTap: _editNegativeCategories,
                ),
                _tile(
                  icon: Icons.person_off_outlined,
                  title: '负反馈 UP 主及权重',
                  subtitle: _intWeightSubtitle(
                    _prefs.ranking.negativeUploaders,
                  ),
                  onTap: _editNegativeUploaders,
                ),
                _sectionHeader(context, '去重与本地记录'),
                _switchTile(
                  icon: Icons.layers_clear_outlined,
                  title: '会话内去重',
                  subtitle: '同一会话与分页加载中过滤重复视频（同一批次始终去重）',
                  value: _prefs.deduplication.session,
                  onChanged: (value) => _apply(
                    _prefs.copyWith(
                      deduplication: _prefs.deduplication.copyWith(
                        session: value,
                      ),
                    ),
                  ),
                ),
                _tile(
                  icon: Icons.history,
                  title: '历史去重窗口',
                  subtitle: _historyWindowSubtitle,
                  onTap: _editHistoryWindow,
                ),
                _tile(
                  icon: Icons.storage_outlined,
                  title: '可见历史容量上限',
                  subtitle: '${_prefs.deduplication.maxEntries} 条',
                  onTap: _editMaxEntries,
                ),
                _tile(
                  icon: Icons.delete_sweep_outlined,
                  title: '清空本地推荐记录',
                  subtitle: '清空可见、点击、已观看和本地隐藏记录',
                  onTap: _clearRecommendationRecords,
                ),
                _sectionHeader(context, '维护与配置'),
                _tile(
                  icon: Icons.cleaning_services_outlined,
                  title: '清空兴趣与偏好',
                  subtitle: '清空兴趣关键词、偏好分区和偏好 UP 主权重',
                  onTap: _clearInterests,
                ),
                _tile(
                  icon: Icons.thumb_down_off_alt_outlined,
                  title: '清空本地负反馈',
                  subtitle: '清空负反馈关键词、分区和 UP 主权重',
                  onTap: _clearNegativeFeedback,
                ),
                _tile(
                  icon: Icons.block,
                  title: '清空屏蔽规则',
                  subtitle: '清空关键词、正则、分区和 UP 主 UID 屏蔽',
                  onTap: _clearBlockedRules,
                ),
                _tile(
                  icon: Icons.visibility_off_outlined,
                  title: '清空本地隐藏视频',
                  onTap: _clearHiddenVideos,
                ),
                _tile(
                  icon: Icons.restore_outlined,
                  title: '恢复默认配置',
                  subtitle: 'App 来源 + 过滤推荐模式',
                  onTap: _resetDefaults,
                ),
                _tile(
                  icon: Icons.file_upload_outlined,
                  title: '导出推荐设置到 JSON 文件',
                  subtitle: '仅导出偏好白名单，不含账号凭证与本地记录',
                  onTap: _exportToFile,
                ),
                _tile(
                  icon: Icons.file_download_outlined,
                  title: '从 JSON 文件导入推荐设置',
                  subtitle: '严格校验版本、字段类型、范围和正则',
                  onTap: _importFromFile,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Text(
                    '推荐过滤只影响首页推荐，不影响搜索、关注动态、收藏夹和历史记录。'
                    '导入导出文件仅包含推荐偏好，不包含 Cookie、Token 或设备标识。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: colorScheme.outline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _modeDescription(RcmdMode mode) => switch (mode) {
    RcmdMode.original => '${mode.label} · 保留原始顺序，仍执行明确屏蔽与去重',
    RcmdMode.filtered => '${mode.label} · 应用全部过滤与去重',
    RcmdMode.enhanced => '${mode.label} · 过滤后按本地兴趣轻量重排',
  };

  Widget _sectionHeader(BuildContext context, String title) {
    final colorScheme = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: colorScheme.primary,
        ),
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Text(title, style: theme.textTheme.titleMedium),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: theme.textTheme.labelMedium!.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
      onTap: onTap,
    );
  }

  Widget _switchTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Text(title, style: theme.textTheme.titleMedium),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: theme.textTheme.labelMedium!.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
      trailing: Switch(
        value: value,
        onChanged: onChanged,
      ),
      onTap: () => onChanged(!value),
    );
  }
}

class _AccountPick {
  final Account? account;
  final bool manage;

  const _AccountPick.account(this.account) : manage = false;
  const _AccountPick.manage() : account = null, manage = true;
}

String? _validateUid(String value) {
  final uid = int.tryParse(value);
  if (uid == null || uid <= 0) return '请输入正整数 UID';
  return null;
}

int? _parsePositiveUid(String value) {
  final uid = int.tryParse(value.trim());
  if (uid == null || uid <= 0) return null;
  return uid;
}

Future<bool?> _confirm(
  BuildContext context, {
  required String title,
  required String content,
}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton.tonal(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

class _IntEditResult {
  final int? value;
  const _IntEditResult(this.value);
}

Future<_IntEditResult?> _showIntEditor(
  BuildContext context, {
  required String title,
  required int? initial,
  required String hintText,
  int? min,
  int? max,
  bool allowEmpty = false,
}) {
  return showDialog<_IntEditResult>(
    context: context,
    builder: (context) => _IntEditorDialog(
      title: title,
      initial: initial,
      hintText: hintText,
      min: min,
      max: max,
      allowEmpty: allowEmpty,
    ),
  );
}

class _IntEditorDialog extends StatefulWidget {
  final String title;
  final int? initial;
  final String hintText;
  final int? min;
  final int? max;
  final bool allowEmpty;

  const _IntEditorDialog({
    required this.title,
    required this.initial,
    required this.hintText,
    this.min,
    this.max,
    this.allowEmpty = false,
  });

  @override
  State<_IntEditorDialog> createState() => _IntEditorDialogState();
}

class _IntEditorDialogState extends State<_IntEditorDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      if (widget.allowEmpty) {
        Navigator.of(context).pop(const _IntEditResult(null));
        return;
      }
      setState(() => _error = '请输入数值');
      return;
    }
    final value = int.tryParse(text);
    if (value == null) {
      setState(() => _error = '请输入整数');
      return;
    }
    if (widget.min != null && value < widget.min!) {
      setState(() => _error = '不能小于 ${widget.min}');
      return;
    }
    if (widget.max != null && value > widget.max!) {
      setState(() => _error = '不能大于 ${widget.max}');
      return;
    }
    Navigator.of(context).pop(_IntEditResult(value));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: TextField(
          controller: _controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            hintText: widget.hintText,
            errorText: _error,
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<List<String>?> _showStringListEditor(
  BuildContext context, {
  required String title,
  required List<String> initial,
  required String hintText,
  String? description,
  String? Function(String value)? validator,
  bool numericKeyboard = false,
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (context) => _StringListEditorDialog(
      title: title,
      initial: initial,
      hintText: hintText,
      description: description,
      validator: validator,
      numericKeyboard: numericKeyboard,
    ),
  );
}

class _StringListEditorDialog extends StatefulWidget {
  final String title;
  final List<String> initial;
  final String hintText;
  final String? description;
  final String? Function(String value)? validator;
  final bool numericKeyboard;

  const _StringListEditorDialog({
    required this.title,
    required this.initial,
    required this.hintText,
    this.description,
    this.validator,
    this.numericKeyboard = false,
  });

  @override
  State<_StringListEditorDialog> createState() =>
      _StringListEditorDialogState();
}

class _StringListEditorDialogState extends State<_StringListEditorDialog> {
  late final List<String> _items = [...widget.initial];
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = '内容不能为空');
      return;
    }
    final error = widget.validator?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (_items.contains(value)) {
      setState(() => _error = '该项已存在');
      return;
    }
    setState(() {
      _items.add(value);
      _controller.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.description != null) ...[
              Text(
                widget.description!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: colorScheme.outline,
                ),
              ),
              const SizedBox(height: 8),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: _items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '暂无内容',
                        style: TextStyle(color: colorScheme.outline),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return Row(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Text(
                                  item,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '删除',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () =>
                                  setState(() => _items.removeAt(index)),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    keyboardType: widget.numericKeyboard
                        ? TextInputType.number
                        : TextInputType.text,
                    inputFormatters: widget.numericKeyboard
                        ? [FilteringTextInputFormatter.digitsOnly]
                        : null,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: widget.hintText,
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _add,
                  child: const Text('添加'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(List<String>.from(_items)),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<Map<K, double>?> _showWeightMapEditor<K>(
  BuildContext context, {
  required String title,
  required String hintText,
  required String description,
  required Map<K, double> initial,
  required K? Function(String value) parseKey,
  required String Function(K key) formatKey,
  required String keyError,
  bool numericKeyboard = false,
}) {
  return showDialog<Map<K, double>>(
    context: context,
    builder: (context) => _WeightMapEditorDialog<K>(
      title: title,
      hintText: hintText,
      description: description,
      initial: initial,
      parseKey: parseKey,
      formatKey: formatKey,
      keyError: keyError,
      numericKeyboard: numericKeyboard,
    ),
  );
}

class _WeightMapEditorDialog<K> extends StatefulWidget {
  final String title;
  final String hintText;
  final String description;
  final Map<K, double> initial;
  final K? Function(String value) parseKey;
  final String Function(K key) formatKey;
  final String keyError;
  final bool numericKeyboard;

  const _WeightMapEditorDialog({
    required this.title,
    required this.hintText,
    required this.description,
    required this.initial,
    required this.parseKey,
    required this.formatKey,
    required this.keyError,
    this.numericKeyboard = false,
  });

  @override
  State<_WeightMapEditorDialog<K>> createState() =>
      _WeightMapEditorDialogState<K>();
}

class _WeightMapEditorDialogState<K> extends State<_WeightMapEditorDialog<K>> {
  late final Map<K, double> _items = Map<K, double>.of(widget.initial);
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = widget.keyError);
      return;
    }
    final key = widget.parseKey(raw);
    if (key == null) {
      setState(() => _error = widget.keyError);
      return;
    }
    if (_items.containsKey(key)) {
      setState(() => _error = '该项已存在');
      return;
    }
    setState(() {
      _items[key] = 1.0;
      _controller.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final entries = _items.entries.toList();
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.description,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colorScheme.outline,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '暂无内容',
                        style: TextStyle(color: colorScheme.outline),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final key = entry.key;
                        final weight = _items[key] ?? entry.value;
                        return Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Text(
                                widget.formatKey(key),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Expanded(
                              flex: 4,
                              child: Slider(
                                value: weight.clamp(0.0, 10.0).toDouble(),
                                min: 0,
                                max: 10,
                                divisions: 100,
                                onChanged: (value) {
                                  setState(() {
                                    _items[key] =
                                        (value * 10).roundToDouble() / 10;
                                  });
                                },
                              ),
                            ),
                            SizedBox(
                              width: 36,
                              child: Text(
                                weight.toStringAsFixed(1),
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            IconButton(
                              tooltip: '删除',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () =>
                                  setState(() => _items.remove(key)),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    keyboardType: widget.numericKeyboard
                        ? TextInputType.number
                        : TextInputType.text,
                    inputFormatters: widget.numericKeyboard
                        ? [FilteringTextInputFormatter.digitsOnly]
                        : null,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: widget.hintText,
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _add,
                  child: const Text('添加'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            Map<K, double>.of({
              for (final entry in _items.entries)
                if (entry.value > 0) entry.key: entry.value,
            }),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<({double original, double interest, double diversity})?>
_showRankingWeightsEditor(
  BuildContext context,
  FeedRankingConfig config,
) {
  var original = config.originalRankWeight.clamp(0.0, 1.0).toDouble();
  var interest = config.interestWeight.clamp(0.0, 1.0).toDouble();
  var diversity = config.diversityWeight.clamp(0.0, 1.0).toDouble();

  return showDialog<({double original, double interest, double diversity})>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final total = original + interest + diversity;
        Widget row(
          String label,
          double value,
          ValueChanged<double> onChanged,
        ) {
          return Row(
            children: [
              SizedBox(
                width: 76,
                child: Text(label, style: const TextStyle(fontSize: 13)),
              ),
              Expanded(
                child: Slider(
                  value: value,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (v) {
                    setState(() {
                      onChanged((v * 20).roundToDouble() / 20);
                    });
                  },
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  value.toStringAsFixed(2),
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          );
        }

        return AlertDialog(
          title: const Text('排序权重'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '归一化权重（0-1），三项之和必须大于 0；仅个性化增强模式生效。',
                  style: TextStyle(
                    fontSize: 12,
                    color: ColorScheme.of(dialogContext).outline,
                  ),
                ),
                const SizedBox(height: 8),
                row('原始顺序', original, (v) {
                  original = v;
                }),
                row('兴趣', interest, (v) {
                  interest = v;
                }),
                row('多样性', diversity, (v) {
                  diversity = v;
                }),
                const SizedBox(height: 4),
                Text(
                  total <= 0
                      ? '权重和必须大于 0'
                      : '当前权重和：${total.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: total <= 0
                        ? Theme.of(dialogContext).colorScheme.error
                        : Theme.of(dialogContext).colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: total <= 0
                  ? null
                  : () => Navigator.of(dialogContext).pop((
                      original: original,
                      interest: interest,
                      diversity: diversity,
                    )),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );
}
