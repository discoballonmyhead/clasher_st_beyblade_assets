import '../model/part_spec.dart';
import 'feel_config.dart';
import 'game_config.dart';

export 'feel_config.dart';
export 'game_config.dart';

// =============================================================================
// ARENA CONFIG
// Every tunable number lives here. Presets per environment are in
// config/env/ (test, current). Units: millimetres, seconds, grams, kilograms
// for impulses.
// =============================================================================

/// Fill-ins for missing part data, by part kind and archetype.
class PartDefaults {
  const PartDefaults({required this.stats, required this.massGrams});

  /// kind -> archetype -> stat -> value.
  final Map<PartKind, Map<Archetype, Map<PartStat, double>>> stats;
  final Map<PartKind, double> massGrams;

  double stat(PartKind kind, Archetype a, PartStat s) =>
      stats[kind]?[a]?[s] ??
      stats[kind]?[Archetype.unknown]?[s] ??
      0;

  double mass(PartKind kind) => massGrams[kind] ?? 0;

  static const standard = PartDefaults(
    massGrams: {PartKind.blade: 35, PartKind.ratchet: 6.5, PartKind.bit: 2.3},
    stats: {
      PartKind.blade: {
        Archetype.attack: {PartStat.attack: 55, PartStat.defense: 25, PartStat.stamina: 25, PartStat.burstRes: 30, PartStat.dash: 0, PartStat.height: 0},
        Archetype.defense: {PartStat.attack: 25, PartStat.defense: 55, PartStat.stamina: 30, PartStat.burstRes: 35, PartStat.dash: 0, PartStat.height: 0},
        Archetype.stamina: {PartStat.attack: 25, PartStat.defense: 30, PartStat.stamina: 55, PartStat.burstRes: 30, PartStat.dash: 0, PartStat.height: 0},
        Archetype.balance: {PartStat.attack: 40, PartStat.defense: 40, PartStat.stamina: 40, PartStat.burstRes: 30, PartStat.dash: 0, PartStat.height: 0},
        Archetype.unknown: {PartStat.attack: 40, PartStat.defense: 35, PartStat.stamina: 35, PartStat.burstRes: 30, PartStat.dash: 0, PartStat.height: 0},
      },
      PartKind.ratchet: {
        Archetype.attack: {PartStat.attack: 14, PartStat.defense: 8, PartStat.stamina: 8, PartStat.burstRes: 15, PartStat.dash: 0, PartStat.height: 60},
        Archetype.defense: {PartStat.attack: 8, PartStat.defense: 14, PartStat.stamina: 9, PartStat.burstRes: 18, PartStat.dash: 0, PartStat.height: 60},
        Archetype.stamina: {PartStat.attack: 8, PartStat.defense: 9, PartStat.stamina: 14, PartStat.burstRes: 15, PartStat.dash: 0, PartStat.height: 60},
        Archetype.balance: {PartStat.attack: 10, PartStat.defense: 10, PartStat.stamina: 10, PartStat.burstRes: 15, PartStat.dash: 0, PartStat.height: 60},
        Archetype.unknown: {PartStat.attack: 10, PartStat.defense: 10, PartStat.stamina: 10, PartStat.burstRes: 15, PartStat.dash: 0, PartStat.height: 60},
      },
      PartKind.bit: {
        Archetype.attack: {PartStat.attack: 30, PartStat.defense: 10, PartStat.stamina: 10, PartStat.burstRes: 10, PartStat.dash: 45, PartStat.height: 0},
        Archetype.defense: {PartStat.attack: 10, PartStat.defense: 30, PartStat.stamina: 15, PartStat.burstRes: 12, PartStat.dash: 10, PartStat.height: 0},
        Archetype.stamina: {PartStat.attack: 10, PartStat.defense: 15, PartStat.stamina: 35, PartStat.burstRes: 10, PartStat.dash: 15, PartStat.height: 0},
        Archetype.balance: {PartStat.attack: 20, PartStat.defense: 20, PartStat.stamina: 20, PartStat.burstRes: 10, PartStat.dash: 25, PartStat.height: 0},
        Archetype.unknown: {PartStat.attack: 18, PartStat.defense: 18, PartStat.stamina: 18, PartStat.burstRes: 10, PartStat.dash: 22, PartStat.height: 0},
      },
    },
  );
}

