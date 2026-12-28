import 'package:PiliPlus/models/common/enum_with_label.dart';

/// 首页推荐处理模式。
///
/// - [original]：保留上游排序，跳过长时长/已观看等偏好过滤与本地重排，
///   仍执行用户明确指定的屏蔽规则与去重。
/// - [filtered]：在原始顺序上执行全部过滤与去重（默认）。
/// - [enhanced]：过滤推荐 + 确定性本地兴趣重排。
enum RcmdMode implements EnumWithLabel {
  original('原始推荐'),
  filtered('过滤推荐'),
  enhanced('个性化增强'),
  ;

  @override
  final String label;

  const RcmdMode(this.label);

  static RcmdMode? tryParse(Object? value) {
    if (value is! String) return null;
    final name = value.trim().toLowerCase();
    for (final mode in values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}
