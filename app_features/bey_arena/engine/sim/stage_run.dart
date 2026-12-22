import '../config/arena_config.dart';
import '../core/rng.dart';
import '../core/vec2.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stadium/stadium.dart';
import 'battle.dart';
import 'events.dart';
import 'match.dart';

/// A minion horde: [count] beys drawn from [pool], streamed in so at most
/// [maxOnField] fight at once.
class HordeSpec {
  const HordeSpec({
    required this.pool,
    required this.count,
    this.maxOnField = 6,
    this.interval = 0.5,
    this.statScale = (0.3, 0.5),
    this.scale = 0.7,
  });

  final List<BeyBuild> pool;
  final int count;
  final int maxOnField;

  /// Battle seconds between two minions dropping in.
  final double interval;

  /// Minion stats are multiplied by a random value in this range.
  final (double, double) statScale;

  /// Minion size (stats untouched).
  final double scale;
}

/// One wave of a stage: fixed enemies (a boss, a mega boss, a rival's deck)
/// first, then an optional horde streaming in.
class StageWave {
  const StageWave({
    this.name = '',
    this.enemies = const [],
    this.horde,
    this.maxOnField = 1,
    this.timeLimit,
    this.auras = const [],
    this.auraLevel = 1,
  });

  final String name;

  /// v5 game mode: auras the enemy side carries in this wave, and their
  /// level.
  final List<String> auras;
  final int auraLevel;

  /// In order; up to [maxOnField] at once (a rival's deck: 1).
  final List<BeyBuild> enemies;
  final HordeSpec? horde;
  final int maxOnField;

  /// Battle seconds before the lower-HP side loses (null = from the horde
  /// size, so a big horde has time).
  final double? timeLimit;

  int get enemyCount => enemies.length + (horde?.count ?? 0);
}

/// A roguelike stage: waves fought one after another by the player's team,
/// one bey at a time (HP carries over). Each new player bey is launched
/// with the minigame; the battle pauses for it. Cleared when every wave is
/// beaten; lost when the whole team is out.
class StageRun implements MatchRunner {
  StageRun({
    required this.config,
    required this.stadium,
    required List<BeyBuild> team,
    required this.waves,
    required this.seed,
    this.id = '',
    this.auraLoadout = const {},
    this.auraLevels = const {},
  }) : team = team.take(config.match.maxBeysPerSide).map(TeamSlot.new).toList() {
    if (this.team.isEmpty) throw ArgumentError('The stage needs at least one bey.');
    if (waves.isEmpty) throw ArgumentError('The stage needs at least one wave.');
  }

  final String id;
  final ArenaConfig config;

  /// v5 game mode: aura ids each side carries and their levels (side 1:
  /// overridden per wave by its enemies' `auras`).
  final Map<int, List<String>> auraLoadout;
  final Map<int, Map<String, int>> auraLevels;
  final StadiumSpec stadium;
  final List<TeamSlot> team;
  final List<StageWave> waves;
  final int seed;

  ArenaBattle? _battle;
  int _wave = 0; // index of the wave being fought (or next)
  bool _over = false;
  int? _winner;
  LaunchInput? _launch;
  int _launches = 0;
  int _kos = 0;
  final Set<String> _fought = {};
  final List<ArenaEvent> _pending = [];

  @override
  bool autoLaunch = false;

  @override
  ArenaBattle? get battle => _battle;

  /// Wave number (from 1) once started.
  @override
  int get round => _battle == null ? 0 : _wave + 1;
  int get waveIndex => _wave;
  StageWave get wave => waves[_wave.clamp(0, waves.length - 1)];

  @override
  bool get isOver => _over;
  @override
  int? get winnerSide => _winner;
  @override
  int get launches => _launches;

  /// Enemies of the current wave still to beat (on the field + waiting).
  int get enemiesLeft {
    final b = _battle;
    if (b == null || b.isOver) return wave.enemyCount;
    return b.alive.where((u) => u.side == 1).length + b.reserve(1);
  }

  bool get _between => _battle == null || _battle!.isOver;

  @override
  bool get awaitingLaunch {
    if (_over || autoLaunch) return false;
    if (_between) return _launch == null;
    return _battle!.awaitingLaunchSide == 0;
  }

  @override
  int? get pendingLaunchSide => awaitingLaunch ? 0 : null;

  @override
  void setLaunch(int side, LaunchInput input) {
    if (side != 0) return;
    _launches++;
    final b = _battle;
    if (b != null && !b.isOver && b.awaitingLaunchSide == 0) {
      b.provideLaunch(0, input);
      _pending.addAll(b.takeEvents());
    } else {
      _launch = input;
    }
  }

  @override
  Vec2 defaultDrop(int side) => stadium.spawns[side % stadium.spawns.length];

  int? _activeSlot() {
    for (var i = 0; i < team.length; i++) {
      if (!team[i].out) return i;
    }
    return null;
  }

  @override
  BeyBuild? nextBuild(int side) {
    if (side == 1) return wave.enemies.isNotEmpty ? wave.enemies.first : wave.horde?.pool.firstOrNull;
    final b = _battle;
    if (b != null && !b.isOver && b.awaitingLaunchSide == 0) return b.reinforcements[0]?.next?.build;
    final slot = _activeSlot();
    return slot == null ? null : team[slot].build;
  }

