import 'dart:convert';

import '../data/arena_profile_store.dart';
import '../progression/arena_profile.dart';

/// Minimal key-value storage, so the local store works with Hive,
/// shared_preferences or anything else the test app uses.
abstract class ArenaKeyValue {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// The test app's store: everything on the device, nothing uploaded.
class LocalArenaStore implements ArenaProfileStore {
  LocalArenaStore(this._kv, {this.prefix = 'bey_arena.'});

  final ArenaKeyValue _kv;
  final String prefix;

  String get _profileKey => '${prefix}profile.v1';
  String get _teamsKey => '${prefix}teams.v1';

  @override
  Future<ArenaProfile?> loadProfile() async {
    final raw = await _kv.read(_profileKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return ArenaProfile.decode(raw);
    } catch (_) {
      return null; // unreadable data starts a new profile
    }
  }

  @override
  Future<void> saveProfile(ArenaProfile profile) => _kv.write(_profileKey, profile.encode());

  @override
  Future<void> clearProfile() => _kv.remove(_profileKey);

  @override
  Future<List<SavedTeam>> teams() async {
    final raw = await _kv.read(_teamsKey);
    if (raw == null) return const [];
    try {
      return [
        for (final t in jsonDecode(raw) as List)
          if (t is Map) SavedTeam.fromJson(Map<String, Object?>.from(t)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeTeams(List<SavedTeam> teams) =>
      _kv.write(_teamsKey, jsonEncode([for (final t in teams) t.toJson()]));

  @override
  Future<void> saveTeam(SavedTeam team) async {
    final all = [...await teams()]..removeWhere((t) => t.id == team.id);
    await _writeTeams([...all, team]);
  }

  @override
  Future<void> deleteTeam(String id) async =>
      _writeTeams([...await teams()]..removeWhere((t) => t.id == id));
}
