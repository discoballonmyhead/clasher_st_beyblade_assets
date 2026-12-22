import 'dart:math' as math;

import '../config/arena_config.dart';
import '../core/rng.dart';
import '../core/vec2.dart';
import '../mechanics/builtin_keywords.dart';
import '../mechanics/keyword.dart';
import '../mechanics/keyword_spec.dart';
import '../mechanics/status.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stadium/stadium.dart';
import '../stats/stat_sheet.dart';
import 'events.dart';
import 'path_tools.dart';
import 'resolver.dart';
import 'unit.dart';
import 'zones.dart';

// =============================================================================
// ONE ROUND
// Fixed-step simulation of the active beys until one side has nobody left.
// Pure Dart; renderers read [units] and drain [takeEvents] every frame.
// =============================================================================

/// What to launch for one side in a round.
/// How a bey is launched: the RPM (from the minigame swipe, the
/// simulator's selector or the CPU) and where it is dropped (stadium mm;
/// null = its usual spawn point).
class LaunchInput {
  const LaunchInput({required this.rpm, this.dropAt});
  final double rpm;
  final Vec2? dropAt;
}

/// More beys waiting to join a side mid-battle: the rest of the player's
/// team, a rival's deck, or a minion horde drawn from a pool.
class Reinforcements {
  Reinforcements({
    List<RoundEntry> entries = const [],
    this.pool = const [],
    int poolCount = 0,
    this.maxOnField = 1,
    this.interval = 0,
    this.statScale = (1.0, 1.0),
    this.scale = 1,
    this.needsLaunch = false,
    this.role,
  })  : _fixed = List.of(entries),
        _poolLeft = pool.isEmpty ? 0 : poolCount;

  /// Builds a pooled minion is drawn from (at random, from the seed).
  final List<BeyBuild> pool;

  /// How many of this side may be on the field at once.
  final int maxOnField;

  /// Battle seconds between two spawns (0 = all free places at once).
  final double interval;

  /// Pooled minions: stat multiplier range (min, max) and size.
  final (double, double) statScale;
  final double scale;

  /// The player's beys: the battle pauses ([ArenaBattle.awaitingLaunchSide])
  /// until the launch minigame gives [ArenaBattle.provideLaunch].
  final bool needsLaunch;

  /// Role given to pooled minions (`minion`).
  final String? role;

  final List<RoundEntry> _fixed;
  int _poolLeft;
  double lastSpawn = -1e9;

  /// Beys still waiting.
  int get remaining => _fixed.length + _poolLeft;
  bool get isEmpty => remaining == 0;

  /// The next fixed entry (its build), if any.
  RoundEntry? get next => _fixed.isEmpty ? null : _fixed.first;

  RoundEntry take(ArenaRng rng) {
    if (_fixed.isNotEmpty) return _fixed.removeAt(0);
    _poolLeft--;
    final b = pool[rng.nextInt(pool.length)];
    final s = statScale.$1 >= statScale.$2
        ? statScale.$1
        : rng.range(statScale.$1, statScale.$2);
    return RoundEntry(
      build: b.copyWith(
          statScale: b.statScale * s,
          scale: b.scale * scale,
          role: role ?? b.role),
      slot: 0,
    );
  }
}

class RoundEntry {
  const RoundEntry(
      {required this.build,
      required this.slot,
      this.hp,
      this.spin,
      this.launch});
  final BeyBuild build;
  final int slot;

  /// Carried HP from an earlier round (null = full).
  final double? hp;

  /// Carried spin when relaunches don't restore it (null = full).
  final double? spin;

  /// Launch RPM and drop point (null = full spin at the spawn point).
  final LaunchInput? launch;
}