class PhysicsConfig {
  const PhysicsConfig({
    this.tickRate = 120,
    this.beyRadiusMm = 22,
    this.centerShare = 0.22,
    this.centerBoost = 2.0,
    this.slant = 0.6,
    this.spinKick = 0.18,
    this.bowlPull = 1100,
    this.airDrag = 0.0006,
    this.maxSpeed = 2600,
    this.wallRestitution = 0.55,
    this.beyRestitution = 0.6,
    this.friction = const {
      Archetype.attack: 120,
      Archetype.balance: 200,
      Archetype.stamina: 260,
      Archetype.defense: 380,
      Archetype.unknown: 220,
    },
    this.driveBase = 1000,
    this.driveCurl = 0.9,
    this.dashRef = 50,
    this.wobbleBelow = 0.2,
    this.wobbleAccel = 320,
    this.launchSpeed = 900,
    this.seek = const {
      Archetype.attack: 0.9,
      Archetype.balance: 0.45,
      Archetype.defense: 0.1,
      Archetype.stamina: -0.15,
      Archetype.unknown: 0.3,
    },
  });

  /// Simulation steps per second (fixed step).
  final int tickRate;
  final double beyRadiusMm;

  /// v5: the small centre dish ([centerShare] of the radius) is more
  /// concave than the outer bowl: up to [centerBoost] times more pull.
  final double centerShare;
  final double centerBoost;

  /// How evenly the floor around the dish slants: 0 = a round bowl, 1 = a
  /// straight slant from the edge to the dish (stadium.json can override).
  final double slant;

  /// v5: blade-on-blade friction. A contact also pushes both beys sideways
  /// by the spinning surfaces (equal and opposite, so momentum is kept):
  /// strong for same-spin, nearly none for opposite spin (they grind).
  final double spinKick;

  /// Slope pull toward the centre at the rim, mm/s², times concavity.
  final double bowlPull;

  /// Quadratic air drag: a = -k v|v| (per mm).
  final double airDrag;
  final double maxSpeed;
  final double wallRestitution;
  final double beyRestitution;

  /// Tip friction (deceleration, mm/s²) by bit archetype.
  final Map<Archetype, double> friction;

  /// Self-propulsion (mm/s²) at dash == dashRef and full spin.
  final double driveBase;

  /// How fast the drive direction turns (rad/s), signed by spin: the
  /// flower / rail pattern of attack bits.
  final double driveCurl;
  final double dashRef;

  /// Below this spin share the bey wobbles.
  final double wobbleBelow;
  final double wobbleAccel;
  final double launchSpeed;

  /// How much the drive bends toward the nearest opponent, by bit
  /// archetype (negative = keeps away). The auto-battler's "aggression".
  final Map<Archetype, double> seek;

  double get dt => 1 / tickRate;
}

class CombatConfig {
  const CombatConfig({
    this.statRef = 100,
    this.hpBase = 1000,
    this.hpPerDefense = 0.35,
    this.hpPerBurstRes = 0.15,
    this.spinBase = 100,
    this.spinPerStamina = 0.5,
    this.spinDrainBase = 2.2,
    this.spinDrainByArchetype = const {
      Archetype.attack: 1.15,
      Archetype.balance: 1.0,
      Archetype.stamina: 0.85,
      Archetype.defense: 0.95,
      Archetype.unknown: 1.0,
    },
    this.spinDrainStaminaRelief = 0.3,
    this.damagePerImpulse = 3400,
    this.recoilShare = 0.3,
    this.spinPerImpulse = 150,
    this.minImpulse = 0.004,
    this.ratioExponent = 0.75,
    this.ratioMin = 0.33,
    this.ratioMax = 3.0,
    this.guardMax = 0.35,
    this.counterSpinDamage = 1.15,
    this.sameSpinDrain = 1.2,
    this.levelHpPerLevel = 0.02,
    this.levelStatPerLevel = 0.015,
    this.pairHitCooldown = 0.15,
  });

  /// A stat total of this size counts as 1.0 in the formulas.
  final double statRef;
  final double hpBase;
  final double hpPerDefense;
  final double hpPerBurstRes;

  /// Spin energy at stamina 0; +[spinPerStamina] per normalised stamina.
  final double spinBase;
  final double spinPerStamina;
  final double spinDrainBase;
  final Map<Archetype, double> spinDrainByArchetype;
  final double spinDrainStaminaRelief;

