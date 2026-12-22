import 'dart:convert';

import '../mechanics/keyword_spec.dart';

/// One number of an ability, with the usual value and the sensible range.
class AbilityParam {
  const AbilityParam(this.id, this.usual, this.min, this.max);
  final String id;
  final double usual, min, max;
}

class AbilityInfo {
  const AbilityInfo({
    required this.id,
    required this.name,
    this.description = '',
    this.suits = const [],
    this.params = const [],
  });
  final String id;
  final String name;
  final String description;

  /// Part kinds it was made for: `blade`, `ratchet`, `bit`.
  final List<String> suits;
  final List<AbilityParam> params;
}

/// abilities.json: names, texts and usual numbers of the abilities. The data
/// tool reads the same file, so both offer the same list. Change a number
/// there to tune an ability everywhere it is used without numbers of its own.
class AbilityCatalog {
  const AbilityCatalog(this.byId);
  final Map<String, AbilityInfo> byId;

  static const empty = AbilityCatalog({});

  factory AbilityCatalog.fromJsonString(String s) {
    final j = jsonDecode(s);
    final out = <String, AbilityInfo>{};
    for (final raw in (j is Map ? j['abilities'] as List? : null) ?? const []) {
      if (raw is! Map || raw['id'] == null) continue;
      final id = '${raw['id']}';
      final params = <AbilityParam>[];
      final p = raw['params'];
      if (p is Map) {
        p.forEach((k, v) {
          if (v is List && v.length >= 3 && v.every((x) => x is num)) {
            params.add(AbilityParam('$k', (v[0] as num).toDouble(),
                (v[1] as num).toDouble(), (v[2] as num).toDouble()));
          }
        });
      }
      out[id] = AbilityInfo(
        id: id,
        name: '${raw['name'] ?? id}',
        description: '${raw['description'] ?? ''}',
        suits: [for (final k in (raw['for'] as List? ?? const [])) '$k'],
        params: params,
      );
    }
    return AbilityCatalog(out);
  }

  bool has(String id) => byId.containsKey(id);

  /// [spec] with the usual numbers for everything it leaves out, and its own
  /// numbers kept inside their range.
  KeywordSpec fill(KeywordSpec spec) {
    final info = byId[spec.id];
    if (info == null || info.params.isEmpty) return spec;
    return KeywordSpec(spec.id, {
      ...spec.params,
      for (final p in info.params)
        p.id: spec.number(p.id, p.usual).clamp(p.min, p.max),
    });
  }
}
