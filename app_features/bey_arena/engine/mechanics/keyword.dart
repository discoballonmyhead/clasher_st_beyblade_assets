import '../config/arena_config.dart';
import '../core/rng.dart';
import '../core/vec2.dart';
import '../model/bey_build.dart';
import '../sim/events.dart';
import '../sim/unit.dart';
import '../sim/zones.dart';
import '../stadium/stadium.dart';
import '../stats/stat_sheet.dart';
import 'keyword_spec.dart';

// =============================================================================
// KEYWORDS
// Every special rule is a keyword: a class registered by id, created from a
// KeywordSpec (id + params) on a part, a bey or a skill node. Hooks run
// inside the battle loop. Add a mechanic = write a class + register it.
// =============================================================================

/// What the battle exposes to keywords and statuses.
abstract class BattleContext {
  ArenaConfig get config;
  StadiumSpec get stadium;
  ArenaRng get rng;

  /// Seconds since the round started.
  double get time;

  Iterable<BeyUnit> get units;
  Iterable<BeyUnit> opponentsOf(BeyUnit u);
  BeyUnit? nearestOpponent(BeyUnit u);

  void emit(ArenaEvent e);

  /// Adds or refreshes a status (see StatusRegistry).
  void applyStatus(BeyUnit target, String statusId, double seconds,
      {BeyUnit? source, int stacks = 1});

  /// Direct damage outside a collision (abilities). [pierce] skips guard.
  void dealDamage(BeyUnit target, double amount,
      {BeyUnit? source, bool pierce = false, String? cause});

  /// Replaces [unit] by new units built from [children] (see `split`).
  List<BeyUnit> split(BeyUnit unit, List<SplitChild> children);

  /// Replaces [unit] by one new unit per build (a blade that comes apart
  /// into real parts). Each keeps the parent's HP share and spin.
  List<BeyUnit> splitInto(BeyUnit unit, List<BeyBuild> builds);

  /// Puts a patch on the floor (ice, fire, a magnet field).
  void addZone(FloorZone z);

  /// True when a bey of [radius] fits at [p]: on the platform and clear of
  /// walls and barriers.
  bool isFree(Vec2 p, double radius);

  /// Adds a keyword to a unit mid-battle (mode keywords, skill effects).
  KeywordInstance? attachKeyword(BeyUnit unit, KeywordSpec spec);
}

/// One child of a split: stat multipliers and its share of the parent's HP.
class SplitChild {
  const SplitChild({this.label, this.multipliers = const {}, this.hpShare = 0.5});
  final String? label;
  final Map<StatId, double> multipliers;
  final double hpShare;
}

/// A collision being resolved. Keywords may change any field in
/// [KeywordInstance.onBeforeHit].
class HitContext {
  HitContext({
    required this.attacker,
    required this.defender,
    required this.impulse,
    required this.damage,
    required this.recoil,
    required this.defenderSpinLoss,
    required this.attackerSpinLoss,
    required this.xtreme,
  });

  final BeyUnit attacker;
  final BeyUnit defender;

  /// Newton-seconds.
  final double impulse;
  double damage;
  double recoil;
  double defenderSpinLoss;
  double attackerSpinLoss;

  /// The attacker was dashing on the Xtreme line.
  final bool xtreme;

  /// Skip the defender's guard: damage goes straight to HP.
  bool pierce = false;

  /// Moves the defender's burst threshold for this hit only.
  double burstThresholdDelta = 0;
  double burstChanceMultiplier = 1;

  /// Statuses to put on the defender after the hit: id -> seconds.
  final Map<String, double> applyToDefender = {};

  bool involves(BeyUnit u) => identical(u, attacker) || identical(u, defender);
}

abstract class KeywordInstance {
  KeywordInstance(this.spec);

  final KeywordSpec spec;
  late final BeyUnit unit;

  String get id => spec.id;

  /// Shown as an icon / name in the battle UI.
  bool get visible => true;

