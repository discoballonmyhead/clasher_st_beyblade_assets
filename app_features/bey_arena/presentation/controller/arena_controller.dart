import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../engine/config/arena_config.dart';
import '../../engine/core/vec2.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/model/part_spec.dart';
import '../../engine/sim/battle.dart';
import '../../engine/sim/events.dart';
import '../../engine/sim/match.dart';
import '../../engine/sim/stage_run.dart';
import '../../engine/sim/unit.dart';
import '../../engine/stadium/stadium.dart';

enum FlashKind { hit, hitStrong, pierce, xtreme, burst, out, spawn, wave }

/// The name of an ability floating up from the bey that used it.
class ArenaCallout {
  ArenaCallout(this.unit, this.keywordId);
  final BeyUnit unit;
  final String keywordId;
  static const life = 1.1;
  double age = 0;
  double get t => (age / life).clamp(0.0, 1.0);
}

/// A short visual effect at a point of the stadium (millimetres).
class ArenaFlash {
  ArenaFlash(this.pos, this.kind, this.size, {double? life, double? angle})
      : life = life ?? defaultLife(kind),
        angle = angle ?? 0;
  final Vec2 pos;
  final FlashKind kind;
  final double size;
  final double life;

  /// Rotation (radians) for sprite-sheet effects.
  final double angle;
  double age = 0;
  double get t => (age / life).clamp(0.0, 1.0);

  /// The effect's key in effects.json `events`.
  String get key => kind.name;

  static double defaultLife(FlashKind k) => switch (k) {
        FlashKind.burst || FlashKind.out => 0.9,
        FlashKind.spawn => 0.6,
        FlashKind.wave => 0.5,
        _ => 0.35,
      };
}

/// One part flying off after a burst (the death animation).
class ArenaDebris {
  ArenaDebris({
    required this.part,
    required this.side,
    required this.pos,
    required this.vel,
    required this.spin,
    required this.sizeMm,
    this.life = 1.0,
  });
  final PartSpec part;
  final int side;
  Vec2 pos;
  final Vec2 vel;
  final double spin;
  final double sizeMm;
  final double life;
  double angle = 0;
  double age = 0;
  double get t => (age / life).clamp(0.0, 1.0);
}

/// What the screen is doing between and during rounds.
enum ArenaPhase {
  /// Waiting for the player's launch minigame (nothing moves).
  launch,

  /// The beys drop in (nothing moves yet).
  spawn,

  /// The round runs.
  play,

  /// A bey is out: its parts fly apart before the next round.
  outro,

  /// The match is over.
  over,
}

/// Runs a match in real time for a screen: play, pause, speed, step, skip.
/// Driven by a Ticker in ArenaView (or by tests calling [advance]).
class ArenaController extends ChangeNotifier {
  ArenaController({
    required this.config,
    required this.stadium,
    required List<BeyBuild> teamA,
    required List<BeyBuild> teamB,
    int seed = 1,
    Set<int> aiSides = const {1},
    this.maxLog = 400,
    this.onEvent,
    Set<int> launchSides = const {},
    Map<int, LaunchInput> fixedLaunch = const {},
    this.spawnSeconds = 0,
    this.outroSeconds = 0,
    this.auraLoadout = const {},
    this.auraLevels = const {},
  })  : _teamA = List.of(teamA),
        _teamB = List.of(teamB),
        _seed = seed,
        _ai = Set.of(aiSides),
        _launchSides = Set.of(launchSides),
        _fixedLaunch = Map.of(fixedLaunch),
        _stageFactory = null {
    _match = _newMatch();
    _enterRound();
  }

