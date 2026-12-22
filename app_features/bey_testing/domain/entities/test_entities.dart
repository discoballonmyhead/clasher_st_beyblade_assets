import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:equatable/equatable.dart';

// =============================================================================
// BEY TESTING: entities
// -----------------------------------------------------------------------------
// A test is one of your combos (combo test) or decks (deck test), and the
// opponents you test it against. Each opponent is a matchup holding the
// battles you recorded. Records and stats are always computed from the
// battles, never stored, so they can't drift from what was recorded.
//
// Every battle is self-describing, by catalog data ids:
//   who      the exact build on each side (myBey / opponentBey, a
//            BeybladeLoadout of part data ids, copied when the battle is
//            recorded, so editing a deck later never rewrites history)
//   result   outcome (from your side), finish type and the points awarded
//   setup    stadium and both launchers (accessory data ids), launch side
// so "which bey beat which, and how" can be answered from one battle, here
// or on the server (sql/24 flattens backups into one row per battle).
// =============================================================================

enum TestKind {
  combo('Combo test'),
  deck('Deck test');

  const TestKind(this.label);
  final String label;

  static TestKind parse(String? s) =>
      values.firstWhere((v) => v.name == s, orElse: () => TestKind.combo);
}

/// How a battle ended, with Beyblade X points.
enum FinishType {
  spin('Spin', 'SF', 1),
  over('Over', 'OF', 2),
  burst('Burst', 'BF', 2),
  xtreme('Xtreme', 'XF', 3);

  const FinishType(this.label, this.code, this.points);
  final String label;

  /// Short form for tables: SF, OF, BF, XF.
  final String code;
  final int points;

  static FinishType parse(String? s) =>
      values.firstWhere((v) => v.name == s, orElse: () => FinishType.spin);
}

/// Which side of the stadium you launched from. Optional; some stadiums
/// play differently from each side, so testers track it.
enum LaunchSide {
  left('Left'),
  right('Right');

  const LaunchSide(this.label);
  final String label;

  LaunchSide get other => this == left ? right : left;

  static LaunchSide? tryParse(Object? s) {
    for (final v in values) {
      if (v.name == s) return v;
    }
    return null;
  }
}

/// How you launched the combo being tested. Flat unless you say otherwise;
/// the opponent's launch isn't asked (you usually don't know it).
enum LaunchType {
  flat('Flat'),
  bank('Bank'),
  sliding('Sliding');

  const LaunchType(this.label);
  final String label;

  static LaunchType parse(Object? s) {
    for (final v in values) {
      if (v.name == s) return v;
    }
    return LaunchType.flat;
  }
}

enum BattleOutcome {
  win,
  loss,
  draw;

  static BattleOutcome parse(String? s) =>
      values.firstWhere((v) => v.name == s, orElse: () => BattleOutcome.draw);
}

/// One recorded battle. See the header for what each group of fields is.
class TestBattle extends Equatable {
  const TestBattle({
    required this.id,
    required this.outcome,
    this.finish,
    this.points,
    this.myBeyIndex = 0,
    this.opponentBeyIndex = 0,
    this.myBey,
    this.opponentBey,
    this.launchSide,
    this.launchType = LaunchType.flat,
    this.stadiumDataId,
    this.myLauncherDataId,
    this.opponentLauncherDataId,
    required this.at,
    this.note,
  });

  final String id;

  // ── Result ──────────────────────────────────────────────────────────────
  /// From your side: you won, they won, or a draw.
  final BattleOutcome outcome;

  /// How the winner won. Null for a draw.
  final FinishType? finish;

  /// Points the winner got, saved when recorded (null in battles recorded
  /// before this field existed; then [finish] decides).
  final int? points;

  // ── Who ─────────────────────────────────────────────────────────────────
  /// Positions in the test's deck / the opponent's deck (0 in combo tests).
  final int myBeyIndex;
  final int opponentBeyIndex;

  /// The builds that battled, by part data ids. Null only in battles
  /// recorded before this field existed; use [TestSession.myBeyOf] and
  /// [TestMatchup.opponentBeyOf], which fall back to the index.
  final BeybladeLoadout? myBey;
  final BeybladeLoadout? opponentBey;

  // ── Setup ───────────────────────────────────────────────────────────────
  /// Your launch side. Null when not tracked.
  final LaunchSide? launchSide;

  /// Your launch for this battle (flat by default).
  final LaunchType launchType;

