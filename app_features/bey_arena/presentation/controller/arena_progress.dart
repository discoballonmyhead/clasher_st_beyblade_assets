import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../data/arena_parts_source.dart';
import '../../data/arena_profile_store.dart';
import '../../data/progression_loader.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/model/part_spec.dart';
import '../../progression/bey_arena_progression.dart';

/// What a finished match reports (from the battle page).
class BattleOutcome {
  const BattleOutcome({required this.winnerSide, required this.knockOuts, required this.fought});

  /// 0 = the player, 1 = the opponent, null = draw.
  final int? winnerSide;

  /// Opponent beys knocked out.
  final int knockOuts;

  /// Build ids of the player's beys that took part.
  final List<String> fought;
}

/// The player's game progress for the screens: loads the profile, runs the
/// rules and saves after every change. One instance in DI.
///
/// The test app saves locally; the main app's store uploads. The rules are
/// the same either way.
class ArenaProgress extends ChangeNotifier {
  ArenaProgress({
    required ArenaProfileStore store,
    required ArenaPartsSource parts,
    required ProgressionLoader loader,
    this.playerId = 'local',
    this.spRewards,
  })  : _store = store,
        _parts = parts,
        _loader = loader;

  final ArenaProfileStore _store;
  final ArenaPartsSource _parts;
  final ProgressionLoader _loader;
  final String playerId;

  /// v5: skill point amounts from the server (`arena_sp_rewards`); merged
  /// over progression.json on load. Errors keep the file's values.
  final Future<Map<String, int>> Function()? spRewards;

  static const ownedPrefix = 'owned:';

  ArenaRules? _rules;
  ArenaProfile? _profile;
  List<PartSpec> _blades = const [], _ratchets = const [], _bits = const [];
  Map<String, PartSpec> _byId = const {};
  Future<void>? _loading;
  Object? _error;

  bool get isReady => _rules != null && _profile != null;
  Object? get error => _error;
  ArenaRules get rules => _rules!;
  ProgressionConfig get config => rules.config;
  ArenaProfile get profile => _profile!;
  List<PartSpec> get blades => _blades;
  List<PartSpec> get ratchets => _ratchets;
  List<PartSpec> get bits => _bits;
  PartSpec? part(String? id) => id == null ? null : _byId[id];

  int get level => rules.playerLevel(profile);
  String? get bracket => config.playerCurve.bracketOf(level);
  (int, int) get levelProgress => config.playerCurve.progress(profile.xp);
  bool get isMaxLevel => level >= config.playerCurve.maxLevel;

  /// Loads once (safe to call from every screen).
  Future<void> ensureLoaded() => _loading ??= _load();

  /// Tries again after a failed load.
  Future<void> reload() {
    _loading = null;
    _error = null;
    return ensureLoaded();
  }

  Future<void> _load() async {
    try {
      final (config, trees) = await _loader.load();
      final fetch = spRewards;
      if (fetch != null) {
        try {
          config.skillPoints = config.skillPoints.withRewards(await fetch());
        } catch (e) {
          debugPrint('[bey_arena] skill point rewards: $e');
        }
      }
      _blades = await _parts.blades();
      _ratchets = await _parts.ratchets();
      _bits = await _parts.bits();
      _byId = {for (final p in [..._blades, ..._ratchets, ..._bits]) p.id: p};
      _rules = ArenaRules(config, trees);
      var p = await _store.loadProfile();
      if (p != null) {
        final scoped = _scopeIds(p);
        if (scoped != null) {
          p = scoped;
          await _store.saveProfile(p);
        }
        final migrated = _rules!.migrateWallet(p);
        if (migrated != null) {
          p = migrated;
          await _store.saveProfile(p);
        }
        final withAuras = _rules!.migrateAuras(p);
        if (withAuras != null) {
          p = withAuras;
          await _store.saveProfile(p);
        }
      }
      // A profile made before the parts catalog synced has no beys: start it again.
      final empty = p != null && p.roster.isEmpty && p.wins + p.losses == 0 && _blades.isNotEmpty;
      if (p == null || empty) {
        p = _rules!.newProfile(
          playerId: playerId,
          seed: DateTime.now().microsecondsSinceEpoch & 0x7FFFFFFF,
          blades: _blades,
          ratchets: _ratchets,
          bits: _bits,
        );
        await _store.saveProfile(p);
      } else if (p.roster.isEmpty && _blades.isNotEmpty) {
        // Made before the catalog had blades and already played (free
        // battles count), so it isn't started again above: keep its
        // progress and hand out the starter beys and parts now.
        final s = _rules!.newProfile(
          playerId: playerId,
          seed: p.rngState & 0x7FFFFFFF,
          blades: _blades,
          ratchets: _ratchets,
          bits: _bits,
        );
        final fixed = p.copy();
        fixed.roster.addAll(s.roster);
        fixed.parts.addAll(s.parts);
        if (fixed.team.isEmpty) fixed.team.addAll(s.team);
        p = fixed;
        await _store.saveProfile(p);
      }
      _profile = p;
      _error = null;
    } catch (e) {
      _error = e;
      _loading = null;
    }
    notifyListeners();
  }

