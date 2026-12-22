import '../core/vec2.dart';
import 'unit.dart';

/// A round patch on the floor: ice, fire, tar, a whirlpool, a magnet field.
/// Made by keywords through `BattleContext.addZone`. It acts on every bey
/// inside it except [owner]'s side (unless [everyone]).
class FloorZone {
  FloorZone({
    required this.kind,
    required this.pos,
    required this.radius,
    required this.life,
    this.owner,
    this.follow,
    this.everyone = false,
    this.statusId,
    this.statusSeconds = 0.3,
    this.pull = 0,
    this.damagePerSec = 0,
    this.spinPerSec = 0,
  }) : left = life;

  /// What it looks like: `frost`, `blaze`, `tar`, `whirlpool`, `magnet`.
  final String kind;
  Vec2 pos;
  final double radius;
  final double life;
  double left;
  final BeyUnit? owner;

  /// Moves with this bey, and ends when it is out.
  final BeyUnit? follow;
  final bool everyone;

  /// Put on beys inside, for [statusSeconds] after they leave.
  final String? statusId;
  final double statusSeconds;

  /// mm/s² toward the middle of the zone (negative pushes away).
  final double pull;
  final double damagePerSec;
  final double spinPerSec;

  /// 1 when new, 0 when it ends.
  double get share => life <= 0 ? 0 : (left / life).clamp(0.0, 1.0);

  bool affects(BeyUnit u) =>
      u.alive &&
      !identical(u, owner) &&
      (everyone || owner == null || owner!.side != u.side) &&
      u.pos.distanceTo(pos) <= radius + u.radius * 0.5;
}
