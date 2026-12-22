import 'dart:math' as math;

import '../core/vec2.dart';
import '../sim/events.dart';
import '../sim/unit.dart';
import '../sim/zones.dart';
import '../stats/stat_sheet.dart';
import 'keyword.dart';
import 'keyword_spec.dart';

// =============================================================================
// ABILITIES
// The whacky ones. Each is a keyword like any other; `ability: true` lets a
// battle switch them all off (ArenaConfig.abilities). Which part has which is
// data: the catalog's `abilities` column, or part_mechanics.json. The usual
// numbers are in assets/bey_arena/config/abilities.json.
// Reaches are in bey radii, times in seconds, shares 0-1.
// =============================================================================

void registerAbilities(KeywordRegistry r) {
  void add(String id, String name, KeywordFactory f, String description) =>
      r.register(id, f, name: name, description: description, ability: true);

  add('harden', 'Harden', Harden.new,
      'Turns to steel when a bey comes close: heavy, hard to hurt and impossible to burst.');
  add('bubble', 'Bubble', Bubble.new,
      'A bubble that swallows one hit whole and flings the attacker away.');
  add('spikes', 'Spikes', Spikes.new, 'Grows spikes: attackers take part of their own hit.');
  add('anchor', 'Anchor', Anchor.new,
      'Drops an anchor near the edge: too heavy to be thrown out.');
  add('second_wind', 'Second wind', SecondWind.new,
      'Once per round, spins back up when it is almost out of spin.');
  add('undying', 'Undying', Undying.new,
      'Once per round, snaps back together instead of bursting.');
  add('boomerang', 'Boomerang', Boomerang.new,
      'Once per round, flies back out of a pocket.');
  add('shockwave', 'Shockwave', Shockwave.new, 'Slams the floor and throws nearby beys away.');
  add('magnet', 'Magnet', Magnet.new, 'Drags the other bey in for a while.');
  add('ghost', 'Ghost', Ghost.new, 'Turns to mist: the other bey goes straight through.');
  add('giant', 'Giant', Giant.new, 'Grows huge and heavy for a few seconds.');
  add('shrink_ray', 'Shrink ray', ShrinkRay.new, 'Makes the other bey tiny and light.');
  add('frost_trail', 'Frost trail', FloorTrail.new, 'Leaves ice behind: beys on it slide out of control.');
  add('blaze_trail', 'Blaze trail', FloorTrail.new, 'Leaves fire behind: beys in it burn.');
  add('tar_trail', 'Tar trail', FloorTrail.new, 'Leaves tar behind: beys in it get stuck.');
  add('blink', 'Blink', Blink.new, 'Vanishes and strikes from behind.');
  add('pinball', 'Pinball', Pinball.new, 'Shoots off walls faster than it came and hits harder after.');
  add('vampire', 'Vampire', Vampire.new, 'Its hits heal it.');
  add('berserk', 'Berserk', Berserk.new, 'The more hurt it is, the harder it hits.');
  add('whirlpool', 'Whirlpool', Whirlpool.new, 'Opens a whirlpool that drags beys in and eats their spin.');
  add('rail_rush', 'Rail rush', RailRush.new, 'Calls the rail and dashes along it.');
  add('wildcard', 'Wildcard', Wildcard.new, 'Nobody knows, not even the bey: a random ability each time.');
}

double _reach(BeyUnit a, BeyUnit b) => a.pos.distanceTo(b.pos) / math.max(1, a.radius);

/// An ability whose cooldown comes from its own default.
abstract class Ability extends ActiveKeyword {
  Ability(super.spec);

  double get defaultCooldown => 9;

  @override
  double get cooldown => spec.number('cooldown', defaultCooldown);

  bool foeWithin(BattleContext ctx, double fallback) {
    final o = ctx.nearestOpponent(unit);
    return o != null && _reach(unit, o) <= spec.number('range', fallback);
  }
}