  /// Catalog accessory data ids (AccessoryType.stadium / .launcher).
  final String? stadiumDataId;
  final String? myLauncherDataId;
  final String? opponentLauncherDataId;

  final DateTime at;
  final String? note;

  bool get isWin => outcome == BattleOutcome.win;
  bool get isLoss => outcome == BattleOutcome.loss;
  bool get isDraw => outcome == BattleOutcome.draw;

  /// Points the winner got (0 for a draw).
  int get awardedPoints => isDraw ? 0 : (points ?? finish?.points ?? 0);

  int get pointsFor => isWin ? awardedPoints : 0;
  int get pointsAgainst => isLoss ? awardedPoints : 0;

  /// The winning / losing build. Null for a draw or an old battle without
  /// snapshots.
  BeybladeLoadout? get winnerBey => isWin ? myBey : (isLoss ? opponentBey : null);
  BeybladeLoadout? get loserBey => isWin ? opponentBey : (isLoss ? myBey : null);

  /// Changes the result or details. Changing outcome or finish recomputes
  /// [points] from the finish.
  TestBattle copyWith({
    BattleOutcome? outcome,
    FinishType? finish,
    LaunchSide? launchSide,
    bool clearLaunchSide = false,
    LaunchType? launchType,
    String? note,
    bool clearNote = false,
  }) {
    final o = outcome ?? this.outcome;
    final f = o == BattleOutcome.draw ? null : (finish ?? this.finish);
    final resultChanged = o != this.outcome || f != this.finish;
    return TestBattle(
      id: id,
      outcome: o,
      finish: f,
      points: resultChanged ? (f?.points ?? 0) : points,
      myBeyIndex: myBeyIndex,
      opponentBeyIndex: opponentBeyIndex,
      myBey: myBey,
      opponentBey: opponentBey,
      launchSide: clearLaunchSide ? null : (launchSide ?? this.launchSide),
      launchType: launchType ?? this.launchType,
      stadiumDataId: stadiumDataId,
      myLauncherDataId: myLauncherDataId,
      opponentLauncherDataId: opponentLauncherDataId,
      at: at,
      note: clearNote ? null : (note ?? this.note),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'outcome': outcome.name,
        'finish': finish?.name,
        'points': awardedPoints,
        'myBeyIndex': myBeyIndex,
        'opponentBeyIndex': opponentBeyIndex,
        'myBey': myBey?.toJson(),
        'opponentBey': opponentBey?.toJson(),
        'launchSide': launchSide?.name,
        'launchType': launchType.name,
        'stadiumDataId': stadiumDataId,
        'myLauncherDataId': myLauncherDataId,
        'opponentLauncherDataId': opponentLauncherDataId,
        'at': at.toUtc().toIso8601String(),
        'note': note,
      };

  factory TestBattle.fromJson(Map<String, dynamic> j) {
    BeybladeLoadout? loadout(Object? v) {
      if (v is! Map) return null;
      try {
        return BeybladeLoadout.fromJson(Map<String, dynamic>.from(v));
      } catch (_) {
        return null; // e.g. a snapshot missing its bit id
      }
    }

    return TestBattle(
      id: j['id'] as String,
      outcome: BattleOutcome.parse(j['outcome'] as String?),
      finish: j['finish'] == null
          ? null
          : FinishType.parse(j['finish'] as String?),
      points: (j['points'] as num?)?.toInt(),
      myBeyIndex: (j['myBeyIndex'] as num?)?.toInt() ?? 0,
      opponentBeyIndex: (j['opponentBeyIndex'] as num?)?.toInt() ?? 0,
      myBey: loadout(j['myBey']),
      opponentBey: loadout(j['opponentBey']),
      launchSide: LaunchSide.tryParse(j['launchSide']),
      launchType: LaunchType.parse(j['launchType']),
      stadiumDataId: j['stadiumDataId'] as String?,
      myLauncherDataId: j['myLauncherDataId'] as String?,
      opponentLauncherDataId: j['opponentLauncherDataId'] as String?,
      at: DateTime.tryParse(j['at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      note: j['note'] as String?,
    );
  }

  @override
  List<Object?> get props => [
        id,
        outcome,
        finish,
        points,
        myBeyIndex,
        opponentBeyIndex,
        myBey,
        opponentBey,
        launchSide,
        launchType,
        stadiumDataId,
        myLauncherDataId,
        opponentLauncherDataId,
        at,
        note,
      ];
}

/// Wins, losses, points and finishes over some set of battles.
class TestRecord extends Equatable {
  const TestRecord({
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.pointsFor = 0,
    this.pointsAgainst = 0,
    this.finishesFor = const {},
    this.finishesAgainst = const {},
  });

  factory TestRecord.of(Iterable<TestBattle> battles) {
    var w = 0, l = 0, d = 0, pf = 0, pa = 0;
    final ff = <FinishType, int>{}, fa = <FinishType, int>{};
    for (final b in battles) {
      switch (b.outcome) {
        case BattleOutcome.win:
          w++;
          if (b.finish != null) ff[b.finish!] = (ff[b.finish!] ?? 0) + 1;
        case BattleOutcome.loss:
          l++;
          if (b.finish != null) fa[b.finish!] = (fa[b.finish!] ?? 0) + 1;
        case BattleOutcome.draw:
          d++;
      }
      pf += b.pointsFor;
      pa += b.pointsAgainst;
    }
    return TestRecord(
      wins: w,
      losses: l,
      draws: d,
      pointsFor: pf,
      pointsAgainst: pa,
      finishesFor: ff,
      finishesAgainst: fa,
    );
  }

  final int wins;
  final int losses;
  final int draws;
  final int pointsFor;
  final int pointsAgainst;
  final Map<FinishType, int> finishesFor;
  final Map<FinishType, int> finishesAgainst;

  int get battles => wins + losses + draws;

  /// Wins over decided battles (draws excluded); 0 with none decided.
  double get winRate =>
      wins + losses == 0 ? 0 : wins / (wins + losses);

  String get winRateLabel =>
      wins + losses == 0 ? '—' : '${(winRate * 100).round()}%';

  String get wld => draws == 0 ? '$wins-$losses' : '$wins-$losses-$draws';

  @override
  List<Object?> get props =>
      [wins, losses, draws, pointsFor, pointsAgainst, finishesFor, finishesAgainst];
}

class TestMatchup extends Equatable {
  const TestMatchup({
    required this.id,
    required this.opponentLabel,
    required this.opponentBeys,
    this.opponentLauncherDataId,
    this.battles = const [],
    required this.createdAt,
  });

  final String id;
  final String opponentLabel;
  final List<BeybladeLoadout> opponentBeys;

  /// The opponent's launcher (catalog accessory data id), copied into each
  /// battle recorded against them.
  final String? opponentLauncherDataId;

  /// Oldest first.
  final List<TestBattle> battles;
  final DateTime createdAt;

  TestRecord get record => TestRecord.of(battles);

  /// The opponent build in [b]: its snapshot, or the deck position for
  /// battles recorded before snapshots existed.
  BeybladeLoadout? opponentBeyOf(TestBattle b) =>
      b.opponentBey ??
      (b.opponentBeyIndex >= 0 && b.opponentBeyIndex < opponentBeys.length
          ? opponentBeys[b.opponentBeyIndex]
          : null);

  /// Your bey [my] against their bey [their] (deck positions).
  TestRecord headToHead(int my, int their) => TestRecord.of(battles.where(
      (b) => b.myBeyIndex == my && b.opponentBeyIndex == their));

  /// Record of their bey at [index] against you.
  TestRecord recordForOpponentBey(int index) =>
      TestRecord.of(battles.where((b) => b.opponentBeyIndex == index));

  TestMatchup copyWith({
    String? opponentLabel,
    List<TestBattle>? battles,
    String? opponentLauncherDataId,
    bool clearOpponentLauncher = false,
  }) =>
      TestMatchup(
        id: id,
        opponentLabel: opponentLabel ?? this.opponentLabel,
        opponentBeys: opponentBeys,
        opponentLauncherDataId: clearOpponentLauncher
            ? null
            : (opponentLauncherDataId ?? this.opponentLauncherDataId),
        battles: battles ?? this.battles,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'opponentLabel': opponentLabel,
        'opponentBeys': [for (final b in opponentBeys) b.toJson()],
        'opponentLauncherDataId': opponentLauncherDataId,
        'battles': [for (final b in battles) b.toJson()],
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory TestMatchup.fromJson(Map<String, dynamic> j) => TestMatchup(
        id: j['id'] as String,
        opponentLabel: j['opponentLabel'] as String? ?? 'Opponent',
        opponentBeys: [
          for (final b in (j['opponentBeys'] as List? ?? const []))
            BeybladeLoadout.fromJson(Map<String, dynamic>.from(b as Map)),
        ],
        opponentLauncherDataId: j['opponentLauncherDataId'] as String?,
        battles: [
          for (final b in (j['battles'] as List? ?? const []))
            TestBattle.fromJson(Map<String, dynamic>.from(b as Map)),
        ],
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now(),
      );

  @override
  List<Object?> get props => [
        id,
        opponentLabel,
        opponentBeys,
        opponentLauncherDataId,
        battles,
        createdAt
      ];
}

class TestSession extends Equatable {
  const TestSession({
    required this.id,
    required this.kind,
    required this.title,
    required this.myBeys,
    this.stadiumDataId,
    this.myLauncherDataId,
    this.matchups = const [],
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.backedUpAt,
  });

  final String id;
  final TestKind kind;
  final String title;

  /// One loadout for a combo test, the deck for a deck test.
  final List<BeybladeLoadout> myBeys;

  /// Stadium and your launcher (catalog accessory data ids). Copied into
  /// each battle when it's recorded; changing them later doesn't touch
  /// battles already recorded.
  final String? stadiumDataId;
  final String? myLauncherDataId;
  final List<TestMatchup> matchups;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// When this version was last uploaded; null if never.
  final DateTime? backedUpAt;

  Iterable<TestBattle> get allBattles => matchups.expand((m) => m.battles);
  TestRecord get record => TestRecord.of(allBattles);

  /// Record of one of my beys across every matchup (deck tests).
  TestRecord recordForMyBey(int index) =>
      TestRecord.of(allBattles.where((b) => b.myBeyIndex == index));

  /// Your build in [b]: its snapshot, or the deck position for battles
  /// recorded before snapshots existed.
  BeybladeLoadout? myBeyOf(TestBattle b) =>
      b.myBey ??
      (b.myBeyIndex >= 0 && b.myBeyIndex < myBeys.length
          ? myBeys[b.myBeyIndex]
          : null);

  bool get needsBackup =>
      backedUpAt == null || updatedAt.isAfter(backedUpAt!);

  TestMatchup? matchup(String id) {
    for (final m in matchups) {
      if (m.id == id) return m;
    }
    return null;
  }

  TestSession copyWith({
    String? title,
    List<BeybladeLoadout>? myBeys,
    String? stadiumDataId,
    bool clearStadium = false,
    String? myLauncherDataId,
    bool clearMyLauncher = false,
    List<TestMatchup>? matchups,
    String? notes,
    DateTime? updatedAt,
    DateTime? backedUpAt,
  }) =>
      TestSession(
        id: id,
        kind: kind,
        title: title ?? this.title,
        myBeys: myBeys ?? this.myBeys,
        stadiumDataId:
            clearStadium ? null : (stadiumDataId ?? this.stadiumDataId),
        myLauncherDataId: clearMyLauncher
            ? null
            : (myLauncherDataId ?? this.myLauncherDataId),
        matchups: matchups ?? this.matchups,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        backedUpAt: backedUpAt ?? this.backedUpAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'myBeys': [for (final b in myBeys) b.toJson()],
        'stadiumDataId': stadiumDataId,
        'myLauncherDataId': myLauncherDataId,
        'matchups': [for (final m in matchups) m.toJson()],
        'notes': notes,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'backedUpAt': backedUpAt?.toUtc().toIso8601String(),
      };

  factory TestSession.fromJson(Map<String, dynamic> j) {
    DateTime? date(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    final created = date(j['createdAt']) ?? DateTime.now();
    return TestSession(
      id: j['id'] as String,
      kind: TestKind.parse(j['kind'] as String?),
      title: j['title'] as String? ?? 'Test',
      myBeys: [
        for (final b in (j['myBeys'] as List? ?? const []))
          BeybladeLoadout.fromJson(Map<String, dynamic>.from(b as Map)),
      ],
      stadiumDataId: j['stadiumDataId'] as String?,
      myLauncherDataId: j['myLauncherDataId'] as String?,
      matchups: [
        for (final m in (j['matchups'] as List? ?? const []))
          TestMatchup.fromJson(Map<String, dynamic>.from(m as Map)),
      ],
      notes: j['notes'] as String? ?? '',
      createdAt: created,
      updatedAt: date(j['updatedAt']) ?? created,
      backedUpAt: date(j['backedUpAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        kind,
        title,
        myBeys,
        stadiumDataId,
        myLauncherDataId,
        matchups,
        notes,
        createdAt,
        updatedAt,
        backedUpAt
      ];
}