  /// A roguelike stage instead of a 3v3 match: [stage] builds the run for a
  /// seed (again on restart). The player (side 0) launches every bey.
  ArenaController.forStage({
    required this.config,
    required this.stadium,
    required StageRun Function(int seed) stage,
    int seed = 1,
    this.maxLog = 400,
    this.onEvent,
    this.spawnSeconds = 0,
    this.outroSeconds = 0,
  })  : auraLoadout = const {},
        auraLevels = const {},
        _teamA = const [],
        _teamB = const [],
        _seed = seed,
        _ai = const {1},
        _launchSides = const {0},
        _fixedLaunch = const {},
        _stageFactory = stage {
    _match = _newMatch();
    _enterRound();
  }

  final StageRun Function(int seed)? _stageFactory;

  final ArenaConfig config;
  final StadiumSpec stadium;
  final int maxLog;

  /// For sounds, haptics or analytics.
  final void Function(ArenaEvent e)? onEvent;

  /// Real seconds of the drop-in animation before a round runs, and of the
  /// burst animation before the next round (0 = none, as in the simulator).
  final double spawnSeconds;
  final double outroSeconds;

  /// Life (s) of the sprite-sheet effect for an event key, when the host
  /// loaded one (see ArenaEffects); flashes then last as long as it.
  double? Function(String key)? effectLife;

  Set<int> _launchSides;
  Map<int, LaunchInput> _fixedLaunch;
  ArenaPhase _phase = ArenaPhase.play;
  double _phaseLeft = 0;
  final List<ArenaDebris> debris = [];

  List<BeyBuild> _teamA, _teamB;
  int _seed;
  Set<int> _ai;
  late MatchRunner _match;

  bool _playing = false;
  double _speed = 1;
  double _acc = 0;
  Duration? _last;
  final List<ArenaEvent> log = [];
  final List<ArenaFlash> flashes = [];
  final List<ArenaCallout> callouts = [];

  /// What runs: an [ArenaMatch] or a [StageRun].
  MatchRunner get runner => _match;

  /// The 3v3 match (not for stages: check [stage] first).
  ArenaMatch get match => _match as ArenaMatch;

  /// The stage run, when this controller plays one.
  StageRun? get stage => _match is StageRun ? _match as StageRun : null;
  ArenaBattle? get battle => _match.battle;
  bool get playing => _playing;
  double get speed => _speed;
  int get seed => _seed;
  Set<int> get aiSides => _ai;
  List<BeyBuild> get teamA => _teamA;
  List<BeyBuild> get teamB => _teamB;
  bool get isOver => _match.isOver;
  int? get winnerSide => _match.winnerSide;
  double get roundTime => battle?.time ?? 0;

  ArenaPhase get phase => _phase;

  /// Progress of the current spawn or outro animation, 0 → 1.
  double get phaseProgress {
    final total = _phase == ArenaPhase.spawn
        ? spawnSeconds
        : (_phase == ArenaPhase.outro ? outroSeconds : 0.0);
    return total <= 0 ? 1 : (1 - _phaseLeft / total).clamp(0.0, 1.0);
  }

  /// The side whose launch the next round waits for (null = none).
  int? get pendingLaunchSide => _phase == ArenaPhase.launch ? _match.pendingLaunchSide : null;

  /// Show the result card only after the last burst animation.
  bool get showResult => isOver && _phase != ArenaPhase.outro;

  /// Where a side drops unless the player picks another point.
  Vec2 defaultDrop(int side) => _match.defaultDrop(side);

  /// The bey a side launches next round.
  BeyBuild? nextBuild(int side) => _match.nextBuild(side);

  /// RPM the simulator uses every round per side (empty = full spin).
  Map<int, LaunchInput> get fixedLaunch => _fixedLaunch;

  /// Gives a side's launch (from the minigame); the round starts once every
  /// launching side has launched. In a stage the next bey may also join a
  /// running battle: it drops in and play goes on.
  void submitLaunch(int side, LaunchInput input) {
    if (_phase != ArenaPhase.launch) return;
    final b = _match.battle;
    final midBattle = b != null && !b.isOver;
    _match.setLaunch(side, input);
    if (!_match.awaitingLaunch) {
      if (midBattle) {
        _collect();
        _phase = ArenaPhase.play;
      } else {
        _startRound();
      }
    }
    notifyListeners();
  }

