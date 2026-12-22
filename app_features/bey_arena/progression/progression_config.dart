import 'dart:convert';

import '../engine/config/game_config.dart';
import '../engine/model/part_spec.dart';
import 'level_curve.dart';

/// One currency of the multi-coin economy.
class CurrencyDef {
  const CurrencyDef(this.id, this.name);
  final String id;
  final String name;
}

/// A cost in one or more currencies (all must be paid), e.g. {mc: 200}.
typedef Cost = Map<String, int>;

enum BladeRarity {
  common,
  rare,
  epic;

  static BladeRarity parse(Object? v) =>
      BladeRarity.values.firstWhere((r) => r.name == '$v', orElse: () => BladeRarity.common);
}

class BannerDef {
  const BannerDef({
    required this.id,
    required this.name,
    required this.cost,
    required this.cost10,
    this.weights = const {BladeRarity.common: 70, BladeRarity.rare: 25, BladeRarity.epic: 5},
    this.pityEvery = 30,
    this.spirits = const {BladeRarity.common: 1, BladeRarity.rare: 3, BladeRarity.epic: 8},
  });

  final String id;
  final String name;
  final Cost cost;
  final Cost cost10;
  final Map<BladeRarity, int> weights;

  /// An epic at the latest on this pull since the last epic.
  final int pityEvery;

  /// Spirits per drop by rarity.
  final Map<BladeRarity, int> spirits;

  factory BannerDef.fromJson(Map<String, Object?> j) {
    Map<BladeRarity, int> rmap(Object? v, Map<BladeRarity, int> d) {
      if (v is! Map) return d;
      return {for (final r in BladeRarity.values) if (v[r.name] is num) r: (v[r.name] as num).toInt()};
    }

    return BannerDef(
      id: '${j['id']}',
      name: '${j['name'] ?? j['id']}',
      cost: _cost(j['cost']),
      cost10: _cost(j['cost10']),
      weights: rmap(j['weights'], const {BladeRarity.common: 70, BladeRarity.rare: 25, BladeRarity.epic: 5}),
      pityEvery: (j['pityEvery'] as num?)?.toInt() ?? 30,
      spirits: rmap(j['spirits'], const {BladeRarity.common: 1, BladeRarity.rare: 3, BladeRarity.epic: 8}),
    );
  }
}

Cost _cost(Object? v) => v is Map
    ? {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()}
    : const {};

/// Battle rewards (game XP, bey XP, currencies).
class RewardRules {
  const RewardRules({
    this.winXp = 60,
    this.lossXp = 25,
    this.koXp = 10,
    this.beyXpShare = 1.0,
    this.win = const {'mc': 80, 'tokens': 1},
    this.loss = const {'mc': 30},
  });

  final int winXp;
  final int lossXp;

  /// Extra XP per opponent bey knocked out.
  final int koXp;

  /// Share of the player XP each bey that fought receives.
  final double beyXpShare;
  final Cost win;
  final Cost loss;

  factory RewardRules.fromJson(Map<String, Object?> j) => RewardRules(
        winXp: (j['winXp'] as num?)?.toInt() ?? 60,
        lossXp: (j['lossXp'] as num?)?.toInt() ?? 25,
        koXp: (j['koXp'] as num?)?.toInt() ?? 10,
        beyXpShare: (j['beyXpShare'] as num?)?.toDouble() ?? 1.0,
        win: j['win'] == null ? const {'mc': 80, 'tokens': 1} : _cost(j['win']),
        loss: j['loss'] == null ? const {'mc': 30} : _cost(j['loss']),
      );
}

/// Shop prices for blades, ratchets and bits (CX breakdown parts are not
/// sold).
class ShopRules {
  const ShopRules({
    this.blade = const [{'mc': 600}],
    this.ratchet = const [{'mc': 150}, {'tokens': 3}],
    this.bit = const [{'mc': 200}, {'gems': 15}],
    this.rarityFactor = const {BladeRarity.common: 1.0, BladeRarity.rare: 1.8, BladeRarity.epic: 3.0},
    this.bitStatFactor = 1.0,
    this.overrides = const {},
    this.archetypeFactor = const {
      Archetype.attack: 1.1,
      Archetype.defense: 1.0,
      Archetype.stamina: 1.0,
      Archetype.balance: 1.05,
      Archetype.unknown: 1.0,
    },
    this.maxUnlockLevel = 20,
  });

