/// 5F · Symfonium 动态字符串与条件公式引擎。
/// 纯 Dart、零外部依赖；支持 %var% 替换、{%|条件% 文本} 条件块、
/// {可选 %var% 文本} 可选块与 && / || / += / -= / [] 区间条件，
/// 语法残缺时安全兜底绝不抛异常。
class SymfoniumStringFormatter {
  const SymfoniumStringFormatter._();

  static const _aliases = {
    'album.title.raw': 'album',
    'cleantitle': 'title',
    'albumartist': 'artist',
    'player.position': 'position',
    'player.duration': 'duration',
    'player.remaining': 'remaining'
  };

  static final _tokenPattern = RegExp(r'%([^%{}]+)%');
  static final _rangePattern =
      RegExp(r'^(.+?)\[\]\s*"?(-?[\d.]+)"?\s*\.\.\s*"?(-?[\d.]+)"?$');
  static final _containsPattern = RegExp(r'^(.+?)\s*(\+=|-=)\s*(.*)$');
  static final _comparePattern = RegExp(r'^(.+?)\s*(==|!=|>=|<=|>|<)\s*(.*)$');

  static String format(String template, Map<String, dynamic> vars) {
    final lookup = <String, String>{};
    vars.forEach((key, value) {
      lookup[key.toLowerCase()] = _stringify(key.toLowerCase(), value);
    });
    try {
      return _cleanup(_render(template, lookup));
    } catch (_) {
      return _cleanup(template.replaceAll(RegExp('[{}]'), ''));
    }
  }

  static String _stringify(String key, dynamic value) {
    if (value == null) return '';
    if (key.endsWith('samplerate')) {
      final rate = num.tryParse('$value');
      if (rate != null) {
        final khz = rate >= 1000 ? rate / 1000 : rate;
        return khz == khz.roundToDouble()
            ? '${khz.toInt()}'
            : khz.toStringAsFixed(1);
      }
    }
    if (value is num) {
      return value == value.roundToDouble() ? '${value.toInt()}' : '$value';
    }
    return '$value';
  }

  static String _resolve(String name, Map<String, String> lookup) {
    var key = name.trim().toLowerCase();
    if (lookup.containsKey(key)) return lookup[key]!;
    key = _aliases[key] ?? key;
    if (lookup.containsKey(key)) return lookup[key]!;
    if (key.startsWith('format.')) return lookup[key.substring(7)] ?? '';
    return lookup['format.$key'] ?? '';
  }

  static int _matchingBrace(String src, int start) {
    var depth = 0;
    for (var i = start; i < src.length; i++) {
      if (src[i] == '{') depth++;
      if (src[i] == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  static String _render(String src, Map<String, String> lookup) {
    final out = StringBuffer();
    var index = 0;
    while (index < src.length) {
      if (src[index] == '{') {
        final end = _matchingBrace(src, index);
        if (end < 0) {
          out.write(_substitute(src.substring(index + 1), lookup));
          break;
        }
        out.write(_block(src.substring(index + 1, end), lookup));
        index = end + 1;
      } else {
        final next = src.indexOf('{', index);
        out.write(_substitute(
            next < 0 ? src.substring(index) : src.substring(index, next),
            lookup));
        index = next < 0 ? src.length : next;
      }
    }
    return out.toString();
  }

  static String _block(String content, Map<String, String> lookup) {
    if (content.startsWith('%|')) {
      final condEnd = content.indexOf('%', 2);
      if (condEnd < 0) return _substitute(content, lookup);
      if (!_evalCondition(content.substring(2, condEnd), lookup)) return '';
      return _render(content.substring(condEnd + 1), lookup);
    }
    for (final token in _topLevelTokens(content)) {
      final parts = token.split('|');
      final value = _resolve(parts.first, lookup);
      if (value.isEmpty || value == '0') return '';
      if (parts.length > 1 &&
          !_evalCondition(parts.sublist(1).join('|'), lookup)) return '';
    }
    return _render(content, lookup);
  }

  static List<String> _topLevelTokens(String content) {
    final tokens = <String>[];
    var depth = 0;
    var start = -1;
    for (var i = 0; i < content.length; i++) {
      final ch = content[i];
      if (ch == '{') depth++;
      if (ch == '}') depth = depth > 0 ? depth - 1 : 0;
      if (ch == '%' && depth == 0) {
        if (start < 0) {
          start = i;
        } else {
          tokens.add(content.substring(start + 1, i));
          start = -1;
        }
      }
    }
    return tokens;
  }

  static String _substitute(String text, Map<String, String> lookup) =>
      text.replaceAllMapped(_tokenPattern, (match) {
        final parts = match.group(1)!.split('|');
        if (parts.length > 1 &&
            !_evalCondition(parts.sublist(1).join('|'), lookup)) return '';
        return _resolve(parts.first, lookup);
      });

  static bool _evalCondition(String cond, Map<String, String> lookup) {
    for (final orPart in cond.split('||')) {
      var all = true;
      for (final atom in orPart.split('&&')) {
        if (!_evalAtom(atom.trim(), lookup)) {
          all = false;
          break;
        }
      }
      if (all) return true;
    }
    return false;
  }

  static bool _evalAtom(String atom, Map<String, String> lookup) {
    if (atom.isEmpty) return false;
    final range = _rangePattern.firstMatch(atom);
    if (range != null) {
      final value = num.tryParse(_resolve(range.group(1)!, lookup));
      final min = num.tryParse(range.group(2)!);
      final max = num.tryParse(range.group(3)!);
      if (value == null || min == null || max == null) return false;
      return value >= min && value <= max;
    }
    final contains = _containsPattern.firstMatch(atom);
    if (contains != null) {
      final value = _resolve(contains.group(1)!, lookup).toLowerCase();
      final needle = _unquote(contains.group(3)!).toLowerCase();
      return contains.group(2) == '+='
          ? value.contains(needle)
          : !value.contains(needle);
    }
    final compare = _comparePattern.firstMatch(atom);
    if (compare != null) {
      final left = _resolve(compare.group(1)!, lookup);
      final op = compare.group(2)!;
      final right = _unquote(compare.group(3)!);
      if (right == 'empty') {
        return op == '=='
            ? left.isEmpty
            : op == '!='
                ? left.isNotEmpty
                : false;
      }
      final leftNum = num.tryParse(left);
      final rightNum = num.tryParse(right);
      if (leftNum != null && rightNum != null) {
        return switch (op) {
          '==' => leftNum == rightNum,
          '!=' => leftNum != rightNum,
          '>=' => leftNum >= rightNum,
          '<=' => leftNum <= rightNum,
          '>' => leftNum > rightNum,
          _ => leftNum < rightNum
        };
      }
      final cmp = left.toLowerCase().compareTo(right.toLowerCase());
      return switch (op) {
        '==' => cmp == 0,
        '!=' => cmp != 0,
        '>=' => cmp >= 0,
        '<=' => cmp <= 0,
        '>' => cmp > 0,
        _ => cmp < 0
      };
    }
    return false;
  }

  static String _unquote(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length >= 2 &&
        trimmed.startsWith('"') &&
        trimmed.endsWith('"')) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }

  static String _cleanup(String text) {
    var out = text.replaceAll('\\n', '\n').replaceAll('\\t', ' ');
    out = out.replaceAll(RegExp(r'[ \t]+\n'), '\n');
    out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    out = out.replaceAll(RegExp(r' {2,}'), ' ');
    return out.trim();
  }
}

