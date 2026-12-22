import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../sim/events.dart';
import '../sim/unit.dart';
import '../stats/stat_sheet.dart';
import 'abilities.dart';
import 'keyword.dart';
import 'keyword_spec.dart';

// =============================================================================
// BUILT-IN KEYWORDS
// Call registerBuiltinKeywords() once (the engine does it on first use).
// Each class documents its params; all params are optional.
// =============================================================================

bool _registered = false;

void registerBuiltinKeywords() {
  if (_registered) return;
  _registered = true;
  final r = KeywordRegistry.instance;
  r.register('dynamic_stat', DynamicStat.new,
      description: 'A stat changes from one value to another once part of the spin is spent.');
  r.register('dual_mode', DualMode.new,
      description: 'The part has two modes, picked before the battle.');
  r.register('split', SplitKeyword.new,
      description: 'Splits into two beys with their own strengths.');
  r.register('low_profile', LowProfile.new,
      description: 'Hits from below go past the guard straight to HP.');
  r.register('burst_guard', BurstGuard.new,
      description: 'Bursts later: lowers its own burst threshold.');
  r.register('burst_breaker', BurstBreaker.new,
      description: 'Makes the target burst sooner.');
  r.register('stat_mod', StatMod.new, description: 'Flat stat changes.');
  r.register('regen', Regen.new, description: 'Recovers HP over time.');
  r.register('smash', Smash.new,
      name: 'Smash', ability: true, description: 'The next hit deals extra damage.');
  r.register('spin_steal', SpinSteal.new,
      name: 'Spin steal', ability: true, description: 'Takes spin from the opponent.');
  r.register('haste', Haste.new,
      name: 'Haste', ability: true, description: 'Speeds up for a moment.');
  r.register('jolt', Jolt.new,
      name: 'Jolt', ability: true, description: 'The next hit stuns the target.');
  r.register('aura', Aura.new,
      description: 'Changes a stat of itself, nearby allies or nearby enemies.');
  registerAbilities(r);
}

PartStat? _partStat(String name) {
  final n = name.trim().toLowerCase();
  for (final s in PartStat.values) {
    if (s.name.toLowerCase() == n) return s;
  }
  return n == 'burst_res' ? PartStat.burstRes : null;
}

StatId _statOfPart(PartStat p) => switch (p) {
      PartStat.attack => StatId.attack,
      PartStat.defense => StatId.defense,
      PartStat.stamina => StatId.stamina,
      PartStat.dash => StatId.dash,
      PartStat.burstRes => StatId.burstRes,
      PartStat.height => StatId.height,
    };

/// Turbo-style gimmick. Params: `stat` (part stat name), `from`, `to`,
/// `at` (share of spin spent, default 0.75). The base already holds `from`.
class DynamicStat extends KeywordInstance {
  DynamicStat(super.spec);

  bool switched = false;

  @override
  void modifyStats(StatSink s, BattleContext ctx) {
    final p = _partStat(spec.str('stat', 'attack'));
    if (p == null) return;
    if (!switched && unit.spinSpent >= spec.number('at', 0.75)) {
      switched = true;
      ctx.emit(KeywordTriggered(ctx.time, unit, id, '${p.name} ${spec.number('from', 0)} → ${spec.number('to', 0)}'));
    }
    if (switched) {
      s.add(_statOfPart(p), (spec.number('to', 0) - spec.number('from', 0)) * _levelScale());
    }
  }

  double _levelScale() => spec.number('scale', 1);

  @override
  void onRoundStart(BattleContext ctx) => switched = false;
}

/// Two-mode parts (Operate, Hells/Nether, Unicorn). The resolver already
/// used the chosen mode's numbers; this keyword adds the chosen mode's own
/// keywords. Params: `mode` (0/1, set by the resolver), `labels` (list),
/// `modes` (list of two lists of keyword specs).
class DualMode extends KeywordInstance {
  DualMode(super.spec);

  int get mode => spec.integer('mode', 0).clamp(0, 1);

  String get label {
    final l = spec.params['labels'];
    if (l is List && l.length > mode) return '${l[mode]}';
    return mode == 0 ? 'Mode 1' : 'Mode 2';
  }

  @override
  void onAttach(BattleContext ctx) {
    final modes = spec.params['modes'];
    if (modes is! List || modes.length <= mode) return;
    final list = modes[mode];
    if (list is! List) return;
    for (final k in list) {
      if (k is Map) {
        ctx.attachKeyword(unit, KeywordSpec.fromJson(Map<String, Object?>.from(k)));
      }
    }
  }
}

/// Bullet Griffon. Params: `hp` (split at or below this HP share, default
/// 0.5), `time` (or after this many seconds), `children`: two maps with
/// `label`, `hpShare` and stat multipliers, e.g.
/// [{"label":"Wing","hpShare":0.5,"attack":1.3,"defense":0.7,"radius":0.8}, ...]
class SplitKeyword extends KeywordInstance {
  SplitKeyword(super.spec);

  bool done = false;

  @override
  bool get inheritOnSplit => false;

