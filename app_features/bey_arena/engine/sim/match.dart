import '../config/arena_config.dart';
import '../core/rng.dart';
import '../core/vec2.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stadium/stadium.dart';
import 'battle.dart';
import 'events.dart';

/// A team slot between rounds.
/// What the battle screen drives: a 3v3 [ArenaMatch] or a roguelike
/// [StageRun]. Side 0 is the player.
abstract class MatchRunner {
  ArenaBattle? get battle;

  /// Round (match) or wave (stage) number, from 1; 0 before the first.
  int get round;
  bool get isOver;
  int? get winnerSide;

  /// True while a human side must launch (the minigame) before play goes on.
  bool get awaitingLaunch;
  int? get pendingLaunchSide;

  /// Launches given so far (a new minigame per launch).
  int get launches;

  /// Launch for the human sides like the CPU (skip to end).
  bool get autoLaunch;
  set autoLaunch(bool v);

  void setLaunch(int side, LaunchInput input);
  Vec2 defaultDrop(int side);

  /// The bey a side launches next.
  BeyBuild? nextBuild(int side);
  bool startRound();
  bool step();
  void requestDash(int side);
  List<ArenaEvent> takeEvents();
  int? runToEnd({int maxSteps = 1 << 22});

  /// Beys of the other side [side] knocked out, and ids of [side]'s beys
  /// that fought (for rewards).
  int knockOuts(int side);
  List<String> fought(int side);
}

class TeamSlot {
  TeamSlot(this.build);
  final BeyBuild build;

  /// HP carried to the next round (null = full).
  double? hp;

  /// Spin carried when relaunches don't restore it.
  double? spin;
  bool out = false;
  KoReason? lastKo;
}

/// Pokémon-style match: up to 3 beys a side, one at a time; the loser of a
/// round is out, the winner stays in with its HP; ends when a side has no
/// beys left.
class ArenaMatch implements MatchRunner {
  ArenaMatch({
    required this.config,
    required this.stadium,
    required List<BeyBuild> teamA,
    required List<BeyBuild> teamB,
    required this.seed,
    this.aiSides = const {1},
    this.launchSides = const {},
    this.fixedLaunch = const {},
    this.auraLoadout = const {},
    this.auraLevels = const {},
  })  : teams = [
          teamA.take(config.match.maxBeysPerSide).map(TeamSlot.new).toList(),
          teamB.take(config.match.maxBeysPerSide).map(TeamSlot.new).toList(),
        ] {
    if (teams[0].isEmpty || teams[1].isEmpty) {
      throw ArgumentError('Each side needs at least one bey.');
    }
  }

  final ArenaConfig config;
  final StadiumSpec stadium;

  /// v5 game mode: aura ids each side carries and their levels.
  final Map<int, List<String>> auraLoadout;
  final Map<int, Map<String, int>> auraLevels;
  final int seed;
  final Set<int> aiSides;
  final List<List<TeamSlot>> teams;

  /// Sides that launch with the minigame before every round: the round
  /// waits ([awaitingLaunch]) until [setLaunch] has been called for each.
  /// Empty: rounds start at once at full spin (the old behaviour).
  final Set<int> launchSides;

  /// A launch used every round for a side (the simulator's RPM selector).
  final Map<int, LaunchInput> fixedLaunch;

  /// Launch for the human sides automatically, like the CPU (skip to end).
  @override
  bool autoLaunch = false;

  final Map<int, LaunchInput> _launch = {};
  int _launches = 0;

  @override
  int get launches => _launches;

  @override
  BeyBuild? nextBuild(int side) {
    final slot = activeSlot(side);
    return slot == null ? null : teams[side][slot].build;
  }

  @override
  int knockOuts(int side) => teams[1 - side].where((t) => t.out).length;

  @override
  List<String> fought(int side) {
    final active = activeSlot(side);
    return [
      for (var i = 0; i < teams[side].length; i++)
        if (teams[side][i].out || i == active) teams[side][i].build.id,
    ];
  }

  /// True while the next round waits for a launch from a human side.
  @override
  bool get awaitingLaunch =>
      !_over &&
      !autoLaunch &&
      (_battle == null || _battle!.isOver) &&
      launchSides.any((s) => !_launch.containsKey(s) && !fixedLaunch.containsKey(s));

  /// The side whose launch the next round is waiting for, if any.
  @override
  int? get pendingLaunchSide {
    if (!awaitingLaunch) return null;
    for (final s in launchSides.toList()..sort()) {
      if (!_launch.containsKey(s) && !fixedLaunch.containsKey(s)) return s;
    }
    return null;
  }

  /// Gives a side's launch for the next round.
  @override
  void setLaunch(int side, LaunchInput input) {
    _launch[side] = input;
    _launches++;
  }

