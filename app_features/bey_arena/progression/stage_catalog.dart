import 'dart:convert';

import '../engine/core/rng.dart';
import '../engine/mechanics/keyword_spec.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';
import '../engine/sim/stage_run.dart';
import '../engine/stats/stat_sheet.dart';
import 'progression_config.dart';

/// One enemy bey of a stage. Parts are catalog data ids ("12") or scoped
/// ids ("blade:12"). A missing or unknown part is picked at random (from
/// [archetype] when given), so a stage always plays; unknown ids are logged.
class StageBeyDef {
  const StageBeyDef({
    this.bladeId,
    this.ratchetId,
    this.bitId,
    this.archetype,
    this.name,
    this.role,
    this.level,
    this.statScale = 1,
    this.scale = 1,
    this.keywords = const [],
    this.modes = const {},
    this.stats = const {},
    this.auras = const [],
    this.auraLevel = 1,
  });

  /// v5: per-stat multipliers by stat name, e.g. {"attack": 1.3,
  /// "defense": 0.9, "drive": 1.2, "massGrams": 1.1} (1 = unchanged).
  final Map<StatId, double> stats;

  /// v5 game mode: aura ids this enemy carries (`abilities` works too) and
  /// their level.
  final List<String> auras;
  final int auraLevel;

  final String? bladeId;
  final String? ratchetId;
  final String? bitId;
  final Archetype? archetype;
  final String? name;

  /// boss, megaBoss, rival, minion (the HUD shows panels for all but minions).
  final String? role;

  /// Null = the stage's enemy level.
  final int? level;

  /// Stats only.
  final double statScale;

  /// Size only (stats untouched).
  final double scale;

  /// Extra keywords, e.g. an aura: {"id": "aura", "params": {...}}.
  final List<KeywordSpec> keywords;
  final Map<PartKind, int> modes;

  static String? _id(Object? v) => v == null || '$v'.trim().isEmpty ? null : '$v'.trim();

  factory StageBeyDef.fromJson(Map<String, Object?> j, {String? role}) {
    final a = j['archetype'];
    final modes = j['modes'];
    return StageBeyDef(
      bladeId: _id(j['blade']),
      ratchetId: _id(j['ratchet']),
      bitId: _id(j['bit']),
      archetype: a == null ? null : Archetype.values.where((x) => x.name == '$a').firstOrNull,
      name: _id(j['name']),
      role: _id(j['role']) ?? role,
      level: (j['level'] as num?)?.toInt(),
      statScale: (j['statScale'] as num?)?.toDouble() ?? 1,
      scale: (j['scale'] as num?)?.toDouble() ?? 1,
      keywords: [
        for (final k in (j['keywords'] as List? ?? const []))
          if (k is Map) KeywordSpec.fromJson(Map<String, Object?>.from(k)),
      ],
      modes: modes is Map
          ? {
              for (final k in PartKind.values)
                if (modes[k.name] is num) k: (modes[k.name] as num).toInt(),
            }
          : const {},
      stats: j['stats'] is Map
          ? {
              for (final e in (j['stats'] as Map).entries)
                if (e.value is num)
                  for (final id in StatId.values)
                    if (id.name == '${e.key}') id: (e.value as num).toDouble(),
            }
          : const {},
      auras: [
        for (final a in ((j['auras'] ?? j['abilities']) as List? ?? const []))
          if (a is String && a.isNotEmpty) a,
      ],
      auraLevel: (j['auraLevel'] as num?)?.toInt() ?? 1,
    );
  }
}

class StageHordeDef {
  const StageHordeDef({
    required this.pool,
    required this.count,
    this.maxOnField = 6,
    this.interval = 0.5,
    this.statScale = (0.3, 0.5),
    this.scale = 0.7,
  });

  /// Empty = random beys.
  final List<StageBeyDef> pool;
  final int count;
  final int maxOnField;
  final double interval;
  final (double, double) statScale;
  final double scale;

