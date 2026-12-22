/// v5: spirals, the two modes, the game mode's time slow, drawn paths and
/// auras. Every number here can be changed with `ArenaConfig.copyWith`.
library;

/// Simulation: the standard auto-battler (X-Dash steers to the rail).
/// Game: wacky; X-Dash slows time, both sides draw a path with a gauge and
/// can fire their auras.
enum ArenaMode { simulation, game }

/// Spirals: for a short while a bey curves outward toward the rail or
/// inward toward the centre instead of keeping its orbit.
class SpiralConfig {
  const SpiralConfig({
    this.support = 1.0,
    this.attackExponent = 1.4,
    this.onContact = 0.35,
    this.onWall = 0.2,
    this.idlePerSec = 0.05,
    this.inwardShare = 0.4,
    this.time = const (0.35, 0.9),
    this.angle = 0.9,
    this.inwardEndAt = 0.12,
  });

  /// The supporting coefficient: every spiral chance is multiplied by it
  /// (0 turns spirals off, 2 doubles them).
  final double support;

  /// Chance × (attack / statRef)^attackExponent: low-attack beys rarely
  /// spiral.
  final double attackExponent;

  /// Chance checked on every bey contact (with the displacement), on every
  /// wall or barrier bounce, and per second anywhere (staying mid included),
  /// before the attack, aggression and spin factors.
  final double onContact;
  final double onWall;
  final double idlePerSec;

  /// Share of spirals that go inward (the rest go outward).
  final double inwardShare;

  /// Seconds (min, max) a spiral lasts.
  final (double, double) time;

  /// Radians off the orbit tangent while spiralling (signed by direction;
  /// the tangent follows the spin direction).
  final double angle;

  /// An inward spiral ends at this share of the radius.
  final double inwardEndAt;
}

/// What an aura does.
enum AuraEffect { stun, slow, haste }

/// Who an aura hits.
enum AuraTarget { self, opponent, both }

/// A game-mode aura (fired during the time slow; it lands when time runs
/// normally again). Not to be confused with the passive `aura` keyword.
class AuraDef {
  const AuraDef({
    required this.id,
    required this.name,
    required this.effect,
    required this.target,
    required this.seconds,
    this.power = 0.5,
    this.secondsPerLevel = 0.05,
    this.powerPerLevel = 0.05,
    this.maxLevel = 5,
    this.charges = 1,
  });

  final String id;
  final String name;
  final AuraEffect effect;
  final AuraTarget target;

  /// Duration at level 1.
  final double seconds;

  /// Slow: speed × (1 - power); haste: speed × (1 + power). Stun ignores it.
  final double power;
  final double secondsPerLevel;
  final double powerPerLevel;
  final int maxLevel;

  /// Uses per round.
  final int charges;

  double secondsAt(int level) =>
      seconds + secondsPerLevel * (level.clamp(1, maxLevel) - 1);
  double powerAt(int level) =>
      (power + powerPerLevel * (level.clamp(1, maxLevel) - 1)).clamp(0.0, 0.95);

  factory AuraDef.fromJson(Map<String, Object?> j) {
    T pick<T extends Enum>(List<T> values, Object? v, T d) =>
        values.where((x) => x.name == '$v').firstOrNull ?? d;
    double n(Object? v, double d) => v is num ? v.toDouble() : d;
    return AuraDef(
      id: '${j['id']}',
      name: '${j['name'] ?? j['id']}',
      effect: pick(AuraEffect.values, j['effect'], AuraEffect.slow),
      target: pick(AuraTarget.values, j['target'], AuraTarget.opponent),
      seconds: n(j['seconds'], 0.8),
      power: n(j['power'], 0.5),
      secondsPerLevel: n(j['secondsPerLevel'], 0.05),
      powerPerLevel: n(j['powerPerLevel'], 0.05),
      maxLevel: (j['maxLevel'] as num?)?.toInt() ?? 5,
      charges: (j['charges'] as num?)?.toInt() ?? 1,
    );
  }