  /// HP per newton-second of impulse, before attack/defense.
  final double damagePerImpulse;
  final double recoilShare;
  final double spinPerImpulse;
  final double minImpulse;
  final double ratioExponent;
  final double ratioMin;
  final double ratioMax;

  /// Damage blocked at full spin and high defense (pierce ignores it).
  final double guardMax;
  final double counterSpinDamage;
  final double sameSpinDrain;

  /// Bey level scaling (game progression).
  final double levelHpPerLevel;
  final double levelStatPerLevel;

  /// Seconds before the same two beys can damage each other again (they
  /// still bounce), so one long contact isn't many hits.
  final double pairHitCooldown;
}

class BurstConfig {
  const BurstConfig({
    this.threshold = 0.30,
    this.minThreshold = 0.25,
    this.maxThreshold = 0.45,
    this.defenseForMinFrom = 0.6,
    this.defenseForMinTo = 1.2,
    this.maxChance = 0.45,
    this.curve = 1.5,
    this.refImpulse = 0.06,
    this.resistanceWeight = 0.5,
  });

  /// No burst rolls above this HP share.
  final double threshold;

  /// High defense lowers the threshold down to this.
  final double minThreshold;

  /// Keywords can't push it above this.
  final double maxThreshold;

  /// Normalised defense from which the threshold starts dropping, and where
  /// it reaches [minThreshold].
  final double defenseForMinFrom;
  final double defenseForMinTo;

  /// Chance per hit at 0 HP with a reference hit.
  final double maxChance;
  final double curve;
  final double refImpulse;
  final double resistanceWeight;
}

class XtremeConfig {
  const XtremeConfig({
    this.minSpeed = 300,
    this.grabBase = 0.6,
    this.grabPerDash = 0.25,
    this.railShare = const (0.88, 0.93),
    this.grabReachMm = 10,
    this.railHold = 18,
    this.exitRadiusMm = 70,
    this.exitAngle = 0.35,
    this.hotSeconds = 0.35,
    this.regrabDelay = 0.3,
    this.boostSpeed = 2400,
    this.hitMultiplier = 1.6,
    this.maxDuration = 1.2,
    this.dashChargePerSec = 0.08,
    this.dashChargePerHit = 0.04,
    this.dashSpeed = 2200,
    this.dashSeekTime = 0.9,
    this.reentryBase = 0.35,
    this.reentryPerBurstRes = 0.15,
    this.pocketMinSpeed = 600,
    this.releaseAngle = 0.6,
    this.releaseSpeed = 0.7,
  });

  /// Speed along the rail needed to try a catch.
  final double minSpeed;

  /// The rail lies ON the platform and follows its drawn shape. Each time a bey touches it the
  /// rail catches it with this chance (60%), plus [grabPerDash] × dash/ref
  /// and the bey's xtremeGrab, at most 95%.
  final double grabBase;
  final double grabPerDash;

  /// Where the rail runs (inner, outer share of the way to the edge) in
  /// stadiums without a rail layer.
  final (double, double) railShare;

  /// How close the tip must get to the rail to catch it (mm, from the
  /// rail's edge).
  final double grabReachMm;

  /// How fast a caught bey is drawn onto the rail (1/s).
  final double railHold;

  /// A rail that turns away from the centre tighter than this (a notch)
  /// throws the bey off, [exitAngle] radians further toward the middle.
  final double exitRadiusMm;
  final double exitAngle;

  /// Hits this long after leaving the rail still count as Xtreme hits, and
  /// the rail can't catch the bey again for [regrabDelay] seconds.
  final double hotSeconds;
  final double regrabDelay;
  final double boostSpeed;
  final double hitMultiplier;
  final double maxDuration;

  /// X-Dash button.
  final double dashChargePerSec;
  final double dashChargePerHit;
  final double dashSpeed;

  /// How long a dash keeps steering to the Xtreme line.
  final double dashSeekTime;

  /// Chance to bounce back out of a pocket.
  final double reentryBase;
  final double reentryPerBurstRes;

  /// Outward speed needed to go over the lip into a pocket (mm/s); slower
  /// beys bounce back like off a wall.
  final double pocketMinSpeed;

