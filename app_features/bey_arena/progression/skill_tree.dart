import 'dart:convert';

import '../engine/mechanics/keyword_spec.dart';
import '../engine/model/part_spec.dart';
import 'progression_config.dart';

/// One node of a bey's skill tree: a keyword (passive or active) unlocked
/// with spirits or currencies.
class SkillNode {
  const SkillNode({
    required this.id,
    required this.name,
    required this.keyword,
    this.description = '',
    this.tier = 1,
    this.requires = const [],
    this.minMastery = 0,
    this.minLevel = 1,
    this.costs = const [],
  });

  final String id;
  final String name;
  final String description;
  final KeywordSpec keyword;
  final int tier;

  /// Node ids that must be unlocked first.
  final List<String> requires;
  final int minMastery;

  /// Bey level needed.
  final int minLevel;

  /// Alternative costs (pay any one). "spirits" means this blade's spirits.
  final List<Cost> costs;

  bool get isActive => const {'smash', 'spin_steal', 'haste', 'jolt'}.contains(keyword.id);

  factory SkillNode.fromJson(Map<String, Object?> j) => SkillNode(
        id: '${j['id']}',
        name: '${j['name'] ?? j['id']}',
        description: '${j['description'] ?? ''}',
        keyword: KeywordSpec.fromJson(Map<String, Object?>.from(j['keyword'] as Map)),
        tier: (j['tier'] as num?)?.toInt() ?? 1,
        requires: [for (final r in (j['requires'] as List? ?? const [])) '$r'],
        minMastery: (j['minMastery'] as num?)?.toInt() ?? 0,
        minLevel: (j['minLevel'] as num?)?.toInt() ?? 1,
        costs: [
          for (final c in (j['costs'] as List? ?? const []))
            if (c is Map) {for (final e in c.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()},
        ],
      );
}

class SkillTree {
  const SkillTree(this.id, this.nodes);
  final String id;
  final List<SkillNode> nodes;

  SkillNode? node(String id) => nodes.where((n) => n.id == id).firstOrNull;
  int get maxTier => nodes.fold(1, (m, n) => n.tier > m ? n.tier : m);
}

/// Trees by blade archetype, with optional per-blade trees (matched by a
/// name fragment). From `skill_trees.json`:
/// `{"archetypes": {"attack": [nodes]}, "blades": [{"match": "dran", "nodes": [...]}]}`
class SkillTreeCatalog {
  SkillTreeCatalog(this._byArchetype, this._byName);

  final Map<Archetype, SkillTree> _byArchetype;
  final List<(String, SkillTree)> _byName;

  static final empty = SkillTreeCatalog(const {}, const []);

  factory SkillTreeCatalog.fromJsonString(String s) =>
      SkillTreeCatalog.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory SkillTreeCatalog.fromJson(Map<String, Object?> j) {
    List<SkillNode> nodes(Object? v) => [
          for (final n in (v as List? ?? const []))
            if (n is Map) SkillNode.fromJson(Map<String, Object?>.from(n)),
        ];
    final byArch = <Archetype, SkillTree>{};
    final a = j['archetypes'];
    if (a is Map) {
      a.forEach((k, v) {
        final arch = Archetype.parse(k);
        byArch[arch] = SkillTree('archetype:${arch.name}', nodes(v));
      });
    }
    final byName = <(String, SkillTree)>[];
    for (final b in (j['blades'] as List? ?? const [])) {
      if (b is! Map) continue;
      final match = '${b['match'] ?? ''}'.toLowerCase();
      if (match.isEmpty) continue;
      byName.add((match, SkillTree('blade:$match', nodes(b['nodes']))));
    }
    return SkillTreeCatalog(byArch, byName);
  }

  SkillTree treeFor(PartSpec blade) {
    final n = blade.name.toLowerCase();
    for (final (match, tree) in _byName) {
      if (n.contains(match)) return tree;
    }
    return _byArchetype[blade.archetype] ??
        _byArchetype[Archetype.balance] ??
        _byArchetype[Archetype.unknown] ??
        const SkillTree('empty', []);
  }
}