/// `seconds` (2.5), `range` (4): steel while an opponent is near.
class Harden extends Ability {
  Harden(super.spec);
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 4);
  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'hardened', spec.number('seconds', 2.5), source: unit);
}

/// `seconds` (4): the bubble pops on the first hit or when time is up.
class Bubble extends Ability {
  Bubble(super.spec);
  @override
  double get defaultCooldown => 12;
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 6);
  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'bubbled', spec.number('seconds', 4), source: unit);
}

/// `seconds` (3).
class Spikes extends Ability {
  Spikes(super.spec);
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 5);
  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'spiked', spec.number('seconds', 3), source: unit);
}

/// `seconds` (1.2), `edge` (0.72): casts when it drifts outward past `edge`
/// of the way to the platform's rim.
class Anchor extends Ability {
  Anchor(super.spec);
  @override
  double get defaultCooldown => 7;
  @override
  bool canCast(BattleContext ctx) {
    if (unit.xtremeTime > 0) return false;
    final share = unit.pos.length / math.max(1, ctx.stadium.rimAt(unit.pos));
    return share > spec.number('edge', 0.72) && unit.vel.dot(unit.pos) > 0 && unit.vel.length > 500;
  }

  @override
  void cast(BattleContext ctx) {
    unit.vel = unit.vel * 0.15;
    ctx.applyStatus(unit, 'anchored', spec.number('seconds', 1.2), source: unit);
  }
}

/// Once: `at` (0.2) of its spin left, gets `spin` (0.2) of the maximum back.
class SecondWind extends KeywordInstance {
  SecondWind(super.spec);
  bool done = false;

  @override
  void onRoundStart(BattleContext ctx) => done = false;

  @override
  void onTick(BattleContext ctx, double dt) {
    if (done || !unit.alive || unit.spinShare > spec.number('at', 0.2)) return;
    done = true;
    unit.spin = (unit.spin + unit.maxSpin * spec.number('spin', 0.2)).clamp(0.0, unit.maxSpin);
    ctx.applyStatus(unit, 'hasted', 1.5, source: unit);
    ctx.emit(AbilityCast(ctx.time, unit, id));
  }
}

/// Once: survives a burst with `hp` (0.15) of its HP, hardened for `seconds`
/// (1).
class Undying extends KeywordInstance {
  Undying(super.spec);
  bool done = false;

  @override
  bool get inheritOnSplit => false;

  @override
  bool preventKnockOut(KoReason reason, BattleContext ctx) {
    if (done || reason != KoReason.burst) return false;
    done = true;
    unit.hp = unit.maxHp * spec.number('hp', 0.15);
    ctx.applyStatus(unit, 'hardened', spec.number('seconds', 1), source: unit);
    ctx.emit(AbilityCast(ctx.time, unit, id));
    return true;
  }
}

/// Once: comes back from an Over or Xtreme pocket for `cost` (0.15) of its
/// spin.
class Boomerang extends KeywordInstance {
  Boomerang(super.spec);
  bool done = false;

  @override
  bool get inheritOnSplit => false;

  @override
  bool preventKnockOut(KoReason reason, BattleContext ctx) {
    if (done || (reason != KoReason.over && reason != KoReason.xtreme)) return false;
    done = true;
    final dir = unit.pos.length > 1e-6 ? unit.pos.normalized : const Vec2(0, 1);
    unit.pos = dir * (ctx.stadium.rimAt(dir) * 0.6);
    unit.vel = dir * -900;
    unit.spin *= 1 - spec.number('cost', 0.15).clamp(0.0, 0.9);
    ctx.emit(AbilityCast(ctx.time, unit, id));
    return true;
  }
}