  /// Profiles saved before v3.4 hold raw catalog dataIds, which repeat
  /// across kinds (blade 1, ratchet 1 and bit 1 are all "1"), so a lookup
  /// could find the wrong kind. Moves them to the kind-scoped ids
  /// ([PartSpec.scopedId]). Null when there is nothing to move.
  ArenaProfile? _scopeIds(ArenaProfile p) {
    final bladeIds = {for (final b in _blades) b.id};
    final ratchetIds = {for (final r in _ratchets) r.id};
    final bitIds = {for (final b in _bits) b.id};
    var changed = false;

    String? scope(Set<String> known, PartKind kind, String? id) {
      if (id == null || known.contains(id)) return id;
      final s = PartSpec.scopedId(kind, id);
      if (!known.contains(s)) return id;
      changed = true;
      return s;
    }

    String blade(String id) => scope(bladeIds, PartKind.blade, id)!;

    final roster = [
      for (final o in p.roster.values)
        {
          ...o.toJson(),
          'blade': blade(o.bladeId),
          if (o.ratchetId != null) 'ratchet': scope(ratchetIds, PartKind.ratchet, o.ratchetId),
          if (o.bitId != null) 'bit': scope(bitIds, PartKind.bit, o.bitId),
        },
    ];

    // An old id can't say whether it was a ratchet or a bit: keep every
    // kind it matches, so nothing the player owned goes missing.
    final parts = <String>{};
    for (final id in p.parts) {
      if (ratchetIds.contains(id) || bitIds.contains(id)) {
        parts.add(id);
        continue;
      }
      final r = PartSpec.scopedId(PartKind.ratchet, id);
      final b = PartSpec.scopedId(PartKind.bit, id);
      var hit = false;
      if (ratchetIds.contains(r)) {
        parts.add(r);
        hit = true;
      }
      if (bitIds.contains(b)) {
        parts.add(b);
        hit = true;
      }
      if (hit) {
        changed = true;
      } else {
        parts.add(id);
      }
    }

    final spirits = {for (final e in p.spirits.entries) blade(e.key): e.value};
    final team = [for (final id in p.team) blade(id)];
    if (!changed) return null;

    final j = p.toJson();
    j['roster'] = roster;
    j['parts'] = parts.toList()..sort();
    j['spirits'] = spirits;
    j['team'] = team;
    return ArenaProfile.fromJson(j);
  }

  Future<RuleResult> _apply(RuleResult r) async {
    if (r.ok && !identical(r.profile, _profile)) {
      _profile = r.profile;
      notifyListeners();
      await _store.saveProfile(r.profile);
    }
    return r;
  }

  // ── actions (each returns what happened, for messages and reward sheets)

  Future<RuleResult> buy(ShopItem item, int priceIndex) => _apply(rules.buy(profile, item, priceIndex));

  /// v5 game mode auras.
  Future<RuleResult> raiseAura(String id) => _apply(rules.raiseAura(profile, id));
  Future<RuleResult> setAuraLoadout(List<String> ids) => _apply(rules.setAuraLoadout(profile, ids));
  Future<RuleResult> setGameMode(bool game) => _apply(rules.setGameMode(profile, game));

  /// v5: skill points after a PvP battle.
  Future<RuleResult> recordPvp({required bool won}) => _apply(rules.applyPvp(profile, won: won));

  /// Auras the CPU carries in hub battles (level 1).
  static const cpuAuras = ['slow_opponent', 'stun_opponent', 'haste_self'];

  /// The aura loadout and levels for a battle (side 0).
  Map<int, List<String>> get auraLoadout => {0: List.of(profile.auraLoadout)};
  Map<int, Map<String, int>> get auraLevels => {0: Map.of(profile.auraLevels)};

  /// Buys gems or tokens with MC.
  Future<RuleResult> exchange(String currency, int amount) => _apply(rules.exchange(profile, currency, amount));

