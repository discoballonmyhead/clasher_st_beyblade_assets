/// Data for one keyword on a part, a bey or a skill node: an id from the
/// registry plus parameters. Plain data so it can come from JSON.
class KeywordSpec {
  const KeywordSpec(this.id, [this.params = const {}]);

  final String id;
  final Map<String, Object?> params;

  factory KeywordSpec.fromJson(Map<String, Object?> j) => KeywordSpec(
        '${j['id']}',
        Map<String, Object?>.from((j['params'] as Map?) ?? const {}),
      );

  /// Reads the catalog's `abilities` column: ids separated by `;` or line
  /// breaks, each with optional numbers in brackets, e.g.
  /// `harden; magnet(seconds=3, pull=6000)`. Null when blank (nothing filled
  /// in); empty for `none`. What it can't read is left out.
  static List<KeywordSpec>? parseList(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final out = <KeywordSpec>[];
    for (final part in text.split(RegExp(r'[;\n]+'))) {
      final m = RegExp(r'^\s*([A-Za-z][\w -]*?)\s*(?:\((.*)\))?\s*$').firstMatch(part);
      if (m == null) continue;
      final id = m.group(1)!.toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
      if (id == 'none') continue;
      final params = <String, Object?>{};
      for (final p in (m.group(2) ?? '').split(',')) {
        final i = p.indexOf('=');
        if (i < 0) continue;
        final v = num.tryParse(p.substring(i + 1).trim());
        if (v != null) params[p.substring(0, i).trim()] = v;
      }
      out.add(KeywordSpec(id, params));
    }
    return out;
  }

  Map<String, Object?> toJson() => {'id': id, if (params.isNotEmpty) 'params': params};

  double number(String key, double fallback) {
    final v = params[key];
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? fallback;
    return fallback;
  }

  int integer(String key, int fallback) => number(key, fallback.toDouble()).round();

  String str(String key, String fallback) {
    final v = params[key];
    return v == null ? fallback : '$v';
  }

  bool flag(String key, bool fallback) {
    final v = params[key];
    if (v is bool) return v;
    if (v is String) return v == 'true' || v == '1';
    if (v is num) return v != 0;
    return fallback;
  }

  Map<String, double> numMap(String key) {
    final v = params[key];
    if (v is! Map) return const {};
    return {
      for (final e in v.entries)
        if (e.value is num) '${e.key}': (e.value as num).toDouble(),
    };
  }

  KeywordSpec withParams(Map<String, Object?> extra) =>
      KeywordSpec(id, {...params, ...extra});

  @override
  String toString() => params.isEmpty ? id : '$id$params';
}