class ArenaBattle implements BattleContext {
  ArenaBattle({
    required this.config,
    required this.stadium,
    required List<RoundEntry> sideA,
    required List<RoundEntry> sideB,
    required int seed,
    this.round = 1,
    Set<int> aiSides = const {1},
    Map<int, Reinforcements> reinforcements = const {},
    double? timeLimit,
    this.auraLoadout = const {},
    this.auraLevels = const {},
  })  : rng = ArenaRng(seed),
        _ai = Set.of(aiSides),
        reinforcements = Map.of(reinforcements),
        _timeLimit = timeLimit {
    registerBuiltinKeywords();
    final resolver = BeyResolver(config);
    final spawns = stadium.spawns;
    var n = 0;
    for (final (side, entries) in [(0, sideA), (1, sideB)]) {
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        final r = resolver.resolve(e.build);
        final spawn = _dropPoint(e.launch?.dropAt) ??
            spawns[(side + 2 * i) % spawns.length];
        final u = _makeUnit(r, side, e.slot, spawn, e.hp);
        final launch = e.launch;
        if (launch != null) {
          final lc = config.launch;
          u.spin = u.maxSpin * lc.spinShare(launch.rpm);
          u.launchPower = lc.power(launch.rpm);
          u.launchRpm = lc.clampRpm(launch.rpm);
        }
        if (e.spin != null) u.spin = e.spin!.clamp(1.0, u.spin);
        n++;
        _units.add(u);
        for (final k in r.keywords) {
          _attach(u, k);
        }
      }
    }
    for (final u in _units) {
      _launch(u);
    }
    _refreshStats();
    for (final u in _units.toList()) {
      for (final k in u.keywords.toList()) {
        k.onRoundStart(this);
      }
    }
    emit(RoundStarted(0, round, List.unmodifiable(_units)));
    assert(n == _units.length);
  }

  @override
  final ArenaConfig config;
  @override
  final StadiumSpec stadium;
  @override
  final ArenaRng rng;
  final int round;
  final Set<int> _ai;

  final List<BeyUnit> _units = [];
  final List<ArenaEvent> _events = [];
  int _nextUid = 1;
  double _time = 0;
  bool _over = false;
  int? _winner;
  final Set<int> _dashRequests = {};
  final Map<int, double> _lastPairHit = {};

  @override
  double get time => _time;
  bool get isOver => _over;

  /// Beys waiting to join each side.
  final Map<int, Reinforcements> reinforcements;
  final double? _timeLimit;
  int? _awaitingLaunch;

  /// The side whose next bey waits for the launch minigame; the battle is
  /// paused (step does nothing) until [provideLaunch].
  int? get awaitingLaunchSide => _awaitingLaunch;

  /// Beys still waiting to join [side].
  int reserve(int side) => reinforcements[side]?.remaining ?? 0;

  /// Launches the waiting player's next bey.
  BeyUnit? provideLaunch(int side, LaunchInput input) {
    if (_awaitingLaunch != side) return null;
    final r = reinforcements[side];
    if (r == null || r.isEmpty) {
      _awaitingLaunch = null;
      return null;
    }
    _awaitingLaunch = null;
    r.lastSpawn = _time;
    return _spawnEntry(side, r.take(rng), launch: input);
  }

  /// Brings [e] into the battle now (a CPU launch unless [launch] is given)
  /// at the drop point, or at the free spot farthest from the other side.
  BeyUnit _spawnEntry(int side, RoundEntry e, {LaunchInput? launch}) {
    final r = BeyResolver(config).resolve(e.build);
    final lc = config.launch;
    final input = launch ??
        e.launch ??
        LaunchInput(
            rpm: (lc.cpuRpm[e.build.bit.archetype] ??
                    lc.cpuRpm[Archetype.unknown] ??
                    12500.0) +
                rng.range(-lc.cpuJitter, lc.cpuJitter));
    final radius = r.base[StatId.radiusMm] ?? config.physics.beyRadiusMm;
    final at = _dropPoint(input.dropAt) ?? _freeSpot(side, radius);
    final u = _makeUnit(r, side, e.slot, at, e.hp);
    u.spin = u.maxSpin * lc.spinShare(input.rpm);
    if (e.spin != null) u.spin = e.spin!.clamp(1.0, u.spin);
    u.launchPower = lc.power(input.rpm);
    u.launchRpm = lc.clampRpm(input.rpm);
    u.spawnedAt = _time;
    _units.add(u);
    for (final k in r.keywords) {
      _attach(u, k);
    }
    _launch(u);
    u.stats.beginTick();
    u.stats.recompute();
    for (final k in u.keywords.toList()) {
      k.onRoundStart(this);
    }
    emit(UnitSpawned(_time, u));
    return u;
  }

  /// A spot on the platform away from the other side (8 seeded tries).
  Vec2 _freeSpot(int side, double radius) {
    Vec2? best;
    var bestScore = -1.0;
    for (var i = 0; i < 8; i++) {
      final share = rng.range(0.5, 0.8);
      final dir = Vec2.polar(1, rng.range(0, 2 * math.pi));
      final p = dir * (stadium.rimAt(dir) * share);
      if (!stadium.onPlatform(p)) continue;
      var nearest = double.infinity;
      for (final u in alive) {
        final d = (u.pos - p).length - u.radius - radius;
        nearest = math.min(nearest, u.side == side ? d * 2 : d);
      }
      if (nearest > bestScore) {
        bestScore = nearest;
        best = p;
      }
    }
    return best ?? stadium.spawns[side % stadium.spawns.length];
  }

  void _reinforce() {
    for (final e in reinforcements.entries) {
      final side = e.key, r = e.value;
      if (r.isEmpty) continue;
      var onField = alive.where((u) => u.side == side).length;
      while (onField < r.maxOnField &&
          !r.isEmpty &&
          _time - r.lastSpawn >= r.interval) {
        if (r.needsLaunch) {
          if (onField == 0) _awaitingLaunch = side;
          break;
        }
        _spawnEntry(side, r.take(rng));
        r.lastSpawn = _time;
        onField++;
        if (r.interval > 0) break;
      }
    }
  }

  /// Winning side when over; null = double knock-out.
  int? get winnerSide => _winner;

  @override
  Iterable<BeyUnit> get units => _units;

  Iterable<BeyUnit> get alive => _units.where((u) => u.alive);

  /// Events since the last call.
  List<ArenaEvent> takeEvents() {
    final out = List<ArenaEvent>.of(_events);
    _events.clear();
    return out;
  }

  /// Player input: use the X-Dash for [side] at the next step. In the game
  /// mode it starts the time slow instead (first press wins).
  void requestDash(int side) => _dashRequests.add(side);

  // ── v5 game mode: time slow, gauges, drawn paths, auras ────────────────

  /// Aura ids each side carries (at most `game.maxAuras`) and their levels.
  final Map<int, List<String>> auraLoadout;
  final Map<int, Map<String, int>> auraLevels;

  int? _slowSide;
  double _slowLeft = 0;
  final Map<int, double> _gauge = {};
  final Map<int, double> _gaugeMax = {};
  final Map<int, List<Vec2>> _pendingPath = {};
  final List<(int, AuraDef)> _pendingAuras = [];
  final Map<int, Map<String, int>> _auraUsed = {};

  /// The side whose X-Dash slowed time, or null.
  int? get slowSide => _slowSide;
  bool get slowing => _slowSide != null;

  /// Real seconds left of the slow.
  double get slowLeft => _slowLeft;

  /// Speed the screen should run the battle at (1, or the slow factor).
  double get timeScale => slowing ? config.game.slowFactor : 1;

  double gaugeOf(int side) => _gauge[side] ?? 0;
  double gaugeMaxOf(int side) => _gaugeMax[side] ?? 0;

  /// The path a side drew in this slow (smoothed), if any.
  List<Vec2>? pendingPath(int side) => _pendingPath[side];

  /// Aura ids [side] can still fire this round.
  List<String> aurasLeft(int side) => [
        for (final id in auraLoadout[side] ?? const <String>[])
          if ((config.game.aura(id)?.charges ?? 0) >
              (_auraUsed[side]?[id] ?? 0))
            id,
      ];

  /// Draws [side]'s path for this slow: smoothed, cut to what the gauge pays
  /// for, starting at the bey. Returns the path (empty when refused). A new
  /// drawing replaces the last one and refunds it.
  List<Vec2> drawPath(int side, List<Vec2> raw) {
    if (!slowing || raw.length < 2) return const [];
    final g = config.game;
    final u = alive.where((x) => x.side == side).firstOrNull;
    if (u == null) return const [];
    final old = _pendingPath[side];
    if (old != null)
      _gauge[side] = gaugeOf(side) + PathTools.length(old) * g.gaugePerMm;
    final budget =
        g.gaugePerMm <= 0 ? double.infinity : gaugeOf(side) / g.gaugePerMm;
    final pts = PathTools.prepare(
      [u.pos, ...raw],
      minPointMm: g.pathMinPointMm,
      simplifyMm: g.pathSimplifyMm,
      minTurnRadiusMm: g.pathMinTurnRadiusMm,
      maxLengthMm: budget,
      maxRadiusMm: stadium.radiusMm * 0.95,
    );
    if (pts.isEmpty) {
      _pendingPath.remove(side);
      return const [];
    }
    _pendingPath[side] = pts;
    _gauge[side] =
        math.max(0, gaugeOf(side) - PathTools.length(pts) * g.gaugePerMm);
    return pts;
  }

  /// Fires one of [side]'s auras during the slow; it lands when time runs
  /// again. False when not slowing, not carried or used up.
  bool fireAura(int side, String auraId) {
    if (!slowing) return false;
    final def = config.game.aura(auraId);
    if (def == null || !aurasLeft(side).contains(auraId)) return false;
    final used = _auraUsed.putIfAbsent(side, () => {});
    used[auraId] = (used[auraId] ?? 0) + 1;
    _pendingAuras.add((side, def));
    return true;
  }

  void _startSlow(int side) {
    final g = config.game;
    _slowSide = side;
    _slowLeft = g.slowSeconds;
    _pendingPath.clear();
    _pendingAuras.clear();
    for (final s in const [0, 1]) {
      final v = s == side ? g.firstGauge : g.secondGauge;
      _gauge[s] = v;
      _gaugeMax[s] = v;
    }
    emit(TimeSlowStarted(_time, side));
    for (final s in _ai) {
      _cpuSlowTurn(s);
    }
  }

  void _endSlow() {
    final side = _slowSide!;
    _slowSide = null;
    _slowLeft = 0;
    final g = config.game;
    _pendingPath.forEach((s, pts) {
      final u = alive.where((x) => x.side == s).firstOrNull;
      if (u == null) return;
      u.path = pts;
      u.pathDone = 0;
      u.pathLeft = g.pathMaxSeconds;
      u.breakoutLeft = 0;
      u.xtremeTime = 0;
    });
    _pendingPath.clear();
    for (final (s, def) in _pendingAuras) {
      final level = auraLevels[s]?[def.id] ?? 1;
      final targets = [
        for (final u in alive)
          if ((def.target != AuraTarget.opponent && u.side == s) ||
              (def.target != AuraTarget.self && u.side != s))
            u,
      ];
      for (final u in targets) {
        final secs = def.secondsAt(level);
        switch (def.effect) {
          case AuraEffect.stun:
            u.frozenLeft = math.max(u.frozenLeft, secs);
          case AuraEffect.slow:
            u.speedScale = 1 - def.powerAt(level);
            u.speedLeft = secs;
          case AuraEffect.haste:
            u.speedScale = 1 + def.powerAt(level);
            u.speedLeft = secs;
        }
      }
      emit(AuraFired(_time, s, def.id, targets));
    }
    _pendingAuras.clear();
    emit(TimeSlowEnded(_time, side));
  }

  /// The CPU's turn in a slow: a curved path toward the opponent and maybe
  /// an aura (opponent-targeted first).
  void _cpuSlowTurn(int side) {
    final g = config.game;
    final u = alive.where((x) => x.side == side).firstOrNull;
    final foe = u == null ? null : nearestOpponent(u);
    if (u == null || foe == null) return;
    if (rng.chance(g.cpuPathChance)) {
      final mid = (u.pos + foe.pos) * 0.5;
      final off = (foe.pos - u.pos).perp.normalized *
          (rng.range(-1, 1) * stadium.radiusMm * 0.3);
      final ctrl = mid + off;
      final raw = <Vec2>[
        for (var i = 1; i <= 12; i++)
          () {
            final t = i / 12;
            return u.pos * ((1 - t) * (1 - t)) +
                ctrl * (2 * t * (1 - t)) +
                foe.pos * (t * t);
          }(),
      ];
      drawPath(side, raw);
    }
    final left = aurasLeft(side);
    if (left.isNotEmpty && rng.chance(g.cpuAuraChance)) {
      final offensive = left
          .where((id) => config.game.aura(id)?.target == AuraTarget.opponent)
          .toList();
      fireAura(side, offensive.isNotEmpty ? offensive.first : left.first);
    }
  }

  /// X-Dash meter for the side's first living unit (0..1).
  double dashChargeOf(int side) {
    for (final u in alive) {
      if (u.side == side) return u.dashCharge;
    }
    return 0;
  }

  // ── setup ────────────────────────────────────────────────────────────────

  BeyUnit _makeUnit(ResolvedBey r, int side, int slot, Vec2 spawn, double? hp,
      {String? label, int? rootUid, Map<StatId, double> mult = const {}}) {
    final base = Map<StatId, double>.of(r.base);
    mult.forEach((k, v) => base[k] = (base[k] ?? 0) * v);
    final stats = StatSheet(base);
    final b = r.build;
    final u = BeyUnit(
      uid: _nextUid++,
      side: side,
      slot: slot,
      build: b,
      stats: stats,
      movement: b.bit.archetype,
      spinDir: b.spin == SpinDir.unknown ? SpinDir.right : b.spin,
      hp: math.min(hp ?? stats[StatId.maxHp], stats[StatId.maxHp]),
      spin: stats[StatId.maxSpin],
      pos: spawn,
      label: label,
      rootUid: rootUid,
    );
    return u;
  }

  /// A chosen drop point, if it is on the platform and not too near the
  /// rail; else null (the usual spawn point is used).
  Vec2? _dropPoint(Vec2? p) {
    if (p == null) return null;
    final max = stadium.rimAt(p) * config.launch.dropMaxRadius;
    final q = p.length > max ? p.normalized * max : p;
    return stadium.onPlatform(q) ? q : null;
  }

  void _launch(BeyUnit u) {
    final toCentre = u.pos.length > 1e-6
        ? (-u.pos).normalized
        : Vec2.polar(1, rng.range(0, 2 * math.pi));
    final aim = toCentre.rotate(rng.range(-0.6, 0.6));
    u.vel =
        aim * config.physics.launchSpeed * rng.range(0.8, 1.1) * u.launchPower;
    u.driveAngle = u.vel.angle;
    u.launchSpin = u.spin;
    u.breakoutCooldown = rng.range(0.3, 1.2);
  }

  /// Roughly normal noise (mean 0, sd 1) from four uniform rolls.
  double _gauss() =>
      (rng.nextDouble() +
          rng.nextDouble() +
          rng.nextDouble() +
          rng.nextDouble() -
          2) *
      1.7320508;

  KeywordInstance? _attach(BeyUnit u, KeywordSpec spec) {
    final k = KeywordRegistry.instance.create(spec);
    if (k == null) return null;
    k.unit = u;
    u.keywords.add(k);
    k.onAttach(this);
    return k;
  }

  @override
  KeywordInstance? attachKeyword(BeyUnit unit, KeywordSpec spec) =>
      _attach(unit, spec);

  // ── context API ──────────────────────────────────────────────────────────

  @override
  void emit(ArenaEvent e) => _events.add(e);

  @override
  Iterable<BeyUnit> opponentsOf(BeyUnit u) =>
      _units.where((o) => o.alive && o.side != u.side);

  @override
  BeyUnit? nearestOpponent(BeyUnit u) {
    BeyUnit? best;
    var d = double.infinity;
    for (final o in opponentsOf(u)) {
      final dd = (o.pos - u.pos).length2;
      if (dd < d) {
        d = dd;
        best = o;
      }
    }
    return best;
  }

  @override
  void applyStatus(BeyUnit target, String statusId, double seconds,
      {BeyUnit? source, int stacks = 1}) {
    final def = StatusRegistry.instance[statusId];
    if (def == null || !target.alive || seconds <= 0) return;
    final existing =
        target.statuses.where((s) => s.def.id == statusId).firstOrNull;
    if (existing == null) {
      target.statuses.add(StatusInstance(def, seconds,
          stacks: stacks.clamp(1, def.maxStacks), sourceUid: source?.uid));
    } else {
      switch (def.stackMode) {
        case StackMode.refresh:
          existing.remaining = seconds;
        case StackMode.stack:
          existing.stacks = (existing.stacks + stacks).clamp(1, def.maxStacks);
          existing.remaining = seconds;
        case StackMode.longest:
          existing.remaining = math.max(existing.remaining, seconds);
      }
    }
    // A zone or trail renews its status every step: log the first only.
    if (existing == null) emit(StatusApplied(_time, target, statusId, seconds));
  }

  /// Patches on the floor right now.
  final List<FloorZone> zones = [];
  static const _maxZones = 60;

  @override
  void addZone(FloorZone z) {
    if (zones.length >= _maxZones) zones.removeAt(0);
    zones.add(z);
  }

  @override
  bool isFree(Vec2 p, double radius) =>
      stadium.onPlatform(p) &&
      !stadium.barriers.any((b) => b.contains(p)) &&
      !stadium.grid
          .near(p, radius)
          .any((i) => (stadium.colliders[i].closest(p) - p).length < radius);

  void _tickZones(double dt) {
    if (zones.isEmpty) return;
    for (final z in zones) {
      z.left -= dt;
      final f = z.follow;
      if (f != null) {
        if (!f.alive) z.left = 0;
        z.pos = f.pos;
      }
      if (z.left <= 0) continue;
      for (final u in _units) {
        if (!z.affects(u) || u.isIntangible) continue;
        if (z.statusId != null) {
          applyStatus(u, z.statusId!, z.statusSeconds, source: z.owner);
        }
        if (z.pull != 0 && u.xtremeTime <= 0) {
          final d = z.pos - u.pos;
          if (d.length > 1) u.vel = u.vel + d.normalized * (z.pull * dt);
        }
        if (z.spinPerSec > 0) u.spin = math.max(0, u.spin - z.spinPerSec * dt);
        if (z.damagePerSec > 0) {
          dealDamage(u, z.damagePerSec * dt, source: z.owner, cause: z.kind);
        }
      }
    }
    zones.removeWhere((z) => z.left <= 0);
  }

  @override
  void dealDamage(BeyUnit target, double amount,
      {BeyUnit? source, bool pierce = false, String? cause}) {
    if (!target.alive || amount <= 0) return;
    final guard = pierce ? 0.0 : _guard(target);
    target.hp -= amount * (1 - guard) * target.stats[StatId.damageTaken];
    if (target.hp <= 0) _knockOut(target, KoReason.burst, by: source);
  }

  @override
  List<BeyUnit> split(BeyUnit unit, List<SplitChild> children) {
    if (!unit.alive) return const [];
    final resolved = ResolvedBey(unit.build, {
      for (final id in StatId.values) id: unit.stats.base(id),
    }, const [], const []);
    final side =
        unit.vel.length > 1 ? unit.vel.normalized.perp : const Vec2(0, 1);
    final out = <BeyUnit>[];
    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final offset = side * (unit.radius * (i == 0 ? 1.1 : -1.1));
      final child = _makeUnit(
          resolved, unit.side, unit.slot, unit.pos + offset, null,
          label: '${unit.name} ${c.label ?? (i + 1)}',
          rootUid: unit.rootUid,
          mult: c.multipliers);
      child.hp = math.max(1, unit.hp * c.hpShare);
      child.spin = math.min(unit.spin, child.stats[StatId.maxSpin]);
      child.launchSpin = unit.launchSpin;
      child.vel = unit.vel + offset.normalized * 350;
      child.driveAngle = unit.driveAngle + (i == 0 ? 0.6 : -0.6);
      child.dashCharge = unit.dashCharge;
      for (final k in unit.keywords) {
        if (k.inheritOnSplit) _attach(child, k.spec);
      }
      for (final s in unit.statuses) {
        child.statuses.add(StatusInstance(s.def, s.remaining,
            stacks: s.stacks, sourceUid: s.sourceUid));
      }
      out.add(child);
    }
    unit.alive = false;
    unit.replaced = true;
    _units.addAll(out);
    for (final c in out) {
      c.stats.beginTick();
      c.stats.recompute();
    }
    emit(UnitSplit(_time, unit, out));
    return out;
  }

  @override
  List<BeyUnit> splitInto(BeyUnit unit, List<BeyBuild> builds) {
    if (!unit.alive || builds.isEmpty) return const [];
    final resolver = BeyResolver(config);
    final side =
        unit.vel.length > 1 ? unit.vel.normalized.perp : const Vec2(0, 1);
    final share = unit.hpShare;
    final out = <BeyUnit>[];
    for (var i = 0; i < builds.length; i++) {
      final r = resolver.resolve(builds[i]);
      final offset = side * (unit.radius * (i.isEven ? 1.1 : -1.1));
      final child = _makeUnit(r, unit.side, unit.slot, unit.pos + offset, null,
          label: builds[i].name, rootUid: unit.rootUid);
      child.hp = math.max(1, child.maxHp * share);
      child.spin = math.min(unit.spin, child.maxSpin);
      child.launchSpin = unit.launchSpin;
      child.vel = unit.vel + offset.normalized * 350;
      child.driveAngle = unit.driveAngle + (i.isEven ? 0.6 : -0.6);
      child.dashCharge = unit.dashCharge;
      child.breakoutCooldown = rng.range(0.2, 0.8);
      for (final k in r.keywords) {
        if (k.id != 'split') _attach(child, k);
      }
      for (final s in unit.statuses) {
        child.statuses.add(StatusInstance(s.def, s.remaining,
            stacks: s.stacks, sourceUid: s.sourceUid));
      }
      out.add(child);
    }
    unit.alive = false;
    unit.replaced = true;
    _units.addAll(out);
    for (final c in out) {
      c.stats.beginTick();
      c.stats.recompute();
    }
    emit(UnitSplit(_time, unit, out));
    return out;
  }

  // ── step ─────────────────────────────────────────────────────────────────

  /// Advances one fixed step. Returns true while the round goes on.
  bool step() {
    if (_over) return false;
    if (_awaitingLaunch != null) return true; // paused for the launch minigame
    final dt = config.physics.dt;
    _time += dt;
    if (_slowSide != null) {
      // Each step is dt / slowFactor real seconds of the slow.
      _slowLeft -= dt / math.max(1e-3, config.game.slowFactor);
      if (_slowLeft <= 0) _endSlow();
    }

    _refreshStats();
    for (final u in _units.toList()) {
      if (!u.alive) continue;
      for (final k in u.keywords.toList()) {
        k.onTick(this, dt);
      }
      if (u.alive) _tickStatuses(u, dt);
    }
    _tickZones(dt);
    _handleDashInputs();
    for (final u in _units) {
      if (u.alive) _move(u, dt);
    }
    _collide();
    for (final u in _units) {
      if (u.alive) _boundary(u);
    }
    _checkTime();
    _reinforce();
    _checkEnd();
    return !_over;
  }

  /// Runs to the end (for tests and servers). Returns the winning side.
  int? runToEnd({int maxSteps = 1 << 20}) {
    var n = 0;
    while (step() && n++ < maxSteps) {}
    return _winner;
  }

  void _refreshStats() {
    final auras = <KeywordInstance>[
      for (final u in _units)
        if (u.alive)
          for (final k in u.keywords)
            if (k.affectsOthers) k,
    ];
    for (final u in _units) {
      if (!u.alive) continue;
      u.stats.beginTick();
      for (final k in u.keywords) {
        k.modifyStats(u.stats, this);
      }
      for (final k in auras) {
        if (!identical(k.unit, u)) k.modifyOther(u, u.stats, this);
      }
      for (final s in u.statuses) {
        s.def.modify?.call(u.stats, s.stacks);
      }
      u.stats.recompute();
      if (u.hp > u.maxHp) u.hp = u.maxHp;
    }
  }

  void _tickStatuses(BeyUnit u, double dt) {
    var burn = 0.0;
    for (final s in u.statuses) {
      s.remaining -= dt;
      burn += s.def.damagePerSecPerStack * s.stacks * dt;
      if (s.def.regenPerSecPerStack > 0) {
        u.hp =
            math.min(u.maxHp, u.hp + s.def.regenPerSecPerStack * s.stacks * dt);
      }
    }
    u.statuses.removeWhere((s) => s.remaining <= 0);
    final regen = u.stats[StatId.regenPerSec];
    if (regen > 0) u.hp = math.min(u.maxHp, u.hp + regen * dt);
    if (burn > 0) dealDamage(u, burn, cause: 'burn');
  }

  void _handleDashInputs() {
    // AI sides dash when charged, now and then.
    for (final side in _ai) {
      final u = alive.where((x) => x.side == side).firstOrNull;
      if (u != null && u.dashCharge >= 1 && rng.chance(0.015))
        _dashRequests.add(side);
    }
    if (config.isGame) {
      // Game mode: the first press slows time; presses during a slow are
      // ignored (only one slow at a time).
      for (final side in _dashRequests) {
        if (slowing) break;
        final u = alive.where((x) => x.side == side).firstOrNull;
        if (u == null || u.dashCharge < 1 || !u.canDash) continue;
        u.dashCharge = 0;
        emit(XDashUsed(_time, u));
        _startSlow(side);
      }
      _dashRequests.clear();
      return;
    }
    for (final side in _dashRequests) {
      for (final u in alive.where((x) => x.side == side)) {
        if (u.dashCharge < 1 || !u.canDash) continue;
        u.dashCharge = 0;
        u.dashSeek = config.xtreme.dashSeekTime;
        emit(XDashUsed(_time, u));
      }
    }
    _dashRequests.clear();
  }

  double _norm(double v) => v / config.combat.statRef;

  double _guard(BeyUnit u) {
    final g = config.combat.guardMax *
            (_norm(u.stats[StatId.defense]).clamp(0.0, 1.5) / 1.5) *
            (0.5 + 0.5 * u.spinShare) +
        u.stats[StatId.guard];
    return g.clamp(0.0, 0.85);
  }

  double _ratio(double a, double d) {
    final c = config.combat;
    final r = math.pow((a + 1) / (d + 1), c.ratioExponent).toDouble();
    return r.clamp(c.ratioMin, c.ratioMax);
  }

  void _move(BeyUnit u, double dt) {
    final p = config.physics;
    final c = config.combat;
    final x = config.xtreme;

    // Spin drain (faster in sudden death).
    final sd = _time > config.match.suddenDeathAfter
        ? 1 +
            (_time - config.match.suddenDeathAfter) *
                config.match.suddenDeathDrainPerSec
        : 1.0;
    final relief = 1 -
        c.spinDrainStaminaRelief *
            (_norm(u.stats[StatId.stamina]).clamp(0.0, 1.5) / 1.5);
    final drain = c.spinDrainBase *
        (c.spinDrainByArchetype[u.movement] ?? 1) *
        relief *
        u.stats[StatId.spinDrain] *
        sd;
    u.spin -= drain * dt;
    if (u.spin <= 0) {
      u.spin = 0;
      _knockOut(u, KoReason.spin);
      return;
    }

    // X-Dash meter.
    u.dashCharge = math.min(
        1, u.dashCharge + x.dashChargePerSec * u.stats[StatId.dashCharge] * dt);

    var a = stadium.slopeAccel(u.pos, p.bowlPull,
        centerShare: p.centerShare,
        centerBoost: p.centerBoost,
        slant: p.slant);

    // Self-propulsion from the bit: it settles into an orbit in its spin
    // direction and now and then breaks out toward the rail. Aggression,
    // attack and unbalance decide how often; unbalance adds the randomness.
    // (Dash only matters on the rail.)
    if (u.canDrive) {
      final m = config.motion;
      final agg = u.stats[StatId.aggression].clamp(0.0, 1.5);
      final variance = u.stats[StatId.moveVariance].clamp(0.0, 1.5);
      final grip = u.stats[StatId.grip].clamp(0.0, 1.5);
      final rMax = stadium.rimAt(u.pos);
      final r = u.pos.length;
      final radial = r > 1e-6 ? u.pos / r : Vec2.polar(1, u.driveAngle);
      final tangent = radial.perp * u.spinDir.sign;

      if (u.breakoutLeft > 0) {
        u.breakoutLeft -= dt;
        if (u.spiralDir > 0 && r >= m.breakoutEndAt * rMax) u.breakoutLeft = 0;
        if (u.spiralDir < 0 && r <= config.spiral.inwardEndAt * rMax)
          u.breakoutLeft = 0;
        if (u.breakoutLeft <= 0) {
          u.breakoutCooldown =
              rng.range(m.breakoutCooldown.$1, m.breakoutCooldown.$2) *
                  (1.25 - 0.5 * agg.clamp(0.0, 1.0));
        }
      } else if (u.breakoutCooldown > 0) {
        u.breakoutCooldown -= dt;
      } else {
        // Spirals out (the old breakouts) and, v5, in; low attack rarely.
        final rate = (m.breakoutRate * (0.3 + 0.7 * variance) +
                config.spiral.idlePerSec) *
            _spiralFactor(u);
        if (rng.chance(rate * dt)) _startSpiral(u);
      }

      final sq = math.sqrt(dt);
      u.wander +=
          -u.wander * m.wanderPull * dt + _gauss() * m.wander * variance * sq;
      u.orbitDrift += -u.orbitDrift * m.wanderPull * dt +
          _gauss() * m.orbitDrift * variance * sq;
      final orbitShare = m.orbitMin +
          (m.orbitMax - m.orbitMin) *
              u.stats[StatId.orbitRadius].clamp(0.0, 1.0) +
          u.orbitDrift;
      final orbit = orbitShare.clamp(0.03, 0.95) * rMax;

      Vec2 heading;
      if (u.breakoutLeft > 0) {
        final ang = u.spiralDir > 0 ? m.breakoutAngle : config.spiral.angle;
        heading =
            tangent * math.cos(ang) + radial * (math.sin(ang) * u.spiralDir);
      } else {
        final e = ((orbit - r) / rMax * m.radialGain).clamp(-1.2, 1.2);
        heading = (tangent + radial * e).normalized;
      }
      heading = heading.rotate(u.wander);

      final seek = (p.seek[u.movement] ?? 0) * (0.5 + agg);
      final target = nearestOpponent(u);
      if (target != null && seek != 0 && u.breakoutLeft <= 0) {
        heading = (heading + (target.pos - u.pos).normalized * (seek * 0.5))
            .normalized;
      }
      u.driveAngle = heading.angle;

      final drive = m.driveBase *
          (m.driveFloor + m.driveByGrip * grip) *
          (0.25 + 0.75 * agg) *
          math.sqrt(u.spinShare) *
          u.stats[StatId.drive] *
          (u.breakoutLeft > 0 && u.spiralDir > 0 ? m.breakoutBoost : 1);
      a = a + heading * drive;
    }

    // Unbalanced blades and bits never run quite true.
    final unb = 0.5 * u.stats[StatId.bladeUnbalance] +
        0.5 * u.stats[StatId.moveVariance];
    if (unb > 0) {
      final k = config.motion.unbalanceWobble *
          unb.clamp(0.0, 1.5) *
          (0.3 + 0.7 * (1 - u.spinShare));
      a = a + Vec2.polar(k, rng.range(0, 2 * math.pi));
    }

    // Wobble at low spin.
    if (u.spinShare < p.wobbleBelow) {
      final k = (1 - u.spinShare / p.wobbleBelow) * p.wobbleAccel;
      a = a + Vec2.polar(k, rng.range(0, 2 * math.pi));
    }

    // Dash: steer to the Xtreme line.
    if (u.dashSeek > 0) {
      u.dashSeek -= dt;
      final target = _rail?.closest(u.pos).point;
      if (target != null) {
        final want = (target - u.pos).normalized * x.dashSpeed;
        u.vel = u.vel + (want - u.vel) * math.min(1, 8 * dt);
      }
    }

    // Tip friction and air drag.
    final speed = u.vel.length;
    if (speed > 0) {
      final fg = config.motion.frictionByGrip;
      final mu = (p.friction[u.movement] ?? 200) *
          u.stats[StatId.friction] *
          (1 - fg / 2 + fg * u.stats[StatId.grip].clamp(0.0, 1.5));
      final fr = math.min(speed / dt, mu);
      a = a - u.vel / speed * fr;
      a = a - u.vel * (p.airDrag * speed);
    }

    u.vel = (u.vel + a * dt).clampLength(p.maxSpeed);

    // v5 game mode: a drawn path overrides the drive.
    if (u.onPath) _followPath(u, dt);

    // The rail lies on the platform: touching it may catch the bey, which
    // then rides along it until it lets go.
    if (u.hotLeft > 0) u.hotLeft -= dt;
    if (u.railPause > 0) u.railPause -= dt;
    final rail = _rail;
    if (rail != null) {
      if (u.xtremeTime > 0) {
        _ride(u, rail, dt);
      } else {
        final hit = rail.near(u.pos, x.grabReachMm + rail.widthMm / 2);
        if (hit != null && !u.wasInXtreme && u.railPause <= 0) _tryGrab(u, rail, hit);
        u.wasInXtreme = hit != null;
      }
    }

    // v5 game mode auras: a stun holds it still, slow/haste scale speed.
    var step = u.vel * dt;
    if (u.frozenLeft > 0) {
      u.frozenLeft -= dt;
      u.vel = Vec2.zero;
      step = Vec2.zero;
    } else if (u.speedLeft > 0) {
      u.speedLeft -= dt;
      step = step * u.speedScale;
      if (u.speedLeft <= 0) u.speedScale = 1;
    }
    u.pos = u.pos + step;
    u.angle += u.spinDir.sign * (8 + 40 * u.spinShare) * dt;
  }

  /// Spiral chance multiplier: the supporting coefficient × attack^exp ×
  /// aggression × spin (low attack, low aggression or low spin: rare).
  double _spiralFactor(BeyUnit u) {
    final s = config.spiral;
    final atk = _norm(u.stats[StatId.attack]).clamp(0.0, 1.5);
    final agg = u.stats[StatId.aggression].clamp(0.0, 1.5);
    return s.support *
        math.pow(atk, s.attackExponent).toDouble() *
        (0.4 + 0.6 * agg) *
        (0.4 + 0.6 * u.spinShare);
  }

  void _startSpiral(BeyUnit u) {
    final s = config.spiral;
    u.spiralDir = rng.chance(s.inwardShare) ? -1 : 1;
    final range = u.spiralDir > 0 ? config.motion.breakoutTime : s.time;
    u.breakoutLeft = rng.range(range.$1, range.$2);
  }

  /// A contact (bey or wall) may start a spiral, cooldown or not.
  void _contactSpiral(BeyUnit u, double base) {
    if (!u.alive ||
        u.breakoutLeft > 0 ||
        u.xtremeTime > 0 ||
        u.onPath ||
        !u.canDrive) return;
    if (rng.chance((base * _spiralFactor(u)).clamp(0.0, 0.95))) _startSpiral(u);
  }

  /// Steers along the drawn path at the path speed (lookahead point).
  void _followPath(BeyUnit u, double dt) {
    final g = config.game;
    final pts = u.path!;
    u.pathLeft -= dt;
    final target = _pathPoint(pts, u.pathDone + g.pathLookaheadMm);
    final to = target - u.pos;
    final dist = to.length;
    if (dist < 1e-6 || u.pathDone >= _pathLength(pts)) {
      u.path = null;
      u.pathLeft = 0;
      return;
    }
    final want = to / dist * (g.pathSpeed * (0.5 + 0.5 * u.spinShare));
    u.vel = u.vel + (want - u.vel) * math.min(1, 10 * dt);
    u.pathDone += u.vel.length * dt;
    if (u.pathLeft <= 0) {
      u.path = null;
      u.pathLeft = 0;
    }
  }

  static double _pathLength(List<Vec2> pts) {
    var l = 0.0;
    for (var i = 1; i < pts.length; i++) {
      l += (pts[i] - pts[i - 1]).length;
    }
    return l;
  }

  static Vec2 _pathPoint(List<Vec2> pts, double at) {
    var left = at;
    for (var i = 1; i < pts.length; i++) {
      final seg = (pts[i] - pts[i - 1]).length;
      if (left <= seg && seg > 0)
        return pts[i - 1] + (pts[i] - pts[i - 1]) * (left / seg);
      left -= seg;
    }
    return pts.last;
  }

  late final RailPath? _rail = stadium.railOr(config.xtreme.railShare);

  /// One step along the rail: fast, drawn onto its line, until the time is
  /// up or the rail turns away and throws the bey at the middle.
  void _ride(BeyUnit u, RailPath rail, double dt) {
    final x = config.xtreme;
    u.xtremeTime -= dt;
    final hit = rail.near(u.pos, u.radius * 2);
    if (hit == null) {
      _leaveRail(u); // knocked off it
      return;
    }
    final dashNorm =
        (u.stats[StatId.dash] / config.physics.dashRef).clamp(0.0, 1.5);
    final speed = x.boostSpeed * (0.85 + 0.3 * dashNorm);
    final along = rail.tangentAt(hit.at) * u.xtremeSign;
    final inward = (-u.pos).normalized;
    if (rail.exitsAt(hit.at + u.xtremeSign * speed * dt, u.xtremeSign,
        x.exitRadiusMm)) {
      final side = along.cross(inward) >= 0 ? 1.0 : -1.0;
      final toCentre = math.acos(along.dot(inward).clamp(-1.0, 1.0));
      u.vel = along.rotate(side * math.min(x.exitAngle, toCentre)) * speed;
      _leaveRail(u);
      return;
    }
    if (u.xtremeTime <= 0) {
      // The rail lets go toward the middle.
      final dir = (along * math.cos(x.releaseAngle) +
              inward * math.sin(x.releaseAngle))
          .normalized;
      u.vel = dir * (x.boostSpeed * x.releaseSpeed);
      _leaveRail(u);
      return;
    }
    final off = (u.pos - hit.point) * math.max(0, 1 - x.railHold * dt);
    final next = rail.pointAt(hit.at + u.xtremeSign * speed * dt) + off;
    u.vel = ((next - u.pos) / dt).clampLength(speed * 1.3);
    u.wasInXtreme = true;
  }

  void _leaveRail(BeyUnit u) {
    u.xtremeTime = 0;
    u.hotLeft = config.xtreme.hotSeconds;
    u.railPause = config.xtreme.regrabDelay;
  }

  void _tryGrab(BeyUnit u, RailPath rail, RailHit hit) {
    final x = config.xtreme;
    if (rail.bendAt(hit.at) < -1 / x.exitRadiusMm) return; // the notch
    final t = rail.tangentAt(hit.at);
    final along = u.vel.dot(t);
    final fromDash = u.dashSeek > 0;
    final chance = (x.grabBase +
            x.grabPerDash *
                (u.stats[StatId.dash] / config.physics.dashRef)
                    .clamp(0.0, 1.5) +
            u.stats[StatId.xtremeGrab])
        .clamp(0.0, 0.95);
    if (u.onPath || u.frozenLeft > 0) return;
    if (fromDash || (along.abs() >= x.minSpeed && rng.chance(chance))) {
      u.xtremeTime = x.maxDuration;
      u.xtremeSign = along >= 0 ? 1 : -1;
      u.dashSeek = 0;
      emit(XtremeGrab(_time, u, fromDash: fromDash));
    }
  }

  void _boundary(BeyUnit u) {
    // Platform walls and barriers near the bey (grid lookup).
    for (final i in stadium.grid.near(u.pos, u.radius)) {
      final c = stadium.colliders[i].closest(u.pos);
      final d = u.pos - c;
      final dist = d.length;
      if (dist >= u.radius || dist < 1e-9) continue;
      final owner = stadium.colliderOwner[i];
      final Vec2 n;
      final double e;
      if (owner < 0) {
        // Off the platform the wall pushes the other way.
        n = stadium.onPlatform(u.pos) ? d / dist : -(d / dist);
        e = config.physics.wallRestitution;
      } else {
        n = stadium.barriers[owner].contains(u.pos) ? -(d / dist) : d / dist;
        e = stadium.barrierRestitution;
      }
      u.pos = c + n * u.radius;
      final vn = u.vel.dot(n);
      if (vn < 0 && u.xtremeTime > 0) {
        u.vel = u.vel - n * vn; // the rail guides it along the wall
      } else if (vn < 0) {
        u.vel = u.vel - n * ((1 + e) * vn);
        if (-vn > 600) emit(WallHit(_time, u, -vn));
        if (-vn > 200) {
          _contactSpiral(u, config.spiral.onWall);
          for (final k in u.keywords) {
            k.onWall(this, n, -vn);
          }
        }
      }
    }
    if (stadium.obstructions.isNotEmpty) _obstructions(u);
    if (stadium.onPlatform(u.pos)) {
      u.pocketRolled = false;
      return;
    }
    final pocket = stadium.pocketAt(u.pos);
    final edge = stadium.platform.closestOnOutline(u.pos);
    final over = u.pos - edge;
    final inward =
        over.length > 1e-6 ? -over.normalized : (-edge).normalized;
    if (pocket == null ||
        u.xtremeTime > 0 ||
        -u.vel.dot(inward) < config.xtreme.pocketMinSpeed && !u.pocketRolled) {
      // No pocket here, held by the rail, or too slow to get over the lip:
      // back onto the platform.
      u.pos = edge + inward * (u.radius * 0.5);
      final vn = u.vel.dot(inward);
      if (vn < 0) u.vel = u.vel - inward * (1.5 * vn);
      return;
    }
    if (!u.pocketRolled) {
      u.pocketRolled = true;
      final x = config.xtreme;
      // Unbalanced ratchets wobble their way back out more often.
      final chance = x.reentryBase +
          x.reentryPerBurstRes *
              _norm(u.stats[StatId.burstRes]).clamp(0.0, 1.0) +
          config.contact.pocketEscapeChance *
              u.stats[StatId.pocketEscape].clamp(0.0, 1.0);
      if (u.xtremeTime <= 0 && rng.chance(chance)) {
        u.pos = edge + inward * (u.radius * 1.2);
        u.vel = inward * (u.vel.length * 0.4);
        emit(PocketSaved(_time, u));
        return;
      }
    }
    _knockOut(
        u, pocket.kind == PocketKind.xtreme ? KoReason.xtreme : KoReason.over);
  }

  /// Moving and still obstructions: the bey is tested against each shape
  /// in the shape's rest position (one inverse transform), so a moving
  /// obstruction costs the same as a still one.
  void _obstructions(BeyUnit u) {
    for (final o in stadium.obstructions) {
      final pose = o.poseAt(_time);
      final q = o.toRest(u.pos, pose);
      if ((q - o.centre).length > o.boundRadius + u.radius) continue;
      final inside = o.shape.contains(q);
      Vec2? best;
      var bestD = double.infinity;
      for (final e in o.edges) {
        final c = e.closest(q);
        final dd = (q - c).length;
        if (dd < bestD) {
          bestD = dd;
          best = c;
        }
      }
      if (best == null || (!inside && bestD >= u.radius) || bestD < 1e-9)
        continue;
      final nRest = inside ? (best - q) / bestD : (q - best) / bestD;
      final n = nRest.rotate(pose.angle);
      final cWorld = o.toWorld(best, pose);
      u.pos = cWorld + n * u.radius;
      final surface = o.surfaceVelocity(cWorld, pose);
      final vn = (u.vel - surface).dot(n);
      if (vn < 0) {
        u.vel = u.vel - n * ((1 + o.restitution) * vn);
        if (-vn > 600) emit(WallHit(_time, u, -vn));
        if (o.damage > 0 && -vn > 400) {
          dealDamage(u, o.damage * (-vn / 1000), cause: 'obstruction');
        }
      }
    }
  }

  void _collide() {
    final list = _units.where((u) => u.alive).toList();
    if (list.length > 16) {
      _collideGrid(list);
      return;
    }
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        _pair(list[i], list[j]);
      }
    }
  }

  /// Many beys (hordes): only pairs in neighbouring cells are tested.
  void _collideGrid(List<BeyUnit> list) {
    var maxR = 1.0;
    for (final u in list) {
      maxR = math.max(maxR, u.radius);
    }
    final cell = 2 * maxR;
    int key(int x, int y) => (x + 32768) * 65536 + (y + 32768);
    final cells = <int, List<int>>{};
    final cx = List<int>.filled(list.length, 0),
        cy = List<int>.filled(list.length, 0);
    for (var i = 0; i < list.length; i++) {
      cx[i] = (list[i].pos.x / cell).floor();
      cy[i] = (list[i].pos.y / cell).floor();
      (cells[key(cx[i], cy[i])] ??= <int>[]).add(i);
    }
    for (var i = 0; i < list.length; i++) {
      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          final bucket = cells[key(cx[i] + dx, cy[i] + dy)];
          if (bucket == null) continue;
          for (final j in bucket) {
            if (j > i) _pair(list[i], list[j]);
          }
        }
      }
    }
  }

  void _pair(BeyUnit a, BeyUnit b) {
    if (!a.alive || !b.alive) return;
    if (a.isIntangible || b.isIntangible) return;
    final d = b.pos - a.pos;
    final dist = d.length;
    final minD = a.radius + b.radius;
    if (dist >= minD || dist < 1e-9) return;
    var n = d / dist;
    final ma = a.massKg, mb = b.massKg;
    final overlap = minD - dist;
    a.pos = a.pos - n * (overlap * mb / (ma + mb));
    b.pos = b.pos + n * (overlap * ma / (ma + mb));
    final vn = (a.vel - b.vel).dot(n); // mm/s, > 0 when closing
    if (vn <= 0) return;
    final cc = config.contact;
    final cross = a.side != b.side;
    final ua = a.stats[StatId.bladeUnbalance].clamp(0.0, 1.5);
    final ub = b.stats[StatId.bladeUnbalance].clamp(0.0, 1.5);
    if (cross && cc.jitterMax > 0) {
      // Where the blades meet is never exact: unbalanced blades with few
      // contact points send the push off the line between the beys.
      double pts(BeyUnit u) =>
          (cc.contactPointsRef / u.stats[StatId.contactPoints].clamp(1.0, 12.0))
              .clamp(0.5, 1.5);
      final amount = cc.jitterMax * 0.5 * (ua * pts(a) + ub * pts(b));
      if (amount > 0) n = n.rotate(rng.range(-amount, amount));
    }
    final e = config.physics.beyRestitution;
    final j0 = (1 + e) * (vn / 1000) / (1 / ma + 1 / mb); // N-s
    a.vel = a.vel - n * (j0 / ma * 1000);
    b.vel = b.vel + n * (j0 / mb * 1000);
    // Spinning blades rub: a sideways impulse from the surfaces' relative
    // speed at the contact (same spin adds up, opposite spin cancels).
    // Equal and opposite, so total momentum is unchanged.
    final kick = config.physics.spinKick;
    if (kick > 0) {
      final rel =
          0.5 * (a.spinDir.sign * a.spinShare + b.spinDir.sign * b.spinShare);
      final jt = kick * j0 * rel;
      if (jt != 0) {
        final t = n.perp;
        a.vel = a.vel - t * (jt / ma * 1000);
        b.vel = b.vel + t * (jt / mb * 1000);
      }
    }
    // Every contact may set off a spiral (with the displacement below).
    _contactSpiral(a, config.spiral.onContact);
    _contactSpiral(b, config.spiral.onContact);
    if (!cross) return; // split halves and team-mates just bounce
    if (j0 < config.combat.minImpulse) return;
    final key = a.uid < b.uid ? a.uid * 65536 + b.uid : b.uid * 65536 + a.uid;
    final last = _lastPairHit[key];
    if (last != null && _time - last < config.combat.pairHitCooldown) return;
    _lastPairHit[key] = _time;
    final sa = a.vel.dot(n) + j0 / ma * 1000; // speed toward b before
    final sb = -(b.vel.dot(n) - j0 / mb * 1000);
    final attacker = sa >= sb ? a : b;
    final defender = identical(attacker, a) ? b : a;
    final toDef = identical(attacker, a) ? n : -n;

    // Unbalanced blades sometimes throw the beys further than the hit alone:
    // both of them, or just the one that was hit.
    final unbalance = 0.5 * (ua + ub);
    if (rng.chance(cc.displaceChance * unbalance)) {
      final extra = cc.displaceScale * rng.nextDouble() * math.max(ua, ub);
      final both = rng.chance(0.5);
      defender.vel =
          defender.vel + toDef * (j0 / defender.massKg * 1000 * extra);
      if (both)
        attacker.vel =
            attacker.vel - toDef * (j0 / attacker.massKg * 1000 * extra);
    }
    // Recoil: a smash attacker bounces itself back.
    final recoil = attacker.stats[StatId.recoilBias].clamp(0.0, 1.5);
    if (recoil > 0 && cc.recoilScale > 0) {
      attacker.vel = attacker.vel -
          toDef * (j0 / attacker.massKg * 1000 * cc.recoilScale * recoil);
    }
    _hit(attacker, defender, j0);
  }

  void _hit(BeyUnit att, BeyUnit def, double impulse) {
    final c = config.combat;
    final x = config.xtreme;
    final xtreme = att.isXtreme;
    final opposite = att.spinDir != def.spinDir;
    // Fewer contact points hit harder; an unbalanced blade lands its hits
    // less evenly.
    final cc = config.contact;
    final points = math
        .pow(
            cc.contactPointsRef /
                att.stats[StatId.contactPoints].clamp(1.0, 12.0),
            cc.contactDamageExponent)
        .toDouble()
        .clamp(0.8, 1.25);
    final spread = 1 +
        rng.range(-1, 1) *
            cc.hitVariance *
            att.stats[StatId.bladeUnbalance].clamp(0.0, 1.0);
    var dmg = impulse *
        points *
        spread *
        c.damagePerImpulse *
        _ratio(att.stats[StatId.attack], def.stats[StatId.defense]) *
        (xtreme ? x.hitMultiplier : 1) *
        (opposite ? c.counterSpinDamage : 1) *
        att.stats[StatId.damageDealt] *
        def.stats[StatId.damageTaken];
    final recoil = impulse *
        c.damagePerImpulse *
        c.recoilShare *
        _ratio(def.stats[StatId.defense], att.stats[StatId.defense]) *
        att.stats[StatId.damageTaken];
    final spinLoss = impulse *
        c.spinPerImpulse *
        _ratio(att.stats[StatId.attack], def.stats[StatId.stamina]) *
        (opposite ? 1 : c.sameSpinDrain);
    final h = HitContext(
      attacker: att,
      defender: def,
      impulse: impulse,
      damage: dmg,
      recoil: recoil,
      defenderSpinLoss: spinLoss,
      attackerSpinLoss: spinLoss * 0.4,
      xtreme: xtreme,
    );
    for (final k in [...att.keywords, ...def.keywords]) {
      k.onBeforeHit(h, this);
    }
    for (final u in [att, def]) {
      for (final s in u.statuses.toList()) {
        s.def.beforeHit?.call(h, u, s, this);
      }
    }
    dmg = h.damage * (h.pierce ? 1 : 1 - _guard(def));
    final rec = h.recoil * (1 - _guard(att));
    def.hp -= dmg;
    att.hp -= rec;
    def.spin = math.max(0, def.spin - h.defenderSpinLoss);
    att.spin = math.max(0, att.spin - h.attackerSpinLoss);
    def.dashCharge = math.min(1, def.dashCharge + x.dashChargePerHit);
    att.dashCharge = math.min(1, att.dashCharge + x.dashChargePerHit * 0.5);
    emit(HitEvent(_time, att, def,
        damage: dmg,
        recoil: rec,
        impulse: impulse,
        pierce: h.pierce,
        xtreme: xtreme));
    h.applyToDefender.forEach((id, s) => applyStatus(def, id, s, source: att));
    for (final k in [...att.keywords, ...def.keywords]) {
      k.onAfterHit(h, this);
    }
    _burstCheck(def, impulse, h, att);
    if (att.alive && att.hp <= 0) _knockOut(att, KoReason.burst, by: def);
  }

  /// The burst threshold for [u] (HP share below which burst rolls start).
  double burstThreshold(BeyUnit u, [double delta = 0]) {
    final b = config.burst;
    final dn = _norm(u.stats[StatId.defense]);
    final t =
        ((dn - b.defenseForMinFrom) / (b.defenseForMinTo - b.defenseForMinFrom))
            .clamp(0.0, 1.0);
    final base = b.threshold - t * (b.threshold - b.minThreshold);
    // Stable beys (even blade and ratchet) burst later.
    final cc = config.contact;
    final stability = 1 -
        0.5 *
            (u.stats[StatId.bladeUnbalance] + u.stats[StatId.pocketEscape])
                .clamp(0.0, 2.0);
    final stable = cc.stabilityPivot >= 1
        ? 0.0
        : ((stability - cc.stabilityPivot) / (1 - cc.stabilityPivot))
            .clamp(0.0, 1.0);
    return (base -
            stable * cc.stabilityThresholdDrop +
            u.stats[StatId.burstThreshold] +
            delta)
        .clamp(0.05, b.maxThreshold);
  }

  void _burstCheck(BeyUnit def, double impulse, HitContext h, BeyUnit att) {
    if (!def.alive) return;
    if (def.hp <= 0) {
      _knockOut(def, KoReason.burst, by: att);
      return;
    }
    final b = config.burst;
    final thr = burstThreshold(def, h.burstThresholdDelta);
    final share = def.hpShare;
    if (share >= thr) return;
    final depth = math.pow((thr - share) / thr, b.curve).toDouble();
    final strength = (impulse / b.refImpulse).clamp(0.0, 1.5);
    final res = 1 -
        b.resistanceWeight * _norm(def.stats[StatId.burstRes]).clamp(0.0, 1.0);
    final chance = b.maxChance *
        depth *
        strength *
        res *
        def.stats[StatId.burstChance] *
        h.burstChanceMultiplier;
    if (rng.chance(chance)) _knockOut(def, KoReason.burst, by: att);
  }

  void _knockOut(BeyUnit u, KoReason reason, {BeyUnit? by}) {
    if (!u.alive) return;
    if (reason != KoReason.time) {
      for (final k in u.keywords.toList()) {
        if (k.preventKnockOut(reason, this)) return;
      }
    }
    u.alive = false;
    u.ko = reason;
    if (reason == KoReason.burst) u.hp = math.min(u.hp, 0);
    for (final k in u.keywords) {
      k.onKnockedOut(this);
    }
    emit(KnockedOut(_time, u, reason, by: by));
  }

  void _checkTime() {
    if (_time < (_timeLimit ?? config.match.hardTimeLimit)) return;
    // Safety stop: lower HP share loses.
    final sides = <int, double>{};
    for (final u in alive) {
      sides[u.side] = math.max(sides[u.side] ?? 0, u.hpShare);
    }
    if (sides.length < 2) return;
    final loser = (sides[0]! <= sides[1]!) ? 0 : 1;
    for (final u in alive.where((u) => u.side == loser).toList()) {
      _knockOut(u, KoReason.time);
    }
  }

  void _checkEnd() {
    if (_awaitingLaunch != null) return;
    final a = alive.any((u) => u.side == 0) || reserve(0) > 0;
    final b = alive.any((u) => u.side == 1) || reserve(1) > 0;
    if (a && b) return;
    _over = true;
    _winner = a ? 0 : (b ? 1 : null);
    emit(RoundEnded(_time, round, _winner));
  }
}
