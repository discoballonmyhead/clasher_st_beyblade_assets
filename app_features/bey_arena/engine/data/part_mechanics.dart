import 'dart:convert';

import '../mechanics/keyword_spec.dart';
import '../model/part_spec.dart';
import 'ability_catalog.dart';

/// Which keywords sit on which parts. Loaded from JSON so designers can
/// add mechanics without code:
///
/// ```json
/// {
///   "version": 1,
///   "parts": [
///     {"id": "bit:<catalog dataId>", "keywords": [{"id": "low_profile"}]},
///     {"match": {"kind": "blade", "name": "bullet griffon"},
///      "keywords": [{"id": "split", "params": {"hp": 0.5}}]}
///   ],
///   "archetypes": {
///     "blade:attack": [{"id": "burst_breaker", "params": {"amount": 0.03}}]
///   }
/// }
/// ```
/// `match.name` is a "contains"; `match.is` (a name or a list) is the whole
/// name, so "Flat" is not also "Gear Flat". Case, spaces and dashes don't
/// matter: "shark scale" finds SharkScale. `modeLabels` names the two modes
/// of dual-mode parts.
///
/// Abilities here are the arena's own picks. A part whose catalog row has
/// something in `abilities` uses that instead (see [PartSpec.abilities]).
class PartMechanicsCatalog {
  PartMechanicsCatalog(this._byId, this._byName, this._byArchetype,
      [this.abilities = AbilityCatalog.empty]);

  /// Names and usual numbers of the abilities.
  final AbilityCatalog abilities;

  PartMechanicsCatalog withAbilities(AbilityCatalog a) =>
      PartMechanicsCatalog(_byId, _byName, _byArchetype, a);

  static String _plain(String s) =>
      s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  final Map<String, _Entry> _byId;
  /// Kind, plain name, whole name or not, entry.
  final List<(PartKind?, String, bool, _Entry)> _byName;
  final Map<String, List<KeywordSpec>> _byArchetype;

  static final empty = PartMechanicsCatalog(const {}, const [], const {});

  factory PartMechanicsCatalog.fromJsonString(String s) =>
      PartMechanicsCatalog.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory PartMechanicsCatalog.fromJson(Map<String, Object?> j) {
    final byId = <String, _Entry>{};
    final byName = <(PartKind?, String, bool, _Entry)>[];
    for (final raw in (j['parts'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final m = Map<String, Object?>.from(raw);
      final e = _Entry(
        [
          for (final k in (m['keywords'] as List? ?? const []))
            if (k is Map) KeywordSpec.fromJson(Map<String, Object?>.from(k)),
        ],
        [for (final l in (m['modeLabels'] as List? ?? const [])) '$l'],
      );
      final id = m['id'];
      if (id != null) byId['$id'] = e;
      final match = m['match'];
      if (match is Map && (match['name'] != null || match['is'] != null)) {
        final kindName = match['kind']?.toString();
        PartKind? kind;
        for (final k in PartKind.values) {
          if (k.name == kindName) kind = k;
        }
        if (match['name'] != null) {
          byName.add((kind, _plain('${match['name']}'), false, e));
        }
        final whole = match['is'];
        for (final n in whole is List ? whole : [if (whole != null) whole]) {
          byName.add((kind, _plain('$n'), true, e));
        }
      }
    }
    final byArch = <String, List<KeywordSpec>>{};
    final arch = j['archetypes'];
    if (arch is Map) {
      arch.forEach((key, list) {
        if (list is List) {
          byArch['$key'.toLowerCase()] = [
            for (final k in list)
              if (k is Map) KeywordSpec.fromJson(Map<String, Object?>.from(k)),
          ];
        }
      });
    }
    return PartMechanicsCatalog(byId, byName, byArch);
  }

  /// The part with its mechanics attached.
  PartSpec apply(PartSpec p) {
    final own = p.abilities;
    final keywords = <KeywordSpec>[
      ...p.keywords,
      for (final a in own ?? const <KeywordSpec>[]) abilities.fill(a),
    ];
    var labels = p.modeLabels;
    final name = _plain(p.name);
    final entry = _byId[p.id] ??
        _byName
            .where((t) =>
                (t.$1 == null || t.$1 == p.kind) &&
                (t.$3 ? name == t.$2 : name.contains(t.$2)))
            .map((t) => t.$4)
            .firstOrNull;
    if (entry != null) {
      keywords.addAll([
        for (final k in entry.keywords)
          if (own == null || !abilities.has(k.id)) abilities.fill(k),
      ]);
      if (entry.modeLabels.isNotEmpty) labels = entry.modeLabels;
    }
    keywords.addAll(_byArchetype['${p.kind.name}:${p.archetype.name}'] ?? const []);
    if (keywords.length == p.keywords.length && identical(labels, p.modeLabels)) return p;
    return p.copyWith(keywords: keywords, modeLabels: labels);
  }
}

class _Entry {
  const _Entry(this.keywords, this.modeLabels);
  final List<KeywordSpec> keywords;
  final List<String> modeLabels;
}