  /// Alternative prices (pay any one). An empty [blade] list keeps blades
  /// out of the shop (summons and level unlocks only).
  final List<Cost> blade;
  final List<Cost> ratchet;
  final List<Cost> bit;
  final Map<Archetype, double> archetypeFactor;

  /// Blade prices are multiplied by their rarity's factor.
  final Map<BladeRarity, double> rarityFactor;

  /// How much a bit's stats move its price: a bit with stats 20% above the
  /// average bit costs 20% more at 1.0 (clamped to x0.6-x2.5). 0 = flat.
  final double bitStatFactor;

  /// Fixed prices for single parts, by scoped id ("bit:12") or lower-case
  /// name; they replace the computed ones.
  final Map<String, List<Cost>> overrides;

  /// Parts unlock in the shop spread between level 1 and this.
  final int maxUnlockLevel;

  factory ShopRules.fromJson(Map<String, Object?> j) {
    List<Cost> list(Object? v, List<Cost> d) =>
        v is List ? [for (final c in v) _cost(c)] : d;
    const d = ShopRules();
    final rf = j['rarityFactor'];
    final ov = j['overrides'];
    return ShopRules(
      blade: list(j['blade'], d.blade),
      ratchet: list(j['ratchet'], d.ratchet),
      bit: list(j['bit'], d.bit),
      rarityFactor: rf is Map
          ? {
              for (final r in BladeRarity.values)
                r: (rf[r.name] as num?)?.toDouble() ?? d.rarityFactor[r] ?? 1.0,
            }
          : d.rarityFactor,
      bitStatFactor: (j['bitStatFactor'] as num?)?.toDouble() ?? d.bitStatFactor,
      overrides: ov is Map
          ? {
              for (final e in ov.entries)
                if (e.value is List) '${e.key}'.toLowerCase(): list(e.value, const []),
            }
          : const {},
      maxUnlockLevel: (j['maxUnlockLevel'] as num?)?.toInt() ?? 20,
    );
  }
}

/// Skill points (currency "sp", spent in the skill trees).
class SkillPointRules {
  const SkillPointRules({
    this.perBeyLevel = 1,
    this.perPlayerLevel = 1,
    this.rewards = defaultRewards,
  });

  /// v5: skill points per result. The server can override these (SQL
  /// table `arena_sp_rewards`, see sql/160): `BeyArenaSetup.spRewards`.
  static const defaultRewards = {
    'npc_win': 1,
    'npc_loss': 0,
    'campaign_clear': 1,
    'campaign_first_clear': 2,
    'campaign_loss': 0,
    'pvp_win': 2,
    'pvp_loss': 1,
  };
  final Map<String, int> rewards;

  int reward(String key) => rewards[key] ?? defaultRewards[key] ?? 0;

  SkillPointRules withRewards(Map<String, int> over) => SkillPointRules(
        perBeyLevel: perBeyLevel,
        perPlayerLevel: perPlayerLevel,
        rewards: {...rewards, ...over},
      );

  /// Granted each time any bey levels up.
  final int perBeyLevel;

  /// Granted each time the player levels up.
  final int perPlayerLevel;

  factory SkillPointRules.fromJson(Map<String, Object?> j) => SkillPointRules(
        perBeyLevel: (j['perBeyLevel'] as num?)?.toInt() ?? 1,
        perPlayerLevel: (j['perPlayerLevel'] as num?)?.toInt() ?? 1,
        rewards: {
          ...defaultRewards,
          if (j['rewards'] is Map)
            for (final e in (j['rewards'] as Map).entries)
              if (e.value is num) '${e.key}': (e.value as num).toInt(),
        },
      );
}

/// v5 game mode auras as a player skill tree: unlock and level each aura
/// with skill points, carry up to [maxCarried] into battle.
class AuraRules {
  const AuraRules({
    this.list = AuraDef.standard,
    this.starting = const {'slow_opponent': 1},
    this.unlockCost = 2,
    this.levelCostBase = 2,
    this.levelCostPerLevel = 1,
    this.maxCarried = 3,
  });

  final List<AuraDef> list;

  /// Auras (and levels) every new profile starts with; also the first
  /// loadout.
  final Map<String, int> starting;

