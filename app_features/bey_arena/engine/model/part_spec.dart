/// Engine-side description of one part. Built by `data/` adapters from the
/// catalog. Every number may be null: missing data is filled from
/// `ArenaConfig.defaults`, never treated as 0.
library;

import '../mechanics/keyword_spec.dart';

enum PartKind { blade, ratchet, bit }

enum Archetype {
  attack,
  defense,
  stamina,
  balance,
  unknown;

  static Archetype parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase() ?? '';
    return switch (s) {
      'attack' || 'a' => Archetype.attack,
      'defense' || 'defence' || 'd' => Archetype.defense,
      'stamina' || 's' => Archetype.stamina,
      'balance' || 'b' => Archetype.balance,
      _ => Archetype.unknown,
    };
  }
}

enum SpinDir {
  right,
  left,
  unknown;

  /// +1 for right (clockwise on screen), -1 for left.
  double get sign => this == SpinDir.left ? -1 : 1;

  static SpinDir parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase() ?? '';
    if (s == 'left' || s == 'l') return SpinDir.left;
    if (s == 'right' || s == 'r') return SpinDir.right;
    return SpinDir.unknown;
  }
}

/// The part stats the engine reads. `height` matters for `low_profile`;
/// `dash` drives movement; `burstRes` lowers burst chance.
enum PartStat { attack, defense, stamina, dash, burstRes, height }

enum StatPairMode { single, dynamic, dualMode }

/// One stat on a part: one number, a dynamic pair (`25/55`: first, then
/// second during the battle) or a dual-mode pair (`25-55`: first or second,
/// picked before the battle). Null [first] means unknown.
class PartStatValue {
  const PartStatValue.single(this.first)
      : second = null,
        mode = StatPairMode.single;
  const PartStatValue.dynamic(this.first, this.second)
      : mode = StatPairMode.dynamic;
  const PartStatValue.dualMode(this.first, this.second)
      : mode = StatPairMode.dualMode;
  const PartStatValue.unknown()
      : first = null,
        second = null,
        mode = StatPairMode.single;

  final double? first;
  final double? second;
  final StatPairMode mode;

  bool get isKnown => first != null;

  /// Parses "40", "25/55" (dynamic) or "25-55" (dual mode). Blank, "-" and
  /// non-numbers are unknown.
  static PartStatValue parse(Object? raw) {
    if (raw == null) return const PartStatValue.unknown();
    if (raw is num) return PartStatValue.single(raw.toDouble());
    final s = raw.toString().trim();
    if (s.isEmpty || s == '-') return const PartStatValue.unknown();
    final dyn = RegExp(r'^(-?\d+(?:\.\d+)?)\s*/\s*(-?\d+(?:\.\d+)?)$').firstMatch(s);
    if (dyn != null) {
      return PartStatValue.dynamic(
          double.parse(dyn.group(1)!), double.parse(dyn.group(2)!));
    }
    final dual = RegExp(r'^(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)$').firstMatch(s);
    if (dual != null) {
      return PartStatValue.dualMode(
          double.parse(dual.group(1)!), double.parse(dual.group(2)!));
    }
    final v = double.tryParse(s);
    return v == null ? const PartStatValue.unknown() : PartStatValue.single(v);
  }

  @override
  String toString() => switch (mode) {
        StatPairMode.single => '${first ?? 'null'}',
        StatPairMode.dynamic => '$first/$second',
        StatPairMode.dualMode => '$first-$second',
      };
}

class PartSpec {
  const PartSpec({
    required this.id,
    required this.kind,
    required this.name,
    this.archetype = Archetype.unknown,
    this.spin = SpinDir.unknown,
    this.massGrams,
    this.heightMm,
    this.stats = const {},
    this.keywords = const [],
    this.imageUrl,
    this.minifiedImageUrl,
    this.modeLabels = const [],
    this.integratedRatchet = false,
    this.diameterMm,
    this.contactPoints,
    this.unbalance,
    this.recoil,
    this.tipShape,
    this.tipWidthMm,
    this.grip,
    this.aggression,
    this.orbitRadius,
    this.splitMode,
    this.splitTopId,
    this.splitBottomId,
    this.splitTop,
    this.splitBottom,
    this.abilities,
  });

  /// Unique across kinds: `<kind>:<catalog dataId>`, e.g. `blade:12`. The
  /// catalog numbers each sheet on its own (blade 1, ratchet 1 and bit 1
  /// all have dataId "1"), so the kind is part of the id. See [scopedId].
  final String id;
  final PartKind kind;
  final String name;
  final Archetype archetype;

  /// Blades only.
  final SpinDir spin;

  /// Null when unknown (the catalog's 0 becomes null in the adapter).
  final double? massGrams;

  /// Ratchet height in mm, when known.
  final double? heightMm;

  final Map<PartStat, PartStatValue> stats;

  /// Mechanics attached to this part (from part_mechanics.json and
  /// [abilities]).
  final List<KeywordSpec> keywords;

  /// The catalog's `abilities` for this part: null when blank, empty for
  /// `none`. Filled in, they replace the ones in part_mechanics.json.
  final List<KeywordSpec>? abilities;

  final String? imageUrl;
  final String? minifiedImageUrl;

  /// Names for dual-mode parts, e.g. ['Attack mode', 'Defense mode'].
  final List<String> modeLabels;