  /// False for keywords a split child should not copy (e.g. split itself).
  bool get inheritOnSplit => true;

  void onAttach(BattleContext ctx) {}
  void onRoundStart(BattleContext ctx) {}
  void onTick(BattleContext ctx, double dt) {}
  void modifyStats(StatSink s, BattleContext ctx) {}

  /// True for keywords that change other beys' stats (auras). The battle
  /// then calls [modifyOther] for every other living bey each tick.
  bool get affectsOthers => false;
  void modifyOther(BeyUnit target, StatSink s, BattleContext ctx) {}
  void onBeforeHit(HitContext h, BattleContext ctx) {}
  void onAfterHit(HitContext h, BattleContext ctx) {}
  void onKnockedOut(BattleContext ctx) {}

  /// The bey bounced off a wall at [speed] (mm/s into it).
  void onWall(BattleContext ctx, Vec2 normal, double speed) {}

  /// Return true to stay in the round. The keyword must fix the cause
  /// itself (HP above 0 for a burst, back on the platform for a pocket).
  bool preventKnockOut(KoReason reason, BattleContext ctx) => false;
}

/// A keyword the bey casts by itself whenever its cooldown is ready and
/// [canCast] says yes. Params: `cooldown` (s), `initial` (first delay, s).
abstract class ActiveKeyword extends KeywordInstance {
  ActiveKeyword(super.spec);

  double get cooldown => spec.number('cooldown', 6);
  late double remaining = spec.number('initial', cooldown * 0.5);

  /// 0..1, for a cooldown ring in the UI.
  double get readiness => cooldown <= 0 ? 1 : (1 - remaining / cooldown).clamp(0.0, 1.0);

  bool canCast(BattleContext ctx) => true;
  void cast(BattleContext ctx);

  @override
  void onTick(BattleContext ctx, double dt) {
    if (remaining > 0) remaining -= dt;
    if (remaining > 0 || !unit.alive || unit.isSilenced) return;
    if (!canCast(ctx)) return;
    cast(ctx);
    remaining = cooldown;
    ctx.emit(AbilityCast(ctx.time, unit, id));
  }
}

typedef KeywordFactory = KeywordInstance Function(KeywordSpec spec);

class KeywordRegistry {
  KeywordRegistry._();
  static final KeywordRegistry instance = KeywordRegistry._();

  final Map<String, KeywordFactory> _factories = {};
  final Map<String, String> _descriptions = {};

  final Map<String, String> _names = {};
  final Set<String> _abilities = {};

  /// [ability]: one of the whacky ones, which a battle can switch off.
  void register(String id, KeywordFactory f,
      {String description = '', String? name, bool ability = false}) {
    _factories[id] = f;
    _descriptions[id] = description;
    if (name != null) _names[id] = name;
    ability ? _abilities.add(id) : _abilities.remove(id);
  }

  bool isAbility(String id) => _abilities.contains(id);

  Iterable<String> get abilityIds => _abilities;

  /// The display name, or null when none was given.
  String? nameOf(String id) => _names[id];

  bool has(String id) => _factories.containsKey(id);

  Iterable<String> get ids => _factories.keys;

  String describe(String id) => _descriptions[id] ?? '';

  /// Null (and ignored by the battle) for unknown ids, so content written
  /// for a newer engine never crashes an older one.
  KeywordInstance? create(KeywordSpec spec) => _factories[spec.id]?.call(spec);
}

/// Stat names used in keyword params ("attack", "maxHp", ...).
StatId? statIdByName(String name) {
  final n = name.trim().toLowerCase();
  for (final s in StatId.values) {
    if (s.name.toLowerCase() == n) return s;
  }
  return switch (n) {
    'hp' => StatId.maxHp,
    'burst_res' || 'burstresistance' => StatId.burstRes,
    'mass' => StatId.massGrams,
    'radius' => StatId.radiusMm,
    'spin' => StatId.maxSpin,
    _ => null,
  };
}
