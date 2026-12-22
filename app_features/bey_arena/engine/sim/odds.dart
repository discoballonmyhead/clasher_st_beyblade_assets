import '../config/arena_config.dart';
import '../model/bey_build.dart';
import '../stadium/stadium.dart';
import 'battle.dart';
import 'events.dart';
import 'match.dart';

/// Plays the same match again and again with new seeds and counts what
/// happens. Work is cut into [run] slices so a screen stays smooth.
class MatchOdds {
  MatchOdds({
    required this.config,
    required this.stadium,
    required this.teamA,
    required this.teamB,
    required this.matches,
    this.seed = 1,
    this.fixedLaunch = const {},
    this.auraLoadout = const {},
  });

  final ArenaConfig config;
  final StadiumSpec stadium;
  final List<BeyBuild> teamA, teamB;
  final int matches;
  final int seed;
  final Map<int, LaunchInput> fixedLaunch;
  final Map<int, List<String>> auraLoadout;

  int done = 0, winsA = 0, winsB = 0, draws = 0, rounds = 0;
  double seconds = 0;

  /// Finishes scored by each side (what the other side's beys went out to).
  final List<Map<KoReason, int>> finishes = [{}, {}];

  bool get isDone => done >= matches;
  double get progress => matches == 0 ? 1 : done / matches;
  double share(int wins) => done == 0 ? 0 : wins / done;
  double get secondsPerRound => rounds == 0 ? 0 : seconds / rounds;

  ArenaMatch? _match;

  /// Works for about [budget], then returns true while there is more.
  bool run(Duration budget) {
    final watch = Stopwatch()..start();
    while (!isDone) {
      final m = _match ??= ArenaMatch(
        config: config,
        stadium: stadium,
        teamA: teamA,
        teamB: teamB,
        seed: (seed + done * 7919) & 0x7FFFFFFF,
        aiSides: const {0, 1},
        fixedLaunch: fixedLaunch,
        auraLoadout: auraLoadout,
      )..autoLaunch = true;
      var going = true;
      while (going) {
        for (var i = 0; i < 40 && going; i++) {
          going = m.step();
        }
        if (going && watch.elapsed >= budget) return true;
      }
      _count(m);
      _match = null;
      if (watch.elapsed >= budget) break;
    }
    return !isDone;
  }

  void _count(ArenaMatch m) {
    done++;
    switch (m.winnerSide) {
      case 0:
        winsA++;
      case 1:
        winsB++;
      default:
        draws++;
    }
    for (final e in m.takeEvents()) {
      if (e is KnockedOut) {
        final by = finishes[1 - e.unit.side];
        by[e.reason] = (by[e.reason] ?? 0) + 1;
      } else if (e is RoundEnded) {
        rounds++;
        seconds += e.time;
      }
    }
  }
}
