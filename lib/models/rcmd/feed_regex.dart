/// 推荐过滤使用的有限安全正则子集。
///
/// 除语法外，额外禁止：长度过大、回溯断言/反向引用、嵌套或重复量词、
/// 对含量词/分支的分组再次量化、超大重复次数。用于避免错误正则在
/// 推荐加载或 UI 线程上造成长时间阻塞。
abstract final class FeedRegex {
  static const int maxLength = 200;
  static const int maxRepeat = 1000;

  /// 返回错误说明；`null` 表示安全且语法正确。
  static String? validate(String pattern) {
    final source = pattern.trim();
    if (source.isEmpty) return '正则表达式不能为空';
    if (source.length > maxLength) {
      return '正则表达式过长（最多 $maxLength 字符）';
    }

    final stack = <_GroupState>[];
    var inClass = false;
    var escaped = false;
    var i = 0;
    while (i < source.length) {
      final ch = source[i];
      if (escaped) {
        if (ch.codeUnitAt(0) >= 0x31 && ch.codeUnitAt(0) <= 0x39) {
          return '不支持反向引用';
        }
        escaped = false;
        i++;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        i++;
        continue;
      }
      if (inClass) {
        if (ch == ']') inClass = false;
        i++;
        continue;
      }
      if (ch == '[') {
        inClass = true;
        i++;
        continue;
      }
      if (ch == '(') {
        var prefixLength = 1;
        if (source.startsWith('(?', i)) {
          if (source.startsWith('(?:', i)) {
            // 非捕获分组允许，但仍受嵌套/量词约束。
            prefixLength = 3;
          } else if (source.startsWith('(?=', i) ||
              source.startsWith('(?!', i) ||
              source.startsWith('(?<=', i) ||
              source.startsWith('(?<!', i)) {
            return '不支持回溯断言/环视';
          } else if (source.startsWith('(?(', i)) {
            return '不支持条件分组';
          } else if (source.startsWith('(?>', i)) {
            return '不支持原子分组';
          } else {
            return '不支持该分组语法';
          }
        }
        if (stack.length >= 4) return '分组嵌套过深';
        stack.add(_GroupState());
        i += prefixLength;
        continue;
      }
      if (ch == '|') {
        if (stack.isNotEmpty) stack.last.hasAlternation = true;
        i++;
        continue;
      }
      if (ch == ')') {
        if (stack.isEmpty) {
          i++;
          continue;
        }
        final group = stack.removeLast();
        final afterClose = i + 1;
        final quantifier = _readQuantifier(source, afterClose);
        if (quantifier.error != null) return quantifier.error;
        final quantified = quantifier.end > afterClose;
        if (quantified) {
          if (group.hasQuantifier || group.hasAlternation) {
            return '不允许对含量词或分支的分组再次使用量词';
          }
          if (_nextStartsQuantifier(source, quantifier.end)) {
            return '不允许连续或重复量词';
          }
        }
        if (stack.isNotEmpty) {
          final parent = stack.last;
          parent.hasQuantifier =
              parent.hasQuantifier || group.hasQuantifier || quantified;
          parent.hasAlternation = parent.hasAlternation || group.hasAlternation;
        }
        i = quantified ? quantifier.end : afterClose;
        continue;
      }
      if (_isQuantifierStart(ch)) {
        final quantifier = _readQuantifier(source, i);
        if (quantifier.error != null) return quantifier.error;
        if (quantifier.end == i) {
          // 非量词的 '{' 按字面字符处理。
          i++;
          continue;
        }
        if (stack.isNotEmpty) stack.last.hasQuantifier = true;
        i = quantifier.end;
        if (_nextStartsQuantifier(source, i)) {
          return '不允许连续或重复量词';
        }
        continue;
      }
      i++;
    }
    if (escaped) return '转义不完整';
    if (inClass) return '字符类未闭合';
    if (stack.isNotEmpty) return '分组未闭合';
    try {
      RegExp(source, caseSensitive: false);
    } on FormatException catch (e) {
      return '非法正则表达式：${e.message}';
    }
    return null;
  }

  static bool isSafe(String pattern) => validate(pattern) == null;

  static RegExp? tryCompile(String pattern) {
    if (!isSafe(pattern)) return null;
    try {
      return RegExp(pattern.trim(), caseSensitive: false);
    } on FormatException {
      return null;
    }
  }

  static bool _isQuantifierStart(String ch) =>
      ch == '*' || ch == '+' || ch == '?' || ch == '{';

  static bool _nextStartsQuantifier(String source, int index) {
    if (index >= source.length) return false;
    final ch = source[index];
    if (ch == '*' || ch == '+' || ch == '?') return true;
    if (ch == '{' && index + 1 < source.length) {
      final next = source.codeUnitAt(index + 1);
      return next >= 0x30 && next <= 0x39;
    }
    return false;
  }

  static _Quantifier _readQuantifier(String source, int index) {
    if (index >= source.length) {
      return _Quantifier(index, null);
    }
    final ch = source[index];
    if (ch == '*' || ch == '+' || ch == '?') {
      var end = index + 1;
      if (end < source.length && source[end] == '?') {
        end++; // 允许单个惰性修饰
      }
      return _Quantifier(end, null);
    }
    if (ch == '{') {
      final match = RegExp(r'\{(\d+)(,(\d*))?\}').matchAsPrefix(source, index);
      if (match == null) return _Quantifier(index, null);
      final min = int.tryParse(match.group(1)!);
      final hasComma = match.group(2) != null;
      final maxText = match.group(3);
      final max = hasComma
          ? (maxText == null || maxText.isEmpty ? null : int.tryParse(maxText))
          : min;
      if (min == null ||
          min > maxRepeat ||
          (max != null && (max > maxRepeat || max < min))) {
        return _Quantifier(index, '重复次数超出安全范围');
      }
      var end = match.end;
      if (end < source.length && source[end] == '?') end++;
      return _Quantifier(end, null);
    }
    return _Quantifier(index, null);
  }
}

class _GroupState {
  bool hasQuantifier = false;
  bool hasAlternation = false;
}

class _Quantifier {
  final int end;
  final String? error;

  const _Quantifier(this.end, this.error);
}