  Future<RuleResult> recordStage(StageSummary s) => _apply(rules.applyStage(
        profile,
        StageSummary(
          stageId: s.stageId,
          cleared: s.cleared,
          knockOuts: s.knockOuts,
          xp: s.xp,
          rewards: s.rewards,
          firstClear: s.firstClear,
          fought: [
            for (final id in s.fought)
              if (id.startsWith(ownedPrefix)) id.substring(ownedPrefix.length),
          ],
        ),
        blades: _blades,
      ));

  Future<RuleResult> summon(BannerDef banner, int count) => _apply(rules.summon(profile, banner, count, _blades));

  Future<RuleResult> unlockBlade(PartSpec blade) => _apply(rules.unlockBlade(profile, blade));

  Future<RuleResult> raiseMastery(String bladeId) => _apply(rules.raiseMastery(profile, bladeId));

  Future<RuleResult> feedSpirits(String bladeId, int count) => _apply(rules.feedSpirits(profile, bladeId, count));

  Future<RuleResult> unlockNode(PartSpec blade, String nodeId, int costIndex) =>
      _apply(rules.unlockNode(profile, blade, nodeId, costIndex));

  Future<RuleResult> equip(String bladeId,
          {String? ratchetId, bool clearRatchet = false, String? bitId, Map<PartKind, int>? modes}) =>
      _apply(rules.equip(profile, bladeId,
          ratchetId: ratchetId, clearRatchet: clearRatchet, bitId: bitId, modes: modes, parts: _byId));

  Future<RuleResult> setTeam(List<String> bladeIds) => _apply(rules.setTeam(profile, bladeIds));

  Future<RuleResult> toggleTeam(String bladeId) {
    final team = [...profile.team];
    team.contains(bladeId) ? team.remove(bladeId) : team.add(bladeId);
    return setTeam(team);
  }

  Future<RuleResult> rename(String name) {
    final p = profile.copy()..name = name.trim().isEmpty ? profile.name : name.trim();
    return _apply(RuleResult(p));
  }

  Future<RuleResult> recordBattle(BattleOutcome o) => _apply(rules.applyBattle(
        profile,
        BattleSummary(
          won: o.winnerSide == 0,
          draw: o.winnerSide == null,
          knockOuts: o.knockOuts,
          fought: [
            for (final id in o.fought)
              if (id.startsWith(ownedPrefix)) id.substring(ownedPrefix.length),
          ],
        ),
        blades: _blades,
      ));

  /// Starts over (test app only; asks first in the UI).
  Future<void> resetProgress() async {
    await _store.clearProfile();
    _profile = null;
    _loading = null;
    await ensureLoaded();
  }

  // ── battles ───────────────────────────────────────────────────────────

  /// True when this bey takes a ratchet and has none (it can't battle).
  bool missingRatchet(String bladeId) {
    final o = profile.roster[bladeId];
    return o != null && rules.missingRatchet(o, _byId);
  }

  BeyBuild? buildOf(String bladeId) {
    final o = profile.roster[bladeId];
    return o == null ? null : rules.buildOwned(o, _byId);
  }

  /// The team as engine builds (beys with missing parts are skipped).
  List<BeyBuild> teamBuilds() => profile.team.map(buildOf).whereType<BeyBuild>().toList();

  /// A CPU team near the player's level.
  List<BeyBuild> opponents(math.Random rng, int count) {
    if (_blades.isEmpty || _bits.isEmpty) return const [];
    final avg = profile.team.isEmpty
        ? 1
        : (profile.team.map((id) => rules.beyLevel(profile.roster[id]!)).fold<int>(0, (a, b) => a + b) /
                profile.team.length)
            .round();
    final maxLevel = config.beyCurve.maxLevel;
    final out = <BeyBuild>[];
    for (var i = 0; i < count; i++) {
      final blade = _blades[rng.nextInt(_blades.length)];
      final fits = _bits.where((b) => !PartSpec.conflict(blade, b)).toList();
      if (fits.isEmpty) continue;
      final bit = fits[rng.nextInt(fits.length)];
      final builtIn = blade.integratedRatchet || bit.integratedRatchet;
      out.add(BeyBuild(
        id: 'cpu-$i',
        blade: blade,
        ratchet: builtIn || _ratchets.isEmpty ? null : _ratchets[rng.nextInt(_ratchets.length)],
        bit: bit,
        level: (avg + rng.nextInt(3) - 1).clamp(1, maxLevel),
      ));
    }
    return out;
  }
}
