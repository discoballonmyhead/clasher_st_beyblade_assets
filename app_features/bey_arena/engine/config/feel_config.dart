import 'dart:math' as math;

import '../model/part_spec.dart';

// =============================================================================
// FEEL: how parts move and react, beyond attack / defense / stamina.
// Ratings use the catalog's 0-10 scale (5 = average part). A blank catalog
// cell falls back to the bit's tip shape, then to its archetype.
// =============================================================================

/// Movement ratings for one tip shape (0-10).
class TipFeel {
  const TipFeel({
    required this.aggression,
    required this.unbalance,
    required this.orbitRadius,
    required this.grip,
  });

  final double aggression;
  final double unbalance;
  final double orbitRadius;
  final double grip;
}

/// A bey's feel, resolved from its parts (all 0-1 except [contactPoints]).
class BeyFeel {
  const BeyFeel({
    required this.contactPoints,
    required this.bladeUnbalance,
    required this.recoil,
    required this.ratchetUnbalance,
    required this.aggression,
    required this.moveVariance,
    required this.orbitRadius,
    required this.grip,
  });

  final double contactPoints;
  final double bladeUnbalance;
  final double recoil;
  final double ratchetUnbalance;
  final double aggression;
  final double moveVariance;
  final double orbitRadius;
  final double grip;
}

class MotionConfig {
  const MotionConfig({
    this.bladeUnbalance = const {
      Archetype.attack: 6.5,
      Archetype.balance: 4.5,
      Archetype.stamina: 3,
      Archetype.defense: 2,
      Archetype.unknown: 4.5,
    },
    this.bladeRecoil = const {
      Archetype.attack: 6,
      Archetype.balance: 4,
      Archetype.stamina: 3,
      Archetype.defense: 2.5,
      Archetype.unknown: 4,
    },
    this.bladeContactPoints = const {
      Archetype.attack: 3,
      Archetype.balance: 4,
      Archetype.stamina: 5,
      Archetype.defense: 6,
      Archetype.unknown: 4,
    },
    this.ratchetUnbalance = 3.5,
    this.bitByArchetype = const {
      Archetype.attack: TipFeel(aggression: 7.5, unbalance: 6, orbitRadius: 7, grip: 7),
      Archetype.balance: TipFeel(aggression: 5, unbalance: 4.5, orbitRadius: 5, grip: 5),
      Archetype.stamina: TipFeel(aggression: 2, unbalance: 2.5, orbitRadius: 1.5, grip: 2.5),
      Archetype.defense: TipFeel(aggression: 1.5, unbalance: 2, orbitRadius: 1, grip: 3),
      Archetype.unknown: TipFeel(aggression: 4, unbalance: 4, orbitRadius: 4, grip: 4.5),
    },
    this.tipShapes = const {
      'flat': TipFeel(aggression: 8, unbalance: 6, orbitRadius: 7.5, grip: 7),
      'rush': TipFeel(aggression: 7, unbalance: 5, orbitRadius: 6.5, grip: 6),
      'gear': TipFeel(aggression: 8.5, unbalance: 7, orbitRadius: 8, grip: 7.5),
      'rubber': TipFeel(aggression: 9, unbalance: 7, orbitRadius: 8, grip: 9.5),
      'point': TipFeel(aggression: 5, unbalance: 4.5, orbitRadius: 4.5, grip: 5),
      'taper': TipFeel(aggression: 5.5, unbalance: 4, orbitRadius: 5, grip: 5.5),
      'hexa': TipFeel(aggression: 4.5, unbalance: 3.5, orbitRadius: 4, grip: 5),
      'needle': TipFeel(aggression: 1.5, unbalance: 2, orbitRadius: 1, grip: 2.5),
      'ball': TipFeel(aggression: 2, unbalance: 2.5, orbitRadius: 1.5, grip: 3),
      'orb': TipFeel(aggression: 2.5, unbalance: 3, orbitRadius: 2, grip: 3.5),
    },
    this.driveBase = 1000,
    this.driveByGrip = 0.75,
    this.driveFloor = 0.45,
    this.orbitMin = 0.08,
    this.orbitMax = 0.85,
    this.radialGain = 3.0,
    this.breakoutRate = 0.9,
    this.breakoutTime = const (0.35, 0.8),
    this.breakoutCooldown = const (0.6, 2.2),
    this.breakoutBoost = 1.5,
    this.breakoutAngle = 0.9,
    this.breakoutEndAt = 0.92,
    this.wander = 2.2,
    this.wanderPull = 1.6,
    this.orbitDrift = 0.25,
    this.unbalanceWobble = 260,
    this.frictionByGrip = 0.5,
  });