  @override
  void onTick(BattleContext ctx, double dt) {
    if (done || !unit.alive) return;
    final byHp = unit.hpShare <= spec.number('hp', 0.5);
    final t = spec.number('time', -1);
    final byTime = t >= 0 && ctx.time >= t;
    if (!byHp && !byTime) return;
    done = true;
    final builds = splitBuilds(unit.build);
    if (builds != null) {
      ctx.splitInto(unit, builds);
    } else {
      ctx.split(unit, _children());
    }
  }

  /// A blade whose halves are real catalog parts (Bullet Griffon): the top
  /// half spins on alone as an attacker; the bottom half keeps the bit and
  /// takes the bit's type. Null for blades without linked halves.
  static List<BeyBuild>? splitBuilds(BeyBuild b) {
    final top = b.blade.splitTop, bottom = b.blade.splitBottom;
    if (top == null || bottom == null) return null;
    // The top half has no tip of its own: a weightless, stat-less attack
    // tip, so its stats are the top half's alone.
    const zero = PartStatValue.single(0);
    final tip = PartSpec(
      id: 'bit:_free_tip',
      kind: PartKind.bit,
      name: '',
      archetype: Archetype.attack,
      massGrams: 0.01,
      tipShape: 'flat',
      stats: const {
        PartStat.attack: zero,
        PartStat.defense: zero,
        PartStat.stamina: zero,
        PartStat.dash: zero,
        PartStat.burstRes: zero,
      },
    );
    return [
      BeyBuild(
        id: '${b.id}:top',
        blade: top.copyWith(
          integratedRatchet: true,
          archetype: top.archetype == Archetype.unknown ? Archetype.attack : null,
        ),
        bit: tip,
        name: top.name,
        level: b.level,
        mastery: b.mastery,
        extraKeywords: b.extraKeywords,
        statBonus: b.statBonus,
        scale: b.scale,
      ),
      BeyBuild(
        id: '${b.id}:bottom',
        blade: bottom.copyWith(integratedRatchet: true, archetype: b.bit.archetype),
        bit: b.bit,
        name: bottom.name,
        modes: b.modes,
        level: b.level,
        mastery: b.mastery,
        extraKeywords: b.extraKeywords,
        statBonus: b.statBonus,
        scale: b.scale,
      ),
    ];
  }

  List<SplitChild> _children() {
    final raw = spec.params['children'];
    final out = <SplitChild>[];
    if (raw is List) {
      for (final c in raw) {
        if (c is! Map) continue;
        final mults = <StatId, double>{};
        String? label;
        var share = 0.5;
        c.forEach((k, v) {
          final key = '$k';
          if (key == 'label') {
            label = '$v';
          } else if (key == 'hpShare' && v is num) {
            share = v.toDouble();
          } else if (v is num) {
            final s = statIdByName(key);
            if (s != null) mults[s] = v.toDouble();
          }
        });
        out.add(SplitChild(label: label, multipliers: mults, hpShare: share));
      }
    }
    if (out.length < 2) {
      return const [
        SplitChild(label: 'A', multipliers: {StatId.attack: 1.25, StatId.defense: 0.75, StatId.radiusMm: 0.8}),
        SplitChild(label: 'B', multipliers: {StatId.attack: 0.75, StatId.defense: 1.25, StatId.radiusMm: 0.8}),
      ];
    }
    return out.take(2).toList();
  }
}

/// Shark Scale. When this bey is lower than the target by more than
/// `minDiff` (mm, default 0), its hits pierce guard. `bonus` multiplies that
/// damage (default 1.1).
class LowProfile extends KeywordInstance {
  LowProfile(super.spec);

  @override
  void onBeforeHit(HitContext h, BattleContext ctx) {
    if (!identical(h.attacker, unit)) return;
    final mine = unit.stats[StatId.height];
    final theirs = h.defender.stats[StatId.height];
    if (mine + spec.number('minDiff', 0) < theirs) {
      h.pierce = true;
      h.damage *= spec.number('bonus', 1.1);
    }
  }
}

/// Lowers its own burst threshold by `amount` (default 0.05).
class BurstGuard extends KeywordInstance {
  BurstGuard(super.spec);

  @override
  void modifyStats(StatSink s, BattleContext ctx) =>
      s.add(StatId.burstThreshold, -spec.number('amount', 0.05));
}

/// Raises the target's burst threshold by `amount` (default 0.05) on hits,
/// and multiplies its burst chance by `chance` (default 1).
class BurstBreaker extends KeywordInstance {
  BurstBreaker(super.spec);

  @override
  void onBeforeHit(HitContext h, BattleContext ctx) {
    if (!identical(h.attacker, unit)) return;
    h.burstThresholdDelta += spec.number('amount', 0.05);
    h.burstChanceMultiplier *= spec.number('chance', 1);
  }
}

/// Flat changes: `mult` {stat: factor}, `add` {stat: value}.
class StatMod extends KeywordInstance {
  StatMod(super.spec);

  @override
  bool get visible => spec.flag('visible', false);

  @override
  void modifyStats(StatSink s, BattleContext ctx) {
    spec.numMap('mult').forEach((k, v) {
      final id = statIdByName(k);
      if (id != null) s.mult(id, v);
    });
    spec.numMap('add').forEach((k, v) {
      final id = statIdByName(k);
      if (id != null) s.add(id, v);
    });
  }
}