  /// Stun 0.4 s, slow 0.8 s, haste 0.8 s, each for self, the opponent or
  /// both (9 auras). `progression.json` → `auras` can replace the list.
  static const List<AuraDef> standard = [
    AuraDef(
        id: 'stun_opponent',
        name: 'Stun - opponent',
        effect: AuraEffect.stun,
        target: AuraTarget.opponent,
        seconds: 0.4),
    AuraDef(
        id: 'stun_self',
        name: 'Stun - self',
        effect: AuraEffect.stun,
        target: AuraTarget.self,
        seconds: 0.4),
    AuraDef(
        id: 'stun_both',
        name: 'Stun - both',
        effect: AuraEffect.stun,
        target: AuraTarget.both,
        seconds: 0.4),
    AuraDef(
        id: 'slow_opponent',
        name: 'Slow - opponent',
        effect: AuraEffect.slow,
        target: AuraTarget.opponent,
        seconds: 0.8),
    AuraDef(
        id: 'slow_self',
        name: 'Slow - self',
        effect: AuraEffect.slow,
        target: AuraTarget.self,
        seconds: 0.8),
    AuraDef(
        id: 'slow_both',
        name: 'Slow - both',
        effect: AuraEffect.slow,
        target: AuraTarget.both,
        seconds: 0.8),
    AuraDef(
        id: 'haste_self',
        name: 'Haste - self',
        effect: AuraEffect.haste,
        target: AuraTarget.self,
        seconds: 0.8),
    AuraDef(
        id: 'haste_opponent',
        name: 'Haste - opponent',
        effect: AuraEffect.haste,
        target: AuraTarget.opponent,
        seconds: 0.8),
    AuraDef(
        id: 'haste_both',
        name: 'Haste - both',
        effect: AuraEffect.haste,
        target: AuraTarget.both,
        seconds: 0.8),
  ];
}

/// The game mode.
class GameModeConfig {
  const GameModeConfig({
    this.slowSeconds = 3,
    this.slowFactor = 0.08,
    this.firstGauge = 100,
    this.secondGauge = 60,
    this.gaugePerMm = 0.12,
    this.pathMinPointMm = 4,
    this.pathSimplifyMm = 6,
    this.pathMinTurnRadiusMm = 30,
    this.pathSpeed = 1500,
    this.pathMaxSeconds = 2.5,
    this.pathLookaheadMm = 24,
    this.maxAuras = 3,
    this.auras = AuraDef.standard,
    this.cpuPathChance = 0.85,
    this.cpuAuraChance = 0.7,
  });

  /// Real seconds the X-Dash time slow lasts.
  final double slowSeconds;

  /// Time runs at this speed during the slow (0.08 = about 12× slower).
  final double slowFactor;

  /// The side that pressed X-Dash first gets [firstGauge]; the other side
  /// [secondGauge]. Only one slow at a time: a press during a slow is ignored.
  final double firstGauge;
  final double secondGauge;

  /// Gauge spent per mm of drawn path.
  final double gaugePerMm;

  /// Drawn points closer than this are dropped; the path is then simplified
  /// (points within [pathSimplifyMm] of the line removed) and rounded so no
  /// turn is tighter than [pathMinTurnRadiusMm] (a bey can't turn on a
  /// point).
  final double pathMinPointMm;
  final double pathSimplifyMm;
  final double pathMinTurnRadiusMm;

  /// Speed (mm/s) a bey follows its path at, for at most [pathMaxSeconds]
  /// after the slow; it steers to a point [pathLookaheadMm] ahead.
  final double pathSpeed;
  final double pathMaxSeconds;
  final double pathLookaheadMm;

  /// Auras a player carries into a battle.
  final int maxAuras;
  final List<AuraDef> auras;

  /// How often the CPU draws a path / fires an aura in a slow.
  final double cpuPathChance;
  final double cpuAuraChance;

  AuraDef? aura(String id) => auras.where((a) => a.id == id).firstOrNull;

  GameModeConfig copyWith({
    double? slowSeconds,
    double? slowFactor,
    double? firstGauge,
    double? secondGauge,
    double? gaugePerMm,
    List<AuraDef>? auras,
    int? maxAuras,
  }) =>
      GameModeConfig(
        slowSeconds: slowSeconds ?? this.slowSeconds,
        slowFactor: slowFactor ?? this.slowFactor,
        firstGauge: firstGauge ?? this.firstGauge,
        secondGauge: secondGauge ?? this.secondGauge,
        gaugePerMm: gaugePerMm ?? this.gaugePerMm,
        pathMinPointMm: pathMinPointMm,
        pathSimplifyMm: pathSimplifyMm,
        pathMinTurnRadiusMm: pathMinTurnRadiusMm,
        pathSpeed: pathSpeed,
        pathMaxSeconds: pathMaxSeconds,
        pathLookaheadMm: pathLookaheadMm,
        maxAuras: maxAuras ?? this.maxAuras,
        auras: auras ?? this.auras,
        cpuPathChance: cpuPathChance,
        cpuAuraChance: cpuAuraChance,
      );
}
