import '../mechanics/keyword_spec.dart';
import '../stats/stat_sheet.dart';
import 'part_spec.dart';

/// A bey as the player built it: parts, dual-mode choices and game
/// progression (level, mastery, skill-tree keywords and stat bonuses).
class BeyBuild {
  const BeyBuild({
    required this.id,
    required this.blade,
    required this.bit,
    this.ratchet,
    this.name,
    this.modes = const {},
    this.level = 1,
    this.mastery = 0,
    this.extraKeywords = const [],
    this.statBonus = const {},
    this.scale = 1,
    this.statScale = 1,
    this.role,
  });

  /// Roster id (any string, unique per player).
  final String id;
  final PartSpec blade;

  /// Always null when the blade or the bit has the ratchet built in
  /// ([ratchetCarrier]). Otherwise every bey has one; if it is still null
  /// (old saves, empty catalog) the engine fills in a default ratchet.
  final PartSpec? ratchet;
  final PartSpec bit;
  final String? name;

  /// Dual-mode choice per part kind: 0 = first value, 1 = second.
  final Map<PartKind, int> modes;

  /// Game level (1-based) and mastery from the spirit crafter.
  final int level;
  final int mastery;

  /// Keywords unlocked in the skill tree.
  final List<KeywordSpec> extraKeywords;

  /// Multiplier bonuses from progression, e.g. {attack: 0.05} = +5%.
  final Map<StatId, double> statBonus;

  /// Size multiplier for bosses: changes how big the bey is drawn and its
  /// collision radius only. Stats and mass are never scaled.
  final double scale;

  /// Multiplies attack, defense, stamina, burst resistance and HP (after
  /// levels): minions below 1, tougher stage bosses above. Not size.
  final double statScale;

  /// Stage role for the screens: `minion`, `boss`, `megaBoss`, `rival`
  /// (null for normal beys).
  final String? role;

  List<PartSpec> get parts => [blade, if (ratchet != null) ratchet!, bit];

  /// The part with the ratchet built in: the blade (e.g. Bullet Griffon) or
  /// the bit (e.g. Turbo). Null for a normal blade + ratchet + bit bey.
  PartSpec? get ratchetCarrier => blade.integratedRatchet
      ? blade
      : bit.integratedRatchet
          ? bit
          : null;

  /// False when the blade or the bit has the ratchet built in.
  bool get takesRatchet => ratchetCarrier == null;

  /// A bey that takes a ratchet but has none yet.
  bool get missingRatchet => takesRatchet && ratchet == null;

  String get displayName =>
      name ?? [blade.name, ratchet?.name, bit.name].whereType<String>().join(' ');

  SpinDir get spin => blade.spin;

  int modeOf(PartKind kind) => (modes[kind] ?? 0).clamp(0, 1);

  BeyBuild copyWith({
    Map<PartKind, int>? modes,
    int? level,
    int? mastery,
    List<KeywordSpec>? extraKeywords,
    Map<StatId, double>? statBonus,
    double? scale,
    double? statScale,
    String? role,
  }) =>
      BeyBuild(
        id: id,
        blade: blade,
        ratchet: ratchet,
        bit: bit,
        name: name,
        modes: modes ?? this.modes,
        level: level ?? this.level,
        mastery: mastery ?? this.mastery,
        extraKeywords: extraKeywords ?? this.extraKeywords,
        statBonus: statBonus ?? this.statBonus,
        scale: scale ?? this.scale,
        statScale: statScale ?? this.statScale,
        role: role ?? this.role,
      );
}