/// `range` (4), `push` (1500 mm/s at the centre), `damage` (26).
class Shockwave extends Ability {
  Shockwave(super.spec);
  @override
  bool canCast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    return o != null && _reach(unit, o) <= spec.number('range', 4) * 0.75;
  }

  @override
  void cast(BattleContext ctx) {
    final range = spec.number('range', 4);
    for (final o in ctx.opponentsOf(unit).toList()) {
      final far = _reach(unit, o) / range;
      if (far > 1 || o.isIntangible) continue;
      final d = o.pos - unit.pos;
      final dir = d.length > 1e-6 ? d.normalized : const Vec2(1, 0);
      // Heavier beys are harder to throw.
      final heavy = 0.045 / math.max(0.01, o.massKg);
      o.vel = o.vel + dir * (spec.number('push', 1500) * (1 - 0.6 * far) * heavy);
      ctx.dealDamage(o, spec.number('damage', 26) * (1 - 0.5 * far), source: unit, cause: id);
    }
  }
}

/// `seconds` (2), `range` (7), `pull` (4000 mm/s²; negative pushes away).
class Magnet extends Ability {
  Magnet(super.spec);
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 7);
  @override
  void cast(BattleContext ctx) {
    final seconds = spec.number('seconds', 2);
    ctx.addZone(FloorZone(
      kind: 'magnet',
      pos: unit.pos,
      radius: unit.radius * spec.number('range', 7),
      life: seconds,
      owner: unit,
      follow: unit,
      pull: spec.number('pull', 4000),
    ));
    // It braces for what it pulls in.
    ctx.applyStatus(unit, 'braced', seconds, source: unit);
  }
}

/// `seconds` (1): casts when a fast bey is about to hit it.
class Ghost extends Ability {
  Ghost(super.spec);
  @override
  double get defaultCooldown => 8;
  @override
  bool canCast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    if (o == null || _reach(unit, o) > spec.number('range', 4)) return false;
    return (o.vel - unit.vel).dot((unit.pos - o.pos).normalized) > 900;
  }

  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'ghosted', spec.number('seconds', 1), source: unit);
}

/// `seconds` (3.5).
class Giant extends Ability {
  Giant(super.spec);
  @override
  double get defaultCooldown => 13;
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 6);
  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'giant', spec.number('seconds', 3.5), source: unit);
}

/// `seconds` (3.5), `range` (6).
class ShrinkRay extends Ability {
  ShrinkRay(super.spec);
  @override
  double get defaultCooldown => 13;
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 6);
  @override
  void cast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    if (o != null) ctx.applyStatus(o, 'shrunk', spec.number('seconds', 3.5), source: unit);
  }
}

/// The trails (`frost_trail`, `blaze_trail`, `tar_trail`). `every` (0.45 s),
/// `life` (3 s), `size` (1.1 radii), `damage` (per second, fire only).
class FloorTrail extends KeywordInstance {
  FloorTrail(super.spec);
  double _next = 0;

  @override
  void onTick(BattleContext ctx, double dt) {
    _next -= dt;
    if (_next > 0 || !unit.alive || unit.isSilenced || unit.vel.length < 150) return;
    _next = math.max(0.15, spec.number('every', 0.45));
    final (kind, status) = switch (id) {
      'blaze_trail' => ('blaze', 'burning'),
      'tar_trail' => ('tar', 'stuck'),
      _ => ('frost', 'slipping'),
    };
    ctx.addZone(FloorZone(
      kind: kind,
      pos: unit.pos,
      radius: unit.radius * spec.number('size', 1.1),
      life: spec.number('life', 3),
      owner: unit,
      statusId: status,
      statusSeconds: spec.number('seconds', 0.6),
      damagePerSec: spec.number('damage', kind == 'blaze' ? 10 : 0),
    ));
  }
}

/// `range` (9), `speed` (1300 mm/s): jumps behind the opponent and strikes.
class Blink extends Ability {
  Blink(super.spec);
  @override
  double get defaultCooldown => 10;

  Vec2? _behind(BattleContext ctx, BeyUnit o) {
    final d = o.pos - unit.pos;
    if (d.length < 1e-6) return null;
    final p = o.pos + d.normalized * (o.radius + unit.radius * 1.3);
    return ctx.isFree(p, unit.radius) ? p : null;
  }

