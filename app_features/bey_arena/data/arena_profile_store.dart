import '../engine/model/part_spec.dart';
import '../progression/arena_profile.dart';

/// A bey saved by part ids (the parts themselves come from the catalog).
class SavedBey {
  const SavedBey({
    required this.bladeId,
    this.ratchetId,
    required this.bitId,
    this.modes = const {},
    this.name,
  });

  final String bladeId;
  final String? ratchetId;
  final String bitId;
  final Map<PartKind, int> modes;
  final String? name;

  Map<String, Object?> toJson() => {
        'blade': bladeId,
        if (ratchetId != null) 'ratchet': ratchetId,
        'bit': bitId,
        if (modes.isNotEmpty) 'modes': {for (final e in modes.entries) e.key.name: e.value},
        if (name != null) 'name': name,
      };

  factory SavedBey.fromJson(Map<String, Object?> j) {
    final modes = <PartKind, int>{};
    final m = j['modes'];
    if (m is Map) {
      for (final k in PartKind.values) {
        final v = m[k.name];
        if (v is num) modes[k] = v.toInt();
      }
    }
    return SavedBey(
      // Saves from before v3.4 hold raw catalog dataIds.
      bladeId: PartSpec.scopedId(PartKind.blade, '${j['blade']}'),
      ratchetId: PartSpec.scopedIdOrNull(PartKind.ratchet, j['ratchet'] as String?),
      bitId: PartSpec.scopedId(PartKind.bit, '${j['bit']}'),
      modes: modes,
      name: j['name'] as String?,
    );
  }
}

class SavedTeam {
  const SavedTeam({required this.id, required this.name, required this.beys});
  final String id;
  final String name;
  final List<SavedBey> beys;

  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'beys': [for (final b in beys) b.toJson()]};

  factory SavedTeam.fromJson(Map<String, Object?> j) => SavedTeam(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Team'}',
        beys: [
          for (final b in (j['beys'] as List? ?? const []))
            if (b is Map) SavedBey.fromJson(Map<String, Object?>.from(b)),
        ],
      );
}

/// Player data for the arena. The test app uses a local store (no
/// uploads, test_env/); the main app will use a Supabase one (live/). Both
/// keep the same [ArenaProfile] JSON, so the screens don't care which.
abstract class ArenaProfileStore {
  /// The saved progress, or null for a new player.
  Future<ArenaProfile?> loadProfile();
  Future<void> saveProfile(ArenaProfile profile);
  Future<void> clearProfile();

  /// Simulator team presets.
  Future<List<SavedTeam>> teams();
  Future<void> saveTeam(SavedTeam team);
  Future<void> deleteTeam(String id);
}

/// Keeps everything in memory (lost on restart).
class MemoryProfileStore implements ArenaProfileStore {
  final Map<String, SavedTeam> _teams = {};
  String? _profile;

  @override
  Future<ArenaProfile?> loadProfile() async => _profile == null ? null : ArenaProfile.decode(_profile!);

  @override
  Future<void> saveProfile(ArenaProfile profile) async => _profile = profile.encode();

  @override
  Future<void> clearProfile() async => _profile = null;

  @override
  Future<List<SavedTeam>> teams() async => _teams.values.toList();

  @override
  Future<void> saveTeam(SavedTeam team) async => _teams[team.id] = team;

  @override
  Future<void> deleteTeam(String id) async => _teams.remove(id);
}
