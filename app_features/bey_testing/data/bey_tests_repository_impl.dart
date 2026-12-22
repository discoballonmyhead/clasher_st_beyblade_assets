import 'dart:async';

import 'package:clasher_st/features/bey_testing/data/bey_tests_local_ds.dart';
import 'package:clasher_st/features/bey_testing/data/bey_tests_remote_ds.dart';
import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/domain/repositories/bey_tests_repository.dart';

class BeyTestsRepositoryImpl implements BeyTestsRepository {
  BeyTestsRepositoryImpl(this._local, this._remote);

  final BeyTestsLocalDataSource _local;
  final BeyTestsRemoteDataSource _remote;
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  bool get signedIn => _remote.signedIn;

  @override
  Future<List<TestSession>> getAll() => _local.getAll();

  @override
  Future<TestSession?> get(String id) => _local.get(id);

  @override
  Future<TestSession> save(TestSession session) async {
    final stamped = session.copyWith(updatedAt: DateTime.now());
    await _local.put(stamped);
    _changes.add(null);
    return stamped;
  }

  @override
  Future<void> delete(String id) async {
    await _local.delete(id);
    _changes.add(null);
    if (_remote.signedIn) {
      try {
        await _remote.delete(id);
      } catch (_) {
        // Offline: the local delete stands; a later restore could bring
        // the old backup back, which is the safe direction to err in.
      }
    }
  }

  @override
  Future<int> backup() async {
    if (!_remote.signedIn) throw StateError('Sign in to back up tests.');
    final pending =
        (await _local.getAll()).where((s) => s.needsBackup).toList();
    if (pending.isEmpty) return 0;
    await _remote.upload(pending);
    // Mark exactly the uploaded version as backed up, without bumping
    // updatedAt (that would make it look changed again).
    for (final s in pending) {
      await _local.put(s.copyWith(backedUpAt: s.updatedAt));
    }
    _changes.add(null);
    return pending.length;
  }

  @override
  Future<int> restore() async {
    if (!_remote.signedIn) throw StateError('Sign in to restore tests.');
    final remote = await _remote.download();
    var restored = 0;
    for (final r in remote) {
      final local = await _local.get(r.id);
      if (local == null || r.updatedAt.isAfter(local.updatedAt)) {
        await _local.put(r.copyWith(backedUpAt: r.updatedAt));
        restored++;
      }
    }
    if (restored > 0) _changes.add(null);
    return restored;
  }
}