  /// When an Xtreme dash ends, the rail releases the bey this many radians
  /// toward the middle, at this share of its speed.
  final double releaseAngle;
  final double releaseSpeed;
}

class MatchConfig {
  const MatchConfig({
    this.maxBeysPerSide = 3,
    this.relaunchRestoresSpin = true,
    this.suddenDeathAfter = 60,
    this.suddenDeathDrainPerSec = 0.08,
    this.hardTimeLimit = 180,
  });

  final int maxBeysPerSide;
  final bool relaunchRestoresSpin;

  /// Seconds into a round before spin drain starts to climb.
  final double suddenDeathAfter;

  /// Extra drain multiplier per second of sudden death.
  final double suddenDeathDrainPerSec;

  /// Safety stop: the lower HP share loses.
  final double hardTimeLimit;
}

class ImageConfig {
  const ImageConfig({
    this.useMinified = true,
    this.fallbackAsset = const {
      Archetype.attack: 'assets/bey_arena/fallback/attack.webp',
      Archetype.defense: 'assets/bey_arena/fallback/defense.webp',
      Archetype.stamina: 'assets/bey_arena/fallback/stamina.webp',
      Archetype.balance: 'assets/bey_arena/fallback/balance.webp',
      Archetype.unknown: 'assets/bey_arena/fallback/unknown.webp',
    },
  });

  /// Use the catalog's minified image when there is one.
  final bool useMinified;
  final Map<Archetype, String> fallbackAsset;

  String? pick(String? full, String? minified) {
    final a = useMinified ? (minified ?? full) : (full ?? minified);
    return (a == null || a.isEmpty) ? null : a;
  }

  String fallbackFor(Archetype a) =>
      fallbackAsset[a] ?? fallbackAsset[Archetype.unknown] ?? '';
}

class ArenaConfig {
  const ArenaConfig({
    this.defaults = PartDefaults.standard,
    this.physics = const PhysicsConfig(),
    this.combat = const CombatConfig(),
    this.burst = const BurstConfig(),
    this.xtreme = const XtremeConfig(),
    this.match = const MatchConfig(),
    this.images = const ImageConfig(),
    this.motion = const MotionConfig(),
    this.contact = const ContactConfig(),
    this.launch = const LaunchConfig(),
    this.mode = ArenaMode.simulation,
    this.spiral = const SpiralConfig(),
    this.game = const GameModeConfig(),
    this.abilities = true,
  });

  final PartDefaults defaults;
  final PhysicsConfig physics;
  final CombatConfig combat;
  final BurstConfig burst;
  final XtremeConfig xtreme;
  final MatchConfig match;
  final ImageConfig images;

  /// How bits move (orbits, breakouts to the rail) and part feel defaults.
  final MotionConfig motion;

  /// Contact randomness, unbalance, pocket comebacks and stability.
  final ContactConfig contact;

  /// Launch RPM, the swipe minigame and drop points.
  final LaunchConfig launch;

  /// v5: simulation (standard) or game (time slow, drawn paths, auras).
  final ArenaMode mode;
  final SpiralConfig spiral;
  final GameModeConfig game;

  /// False plays without the abilities (KeywordRegistry.isAbility): parts
  /// and physics only.
  final bool abilities;

  bool get isGame => mode == ArenaMode.game;

  static const standard = ArenaConfig();

  ArenaConfig copyWith({
    PartDefaults? defaults,
    PhysicsConfig? physics,
    CombatConfig? combat,
    BurstConfig? burst,
    XtremeConfig? xtreme,
    MatchConfig? match,
    ImageConfig? images,
    MotionConfig? motion,
    ContactConfig? contact,
    LaunchConfig? launch,
    ArenaMode? mode,
    SpiralConfig? spiral,
    GameModeConfig? game,
    bool? abilities,
  }) =>
      ArenaConfig(
        defaults: defaults ?? this.defaults,
        physics: physics ?? this.physics,
        combat: combat ?? this.combat,
        burst: burst ?? this.burst,
        xtreme: xtreme ?? this.xtreme,
        match: match ?? this.match,
        images: images ?? this.images,
        motion: motion ?? this.motion,
        contact: contact ?? this.contact,
        launch: launch ?? this.launch,
        mode: mode ?? this.mode,
        spiral: spiral ?? this.spiral,
        game: game ?? this.game,
        abilities: abilities ?? this.abilities,
      );
}