  @override
  bool canCast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    return o != null &&
        unit.xtremeTime <= 0 &&
        foeWithin(ctx, 9) &&
        _reach(unit, o) > 2.5 &&
        _behind(ctx, o) != null;
  }

  @override
  void cast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit)!;
    final p = _behind(ctx, o);
    if (p == null) return;
    unit.pos = p;
    unit.vel = (o.pos - p).normalized * spec.number('speed', 1300);
  }
}

/// `boost` (1.35): speed after a wall; the next hit within `seconds` (1.2)
/// is charged.
class Pinball extends KeywordInstance {
  Pinball(super.spec);

  @override
  void onWall(BattleContext ctx, Vec2 normal, double speed) {
    if (speed < 350 || unit.isSilenced) return;
    unit.vel = (unit.vel * spec.number('boost', 1.35)).clampLength(2600);
    ctx.applyStatus(unit, 'charged', spec.number('seconds', 1.2), source: unit);
  }
}

/// `share` (0.3) of the damage it deals comes back as HP.
class Vampire extends KeywordInstance {
  Vampire(super.spec);

  @override
  void onAfterHit(HitContext h, BattleContext ctx) {
    if (!identical(h.attacker, unit) || !unit.alive || unit.hp <= 0) return;
    unit.hp = math.min(unit.maxHp, unit.hp + h.damage * spec.number('share', 0.3));
  }
}

/// `attack` (0.6): attack bonus at 0 HP, growing evenly as HP falls.
class Berserk extends KeywordInstance {
  Berserk(super.spec);

  @override
  void modifyStats(StatSink s, BattleContext ctx) =>
      s.mult(StatId.attack, 1 + spec.number('attack', 0.6) * (1 - unit.hpShare));
}

/// `seconds` (3), `size` (3.2 radii), `pull` (3200), `spin` (2 per second).
class Whirlpool extends Ability {
  Whirlpool(super.spec);
  @override
  double get defaultCooldown => 12;
  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 6);
  @override
  void cast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit)!;
    ctx.addZone(FloorZone(
      kind: 'whirlpool',
      pos: o.pos,
      radius: unit.radius * spec.number('size', 3.2),
      life: spec.number('seconds', 3),
      owner: unit,
      pull: spec.number('pull', 3200),
      spinPerSec: spec.number('spin', 2),
    ));
  }
}

/// Dashes to the rail without using the X-Dash meter.
class RailRush extends Ability {
  RailRush(super.spec);
  @override
  bool canCast(BattleContext ctx) => unit.xtremeTime <= 0 && unit.dashSeek <= 0 && unit.canDash;
  @override
  void cast(BattleContext ctx) => unit.dashSeek = ctx.config.xtreme.dashSeekTime;
}

/// Casts a random ability from `from` (default: all the simple ones).
class Wildcard extends Ability {
  Wildcard(super.spec);
  @override
  double get defaultCooldown => 7;

  static const _pool = [
    'harden', 'bubble', 'spikes', 'shockwave', 'magnet', 'ghost',
    'giant', 'shrink_ray', 'whirlpool', 'rail_rush', 'haste',
  ];

  @override
  bool canCast(BattleContext ctx) => foeWithin(ctx, 6);

  @override
  void cast(BattleContext ctx) {
    final raw = spec.params['from'];
    final from = raw is List && raw.isNotEmpty ? [for (final x in raw) '$x'] : _pool;
    final pick = from[(ctx.rng.nextDouble() * from.length).floor().clamp(0, from.length - 1)];
    final k = KeywordRegistry.instance.create(KeywordSpec(pick));
    if (k is! ActiveKeyword || k is Wildcard) return;
    k.unit = unit;
    k.cast(ctx);
    ctx.emit(AbilityCast(ctx.time, unit, pick));
  }
}