/// `perSec` HP per second (default 8), up to max HP.
class Regen extends KeywordInstance {
  Regen(super.spec);

  @override
  void onTick(BattleContext ctx, double dt) {
    if (!unit.alive) return;
    unit.hp = (unit.hp + spec.number('perSec', 8) * dt).clamp(0.0, unit.maxHp);
  }
}

/// Active. The next hit within `window` s (default 2.5) deals ×`mult`
/// (default 1.8). Cooldown default 7 s.
class Smash extends ActiveKeyword {
  Smash(super.spec);

  @override
  double get cooldown => spec.number('cooldown', 7);

  double armed = 0;

  @override
  void cast(BattleContext ctx) => armed = spec.number('window', 2.5);

  @override
  void onTick(BattleContext ctx, double dt) {
    if (armed > 0) armed -= dt;
    super.onTick(ctx, dt);
  }

  @override
  void onBeforeHit(HitContext h, BattleContext ctx) {
    if (armed > 0 && identical(h.attacker, unit)) {
      h.damage *= spec.number('mult', 1.8);
      armed = 0;
      ctx.emit(KeywordTriggered(ctx.time, unit, id));
    }
  }
}

/// Active. When an opponent is within `range` radii (default 3), takes
/// `amount` spin (default 4) and keeps `keep` of it (default 0.7).
class SpinSteal extends ActiveKeyword {
  SpinSteal(super.spec);

  @override
  double get cooldown => spec.number('cooldown', 8);

  @override
  bool canCast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    return o != null && o.pos.distanceTo(unit.pos) <= unit.radius * spec.number('range', 3);
  }

  @override
  void cast(BattleContext ctx) {
    final o = ctx.nearestOpponent(unit);
    if (o == null) return;
    final take = spec.number('amount', 4).clamp(0.0, o.spin);
    o.spin -= take;
    unit.spin = (unit.spin + take * spec.number('keep', 0.7)).clamp(0.0, unit.maxSpin);
  }
}

/// Active. Hasted for `seconds` (default 2.5). Cooldown default 9 s.
class Haste extends ActiveKeyword {
  Haste(super.spec);

  @override
  double get cooldown => spec.number('cooldown', 9);

  @override
  void cast(BattleContext ctx) =>
      ctx.applyStatus(unit, 'hasted', spec.number('seconds', 2.5), source: unit);
}

/// Active. The next hit within `window` s (default 3) puts `status`
/// (default stunned) on the target for `seconds` (default 0.8).
class Jolt extends ActiveKeyword {
  Jolt(super.spec);

  @override
  double get cooldown => spec.number('cooldown', 10);

  double armed = 0;

  @override
  void cast(BattleContext ctx) => armed = spec.number('window', 3);

  @override
  void onTick(BattleContext ctx, double dt) {
    if (armed > 0) armed -= dt;
    super.onTick(ctx, dt);
  }

  @override
  void onBeforeHit(HitContext h, BattleContext ctx) {
    if (armed > 0 && identical(h.attacker, unit)) {
      h.applyToDefender[spec.str('status', 'stunned')] = spec.number('seconds', 0.8);
      armed = 0;
    }
  }
}

/// An aura: changes stats while it lasts. Params:
/// - `target`: `self`, `allies`, `enemies` or `all` (default `enemies`).
/// - `radius`: reach in bey radii from this bey (default 4; 0 = the whole
///   stadium). Self is always in reach.
/// - `mult` {stat: factor} and/or `add` {stat: value}, as in `stat_mod`.
///   Below 1 / negative is a debuff, above 1 / positive a buff.
///
/// Example: `{"id": "aura", "params": {"target": "enemies", "radius": 4,
/// "mult": {"defense": 0.85}}}`.
class Aura extends KeywordInstance {
  Aura(super.spec);

  String get target => spec.str('target', 'enemies');
  bool get _self => target == 'self' || target == 'allies' || target == 'all';

  @override
  bool get affectsOthers => target != 'self';

  /// Reach in mm (0 = everywhere), for the battle view's ring.
  double get reachMm => spec.number('radius', 4) * unit.radius;

  void _apply(StatSink s) {
    spec.numMap('mult').forEach((k, v) {
      final id = statIdByName(k);
      if (id != null) s.mult(id, v);
    });
    spec.numMap('add').forEach((k, v) {
      final id = statIdByName(k);
      if (id != null) s.add(id, v);
    });
  }

  @override
  void modifyStats(StatSink s, BattleContext ctx) {
    if (_self && unit.alive) _apply(s);
  }

  @override
  void modifyOther(BeyUnit target, StatSink s, BattleContext ctx) {
    if (!unit.alive || unit.isSilenced) return;
    final t = this.target;
    final ally = target.side == unit.side;
    final ok = t == 'all' || (t == 'allies' && ally) || (t == 'enemies' && !ally);
    if (!ok) return;
    final reach = reachMm;
    if (reach > 0 && target.pos.distanceTo(unit.pos) > reach + target.radius) return;
    _apply(s);
  }
}