  /// Seconds since [u] joined a running battle (null for the beys that
  /// started the round, which drop in with the spawn phase).
  double? joinedAgo(BeyUnit u) {
    final b = battle;
    if (b == null || u.spawnedAt <= 0) return null;
    return b.time - u.spawnedAt;
  }

  Iterable<BeyUnit> get units => battle?.units ?? const [];
  Iterable<BeyUnit> get alive => units.where((u) => u.alive);

  MatchRunner _newMatch() {
    final f = _stageFactory;
    if (f != null) return f(_seed);
    final m = ArenaMatch(
      config: config,
      stadium: stadium,
      teamA: _teamA,
      teamB: _teamB,
      seed: _seed,
      aiSides: _ai,
      launchSides: _launchSides,
      fixedLaunch: _fixedLaunch,
      auraLoadout: auraLoadout,
      auraLevels: auraLevels,
    );
    return m;
  }

  /// Starts the next round, or waits for a launch.
  void _enterRound() {
    if (_match.isOver) {
      _phase = ArenaPhase.over;
    } else if (_match.awaitingLaunch) {
      _phase = ArenaPhase.launch;
    } else {
      _startRound();
    }
  }

  void _startRound() {
    if (!_match.startRound()) {
      _phase = _match.isOver ? ArenaPhase.over : ArenaPhase.launch;
      return;
    }
    _collect();
    for (final u in alive) {
      _flash(u.pos, FlashKind.spawn, u.radius / 22);
    }
    if (spawnSeconds > 0) {
      _phase = ArenaPhase.spawn;
      _phaseLeft = spawnSeconds;
    } else {
      _phase = ArenaPhase.play;
    }
  }

  void _flash(Vec2 pos, FlashKind kind, double size) {
    final life = effectLife?.call(kind.name);
    flashes.add(ArenaFlash(pos, kind, size, life: life, angle: _fxRng.nextDouble() * 2 * math.pi));
  }

  // Effects only: never touches the seeded match.
  final math.Random _fxRng = math.Random();

  /// The burst animation: blade, ratchet and bit fly apart.
  void _burstApart(BeyUnit u) {
    final b = u.build;
    final parts = <PartSpec>[b.blade, if (b.ratchet != null) b.ratchet!, b.bit];
    final base = _fxRng.nextDouble() * 2 * math.pi;
    for (var i = 0; i < parts.length; i++) {
      final dir = base + i * 2 * math.pi / parts.length + (_fxRng.nextDouble() - 0.5) * 0.9;
      final speed = 180 + _fxRng.nextDouble() * 220;
      debris.add(ArenaDebris(
        part: parts[i],
        side: u.side,
        pos: u.pos,
        vel: Vec2.polar(speed, dir) + u.vel * 0.3,
        spin: (_fxRng.nextDouble() * 14 + 8) * (_fxRng.nextBool() ? 1 : -1),
        sizeMm: u.radius * (i == 0 ? 2 : 1.1),
        life: math.max(0.6, outroSeconds),
      ));
    }
  }

  void play() {
    if (_match.isOver) return;
    _playing = true;
    notifyListeners();
  }

  void pause() {
    _playing = false;
    notifyListeners();
  }

  void togglePlay() => _playing ? pause() : play();

  set speed(double v) {
    _speed = v.clamp(0.1, 8.0);
    notifyListeners();
  }

  /// Ticker callback ([elapsed] since the ticker started).
  void onTick(Duration elapsed) {
    final last = _last;
    _last = elapsed;
    if (last == null) return;
    var dt = (elapsed - last).inMicroseconds / 1e6;
    if (dt > 0.1) dt = 0.1; // the app was in the background
    advance(dt);
  }

