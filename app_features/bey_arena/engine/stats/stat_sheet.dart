/// Runtime stats of a bey in battle. Base values come from the parts and
/// progression; keywords and statuses add modifiers every tick through a
/// [StatSink] (the same idea as Dota 2 modifiers).
enum StatId {
  maxHp,
  attack,
  defense,
  stamina,
  burstRes,
  dash,
  height,
  massGrams,
  radiusMm,
  maxSpin,

  /// Feel, from the parts (0-1 unless noted; see MotionConfig).
  contactPoints, // count
  bladeUnbalance,
  recoilBias,
  aggression,
  moveVariance,
  orbitRadius,
  pocketEscape,
  grip,

  /// Multipliers (base 1).
  spinDrain,
  drive,
  friction,
  damageDealt,
  damageTaken,
  burstChance,
  dashCharge,

  /// Additive (base 0).
  guard,
  burstThreshold,
  xtremeGrab,
  regenPerSec,
}

/// Collects one tick's modifiers.
abstract class StatSink {
  void add(StatId id, double v);
  void mult(StatId id, double v);

  /// Forces a value after adds and multipliers (last one wins).
  void set(StatId id, double v);
}

class StatSheet implements StatSink {
  StatSheet(Map<StatId, double> base) : _base = Map.of(base) {
    for (final id in StatId.values) {
      _base.putIfAbsent(id, () => _defaultBase(id));
    }
    _final.addAll(_base);
  }

  final Map<StatId, double> _base;
  final Map<StatId, double> _add = {};
  final Map<StatId, double> _mult = {};
  final Map<StatId, double> _set = {};
  final Map<StatId, double> _final = {};

  /// Base value of a stat nobody set (1 for multipliers, 0 otherwise).
  static double defaultBaseOf(StatId id) => _defaultBase(id);

  static double _defaultBase(StatId id) => switch (id) {
        StatId.spinDrain ||
        StatId.drive ||
        StatId.friction ||
        StatId.damageDealt ||
        StatId.damageTaken ||
        StatId.burstChance ||
        StatId.dashCharge =>
          1,
        _ => 0,
      };

  double base(StatId id) => _base[id] ?? 0;

  void setBase(StatId id, double v) => _base[id] = v;

  /// Final value from the last [recompute].
  double operator [](StatId id) => _final[id] ?? 0;

  void beginTick() {
    _add.clear();
    _mult.clear();
    _set.clear();
  }

  @override
  void add(StatId id, double v) => _add[id] = (_add[id] ?? 0) + v;

  @override
  void mult(StatId id, double v) => _mult[id] = (_mult[id] ?? 1) * v;

  @override
  void set(StatId id, double v) => _set[id] = v;

  void recompute() {
    for (final id in StatId.values) {
      final v = ((_base[id] ?? 0) + (_add[id] ?? 0)) * (_mult[id] ?? 1);
      _final[id] = _set[id] ?? v;
    }
  }

  Map<StatId, double> get snapshot => Map.unmodifiable(_final);
}