  factory StageHordeDef.fromJson(Map<String, Object?> j) {
    final ss = j['statScale'];
    (double, double) range = (0.3, 0.5);
    if (ss is List && ss.length == 2 && ss[0] is num && ss[1] is num) {
      range = ((ss[0] as num).toDouble(), (ss[1] as num).toDouble());
    } else if (ss is num) {
      range = (ss.toDouble(), ss.toDouble());
    }
    return StageHordeDef(
      pool: [
        for (final b in (j['pool'] as List? ?? const []))
          if (b is Map) StageBeyDef.fromJson(Map<String, Object?>.from(b), role: 'minion'),
      ],
      count: ((j['count'] as num?)?.toInt() ?? 10).clamp(1, 100000),
      maxOnField: ((j['maxOnField'] as num?)?.toInt() ?? 6).clamp(1, 64),
      interval: ((j['interval'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 60.0),
      statScale: range,
      scale: (j['scale'] as num?)?.toDouble() ?? 0.7,
    );
  }
}

class StageWaveDef {
  const StageWaveDef({
    this.name = '',
    this.enemies = const [],
    this.horde,
    this.maxOnField = 1,
    this.timeLimit,
  });

  final String name;
  final List<StageBeyDef> enemies;
  final StageHordeDef? horde;
  final int maxOnField;
  final double? timeLimit;

  /// `kind` sets the enemies' default role: boss, megaBoss, rival.
  factory StageWaveDef.fromJson(Map<String, Object?> j) {
    final kind = StageBeyDef._id(j['kind']);
    return StageWaveDef(
      name: '${j['name'] ?? ''}',
      enemies: [
        for (final b in (j['enemies'] as List? ?? const []))
          if (b is Map) StageBeyDef.fromJson(Map<String, Object?>.from(b), role: kind),
      ],
      horde: j['horde'] is Map ? StageHordeDef.fromJson(Map<String, Object?>.from(j['horde'] as Map)) : null,
      maxOnField: ((j['maxOnField'] as num?)?.toInt() ?? 1).clamp(1, 64),
      timeLimit: (j['timeLimit'] as num?)?.toDouble(),
    );
  }
}

class StageDef {
  const StageDef({
    required this.id,
    required this.name,
    required this.waves,
    this.chapterId = '',
    this.description = '',
    this.stadiumId,
    this.enemyLevel = 1,
    this.xp = 100,
    this.rewards = const {},
    this.firstClear = const {},
    this.requires,
  });

  final String id;
  final String name;
  final String chapterId;
  final String description;

  /// Null = the catalog's default stadium.
  final String? stadiumId;
  final int enemyLevel;
  final List<StageWaveDef> waves;
  final int xp;
  final Cost rewards;
  final Cost firstClear;

  /// Stage id that must be cleared first (null = the one before it).
  final String? requires;

  static Cost _cost(Object? v) => v is Map
      ? {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()}
      : const {};

  factory StageDef.fromJson(Map<String, Object?> j, {String chapterId = ''}) => StageDef(
        id: '${j['id']}',
        name: '${j['name'] ?? j['id']}',
        chapterId: chapterId,
        description: '${j['description'] ?? ''}',
        stadiumId: StageBeyDef._id(j['stadium']),
        enemyLevel: (j['enemyLevel'] as num?)?.toInt() ?? 1,
        waves: [
          for (final w in (j['waves'] as List? ?? const []))
            if (w is Map) StageWaveDef.fromJson(Map<String, Object?>.from(w)),
        ],
        xp: (j['xp'] as num?)?.toInt() ?? 100,
        rewards: _cost(j['rewards']),
        firstClear: _cost(j['firstClear']),
        requires: StageBeyDef._id(j['requires']),
      );
}

class StageChapter {
  const StageChapter({required this.id, required this.name, required this.stages});
  final String id;
  final String name;
  final List<StageDef> stages;
}

/// stages.json: chapters of stages, each stage a list of waves (hordes,
/// bosses, mega bosses, rivals). Pure Dart; [resolveWaves] turns a stage
/// into engine waves with the catalog's parts.
class StageCatalog {
  StageCatalog(this.chapters, {this.defaultStadium = 'standard'});

  static final empty = StageCatalog(const []);

  final List<StageChapter> chapters;
  final String defaultStadium;

  List<StageDef> get stages => [for (final c in chapters) ...c.stages];

  StageDef? byId(String id) => stages.where((s) => s.id == id).firstOrNull;

  factory StageCatalog.fromJsonString(String s) =>
      StageCatalog.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory StageCatalog.fromJson(Map<String, Object?> j) {
    final chapters = <StageChapter>[];
    for (final c in (j['chapters'] as List? ?? const [])) {
      if (c is! Map) continue;
      final id = '${c['id'] ?? 'chapter${chapters.length + 1}'}';
      final stages = [
        for (final s in (c['stages'] as List? ?? const []))
          if (s is Map) StageDef.fromJson(Map<String, Object?>.from(s), chapterId: id),
      ].where((s) => s.waves.isNotEmpty).toList();
      chapters.add(StageChapter(id: id, name: '${c['name'] ?? id}', stages: stages));
    }
    return StageCatalog(chapters, defaultStadium: '${j['stadium'] ?? 'standard'}');
  }

  /// The stage that must be cleared before [s] (null = open).
  StageDef? requirement(StageDef s) {
    if (s.requires != null) return byId(s.requires!);
    final all = stages;
    final i = all.indexWhere((x) => x.id == s.id);
    return i <= 0 ? null : all[i - 1];
  }

  bool isUnlocked(StageDef s, Map<String, int> cleared) {
    final r = requirement(s);
    return r == null || (cleared[r.id] ?? 0) > 0;
  }

  /// Engine waves for [s]. [log] gets one line per unknown part id.
  List<StageWave> resolveWaves(
    StageDef s, {
    required List<PartSpec> blades,
    required List<PartSpec> ratchets,
    required List<PartSpec> bits,
    required int seed,
    void Function(String message)? log,
  }) {
    final rng = ArenaRng(seed & 0x7FFFFFFF);
    var n = 0;

    PartSpec? find(List<PartSpec> list, PartKind kind, String? id) {
      if (id == null) return null;
      final scoped = id.contains(':') ? id : PartSpec.scopedId(kind, id);
      for (final p in list) {
        if (p.id == scoped || p.id == id) return p;
      }
      log?.call('Stage ${s.id}: no ${kind.name} "$id" in the catalog, picking one at random.');
      return null;
    }

    T? pick<T>(List<T> list) => list.isEmpty ? null : list[rng.nextInt(list.length)];

    BeyBuild? bey(StageBeyDef d) {
      final arch = d.archetype;
      var blade = find(blades, PartKind.blade, d.bladeId);
      blade ??= pick(arch == null ? blades : blades.where((b) => b.archetype == arch).toList()) ?? pick(blades);
      if (blade == null) return null;
      var bit = find(bits, PartKind.bit, d.bitId);
      if (bit != null && PartSpec.conflict(blade, bit)) {
        log?.call('Stage ${s.id}: bit "${d.bitId}" does not fit ${blade.name}, picking one at random.');
        bit = null;
      }
      final fits = bits.where((b) => !PartSpec.conflict(blade, b)).toList();
      bit ??= pick(arch == null ? fits : fits.where((b) => b.archetype == arch).toList()) ?? pick(fits);
      if (bit == null) return null;
      PartSpec? ratchet;
      if (PartSpec.carrier(blade, bit) == null) {
        ratchet = find(ratchets, PartKind.ratchet, d.ratchetId) ?? pick(ratchets);
      }
      return BeyBuild(
        id: 'stage:${s.id}:${n++}',
        blade: blade,
        ratchet: ratchet,
        bit: bit,
        name: d.name,
        modes: d.modes,
        level: d.level ?? s.enemyLevel,
        extraKeywords: d.keywords,
        scale: d.scale,
        statScale: d.statScale,
        role: d.role,
        statBonus: {for (final e in d.stats.entries) e.key: e.value - 1},
      );
    }

    final waves = <StageWave>[];
    for (final w in s.waves) {
      final enemies = [for (final d in w.enemies) bey(d)].whereType<BeyBuild>().toList();
      HordeSpec? horde;
      final h = w.horde;
      if (h != null) {
        final defs = h.pool.isEmpty ? List.filled(6, const StageBeyDef(role: 'minion')) : h.pool;
        final pool = [for (final d in defs) bey(d)].whereType<BeyBuild>().toList();
        if (pool.isNotEmpty) {
          horde = HordeSpec(
            pool: pool,
            count: h.count,
            maxOnField: h.maxOnField,
            interval: h.interval,
            statScale: h.statScale,
            scale: h.scale,
          );
        }
      }
      if (enemies.isEmpty && horde == null) continue;
      final auras = <String>{for (final d in w.enemies) ...d.auras}.take(3).toList();
      var auraLevel = 1;
      for (final d in w.enemies) {
        if (d.auraLevel > auraLevel) auraLevel = d.auraLevel;
      }
      waves.add(StageWave(
        name: w.name,
        enemies: enemies,
        horde: horde,
        maxOnField: w.maxOnField,
        timeLimit: w.timeLimit,
        auras: auras,
        auraLevel: auraLevel,
      ));
    }
    return waves;
  }
}
