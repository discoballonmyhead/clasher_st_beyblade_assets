import 'dart:math' as math;

import '../config/arena_config.dart';
import '../mechanics/builtin_keywords.dart';
import '../mechanics/keyword.dart';
import '../mechanics/keyword_spec.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stats/stat_sheet.dart';

/// Turns a [BeyBuild] into base stats and keyword specs. Missing part data
/// comes from [ArenaConfig.defaults]. Dual-mode stats use the chosen mode;
/// dynamic stats start at their first value and get a `dynamic_stat`
/// keyword.
class ResolvedBey {
  const ResolvedBey(this.build, this.base, this.keywords, this.filledIn);

  final BeyBuild build;
  final Map<StatId, double> base;
  final List<KeywordSpec> keywords;

  /// "part:stat" entries that came from config defaults (for debug views).
  final List<String> filledIn;
}

class BeyResolver {
  const BeyResolver(this.config);

  final ArenaConfig config;

  double _norm(double v) => v / config.combat.statRef;

  ResolvedBey resolve(BeyBuild b) {
    final filled = <String>[];
    final totals = {for (final s in PartStat.values) s: 0.0};
    final keywords = <KeywordSpec>[];

    for (final part in b.parts) {
      final arch = part.archetype;
      for (final s in PartStat.values) {
        final v = part.stat(s);
        double value;
        if (!v.isKnown) {
          value = config.defaults.stat(part.kind, arch, s);
          filled.add('${part.kind.name}:${s.name}');
        } else {
          switch (v.mode) {
            case StatPairMode.single:
              value = v.first!;
            case StatPairMode.dynamic:
              value = v.first!;
              final already = part.keywords.any((k) =>
                  k.id == 'dynamic_stat' && k.str('stat', '') == s.name);
              if (!already && v.second != null) {
                keywords.add(KeywordSpec('dynamic_stat', {
                  'stat': s.name,
                  'from': v.first,
                  'to': v.second,
                  'at': 0.75,
                  'part': part.id,
                }));
              }
            case StatPairMode.dualMode:
              final mode = b.modeOf(part.kind);
              value = (mode == 0 ? v.first : (v.second ?? v.first))!;
          }
        }
        if (s == PartStat.height) continue;
        totals[s] = totals[s]! + value;
      }
      for (final k in part.keywords) {
        if (k.id == 'dual_mode') {
          keywords.add(k.withParams({'mode': b.modeOf(part.kind), 'part': part.id}));
        } else {
          keywords.add(k);
        }
      }
      if (part.hasDualMode && !part.keywords.any((k) => k.id == 'dual_mode')) {
        keywords.add(KeywordSpec('dual_mode', {
          'mode': b.modeOf(part.kind),
          'part': part.id,
          if (part.modeLabels.isNotEmpty) 'labels': part.modeLabels,
        }));
      }
    }

    // A bey that takes a ratchet but has none (old save, empty catalog)
    // still battles as blade + ratchet + bit: the default ratchet fills in.
    if (b.missingRatchet) {
      for (final s in PartStat.values) {
        if (s == PartStat.height) continue;
        totals[s] = totals[s]! + config.defaults.stat(PartKind.ratchet, Archetype.unknown, s);
        filled.add('ratchet:${s.name}');
      }
    }

    // Height: the ratchet's height when known, else the parts' height stats
    // (the carrier's, for a built-in ratchet), else the default ratchet
    // height.
    final r = b.ratchet;
    double height;
    if (r?.heightMm != null) {
      height = r!.heightMm!;
    } else {
      final known = b.parts
          .map((p) => p.stat(PartStat.height))
          .where((v) => v.isKnown)
          .map((v) => v.first!)
          .fold<double>(0, (a, v) => a + v);
      height = known > 0
          ? known
          : config.defaults.stat(PartKind.ratchet, r?.archetype ?? Archetype.unknown, PartStat.height);
    }

    var mass = 0.0;
    for (final p in b.parts) {
      if (p.massGrams == null || p.massGrams! <= 0) {
        filled.add('${p.kind.name}:mass');
        mass += config.defaults.mass(p.kind);
      } else {
        mass += p.massGrams!;
      }
    }
    // No ratchet part: a built-in ratchet weighs in with its carrier (blade
    // or bit), so add the default ratchet mass only when the carrier's own
    // mass is unknown. A missing ratchet always gets the default.
    final carrier = b.ratchetCarrier;
    if (b.ratchet == null &&
        (carrier == null || carrier.massGrams == null || carrier.massGrams! <= 0)) {
      mass += config.defaults.mass(PartKind.ratchet);
      if (carrier == null) filled.add('ratchet:mass');
    }

    final c = config.combat;
    final lvl = math.max(0, b.level - 1);
    // statScale: minions are weaker (below 1), stage bosses can be
    // stronger. Size (scale) never changes stats.
    final ss = b.statScale > 0 ? b.statScale : 1.0;
    final statLevel = (1 + c.levelStatPerLevel * lvl + 0.01 * b.mastery) * ss;
    final hpLevel = (1 + c.levelHpPerLevel * lvl + 0.01 * b.mastery) * ss;
    double bonus(StatId id) => 1 + (b.statBonus[id] ?? 0);

    final atk = totals[PartStat.attack]! * statLevel * bonus(StatId.attack);
    final def = totals[PartStat.defense]! * statLevel * bonus(StatId.defense);
    final sta = totals[PartStat.stamina]! * statLevel * bonus(StatId.stamina);
    final bur = totals[PartStat.burstRes]! * statLevel * bonus(StatId.burstRes);
    final dash = totals[PartStat.dash]! * bonus(StatId.dash);

    final maxHp = c.hpBase *
        (1 + c.hpPerDefense * _norm(def) + c.hpPerBurstRes * _norm(bur)) *
        hpLevel *
        bonus(StatId.maxHp);
    final maxSpin = c.spinBase * (1 + c.spinPerStamina * _norm(sta)) * bonus(StatId.maxSpin);

    registerBuiltinKeywords();
    _dropRepeats(keywords);
    keywords.addAll(b.extraKeywords);
    if (!config.abilities) {
      keywords.removeWhere((k) => KeywordRegistry.instance.isAbility(k.id));
    }

    // A blade that comes apart (Bullet Griffon) splits at half HP unless
    // part_mechanics.json sets its own split.
    if (b.blade.canSplitIntoParts && !keywords.any((k) => k.id == 'split')) {
      keywords.add(const KeywordSpec('split', {'hp': 0.5}));
    }

    final feel = config.motion.feelOf(b.blade, b.ratchet, b.bit);
    final diameter = b.blade.diameterMm;
    final radius = (diameter != null && diameter > 0 ? diameter / 2 : config.physics.beyRadiusMm) *
        (b.scale > 0 ? b.scale : 1);

    final out = <StatId, double>{
        StatId.maxHp: maxHp,
        StatId.attack: atk,
        StatId.defense: def,
        StatId.stamina: sta,
        StatId.burstRes: bur,
        StatId.dash: dash,
        StatId.height: height,
        StatId.massGrams: mass,
        StatId.radiusMm: radius,
        StatId.maxSpin: maxSpin,
        StatId.contactPoints: feel.contactPoints,
        StatId.bladeUnbalance: feel.bladeUnbalance,
        StatId.recoilBias: feel.recoil,
        StatId.aggression: feel.aggression,
        StatId.moveVariance: feel.moveVariance,
        StatId.orbitRadius: feel.orbitRadius,
        StatId.pocketEscape: feel.ratchetUnbalance,
        StatId.grip: feel.grip,
    };
    // v5: per-stat modifiers for every other stat (campaign bosses etc.):
    // additive stats get the value added, the rest are multiplied by
    // 1 + value. Mass and size can be changed this way too.
    b.statBonus.forEach((id, v) {
      if (_bonusApplied.contains(id)) return;
      if (_additive.contains(id)) {
        out[id] = (out[id] ?? 0) + v;
      } else {
        out[id] = (out[id] ?? StatSheet.defaultBaseOf(id)) * (1 + v);
      }
    });
    return ResolvedBey(b, out, keywords, filled);
  }

  /// The same ability on two parts counts once, so two Hardens don't take
  /// turns forever. The blade's comes first.
  static void _dropRepeats(List<KeywordSpec> keywords) {
    final seen = <String>{};
    keywords.retainWhere(
        (k) => !KeywordRegistry.instance.isAbility(k.id) || seen.add(k.id));
  }

  static const _bonusApplied = {
    StatId.attack,
    StatId.defense,
    StatId.stamina,
    StatId.burstRes,
    StatId.dash,
    StatId.maxHp,
    StatId.maxSpin,
  };
  static const _additive = {
    StatId.guard,
    StatId.burstThreshold,
    StatId.xtremeGrab,
    StatId.regenPerSec,
  };
}
