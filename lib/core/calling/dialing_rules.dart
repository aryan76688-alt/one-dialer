import 'dart:convert';

import '../../features/recents/call_log.dart' show numberKey;

/// Per-SIM automatic routing rule (country code, prefix/wildcard, or favourite contacts group).
class SimDialingRule {
  const SimDialingRule({
    required this.id,
    required this.pattern,
    required this.simId,
    this.isFavoriteGroup = false,
    this.enabled = true,
  });

  factory SimDialingRule.fromJson(Map<Object?, Object?> map) => SimDialingRule(
    id: map['id'] as String? ?? '',
    pattern: map['pattern'] as String? ?? '',
    simId: map['simId'] as String? ?? '',
    isFavoriteGroup: map['fav'] == true,
    enabled: map['enabled'] != false,
  );

  final String id;
  final String pattern;
  final String simId;
  final bool isFavoriteGroup;
  final bool enabled;

  Map<String, Object?> toJson() => {
    'id': id,
    'pattern': pattern,
    'simId': simId,
    'fav': isFavoriteGroup,
    'enabled': enabled,
  };

  SimDialingRule copyWith({String? pattern, String? simId, bool? isFavoriteGroup, bool? enabled}) => SimDialingRule(
    id: id,
    pattern: pattern ?? this.pattern,
    simId: simId ?? this.simId,
    isFavoriteGroup: isFavoriteGroup ?? this.isFavoriteGroup,
    enabled: enabled ?? this.enabled,
  );

  static String encodeList(List<SimDialingRule> rules) => jsonEncode([for (final r in rules) r.toJson()]);

  static List<SimDialingRule> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<Object?>;
      return [for (final item in list) if (item is Map<Object?, Object?>) SimDialingRule.fromJson(item)];
    } catch (_) {
      return const [];
    }
  }
}

/// Pre-compiled evaluator for [SimDialingRule] lists so `placeCall()` resolves in < 1 ms.
class CompiledDialingRules {
  CompiledDialingRules._(this._matchers);

  factory CompiledDialingRules.compile(List<SimDialingRule> rules) {
    final compiled = <_CompiledRule>[];
    for (final rule in rules) {
      if (!rule.enabled || rule.simId.isEmpty) continue;
      if (rule.isFavoriteGroup) {
        compiled.add(_CompiledRule(rule.simId, favoriteOnly: true));
        continue;
      }
      final trimmed = rule.pattern.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.contains('*') || trimmed.contains('?')) {
        final buf = StringBuffer('^');
        for (var i = 0; i < trimmed.length; i++) {
          final ch = trimmed[i];
          if (ch == '*') {
            buf.write('.*');
          } else if (ch == '?') {
            buf.write('.');
          } else if (ch == '+') {
            buf.write(r'\+');
          } else if (RegExp(r'\d').hasMatch(ch)) {
            buf.write(ch);
          }
        }
        compiled.add(_CompiledRule(rule.simId, regex: RegExp(buf.toString())));
      } else {
        final normalized = _normalizePrefix(trimmed);
        if (normalized.isNotEmpty) compiled.add(_CompiledRule(rule.simId, prefix: normalized));
      }
    }
    return CompiledDialingRules._(compiled);
  }

  final List<_CompiledRule> _matchers;

  static String _normalizePrefix(String input) {
    final trimmed = input.trimLeft();
    final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    return trimmed.startsWith('+') ? '+$digits' : digits;
  }

  /// Resolves the preferred `simId` for [number] and optional [isFavorite] contact flag; null if no rule matches.
  String? resolve(String number, {bool isFavorite = false}) {
    if (_matchers.isEmpty) return null;
    final form = _normalizePrefix(number);
    final key = numberKey(number);
    for (final m in _matchers) {
      if (m.favoriteOnly) {
        if (isFavorite) return m.simId;
        continue;
      }
      if (m.regex != null) {
        if (m.regex!.hasMatch(form) || (key.isNotEmpty && m.regex!.hasMatch(key))) return m.simId;
      } else if (m.prefix != null) {
        if (form.startsWith(m.prefix!) || (!m.prefix!.startsWith('+') && key.startsWith(m.prefix!))) {
          return m.simId;
        }
      }
    }
    return null;
  }
}

class _CompiledRule {
  const _CompiledRule(this.simId, {this.prefix, this.regex, this.favoriteOnly = false});

  final String simId;
  final String? prefix;
  final RegExp? regex;
  final bool favoriteOnly;
}
