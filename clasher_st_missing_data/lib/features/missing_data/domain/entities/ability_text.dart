/// One entry of an abilities cell: `magnet(seconds=3, pull=6000)`.
class AbilityEntry {
  const AbilityEntry(this.id, [this.params = const {}]);

  final String id;

  /// Numbers that differ from the usual ones, as typed.
  final Map<String, String> params;

  @override
  String toString() =>
      params.isEmpty ? id : '$id(${[for (final e in params.entries) '${e.key}=${e.value}'].join(', ')})';

  @override
  bool operator ==(Object other) => other is AbilityEntry && '$other' == '$this';

  @override
  int get hashCode => toString().hashCode;
}

/// Reads an abilities cell. Tolerant: what it can't read is kept as an entry, the engine explains it on Apply.
/// Blank = not filled in, `none` = no abilities on purpose; both give an empty list.
List<AbilityEntry> readAbilities(String text) {
  final out = <AbilityEntry>[];
  for (final m in RegExp(r'([^;,()]+)(?:\(([^)]*)\)?)?').allMatches(text)) {
    final id = m[1]!.trim();
    if (id.isEmpty || id.toLowerCase() == 'none') continue;
    final params = <String, String>{};
    for (final p in (m[2] ?? '').split(RegExp('[,;]'))) {
      final i = p.indexOf('=');
      if (i > 0) params[p.substring(0, i).trim()] = p.substring(i + 1).trim();
    }
    out.add(AbilityEntry(id, params));
  }
  return out;
}

String writeAbilities(List<AbilityEntry> list) => list.isEmpty ? 'none' : list.join('; ');

/// 3.0 -> "3", 2.5 -> "2.5".
String shortNumber(num n) {
  final s = n.toStringAsFixed(2);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}
