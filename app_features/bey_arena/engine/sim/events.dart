import 'unit.dart';

/// How a bey left the round.
enum KoReason { burst, spin, over, xtreme, time }

/// Everything that happens in a battle, for the renderer, the log, sounds
/// and replays. [time] is seconds into the round.
sealed class ArenaEvent {
  const ArenaEvent(this.time);
  final double time;
}

class RoundStarted extends ArenaEvent {
  const RoundStarted(super.time, this.round, this.units);
  final int round;
  final List<BeyUnit> units;
}

class HitEvent extends ArenaEvent {
  const HitEvent(super.time, this.attacker, this.defender,
      {required this.damage,
      required this.recoil,
      required this.impulse,
      required this.pierce,
      required this.xtreme});
  final BeyUnit attacker;
  final BeyUnit defender;
  final double damage;
  final double recoil;
  final double impulse;
  final bool pierce;
  final bool xtreme;
}

class WallHit extends ArenaEvent {
  const WallHit(super.time, this.unit, this.speed);
  final BeyUnit unit;
  final double speed;
}

class KnockedOut extends ArenaEvent {
  const KnockedOut(super.time, this.unit, this.reason, {this.by});
  final BeyUnit unit;
  final KoReason reason;
  final BeyUnit? by;
}

class AbilityCast extends ArenaEvent {
  const AbilityCast(super.time, this.unit, this.keywordId);
  final BeyUnit unit;
  final String keywordId;
}

class StatusApplied extends ArenaEvent {
  const StatusApplied(super.time, this.unit, this.statusId, this.seconds);
  final BeyUnit unit;
  final String statusId;
  final double seconds;
}

class KeywordTriggered extends ArenaEvent {
  const KeywordTriggered(super.time, this.unit, this.keywordId, [this.detail]);
  final BeyUnit unit;
  final String keywordId;
  final String? detail;
}

class XtremeGrab extends ArenaEvent {
  const XtremeGrab(super.time, this.unit, {required this.fromDash});
  final BeyUnit unit;
  final bool fromDash;
}

class XDashUsed extends ArenaEvent {
  const XDashUsed(super.time, this.unit);
  final BeyUnit unit;
}

class PocketSaved extends ArenaEvent {
  const PocketSaved(super.time, this.unit);
  final BeyUnit unit;
}

/// v5 game mode: [side] pressed X-Dash first and time slows down.
class TimeSlowStarted extends ArenaEvent {
  const TimeSlowStarted(super.time, this.side);
  final int side;
}

/// v5 game mode: time runs again; drawn paths and auras take effect.
class TimeSlowEnded extends ArenaEvent {
  const TimeSlowEnded(super.time, this.side);
  final int side;
}

/// v5 game mode: [side] fired an aura on [targets].
class AuraFired extends ArenaEvent {
  const AuraFired(super.time, this.side, this.auraId, this.targets);
  final int side;
  final String auraId;
  final List<BeyUnit> targets;
}

/// A bey joined mid-battle (the next of a team, a rival's next bey, a minion).
class UnitSpawned extends ArenaEvent {
  const UnitSpawned(super.time, this.unit);
  final BeyUnit unit;
}

class UnitSplit extends ArenaEvent {
  const UnitSplit(super.time, this.parent, this.children);
  final BeyUnit parent;
  final List<BeyUnit> children;
}

class RoundEnded extends ArenaEvent {
  /// [winnerSide] is null for a double knock-out.
  const RoundEnded(super.time, this.round, this.winnerSide);
  final int round;
  final int? winnerSide;
}

class MatchEnded extends ArenaEvent {
  const MatchEnded(super.time, this.winnerSide);

  /// Null for a draw (both sides out in the same moment).
  final int? winnerSide;
}