  LaunchInput _cpuLaunch(BeyBuild b) {
    final lc = config.launch;
    final rng = ArenaRng((seed * 131 + _wave * 977 + _launches * 31) & 0x7FFFFFFF);
    final base = lc.cpuRpm[b.bit.archetype] ?? lc.cpuRpm[Archetype.unknown] ?? 12500.0;
    return LaunchInput(rpm: lc.clampRpm(base + rng.range(-lc.cpuJitter, lc.cpuJitter)));
  }

  @override
  bool startRound() {
    if (_over) return false;
    if (!_between) return true;
    final first = _activeSlot();
    if (first == null) {
      _finish(1);
      return false;
    }
    if (awaitingLaunch) return false;
    final w = wave;
    final firstSlot = team[first];
    final launch = _launch ?? _cpuLaunch(firstSlot.build);
    _launch = null;
    final rest = [
      for (var i = first + 1; i < team.length; i++)
        if (!team[i].out) RoundEntry(build: team[i].build, slot: i, hp: team[i].hp),
    ];
    final onField = w.maxOnField.clamp(1, 1 << 20);
    final h = w.horde;
    final starting = w.enemies.take(onField).toList();
    final waiting = w.enemies.skip(starting.length).toList();
    // Enough time to beat a whole horde (about 0.35 s a minion at least).
    final hordeTime = h == null ? 0.0 : h.count * (h.interval > 0.35 ? h.interval : 0.35) + 90;
    _battle = ArenaBattle(
      config: config,
      stadium: stadium,
      sideA: [RoundEntry(build: firstSlot.build, slot: first, hp: firstSlot.hp, launch: launch)],
      sideB: [for (final e in starting) RoundEntry(build: e, slot: 0)],
      seed: (seed * 31 + (_wave + 1) * 7919) & 0x7FFFFFFF,
      round: _wave + 1,
      auraLoadout: {...auraLoadout, if (w.auras.isNotEmpty) 1: w.auras},
      auraLevels: {...auraLevels, if (w.auraLevel > 1) 1: {for (final a in w.auras) a: w.auraLevel}},
      reinforcements: {
        if (rest.isNotEmpty) 0: Reinforcements(entries: rest, needsLaunch: !autoLaunch),
        if (waiting.isNotEmpty || h != null)
          1: Reinforcements(
            entries: [for (final e in waiting) RoundEntry(build: e, slot: 0)],
            pool: h?.pool ?? const [],
            poolCount: h?.count ?? 0,
            maxOnField: h == null ? onField : (h.maxOnField + starting.length),
            interval: h?.interval ?? 0,
            statScale: h?.statScale ?? (1.0, 1.0),
            scale: h?.scale ?? 1,
            role: 'minion',
          ),
      },
      timeLimit: w.timeLimit ?? (hordeTime > config.match.hardTimeLimit ? hordeTime : null),
    );
    _fought.add(firstSlot.build.id);
    return true;
  }

  @override
  bool step() {
    if (_over) return false;
    if (_between) {
      if (awaitingLaunch) return true;
      if (!startRound()) return false;
    }
    final b = _battle!;
    if (b.awaitingLaunchSide == 0) {
      if (!autoLaunch) return true; // paused for the launch minigame
      final next = b.reinforcements[0]?.next?.build;
      if (next != null) _launches++;
      b.provideLaunch(0, next == null ? const LaunchInput(rpm: 12500) : _cpuLaunch(next));
    }
    b.step();
    final events = b.takeEvents();
    for (final e in events) {
      if (e is KnockedOut && e.unit.side == 1) _kos++;
      if (e is UnitSpawned && e.unit.side == 0) _fought.add(e.unit.build.id);
    }
    _pending.addAll(events);
    if (b.isOver) _closeWave(b);
    return !_over;
  }

  void _closeWave(ArenaBattle b) {
    // The player's beys keep their HP; the ones knocked out are out.
    for (var i = 0; i < team.length; i++) {
      final units = b.units.where((u) => u.side == 0 && u.slot == i && !u.replaced);
      if (units.isEmpty) continue;
      final alive = units.where((u) => u.alive).toList();
      if (alive.isEmpty) {
        team[i].out = true;
        team[i].hp = 0;
        team[i].lastKo = units.map((u) => u.ko).whereType<KoReason>().lastOrNull;
      } else {
        team[i].hp = alive.fold<double>(0, (s, u) => s + u.hp);
        team[i].spin = alive.fold<double>(0, (s, u) => s > u.spin ? s : u.spin);
      }
    }
    if (b.winnerSide == 0) {
      _wave++;
      if (_wave >= waves.length) {
        _wave = waves.length - 1;
        _finish(0);
      }
    } else {
      _finish(1);
    }
  }

  void _finish(int? winner) {
    if (_over) return;
    _over = true;
    _winner = winner;
    _pending.add(MatchEnded(_battle?.time ?? 0, winner));
  }

  @override
  void requestDash(int side) => _battle?.requestDash(side);

  @override
  List<ArenaEvent> takeEvents() {
    final out = List<ArenaEvent>.of(_pending);
    _pending.clear();
    return out;
  }

  @override
  int? runToEnd({int maxSteps = 1 << 22}) {
    var n = 0;
    while (step() && n++ < maxSteps) {}
    return _winner;
  }

  @override
  int knockOuts(int side) => side == 0 ? _kos : 0;

  @override
  List<String> fought(int side) => side == 0 ? _fought.toList() : const [];
}
