import 'dart:async';

import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/domain/repositories/bey_tests_repository.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

class BeyTestsState extends Equatable {
  const BeyTestsState({
    this.loading = true,
    this.sessions = const [],
    this.backupBusy = false,
    this.message,
  });

  final bool loading;
  final List<TestSession> sessions;
  final bool backupBusy;

  /// One-shot feedback (backup / restore result or error) for a snackbar.
  final String? message;

  int get pendingBackup => sessions.where((s) => s.needsBackup).length;

  BeyTestsState copyWith({
    bool? loading,
    List<TestSession>? sessions,
    bool? backupBusy,
    String? message,
    bool clearMessage = false,
  }) =>
      BeyTestsState(
        loading: loading ?? this.loading,
        sessions: sessions ?? this.sessions,
        backupBusy: backupBusy ?? this.backupBusy,
        message: clearMessage ? null : (message ?? this.message),
      );

  @override
  List<Object?> get props => [loading, sessions, backupBusy, message];
}

/// The list of tests. Reloads itself whenever anything is saved or
/// deleted anywhere (the repository announces changes), so recording a
/// battle on the score page shows up here without manual refreshes.
class BeyTestsCubit extends Cubit<BeyTestsState> {
  BeyTestsCubit(this._repo) : super(const BeyTestsState()) {
    _sub = _repo.changes.listen((_) => load());
  }

  final BeyTestsRepository _repo;
  late final StreamSubscription<void> _sub;

  bool get signedIn => _repo.signedIn;

  Future<void> load() async {
    final sessions = await _repo.getAll();
    if (!isClosed) emit(state.copyWith(loading: false, sessions: sessions));
  }

  Future<TestSession> create({
    required TestKind kind,
    required String title,
    required List<BeybladeLoadout> myBeys,
  }) {
    final now = DateTime.now();
    return _repo.save(TestSession(
      id: const Uuid().v4(),
      kind: kind,
      title: title.trim().isEmpty ? kind.label : title.trim(),
      myBeys: myBeys,
      createdAt: now,
      updatedAt: now,
    ));
  }

  Future<void> delete(String id) => _repo.delete(id);

  Future<void> backup() async {
    emit(state.copyWith(backupBusy: true, clearMessage: true));
    try {
      final n = await _repo.backup();
      emit(state.copyWith(
        backupBusy: false,
        message: n == 0
            ? 'Everything is already backed up.'
            : 'Backed up $n test${n == 1 ? '' : 's'}.',
      ));
    } catch (e) {
      emit(state.copyWith(
          backupBusy: false, message: _friendly(e, 'Backup failed.')));
    }
  }

  Future<void> restore() async {
    emit(state.copyWith(backupBusy: true, clearMessage: true));
    try {
      final n = await _repo.restore();
      emit(state.copyWith(
        backupBusy: false,
        message: n == 0
            ? 'Nothing newer in your backup.'
            : 'Restored $n test${n == 1 ? '' : 's'}.',
      ));
    } catch (e) {
      emit(state.copyWith(
          backupBusy: false, message: _friendly(e, 'Restore failed.')));
    }
  }

  void clearMessage() => emit(state.copyWith(clearMessage: true));

  static String _friendly(Object e, String fallback) =>
      e is StateError ? e.message : '$fallback Check your connection.';

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
