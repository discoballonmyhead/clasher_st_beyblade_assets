import 'dart:convert';

import '../engine/model/part_spec.dart';

/// A blade the player owns, with its progress and equipment.
class OwnedBey {
  OwnedBey({
    required this.bladeId,
    this.xp = 0,
    this.mastery = 0,
    this.ratchetId,
    this.bitId,
    Map<PartKind, int>? modes,
    Set<String>? nodes,
  })  : modes = modes ?? {},
        nodes = nodes ?? {};

  final String bladeId;
  int xp;
  int mastery;
  String? ratchetId;
  String? bitId;
  final Map<PartKind, int> modes;

  /// Unlocked skill nodes.
  final Set<String> nodes;

  Map<String, Object?> toJson() => {
        'blade': bladeId,
        'xp': xp,
        'mastery': mastery,
        if (ratchetId != null) 'ratchet': ratchetId,
        if (bitId != null) 'bit': bitId,
        if (modes.isNotEmpty) 'modes': {for (final e in modes.entries) e.key.name: e.value},
        if (nodes.isNotEmpty) 'nodes': nodes.toList()..sort(),
      };

  factory OwnedBey.fromJson(Map<String, Object?> j) {
    final modes = <PartKind, int>{};
    final m = j['modes'];
    if (m is Map) {
      for (final k in PartKind.values) {
        if (m[k.name] is num) modes[k] = (m[k.name] as num).toInt();
      }
    }
    return OwnedBey(
      bladeId: '${j['blade']}',
      xp: (j['xp'] as num?)?.toInt() ?? 0,
      mastery: (j['mastery'] as num?)?.toInt() ?? 0,
      ratchetId: j['ratchet'] as String?,
      bitId: j['bit'] as String?,
      modes: modes,
      nodes: {for (final n in (j['nodes'] as List? ?? const [])) '$n'},
    );
  }
}

/// Everything the game remembers about one player. Plain data; the rules
/// in progression_rules.dart change it. Stored as JSON (locally in the test
/// app, in Supabase in the main app).
class ArenaProfile {
  ArenaProfile({
    this.version = 1,
    required this.playerId,
    this.rngState = 1,
    this.xp = 0,
    Map<String, int>? wallet,
    Map<String, OwnedBey>? roster,
    Map<String, int>? spirits,
    Set<String>? parts,
    Map<String, int>? pity,
    List<String>? team,
    this.wins = 0,
    this.losses = 0,
    Set<int>? claimedLevels,
    Map<String, int>? clearedStages,
    Map<String, int>? auraLevels,
    List<String>? auraLoadout,
    this.gameMode = false,
    this.name = 'Blader',
  })  : clearedStages = clearedStages ?? {},
        auraLevels = auraLevels ?? {},
        auraLoadout = auraLoadout ?? [],
        wallet = wallet ?? {},
        roster = roster ?? {},
        spirits = spirits ?? {},
        parts = parts ?? {},
        pity = pity ?? {},
        team = team ?? [],
        claimedLevels = claimedLevels ?? {};

  final int version;
  final String playerId;
  String name;

  /// Seeded random state for summons and unlocks (same result on replay).
  int rngState;

  /// Game XP (total).
  int xp;
  final Map<String, int> wallet;
  final Map<String, OwnedBey> roster;

  /// Spirits per blade id (owned or not).
  final Map<String, int> spirits;

  /// Owned ratchet and bit ids.
  final Set<String> parts;

  /// Pulls since the last epic, per banner.
  final Map<String, int> pity;

  /// Blade ids in the battle team (up to 3, owned).
  final List<String> team;
  int wins;
  int losses;

  /// Levels whose rewards were already given.
  final Set<int> claimedLevels;

  /// Stage id -> times cleared (first-clear rewards once).
  final Map<String, int> clearedStages;

  /// v5 game mode: aura id -> level (missing = locked), and the auras
  /// carried into battle (at most 3).
  final Map<String, int> auraLevels;
  final List<String> auraLoadout;

  /// v5: battles in the game mode (else the standard simulation).
  bool gameMode;

  int coins(String currency) => wallet[currency] ?? 0;

  Map<String, Object?> toJson() => {
        'version': version,
        'playerId': playerId,
        'name': name,
        'rng': rngState,
        'xp': xp,
        'wallet': wallet,
        'roster': [for (final b in roster.values) b.toJson()],
        'spirits': spirits,
        'parts': parts.toList()..sort(),
        'pity': pity,
        'team': team,
        'wins': wins,
        'losses': losses,
        'claimedLevels': claimedLevels.toList()..sort(),
        'clearedStages': clearedStages,
        'auraLevels': auraLevels,
        'auraLoadout': auraLoadout,
        'gameMode': gameMode,
      };

  String encode() => jsonEncode(toJson());

  factory ArenaProfile.decode(String s) => ArenaProfile.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory ArenaProfile.fromJson(Map<String, Object?> j) {
    Map<String, int> ints(Object? v) =>
        v is Map ? {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()} : {};
    final roster = <String, OwnedBey>{};
    for (final b in (j['roster'] as List? ?? const [])) {
      if (b is Map) {
        final o = OwnedBey.fromJson(Map<String, Object?>.from(b));
        roster[o.bladeId] = o;
      }
    }
    return ArenaProfile(
      version: (j['version'] as num?)?.toInt() ?? 1,
      playerId: '${j['playerId'] ?? 'local'}',
      name: '${j['name'] ?? 'Blader'}',
      rngState: (j['rng'] as num?)?.toInt() ?? 1,
      xp: (j['xp'] as num?)?.toInt() ?? 0,
      wallet: ints(j['wallet']),
      roster: roster,
      spirits: ints(j['spirits']),
      parts: {for (final p in (j['parts'] as List? ?? const [])) '$p'},
      pity: ints(j['pity']),
      team: [for (final t in (j['team'] as List? ?? const [])) '$t'],
      wins: (j['wins'] as num?)?.toInt() ?? 0,
      losses: (j['losses'] as num?)?.toInt() ?? 0,
      claimedLevels: {for (final l in (j['claimedLevels'] as List? ?? const [])) (l as num).toInt()},
      clearedStages: ints(j['clearedStages']),
      auraLevels: ints(j['auraLevels']),
      auraLoadout: [for (final a in (j['auraLoadout'] as List? ?? const [])) '$a'],
      gameMode: j['gameMode'] == true,
    );
  }

  /// A deep copy (rules never change the profile they were given).
  ArenaProfile copy() => ArenaProfile.fromJson(jsonDecode(encode()) as Map<String, Object?>);
}