  /// Advances [realSeconds] of wall time (times [speed]) when playing, and
  /// ages the effects either way.
  void advance(double realSeconds) {
    var changed = _ageFlashes(realSeconds);
    switch (_phase) {
      case ArenaPhase.spawn:
        _phaseLeft -= realSeconds;
        if (_phaseLeft <= 0) _phase = ArenaPhase.play;
        changed = true;
      case ArenaPhase.outro:
        _phaseLeft -= realSeconds;
        if (_phaseLeft <= 0) _enterRound();
        changed = true;
      case ArenaPhase.play when _playing:
        _acc += realSeconds * _speed;
        final step = config.physics.dt;
        var n = 0;
        // A game-mode time slow makes each step cost more wall time.
        double cost() => step / (_match.battle?.timeScale ?? 1);
        while (_acc >= cost() && n < 1200) {
          _acc -= cost();
          n++;
          final more = _match.step();
          if (_roundEnded()) break;
          if (_joinWait()) break;
          if (!more) {
            _playing = false;
            _phase = ArenaPhase.over;
            break;
          }
        }
        _collect();
        changed = true;
      default:
    }
    if (changed) notifyListeners();
  }

  /// After a step: if the round just ended, switch to the outro (or the
  /// next launch). True when stepping must stop.
  bool _roundEnded() {
    final b = _match.battle;
    final ended = b == null || b.isOver;
    if (!ended) return false;
    if (outroSeconds > 0) {
      _collect();
      _phase = ArenaPhase.outro;
      _phaseLeft = outroSeconds;
      _acc = 0;
      return true;
    }
    if (_match.isOver) {
      _phase = ArenaPhase.over;
      _playing = false;
      return true;
    }
    if (_match.awaitingLaunch) {
      _collect();
      _phase = ArenaPhase.launch;
      _acc = 0;
      return true;
    }
    return false;
  }

  /// A stage battle paused for the player's next bey: show the launch.
  bool _joinWait() {
    final b = _match.battle;
    if (b == null || b.isOver || !_match.awaitingLaunch) return false;
    _collect();
    _phase = ArenaPhase.launch;
    _acc = 0;
    return true;
  }

  /// One simulation step (1/tickRate s), paused.
  void stepOnce([int steps = 1]) {
    if (_phase == ArenaPhase.spawn) _phase = ArenaPhase.play;
    if (_phase == ArenaPhase.outro) _enterRound();
    if (_phase != ArenaPhase.play) {
      notifyListeners();
      return;
    }
    for (var i = 0; i < steps; i++) {
      final more = _match.step();
      if (_roundEnded()) break;
      if (_joinWait()) break;
      if (!more) {
        _phase = ArenaPhase.over;
        break;
      }
    }
    _collect();
    notifyListeners();
  }

  void stepSeconds(double s) => stepOnce((s / config.physics.dt).round());

  void skipToEnd() {
    _playing = false;
    _match.autoLaunch = true; // the player's launches go to the CPU
    var guard = 0;
    while (_match.step() && guard++ < 5000000) {
      if (guard % 2000 == 0) _collect(flashes: false);
    }
    _collect(flashes: false);
    flashes.clear();
    debris.clear();
    callouts.clear();
    _phase = ArenaPhase.over;
    notifyListeners();
  }

  void requestDash(int side) => _match.requestDash(side);

  // ── v5 game mode ─────────────────────────────────────────────────────────

  /// Aura ids and levels per side for 3v3 matches (stages take theirs in
  /// the factory).
  final Map<int, List<String>> auraLoadout;
  final Map<int, Map<String, int>> auraLevels;

  bool get isGame => config.isGame;
  bool get slowing => battle?.slowing ?? false;
  int? get slowSide => battle?.slowSide;
  double get slowLeft => battle?.slowLeft ?? 0;
  double gaugeOf(int side) => battle?.gaugeOf(side) ?? 0;
  double gaugeMaxOf(int side) => battle?.gaugeMaxOf(side) ?? 0;
  List<Vec2>? pendingPath(int side) => battle?.pendingPath(side);
  List<String> aurasLeft(int side) => battle?.aurasLeft(side) ?? const [];