  /// Skill points to unlock an aura (level 1), and to raise it to level L:
  /// levelCostBase + levelCostPerLevel × (L - 2).
  final int unlockCost;
  final int levelCostBase;
  final int levelCostPerLevel;
  final int maxCarried;

  AuraDef? byId(String id) => list.where((a) => a.id == id).firstOrNull;

  /// Skill points to go from [level] to level + 1 (null at the top).
  int? costFrom(String id, int level) {
    final a = byId(id);
    if (a == null || level >= a.maxLevel) return null;
    return level <= 0 ? unlockCost : levelCostBase + levelCostPerLevel * (level - 1);
  }

  factory AuraRules.fromJson(Map<String, Object?> j) {
    const d = AuraRules();
    final st = j['starting'];
    return AuraRules(
      list: j['list'] is List
          ? [
              for (final a in j['list'] as List)
                if (a is Map) AuraDef.fromJson(Map<String, Object?>.from(a)),
            ]
          : d.list,
      starting: st is Map
          ? {for (final e in st.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()}
          : d.starting,
      unlockCost: (j['unlockCost'] as num?)?.toInt() ?? d.unlockCost,
      levelCostBase: (j['levelCostBase'] as num?)?.toInt() ?? d.levelCostBase,
      levelCostPerLevel: (j['levelCostPerLevel'] as num?)?.toInt() ?? d.levelCostPerLevel,
      maxCarried: (j['maxCarried'] as num?)?.toInt() ?? d.maxCarried,
    );
  }
}

class ProgressionConfig {
  ProgressionConfig({
    LevelCurve? playerCurve,
    LevelCurve? beyCurve,
    this.currencies = const [
      CurrencyDef('mc', 'MC'),
      CurrencyDef('gems', 'Gems'),
      CurrencyDef('tokens', 'Battle tokens'),
      CurrencyDef('sp', 'Skill points'),
    ],
    this.startingWallet = const {'mc': 500, 'gems': 60},
    this.starterBlades = 3,
    this.starterRatchets = 2,
    this.starterBits = 3,
    this.unlockEveryLevels = 3,
    this.unlockSpirits = 10,
    this.spiritXp = 40,
    this.masteryCosts = const [
      {'spirits': 5, 'mc': 100},
      {'spirits': 10, 'mc': 200},
      {'spirits': 15, 'mc': 300},
      {'spirits': 20, 'mc': 450},
      {'spirits': 30, 'mc': 600},
      {'spirits': 40, 'mc': 800},
      {'spirits': 55, 'mc': 1000},
      {'spirits': 70, 'mc': 1300},
      {'spirits': 90, 'mc': 1600},
      {'spirits': 120, 'mc': 2000},
    ],
    this.banners = const [
      BannerDef(id: 'standard', name: 'Spirit Summon', cost: {'mc': 100}, cost10: {'mc': 900}),
    ],
    this.rewards = const RewardRules(),
    this.shop = const ShopRules(),
    this.rarityByName = const {},
    this.exchange = const {'gems': 10, 'tokens': 25},
    this.skillPoints = const SkillPointRules(),
    this.currencyMigration = const {'coins': 'mc'},
    this.auras = const AuraRules(),
  })  : playerCurve = playerCurve ??
            LevelCurve.generate(
              levels: 50,
              first: 100,
              generator: const CurveGenerator(constant: 40, ratio: 1.04),
              brackets: const [
                LevelBracket(1, 9, 'Rookie'),
                LevelBracket(10, 19, 'Blader'),
                LevelBracket(20, 34, 'Ace'),
                LevelBracket(35, 49, 'Champion'),
                LevelBracket(50, 50, 'Legend'),
              ],
              rewards: const {
                5: {'mc': 300},
                10: {'gems': 30},
                15: {'mc': 600},
                20: {'gems': 50},
                30: {'gems': 80},
                40: {'gems': 100},
                50: {'gems': 200},
              },
            ),
        beyCurve = beyCurve ??
            LevelCurve.generate(levels: 30, first: 80, generator: const CurveGenerator(constant: 30, ratio: 1.03));

  final LevelCurve playerCurve;
  final LevelCurve beyCurve;
  final List<CurrencyDef> currencies;
  final Cost startingWallet;
  final int starterBlades;
  final int starterRatchets;
  final int starterBits;