  /// Where a side drops by default (its first spawn point).
  @override
  Vec2 defaultDrop(int side) => stadium.spawns[side % stadium.spawns.length];

  /// The CPU's launch for the next round: RPM by bit type ± jitter, from
  /// the match seed (so replays match), at its usual spawn point.
  LaunchInput cpuLaunch(int side, BeyBuild build, int round) {
    final lc = config.launch;
    final rng = ArenaRng((seed * 131 + round * 977 + side * 7919) & 0x7FFFFFFF);
    final base = lc.cpuRpm[build.bit.archetype] ?? lc.cpuRpm[Archetype.unknown] ?? 12500.0;
    return LaunchInput(rpm: lc.clampRpm(base + rng.range(-lc.cpuJitter, lc.cpuJitter)));
  }

  ArenaBattle? _battle;
  int _round = 0;
  bool _over = false;
  int? _winner;
  final List<ArenaEvent> _pending = [];

  @override
  ArenaBattle? get battle => _battle;
  @override
  int get round => _round;
  @override
  bool get isOver => _over;
  @override
  int? get winnerSide => _winner;

  /// The slot index each side has on the floor (null when none).
  int? activeSlot(int side) {
    for (var i = 0; i < teams[side].length; i++) {
      if (!teams[side][i].out) return i;
    }
    return null;
  }

  /// Starts the next round if none is running. Returns false when the
  /// match is over.
  @override
  bool startRound() {
    if (_over) return false;
    if (_battle != null && !_battle!.isOver) return true;
    final a = activeSlot(0), b = activeSlot(1);
    if (a == null || b == null) {
      _finish();
      return false;
    }
    if (awaitingLaunch) return false;
    _round++;
    _battle = ArenaBattle(
      config: config,
      stadium: stadium,
      sideA: [_entry(0, a)],
      sideB: [_entry(1, b)],
      seed: (seed * 31 + _round * 7919) & 0x7FFFFFFF,
      round: _round,
      aiSides: aiSides,
      auraLoadout: auraLoadout,
      auraLevels: auraLevels,
    );
    return true;
  }

  RoundEntry _entry(int side, int slot) {
    final t = teams[side][slot];
    final interactive = launchSides.isNotEmpty || fixedLaunch.isNotEmpty || autoLaunch;
    final launch = _launch.remove(side) ??
        fixedLaunch[side] ??
        (interactive ? cpuLaunch(side, t.build, _round) : null);
    return RoundEntry(
      build: t.build,
      slot: slot,
      hp: t.hp,
      spin: config.match.relaunchRestoresSpin ? null : t.spin,
      launch: launch,
    );
  }

  /// One fixed step. Starts rounds by itself; returns false when over.
  @override
  bool step() {
    if (_over) return false;
    if (_battle == null || _battle!.isOver) {
      if (_over) return false;
      if (awaitingLaunch) return true; // waiting for the launch minigame
      if (!startRound()) return false;
    }
    final b = _battle!;
    b.step();
    _pending.addAll(b.takeEvents());
    if (b.isOver) _closeRound(b);
    return !_over;
  }

  @override
  void requestDash(int side) => _battle?.requestDash(side);

  @override
  List<ArenaEvent> takeEvents() {
    final out = List<ArenaEvent>.of(_pending);
    _pending.clear();
    return out;
  }

  /// Runs everything (tests, servers, the simulator's "skip").
  @override
  int? runToEnd({int maxSteps = 1 << 22}) {
    var n = 0;
    while (step() && n++ < maxSteps) {}
    return _winner;
  }

  void _closeRound(ArenaBattle b) {
    for (final side in [0, 1]) {
      final slot = activeSlot(side);
      if (slot == null) continue;
      final units = b.units.where((u) => u.side == side && u.slot == slot && !u.replaced);
      final alive = units.where((u) => u.alive).toList();
      final t = teams[side][slot];
      if (alive.isEmpty) {
        t.out = true;
        t.lastKo = units.map((u) => u.ko).whereType<KoReason>().lastOrNull;
        t.hp = 0;
      } else {
        t.hp = alive.fold<double>(0, (s, u) => s + u.hp);
        t.spin = alive.fold<double>(0, (s, u) => s > u.spin ? s : u.spin);
      }
    }
    if (activeSlot(0) == null || activeSlot(1) == null) _finish();
  }

  void _finish() {
    if (_over) return;
    _over = true;
    final a = activeSlot(0) != null, b = activeSlot(1) != null;
    _winner = a ? 0 : (b ? 1 : null);
    _pending.add(MatchEnded(_battle?.time ?? 0, _winner));
  }
}