  /// Auras [side] carries in the current battle.
  List<String> carriedAuras(int side) => battle?.auraLoadout[side] ?? auraLoadout[side] ?? const [];

  /// The player's drawn path for this slow (mm points); returns the
  /// smoothed path that will be followed.
  List<Vec2> drawPath(int side, List<Vec2> raw) {
    final pts = battle?.drawPath(side, raw) ?? const <Vec2>[];
    notifyListeners();
    return pts;
  }

  bool fireAura(int side, String id) {
    final ok = battle?.fireAura(side, id) ?? false;
    if (ok) notifyListeners();
    return ok;
  }

  /// New match; any argument left out keeps its current value.
  void restart({
    int? seed,
    List<BeyBuild>? teamA,
    List<BeyBuild>? teamB,
    Set<int>? aiSides,
    Map<int, LaunchInput>? fixedLaunch,
  }) {
    _seed = seed ?? _seed;
    _teamA = teamA ?? _teamA;
    _teamB = teamB ?? _teamB;
    _ai = aiSides ?? _ai;
    _fixedLaunch = fixedLaunch ?? _fixedLaunch;
    _playing = false;
    _acc = 0;
    log.clear();
    flashes.clear();
    debris.clear();
    _match = _newMatch();
    _enterRound();
    _collect();
    notifyListeners();
  }

  void _collect({bool flashes = true}) {
    final events = _match.takeEvents();
    if (events.isEmpty) return;
    for (final e in events) {
      onEvent?.call(e);
      if (e is WallHit) continue;
      log.add(e);
      if (!flashes) continue;
      switch (e) {
        case HitEvent(:final attacker, :final defender, :final damage, :final pierce, :final xtreme):
          // At the contact point, on the defender's edge.
          final mid = attacker.pos + (defender.pos - attacker.pos).normalized * attacker.radius;
          final kind = xtreme
              ? FlashKind.xtreme
              : (pierce ? FlashKind.pierce : (damage >= 40 ? FlashKind.hitStrong : FlashKind.hit));
          _flash(mid, kind, (damage / 40).clamp(0.6, 3.0));
        case KnockedOut(:final unit, :final reason):
          final burst = reason == KoReason.burst;
          // Minions of a horde: small effects, no flying parts (hundreds
          // of them would bury the screen).
          final minion = unit.build.role == 'minion';
          _flash(unit.pos, burst ? FlashKind.burst : FlashKind.out, minion ? 1.0 : 2.5);
          if (burst && !minion) _burstApart(unit);
        case AbilityCast(:final unit, :final keywordId):
          callouts.removeWhere((c) => identical(c.unit, unit));
          callouts.add(ArenaCallout(unit, keywordId));
          if (keywordId == 'shockwave') _flash(unit.pos, FlashKind.wave, 4);
          if (keywordId == 'blink') _flash(unit.pos, FlashKind.spawn, unit.radius / 22);
        case UnitSpawned(:final unit):
          _flash(unit.pos, FlashKind.spawn, unit.radius / 22);
        default:
      }
    }
    if (log.length > maxLog) log.removeRange(0, log.length - maxLog);
  }

  bool _ageFlashes(double dt) {
    if (flashes.isEmpty && debris.isEmpty && callouts.isEmpty) return false;
    for (final c in callouts) {
      c.age += dt;
    }
    callouts.removeWhere((c) => c.age >= ArenaCallout.life);
    for (final f in flashes) {
      f.age += dt;
    }
    flashes.removeWhere((f) => f.age >= f.life);
    for (final d in debris) {
      d.age += dt;
      final slow = 1 - 0.6 * d.t; // parts lose speed as they fly
      d.pos = d.pos + d.vel * (dt * slow);
      d.angle += d.spin * dt;
    }
    debris.removeWhere((d) => d.age >= d.life);
    return true;
  }
}