  /// Blank-cell defaults per archetype (0-10; contact points are a count).
  final Map<Archetype, double> bladeUnbalance;
  final Map<Archetype, double> bladeRecoil;
  final Map<Archetype, double> bladeContactPoints;
  final double ratchetUnbalance;
  final Map<Archetype, TipFeel> bitByArchetype;

  /// Lower-case `tipShape` → ratings, used before the archetype.
  final Map<String, TipFeel> tipShapes;

  /// Drive acceleration (mm/s²) at full spin = driveBase ×
  /// (driveFloor + driveByGrip × grip).
  final double driveBase;
  final double driveByGrip;
  final double driveFloor;

  /// The orbit a bit settles into, as a share of the stadium radius, for
  /// orbitRadius 0 and 10.
  final double orbitMin;
  final double orbitMax;

  /// How hard the bey steers back to its orbit.
  final double radialGain;

  /// Breakouts per second at aggression 10, full spin, attack 50 and
  /// unbalance 10 (scaled down by each).
  final double breakoutRate;

  /// Seconds (min, max) a breakout lasts, and the pause before the next.
  final (double, double) breakoutTime;
  final (double, double) breakoutCooldown;

  /// Drive multiplier and outward angle (radians off the tangent) during a
  /// breakout, which ends at this share of the radius (the rail).
  final double breakoutBoost;
  final double breakoutAngle;
  final double breakoutEndAt;

  /// Heading noise (radians/√s at unbalance 10) and how fast it settles.
  final double wander;
  final double wanderPull;

  /// How far the orbit drifts in and out (share of radius at unbalance 10).
  final double orbitDrift;

  /// Random push (mm/s²) from an unbalanced blade and bit.
  final double unbalanceWobble;

  /// Tip friction multiplier: 1 - frictionByGrip/2 + frictionByGrip × grip.
  final double frictionByGrip;

  /// Resolves the feel ratings of a blade, an optional ratchet and a bit.
  BeyFeel feelOf(PartSpec blade, PartSpec? ratchet, PartSpec bit) {
    double r10(double? v, double fallback) => ((v ?? fallback).clamp(0.0, 10.0)) / 10;
    final shape = bit.tipShape?.trim().toLowerCase();
    final tip = (shape == null ? null : tipShapes[shape]) ??
        bitByArchetype[bit.archetype] ??
        bitByArchetype[Archetype.unknown]!;
    final ba = blade.archetype;
    return BeyFeel(
      contactPoints: (blade.contactPoints?.toDouble() ??
              bladeContactPoints[ba] ??
              bladeContactPoints[Archetype.unknown]!)
          .clamp(1.0, 12.0),
      bladeUnbalance: r10(blade.unbalance, bladeUnbalance[ba] ?? bladeUnbalance[Archetype.unknown]!),
      recoil: r10(blade.recoil, bladeRecoil[ba] ?? bladeRecoil[Archetype.unknown]!),
      ratchetUnbalance: r10(ratchet?.unbalance, ratchetUnbalance),
      aggression: r10(bit.aggression, tip.aggression),
      moveVariance: r10(bit.unbalance, tip.unbalance),
      orbitRadius: r10(bit.orbitRadius, tip.orbitRadius),
      grip: r10(bit.grip, tip.grip),
    );
  }
}