  /// Blades or bits with the ratchet built in (catalog
  /// `hasIntegratedRatchet`): the bey has no separate ratchet.
  final bool integratedRatchet;

  // ── Feel (catalog ratings 0-10 and sizes; null = unknown, see
  // MotionConfig for the defaults) ───────────────────────────────────────

  /// Blade or ratchet: widest point in mm. A blade's sets the bey's
  /// collision radius.
  final double? diameterMm;

  /// Blade: main striking edges. Ratchet: protrusions.
  final int? contactPoints;

  /// 0-10. Blade: post-hit displacement and wobble. Ratchet: comebacks from
  /// a pocket edge. Bit: how erratic the movement is.
  final double? unbalance;

  /// Blade, 0-10: how much of a hit pushes this bey back.
  final double? recoil;

  /// Bit: flat, rush, point, taper, needle, ball, orb, gear, rubber, hexa.
  final String? tipShape;
  final double? tipWidthMm;

  /// Bit, 0-10: floor grip (catalog column `friction`).
  final double? grip;

  /// Bit, 0-10: how often the bey breaks out of its orbit toward the rail.
  final double? aggression;

  /// Bit, 0-10: where the bey settles in the bowl (0 centre, 10 rail).
  final double? orbitRadius;

  /// Blade: `topBottom` for blades that come apart (Bullet Griffon).
  final String? splitMode;

  /// Scoped ids of the halves (catalog `splitTopDataId` /
  /// `splitBottomDataId`).
  final String? splitTopId;
  final String? splitBottomId;

  /// The halves, linked by the parts source. Null until linked.
  final PartSpec? splitTop;
  final PartSpec? splitBottom;

  /// True for a blade that comes apart and whose halves are known.
  bool get canSplitIntoParts => splitTop != null && splitBottom != null;

  PartStatValue stat(PartStat s) => stats[s] ?? const PartStatValue.unknown();

  bool get hasDualMode =>
      stats.values.any((v) => v.mode == StatPairMode.dualMode) ||
      keywords.any((k) => k.id == 'dual_mode');

  PartSpec copyWith({
    List<KeywordSpec>? keywords,
    List<String>? modeLabels,
    Archetype? archetype,
    bool? integratedRatchet,
    PartSpec? splitTop,
    PartSpec? splitBottom,
  }) =>
      PartSpec(
        id: id,
        kind: kind,
        name: name,
        archetype: archetype ?? this.archetype,
        spin: spin,
        massGrams: massGrams,
        heightMm: heightMm,
        stats: stats,
        keywords: keywords ?? this.keywords,
        imageUrl: imageUrl,
        minifiedImageUrl: minifiedImageUrl,
        modeLabels: modeLabels ?? this.modeLabels,
        integratedRatchet: integratedRatchet ?? this.integratedRatchet,
        diameterMm: diameterMm,
        contactPoints: contactPoints,
        unbalance: unbalance,
        recoil: recoil,
        tipShape: tipShape,
        tipWidthMm: tipWidthMm,
        grip: grip,
        aggression: aggression,
        orbitRadius: orbitRadius,
        splitMode: splitMode,
        splitTopId: splitTopId,
        splitBottomId: splitBottomId,
        splitTop: splitTop ?? this.splitTop,
        splitBottom: splitBottom ?? this.splitBottom,
        abilities: abilities,
      );

  /// The arena id for a catalog part: `blade:12`, `ratchet:12`, `bit:12`.
  static String scopedId(PartKind kind, String dataId) {
    final prefix = '${kind.name}:';
    return dataId.startsWith(prefix) ? dataId : '$prefix$dataId';
  }

  /// [scopedId] for an id that may be null.
  static String? scopedIdOrNull(PartKind kind, String? dataId) =>
      dataId == null ? null : scopedId(kind, dataId);

  /// A blade and a bit that both have the ratchet built in can't go
  /// together (same rule as the catalog's integratedRatchetConflict).
  static bool conflict(PartSpec? blade, PartSpec? bit) =>
      (blade?.integratedRatchet ?? false) && (bit?.integratedRatchet ?? false);

  /// The part that carries the ratchet for this blade and bit, if either
  /// does. Blade first, so a built-in blade is named even before a bit is
  /// picked.
  static PartSpec? carrier(PartSpec? blade, PartSpec? bit) =>
      (blade?.integratedRatchet ?? false)
          ? blade
          : (bit?.integratedRatchet ?? false)
              ? bit
              : null;
}

/// Links blades that come apart (Bullet Griffon) to their halves, and
/// drops the halves themselves: they are never sold, summoned or listed.
List<PartSpec> linkSplitBlades(Iterable<PartSpec> blades) {
  final all = blades.toList();
  final byId = {for (final b in all) b.id: b};
  final halves = <String>{};
  final out = <PartSpec>[];
  for (final b in all) {
    final top = b.splitTopId == null ? null : byId[b.splitTopId];
    final bottom = b.splitBottomId == null ? null : byId[b.splitBottomId];
    if (top != null && bottom != null && !identical(top, b) && !identical(bottom, b)) {
      halves..add(top.id)..add(bottom.id);
      out.add(b.copyWith(splitTop: top, splitBottom: bottom));
    } else {
      out.add(b);
    }
  }
  return out.where((b) => !halves.contains(b.id)).toList();
}