  /// A random locked blade unlocks every this many player levels.
  final int unlockEveryLevels;

  /// Spirits needed to unlock a locked blade in the crafter.
  final int unlockSpirits;

  /// Bey XP per spirit fed in the crafter.
  final int spiritXp;

  /// Mastery n+1 costs masteryCosts[n] ("spirits" = that blade's spirits).
  final List<Cost> masteryCosts;
  final List<BannerDef> banners;
  final RewardRules rewards;
  final ShopRules shop;

  /// Lower-case name fragment -> rarity (otherwise a stable hash decides).
  final Map<String, BladeRarity> rarityByName;

  /// MC paid for one unit of another currency (gems, tokens). Currencies
  /// missing here can't be bought. MC is never bought with them.
  final Map<String, int> exchange;
  /// Not final: the server values (`arena_sp_rewards`) are merged in on
  /// load with `skillPoints = skillPoints.withRewards(...)`.
  SkillPointRules skillPoints;

  /// Old currency id -> new id, applied to saved wallets on load (v4.3
  /// renamed coins to MC).
  final Map<String, String> currencyMigration;

  /// v5 game mode auras (skill tree, loadout).
  final AuraRules auras;

  int get maxMastery => masteryCosts.length;

  String currencyName(String id) =>
      currencies.where((c) => c.id == id).map((c) => c.name).firstOrNull ??
      switch (id) {
        'spirits' => 'Spirits',
        'sp' => 'Skill points',
        'mc' => 'MC',
        _ => id,
      };

  factory ProgressionConfig.fromJsonString(String s) =>
      ProgressionConfig.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory ProgressionConfig.fromJson(Map<String, Object?> j) {
    Map<String, Object?>? m(String k) => j[k] is Map ? Map<String, Object?>.from(j[k] as Map) : null;
    final d = ProgressionConfig();
    return ProgressionConfig(
      playerCurve: m('playerCurve') == null ? null : LevelCurve.fromJson(m('playerCurve')!),
      beyCurve: m('beyCurve') == null ? null : LevelCurve.fromJson(m('beyCurve')!),
      currencies: j['currencies'] is List
          ? [
              for (final c in j['currencies'] as List)
                if (c is Map) CurrencyDef('${c['id']}', '${c['name'] ?? c['id']}'),
            ]
          : d.currencies,
      startingWallet: j['startingWallet'] == null ? d.startingWallet : _cost(j['startingWallet']),
      starterBlades: (j['starterBlades'] as num?)?.toInt() ?? d.starterBlades,
      starterRatchets: (j['starterRatchets'] as num?)?.toInt() ?? d.starterRatchets,
      starterBits: (j['starterBits'] as num?)?.toInt() ?? d.starterBits,
      unlockEveryLevels: (j['unlockEveryLevels'] as num?)?.toInt() ?? d.unlockEveryLevels,
      unlockSpirits: (j['unlockSpirits'] as num?)?.toInt() ?? d.unlockSpirits,
      spiritXp: (j['spiritXp'] as num?)?.toInt() ?? d.spiritXp,
      masteryCosts: j['masteryCosts'] is List ? [for (final c in j['masteryCosts'] as List) _cost(c)] : d.masteryCosts,
      banners: j['banners'] is List
          ? [for (final b in j['banners'] as List) if (b is Map) BannerDef.fromJson(Map<String, Object?>.from(b))]
          : d.banners,
      rewards: m('rewards') == null ? d.rewards : RewardRules.fromJson(m('rewards')!),
      shop: m('shop') == null ? d.shop : ShopRules.fromJson(m('shop')!),
      rarityByName: m('rarityByName') == null
          ? const {}
          : {for (final e in m('rarityByName')!.entries) e.key.toLowerCase(): BladeRarity.parse(e.value)},
      exchange: j['exchange'] == null ? d.exchange : _cost(j['exchange']),
      skillPoints: m('skillPoints') == null ? d.skillPoints : SkillPointRules.fromJson(m('skillPoints')!),
      currencyMigration: m('currencyMigration') == null
          ? d.currencyMigration
          : {for (final e in m('currencyMigration')!.entries) e.key: '${e.value}'},
      auras: m('auras') == null ? d.auras : AuraRules.fromJson(m('auras')!),
    );
  }
}