/// Contact randomness, unbalance and stability.
class ContactConfig {
  const ContactConfig({
    this.jitterMax = 0.35,
    this.contactPointsRef = 3,
    this.contactDamageExponent = 0.2,
    this.displaceChance = 0.45,
    this.displaceScale = 0.8,
    this.recoilScale = 0.35,
    this.hitVariance = 0.25,
    this.pocketEscapeChance = 0.3,
    this.stabilityPivot = 0.5,
    this.stabilityThresholdDrop = 0.06,
  });

  /// Max angle (radians) the push of a hit turns away from the line between
  /// the beys, at full blade unbalance and [contactPointsRef] points.
  final double jitterMax;

  /// Contact points of an average blade: fewer hit harder and more
  /// randomly, more hit softer and steadier.
  final double contactPointsRef;
  final double contactDamageExponent;

  /// Chance (at full unbalance) that a hit throws the beys further, and how
  /// much further at most (0.8 = up to +80%).
  final double displaceChance;
  final double displaceScale;

  /// Share of a hit's push that bounces a full-recoil attacker back.
  final double recoilScale;

  /// Damage spread (±) at full attacker blade unbalance.
  final double hitVariance;

  /// Extra pocket comeback chance at full ratchet unbalance.
  final double pocketEscapeChance;

  /// Stability = 1 - average of blade and ratchet unbalance. Above the
  /// pivot the burst threshold drops, by up to [stabilityThresholdDrop].
  final double stabilityPivot;
  final double stabilityThresholdDrop;
}

/// The launch: RPM from the minigame swipe, and what it does to the bey.
/// Real launchers reach 15–16k RPM; about 10k is a typical defense launch.
class LaunchConfig {
  const LaunchConfig({
    this.maxRpm = 16000,
    this.minRpm = 4000,
    this.fullSwipe = 4.5,
    this.swipeCurve = 0.85,
    this.minSpinShare = 0.4,
    this.minPower = 0.6,
    this.cpuRpm = const {
      Archetype.attack: 14000,
      Archetype.balance: 13000,
      Archetype.stamina: 12500,
      Archetype.defense: 10500,
      Archetype.unknown: 12500,
    },
    this.cpuJitter = 700,
    this.dropMaxRadius = 0.8,
    this.dropMinGapRadii = 3,
  });

  /// RPM range of a launch: a full-speed swipe gives [maxRpm], a lazy one
  /// [minRpm].
  final double maxRpm;
  final double minRpm;

  /// Swipe speed (screen short sides per second) that gives [maxRpm], and
  /// the curve between (below 1 makes medium swipes count for more).
  final double fullSwipe;
  final double swipeCurve;

  /// Spin at launch = maxSpin × (minSpinShare + (1 - minSpinShare) ×
  /// rpm / maxRpm).
  final double minSpinShare;

  /// Launch speed multiplier at [minRpm] (1 at [maxRpm]).
  final double minPower;

  /// CPU launches, per bit type, ± [cpuJitter].
  final Map<Archetype, double> cpuRpm;
  final double cpuJitter;

  /// Drop points: within this share of the stadium radius, and at least
  /// this many bey radii from the other side's drop point.
  final double dropMaxRadius;
  final double dropMinGapRadii;

  double clampRpm(double rpm) => rpm.clamp(minRpm, maxRpm);

  /// RPM for a swipe of [screensPerSecond] (speed / screen short side).
  double rpmFromSwipe(double screensPerSecond) {
    final t = (screensPerSecond / fullSwipe).clamp(0.0, 1.0);
    return minRpm + (maxRpm - minRpm) * math.pow(t, swipeCurve).toDouble();
  }

  /// Share of the bey's max spin it starts with.
  double spinShare(double rpm) =>
      (minSpinShare + (1 - minSpinShare) * (clampRpm(rpm) / maxRpm)).clamp(0.0, 1.0);

  /// Launch speed multiplier.
  double power(double rpm) =>
      minPower + (1 - minPower) * ((clampRpm(rpm) - minRpm) / (maxRpm - minRpm)).clamp(0.0, 1.0);
}
