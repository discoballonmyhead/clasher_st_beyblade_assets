import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';

/// Tests live on the device; the backup is an optional copy in the user's
/// account. Every write goes local first and is announced on [changes].
abstract class BeyTestsRepository {
  /// Fires after any local save or delete, so lists can refresh.
  Stream<void> get changes;

  Future<List<TestSession>> getAll();
  Future<TestSession?> get(String id);

  /// Saves locally and stamps a new updatedAt.
  Future<TestSession> save(TestSession session);

  /// Deletes locally, and the backup copy too when signed in (best effort).
  Future<void> delete(String id);

  bool get signedIn;

  /// Uploads every test changed since its last backup. Returns how many.
  Future<int> backup();

  /// Downloads the backup and keeps the newer copy of each test (the
  /// device's copy wins when it is newer). Returns how many came back.
  Future<int> restore();
}
