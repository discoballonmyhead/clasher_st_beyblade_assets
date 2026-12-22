import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/domain/repositories/bey_tests_repository.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

class TestSessionState extends Equatable {
  const TestSessionState(
      {this.loading = true, this.session, this.notFound = false});

  final bool loading;
  final TestSession? session;
  final bool notFound;

  @override
  List<Object?> get props => [loading, session, notFound];
}

/// One test. Every change is saved immediately, so nothing is lost if the
/// app closes mid-session. The state updates first and the save follows,
/// so scoring buttons respond instantly.
class TestSessionCubit extends Cubit<TestSessionState> {
  TestSessionCubit(this._repo, this.sessionId)
      : super(const TestSessionState());

  final BeyTestsRepository _repo;
  final String sessionId;
  static const _uuid = Uuid();

  /// Saves run one after another, so a fast double tap can never let an
  /// older snapshot land after a newer one.
  Future<void> _saving = Future.value();

  Future<void> load() async {
    final s = await _repo.get(sessionId);
    if (isClosed) return;
    emit(TestSessionState(loading: false, session: s, notFound: s == null));
  }

  void _apply(TestSession Function(TestSession s) change) {
    final current = state.session;
    if (current == null) return;
    final next = change(current);
    emit(TestSessionState(loading: false, session: next));
    _saving = _saving.then((_) => _repo.save(next)).catchError((Object _) {
      // The in-memory state stays correct; the next change saves again.
      return next;
    });
  }

  List<TestMatchup> _replace(List<TestMatchup> list, String id,
          TestMatchup Function(TestMatchup) f) =>
      [for (final m in list) m.id == id ? f(m) : m];

  /// Returns the new matchup's id.
  String addMatchup(String label, List<BeybladeLoadout> beys,
      {String? opponentLauncherDataId}) {
    final id = _uuid.v4();
    _apply((s) => s.copyWith(matchups: [
          ...s.matchups,
          TestMatchup(
            id: id,
            opponentLabel: label.trim().isEmpty
                ? 'Opponent ${s.matchups.length + 1}'
                : label.trim(),
            opponentBeys: beys,
            opponentLauncherDataId: opponentLauncherDataId,
            createdAt: DateTime.now(),
          ),
        ]));
    return id;
  }

  // ── Setup (catalog accessory data ids; null clears) ─────────────────────

  void setStadium(String? dataId) => _apply(
      (s) => s.copyWith(stadiumDataId: dataId, clearStadium: dataId == null));

  void setMyLauncher(String? dataId) => _apply((s) =>
      s.copyWith(myLauncherDataId: dataId, clearMyLauncher: dataId == null));

  void setOpponentLauncher(String matchupId, String? dataId) =>
      _apply((s) => s.copyWith(
          matchups: _replace(
              s.matchups,
              matchupId,
              (m) => m.copyWith(
                  opponentLauncherDataId: dataId,
                  clearOpponentLauncher: dataId == null))));

  void deleteMatchup(String matchupId) => _apply((s) => s.copyWith(matchups: [
        for (final m in s.matchups)
          if (m.id != matchupId) m
      ]));

  void renameMatchup(String matchupId, String label) =>
      _apply((s) => s.copyWith(
          matchups: _replace(
              s.matchups,
              matchupId,
              (m) => m.copyWith(
                  opponentLabel:
                      label.trim().isEmpty ? m.opponentLabel : label.trim()))));

  /// Records one battle. Copies in everything that identifies it: both
  /// builds (part data ids), the points for [finish], the stadium and both
  /// launchers as set right now, and [launchSide].
  void recordBattle(
    String matchupId, {
    required BattleOutcome outcome,
    FinishType? finish,
    int myBeyIndex = 0,
    int opponentBeyIndex = 0,
    LaunchSide? launchSide,
    LaunchType launchType = LaunchType.flat,
    String? note,
  }) {
    assert(outcome == BattleOutcome.draw || finish != null,
        'A win or loss needs a finish type');
    _apply((s) {
      final m = s.matchup(matchupId);
      if (m == null) return s;
      final f = outcome == BattleOutcome.draw ? null : finish;
      final battle = TestBattle(
        id: _uuid.v4(),
        outcome: outcome,
        finish: f,
        points: f?.points ?? 0,
        myBeyIndex: myBeyIndex,
        opponentBeyIndex: opponentBeyIndex,
        myBey: myBeyIndex >= 0 && myBeyIndex < s.myBeys.length
            ? s.myBeys[myBeyIndex]
            : null,
        opponentBey:
            opponentBeyIndex >= 0 && opponentBeyIndex < m.opponentBeys.length
                ? m.opponentBeys[opponentBeyIndex]
                : null,
        launchSide: launchSide,
        launchType: launchType,
        stadiumDataId: s.stadiumDataId,
        myLauncherDataId: s.myLauncherDataId,
        opponentLauncherDataId: m.opponentLauncherDataId,
        at: DateTime.now(),
        note: note == null || note.trim().isEmpty ? null : note.trim(),
      );
      return s.copyWith(
          matchups: _replace(s.matchups, matchupId,
              (m) => m.copyWith(battles: [...m.battles, battle])));
    });
  }

  /// Fixes a recorded battle: result, finish, side or note. The builds and
  /// setup it was recorded with stay as they were.
  void updateBattle(
    String matchupId,
    String battleId, {
    BattleOutcome? outcome,
    FinishType? finish,
    LaunchSide? launchSide,
    bool clearLaunchSide = false,
    LaunchType? launchType,
    String? note,
  }) =>
      _apply((s) => s.copyWith(
          matchups: _replace(
              s.matchups,
              matchupId,
              (m) => m.copyWith(battles: [
                    for (final b in m.battles)
                      if (b.id != battleId)
                        b
                      else
                        b.copyWith(
                          outcome: outcome,
                          finish: finish,
                          launchSide: launchSide,
                          clearLaunchSide: clearLaunchSide,
                          launchType: launchType,
                          note: note?.trim(),
                          clearNote: note != null && note.trim().isEmpty,
                        ),
                  ]))));

  void undoLastBattle(String matchupId) => _apply((s) => s.copyWith(
      matchups: _replace(
          s.matchups,
          matchupId,
          (m) => m.battles.isEmpty
              ? m
              : m.copyWith(
                  battles: m.battles.sublist(0, m.battles.length - 1)))));

  void deleteBattle(String matchupId, String battleId) =>
      _apply((s) => s.copyWith(
          matchups: _replace(
              s.matchups,
              matchupId,
              (m) => m.copyWith(battles: [
                    for (final b in m.battles)
                      if (b.id != battleId) b,
                  ]))));

  void rename(String title) {
    if (title.trim().isEmpty) return;
    _apply((s) => s.copyWith(title: title.trim()));
  }

  void setNotes(String notes) => _apply((s) => s.copyWith(notes: notes));

  /// Waits for pending saves (call before leaving if it matters).
  Future<void> flush() => _saving;
}
