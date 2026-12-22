import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The optional online backup. Three RPCs (see 22_bey_test_backups.sql),
/// each acting only on the caller's own rows.
class BeyTestsRemoteDataSource {
  BeyTestsRemoteDataSource(this._client);

  final SupabaseClient _client;

  bool get signedIn => _client.auth.currentUser != null;

  Future<void> upload(List<TestSession> sessions) async {
    if (sessions.isEmpty) return;
    await _client.rpc('bey_tests_backup_upsert', params: {
      'p_sessions': [
        for (final s in sessions)
          {
            'session_id': s.id,
            'payload': s.toJson(),
            'updated_at': s.updatedAt.toUtc().toIso8601String(),
          },
      ],
    });
  }

  Future<List<TestSession>> download() async {
    final raw = await _client.rpc('bey_tests_backup_list');
    final out = <TestSession>[];
    for (final row in (raw as List? ?? const [])) {
      final payload = (row as Map)['payload'];
      if (payload is Map) {
        out.add(TestSession.fromJson(Map<String, dynamic>.from(payload)));
      }
    }
    return out;
  }

  Future<void> delete(String id) async {
    await _client.rpc('bey_tests_backup_delete', params: {'p_session_id': id});
  }
}
