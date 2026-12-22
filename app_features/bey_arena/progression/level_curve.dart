import 'dart:math' as math;

/// A named range of levels ("Rookie" for 1-9).
class LevelBracket {
  const LevelBracket(this.from, this.to, this.name);
  final int from;
  final int to;
  final String name;

  Map<String, Object?> toJson() => {'from': from, 'to': to, 'name': name};
  factory LevelBracket.fromJson(Map<String, Object?> j) =>
      LevelBracket((j['from'] as num).toInt(), (j['to'] as num).toInt(), '${j['name']}');
}

/// How the next requirement is suggested: `next = prev × ratio + constant`.
/// It only fills NEW levels; levels already set never change.
class CurveGenerator {
  const CurveGenerator({this.constant = 50, this.ratio = 1.0});
  final double constant;
  final double ratio;

  int next(int previous) => math.max(1, (previous * ratio + constant).round());

  Map<String, Object?> toJson() => {'constant': constant, 'ratio': ratio};
  factory CurveGenerator.fromJson(Map<String, Object?> j) => CurveGenerator(
        constant: (j['constant'] as num?)?.toDouble() ?? 50,
        ratio: (j['ratio'] as num?)?.toDouble() ?? 1.0,
      );
}

/// Levels and the XP each needs. Shared by game XP, bey XP, and (on the app
/// side) app XP, badge XP and card stars.
///
/// Rules:
/// * [requirements][i] = XP to go from level i+1 to level i+2.
/// * XP is stored as a total and never goes above [maxXp]; at the top level
///   extra XP is dropped (so new levels must be earned).
/// * Levels are removed only from the top ([removeTop]).
/// * [extend] adds levels using the generator; existing ones stay as set.
class LevelCurve {
  LevelCurve(List<int> requirements, {this.brackets = const [], this.rewards = const {}, this.generator = const CurveGenerator()})
      : requirements = List.unmodifiable(requirements.map((r) => math.max(1, r))) {
    var sum = 0;
    _cumulative = [0];
    for (final r in this.requirements) {
      sum += r;
      _cumulative.add(sum);
    }
  }

  /// [levels] levels in total; the first step needs [first].
  factory LevelCurve.generate({
    required int levels,
    required int first,
    CurveGenerator generator = const CurveGenerator(),
    List<LevelBracket> brackets = const [],
    Map<int, Map<String, int>> rewards = const {},
  }) {
    final req = <int>[];
    var prev = first;
    for (var i = 0; i < levels - 1; i++) {
      req.add(prev);
      prev = generator.next(prev);
    }
    return LevelCurve(req, brackets: brackets, rewards: rewards, generator: generator);
  }

  final List<int> requirements;
  final List<LevelBracket> brackets;

  /// Level -> currency rewards granted once when reached.
  final Map<int, Map<String, int>> rewards;
  final CurveGenerator generator;
  late final List<int> _cumulative;

  int get maxLevel => requirements.length + 1;
  int get maxXp => _cumulative.last;

  /// Total XP needed to reach [level].
  int xpForLevel(int level) => _cumulative[(level - 1).clamp(0, requirements.length)];

  int capXp(int xp) => xp.clamp(0, maxXp);

  int levelOf(int xp) {
    final x = capXp(xp);
    var lo = 0, hi = _cumulative.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_cumulative[mid] <= x) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo + 1;
  }

  /// XP gained inside the current level, and needed for the next (0 at top).
  (int into, int need) progress(int xp) {
    final l = levelOf(xp);
    if (l >= maxLevel) return (0, 0);
    return (capXp(xp) - xpForLevel(l), requirements[l - 1]);
  }

  String? bracketOf(int level) {
    for (final b in brackets) {
      if (level >= b.from && level <= b.to) return b.name;
    }
    return null;
  }

  /// Adds [count] levels at the top using [gen] (or the curve's generator).
  LevelCurve extend(int count, [CurveGenerator? gen]) {
    final g = gen ?? generator;
    final req = List<int>.of(requirements);
    for (var i = 0; i < count; i++) {
      req.add(req.isEmpty ? 100 : g.next(req.last));
    }
    return LevelCurve(req, brackets: brackets, rewards: rewards, generator: g);
  }

  /// Removes [count] levels from the top (never below level 1).
  LevelCurve removeTop(int count) => LevelCurve(
        requirements.take(math.max(0, requirements.length - count)).toList(),
        brackets: brackets,
        rewards: {for (final e in rewards.entries) if (e.key <= math.max(1, maxLevel - count)) e.key: e.value},
        generator: generator,
      );

  /// Changes one level's requirement by hand.
  LevelCurve withRequirement(int level, int xp) {
    final req = List<int>.of(requirements);
    if (level >= 1 && level <= req.length) req[level - 1] = xp;
    return LevelCurve(req, brackets: brackets, rewards: rewards, generator: generator);
  }

  Map<String, Object?> toJson() => {
        'requirements': requirements,
        'brackets': [for (final b in brackets) b.toJson()],
        'rewards': {for (final e in rewards.entries) '${e.key}': e.value},
        'generator': generator.toJson(),
      };

  /// Either explicit `requirements`, or `levels` + `first` (+ `generator`).
  factory LevelCurve.fromJson(Map<String, Object?> j) {
    final brackets = [
      for (final b in (j['brackets'] as List? ?? const []))
        if (b is Map) LevelBracket.fromJson(Map<String, Object?>.from(b)),
    ];
    final rewards = <int, Map<String, int>>{};
    final r = j['rewards'];
    if (r is Map) {
      r.forEach((k, v) {
        final lvl = int.tryParse('$k');
        if (lvl != null && v is Map) {
          rewards[lvl] = {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()};
        }
      });
    }
    final gen = j['generator'] is Map
        ? CurveGenerator.fromJson(Map<String, Object?>.from(j['generator'] as Map))
        : const CurveGenerator();
    final req = j['requirements'];
    if (req is List && req.isNotEmpty) {
      return LevelCurve([for (final x in req) (x as num).toInt()], brackets: brackets, rewards: rewards, generator: gen);
    }
    return LevelCurve.generate(
      levels: (j['levels'] as num?)?.toInt() ?? 30,
      first: (j['first'] as num?)?.toInt() ?? 100,
      generator: gen,
      brackets: brackets,
      rewards: rewards,
    );
  }
}
