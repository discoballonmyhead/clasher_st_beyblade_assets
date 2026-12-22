import 'package:clasher_st/core/constants/trc_constant_tokens.dart';
import 'package:clasher_st/core/responsive/responsive.dart';
import 'package:clasher_st/core/services/translation/translation_helper.dart';
import 'package:clasher_st/core/widgets/app_beyblade_loading_indicator.dart';
import 'package:clasher_st/core/widgets/app_info_chip.dart';
import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/bt_routes/bey_test_routes.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/bey_tests_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/test_session_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/widgets/test_setup_widgets.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/bey_builder_sheet.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/bey_slot_card.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/randomizer_sheet.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/resolved_bey_thumb.dart';
import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class TestSessionPage extends StatelessWidget {
  const TestSessionPage({super.key});

  Future<void> _rename(BuildContext context, TestSession s) async {
    final ctrl = TextEditingController(text: s.title);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Rename test'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, ctrl.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (name != null && context.mounted) {
      context.read<TestSessionCubit>().rename(name);
    }
  }

  Future<void> _delete(BuildContext context, TestSession s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this test?'),
        content: const Text('Its battles are removed from this device and '
            'from your backup.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await context.read<TestSessionCubit>().flush();
    await sl<BeyTestsCubit>().delete(s.id);
    if (context.mounted) context.pop();
  }

  Future<void> _addOpponent(BuildContext context, TestSession s) async {
    final cubit = context.read<TestSessionCubit>();
    final draft = await _OpponentSheet.show(context,
        beyCount: s.kind == TestKind.combo ? 1 : s.myBeys.length);
    if (draft == null || !context.mounted) return;
    final id = cubit.addMatchup(draft.label, draft.beys,
        opponentLauncherDataId: draft.launcherId);
    context.push(BeyTestRoutes.matchup(s.id, id), extra: cubit);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return BlocBuilder<TestSessionCubit, TestSessionState>(
      builder: (context, st) {
        final s = st.session;
        if (st.loading) {
          return const Scaffold(body: Center(child: BeybladeSpinner()));
        }
        if (s == null) {
          return ResponsiveScaffold(
            appBar: AppBar(),
            body: const HoloEmptyState(
              icon: Icons.search_off,
              title: 'Test not found',
              message: 'It may have been deleted on this device.',
            ),
          );
        }
        return ResponsiveScaffold(
          backgroundColor: cs.surface,
          appBar: AppBar(
            title: GestureDetector(
              onTap: () => _rename(context, s),
              child: Text(s.title, overflow: TextOverflow.ellipsis),
            ),
            actions: [
              IconButton(
                tooltip: 'Rename',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _rename(context, s),
              ),
              IconButton(
                tooltip: 'Delete test',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(context, s),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'fab_add_opponent',
            onPressed: () => _addOpponent(context, s),
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Add opponent'),
          ),
          body: SafeArea(child: _Body(session: s)),
        );
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.session});

  final TestSession session;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final t = HoloTokens.of(context);
    final s = session;
    final r = s.record;
    final diff = r.pointsFor - r.pointsAgainst;
    final ranked = [...s.matchups]
      ..sort((a, b) => b.record.winRate.compareTo(a.record.winRate));

    return Padding(
      padding: EdgeInsets.fromLTRB(
          rc.horizontalPadding, rc.sm, rc.horizontalPadding, 0),
      child: ListView(
        // padding: EdgeInsets.fromLTRB(
        //     rc.horizontalPadding, rc.md, rc.horizontalPadding, rc.xxl * 3),
        children: [
          HoloSectionLabel(
            title: s.kind == TestKind.combo ? 'Your combo' : 'Your deck',
            info: const InfoChip(
              title: 'How testing works',
              popupIcon: Icons.science_outlined,
              details: 'Add an opponent, then record each battle: who won and '
                  'how (Spin 1, Over 2, Burst 2, Xtreme 3 points), or a draw. '
                  'Each battle keeps both builds by their part ids, plus the '
                  'stadium, launchers and your launch side. Records and stats '
                  'are worked out from the battles you recorded.\n\n'
                  'Everything is saved on this device as you go.',
            ),
            alignInfoEnd: true,
          ),
          SizedBox(height: rc.sm),
          for (var i = 0; i < s.myBeys.length; i++) ...[
            BeySlotCard(index: i, loadout: s.myBeys[i]),
            SizedBox(height: rc.xs),
          ],
          SizedBox(height: rc.lg),
          const HoloSectionLabel(
            title: 'Setup',
            info: InfoChip(
              title: 'Stadium and launchers',
              popupIcon: Icons.stadium_outlined,
              details: 'Picked from the catalog. They are copied into each '
                  'battle when you record it, so you can change them between '
                  'sessions without changing older battles. Each opponent '
                  'has their own launcher, set when you add them or on their '
                  'scoring screen.',
            ),
            alignInfoEnd: true,
          ),
          SizedBox(height: rc.xs),
          HoloCard(
            padding: EdgeInsets.symmetric(horizontal: rc.sm, vertical: rc.xs),
            child: Column(
              children: [
                SetupTile(
                  icon: Icons.stadium_outlined,
                  label: 'Stadium',
                  dataId: s.stadiumDataId,
                  onTap: () async {
                    final cubit = context.read<TestSessionCubit>();
                    final c = await AccessoryPickerSheet.show(context,
                        type: AccessoryType.stadium,
                        title: 'Stadium',
                        selectedId: s.stadiumDataId);
                    if (c != null) cubit.setStadium(c.dataId);
                  },
                ),
                SetupTile(
                  icon: Icons.rocket_launch_outlined,
                  label: 'Your launcher',
                  dataId: s.myLauncherDataId,
                  onTap: () async {
                    final cubit = context.read<TestSessionCubit>();
                    final c = await AccessoryPickerSheet.show(context,
                        type: AccessoryType.launcher,
                        title: 'Your launcher',
                        selectedId: s.myLauncherDataId);
                    if (c != null) cubit.setMyLauncher(c.dataId);
                  },
                ),
              ],
            ),
          ),
          SizedBox(height: rc.lg),
          const HoloSectionLabel(title: 'Overall'),
          SizedBox(height: rc.sm),
          Row(
            children: [
              Expanded(
                  child: HoloStatTile(
                      label: 'Battles',
                      value: '${r.battles}',
                      caption: r.wld,
                      icon: Icons.sports_mma_outlined)),
              SizedBox(width: rc.sm),
              Expanded(
                  child: HoloStatTile(
                      label: 'Win rate',
                      value: r.winRateLabel,
                      icon: Icons.percent,
                      accent: r.battles == 0
                          ? null
                          : (r.winRate >= 0.5 ? t.success : t.danger))),
              SizedBox(width: rc.sm),
              Expanded(
                  child: HoloStatTile(
                      label: 'Points',
                      value: '${diff >= 0 ? '+' : ''}$diff',
                      caption:
                          '${r.pointsFor} for - ${r.pointsAgainst} against',
                      icon: Icons.scoreboard_outlined)),
            ],
          ),
          if (r.battles > 0) ...[
            SizedBox(height: rc.md),
            _FinishTable(record: r),
          ],
          if (s.kind == TestKind.deck && r.battles > 0) ...[
            SizedBox(height: rc.lg),
            const HoloSectionLabel(
              title: 'By bey',
              info: InfoChip(
                title: 'Per-bey record',
                popupIcon: Icons.style_outlined,
                details: 'How each of your beys did across every opponent, '
                    'from the bey you picked for each recorded battle.',
              ),
              alignInfoEnd: true,
            ),
            SizedBox(height: rc.sm),
            HoloCard(
              padding: EdgeInsets.symmetric(vertical: rc.xs),
              child: Column(
                children: [
                  for (var i = 0; i < s.myBeys.length; i++)
                    _StatRow(
                      leading: '${i + 1}',
                      label: _BeyName(loadout: s.myBeys[i]),
                      record: s.recordForMyBey(i),
                      showFinishes: true,
                    ),
                ],
              ),
            ),
          ],
          if (r.battles > 0) ...[
            SizedBox(height: rc.lg),
            const HoloSectionLabel(
              title: 'Against their beys',
              info: InfoChip(
                title: 'Opponent beys',
                popupIcon: Icons.shield_outlined,
                details: 'Every build you faced, across all opponents, '
                    'matched by its exact parts. Toughest first: lowest win '
                    'rate for you. The second line shows how you won and how '
                    'you lost against it.',
              ),
              alignInfoEnd: true,
            ),
            SizedBox(height: rc.sm),
            HoloCard(
              padding: EdgeInsets.symmetric(vertical: rc.xs),
              child: Column(
                children: [
                  for (final (i, e) in _againstTheirBeys(s).indexed)
                    _StatRow(
                      leading: '${i + 1}',
                      label: _BeyName(loadout: e.$1),
                      record: e.$2,
                      showFinishes: true,
                    ),
                ],
              ),
            ),
          ],
          SizedBox(height: rc.lg),
          HoloSectionLabel(title: 'Opponents (${s.matchups.length})'),
          SizedBox(height: rc.sm),
          if (s.matchups.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: rc.lg),
              child: Text('Add an opponent to start recording battles.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant)),
            )
          else
            HoloCard(
              padding: EdgeInsets.symmetric(vertical: rc.xs),
              child: Column(
                children: [
                  for (var i = 0; i < ranked.length; i++)
                    InkWell(
                      onTap: () => context.push(
                        BeyTestRoutes.matchup(s.id, ranked[i].id),
                        extra: context.read<TestSessionCubit>(),
                      ),
                      child: _StatRow(
                        leading: '${i + 1}',
                        label: OpponentName(
                            label: ranked[i].opponentLabel,
                            beys: ranked[i].opponentBeys,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        record: ranked[i].record,
                        chevron: true,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Your record against each distinct opponent build (same part data ids =
/// same build), toughest first.
List<(BeybladeLoadout, TestRecord)> _againstTheirBeys(TestSession s) {
  final groups = <BeybladeLoadout, List<TestBattle>>{};
  for (final m in s.matchups) {
    for (final b in m.battles) {
      final bey = m.opponentBeyOf(b);
      if (bey == null) continue;
      (groups[bey] ??= []).add(b);
    }
  }
  final out = [
    for (final e in groups.entries) (e.key, TestRecord.of(e.value)),
  ]..sort((a, b) {
      final byRate = a.$2.winRate.compareTo(b.$2.winRate);
      return byRate != 0 ? byRate : b.$2.battles.compareTo(a.$2.battles);
    });
  return out;
}

/// "Won by XF 2 - SF 1   Lost to BF 1", or null with no decided battles.
String? _finishLine(TestRecord r) {
  String part(Map<FinishType, int> m) => [
        for (final f in FinishType.values)
          if ((m[f] ?? 0) > 0) '${f.code} ${m[f]}',
      ].join(' - ');
  final won = part(r.finishesFor);
  final lost = part(r.finishesAgainst);
  if (won.isEmpty && lost.isEmpty) return null;
  return [
    if (won.isNotEmpty) 'Won by $won',
    if (lost.isNotEmpty) 'Lost to $lost',
  ].join('   ');
}

/// The resolved bey's name as plain text, for table rows.
class _BeyName extends StatelessWidget {
  const _BeyName({required this.loadout});
  final BeybladeLoadout loadout;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontWeight: FontWeight.w700);
    return ResolvedBeyBuilder(
      loadout: loadout,
      builder: (context, bey) => Text(bey.nomenclatureName,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      loading: (_) => const Text('…', style: style),
      failed: (_) => const Text('Unavailable build', style: style),
    );
  }
}

/// W-L, points and win rate in one row.
class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.leading,
    required this.label,
    required this.record,
    this.chevron = false,
    this.showFinishes = false,
  });

  final String leading;
  final Widget label;
  final TestRecord record;
  final bool chevron;

  /// Adds a line with the finishes won by and lost to.
  final bool showFinishes;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final t = HoloTokens.of(context);
    final r = record;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: rc.sm * 1.5, vertical: rc.sm),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(leading,
                style:
                    TextStyle(color: cs.onSurfaceVariant, fontSize: rc.bodySM)),
          ),
          Expanded(
            child: !showFinishes || _finishLine(r) == null
                ? label
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      label,
                      const SizedBox(height: 2),
                      Text(_finishLine(r)!,
                          maxLines: 2,
                          style: TextStyle(
                              fontSize: rc.bodySM * 0.92,
                              color: cs.onSurfaceVariant)),
                    ],
                  ),
          ),
          SizedBox(width: rc.sm),
          SizedBox(
            width: 52,
            child: Text(r.wld,
                textAlign: TextAlign.end,
                style:
                    TextStyle(fontSize: rc.bodySM, color: cs.onSurfaceVariant)),
          ),
          SizedBox(
            width: 48,
            child: Text(
              '${r.pointsFor - r.pointsAgainst >= 0 ? '+' : ''}${r.pointsFor - r.pointsAgainst}',
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: rc.bodySM, color: cs.onSurfaceVariant),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              r.winRateLabel,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: r.wins + r.losses == 0
                    ? cs.onSurfaceVariant
                    : (r.winRate >= 0.5 ? t.success : t.danger),
              ),
            ),
          ),
          if (chevron) Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _FinishTable extends StatelessWidget {
  const _FinishTable({required this.record});
  final TestRecord record;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final t = HoloTokens.of(context);
    final head = TextStyle(
        fontSize: rc.bodySM,
        fontWeight: FontWeight.w700,
        color: cs.onSurfaceVariant);

    Widget row(String a, String b, String c, {TextStyle? style}) => Padding(
          padding: EdgeInsets.symmetric(vertical: rc.xs),
          child: Row(
            children: [
              Expanded(child: Text(a, style: style)),
              SizedBox(
                  width: 72,
                  child: Text(b, textAlign: TextAlign.end, style: style)),
              SizedBox(
                  width: 72,
                  child: Text(c, textAlign: TextAlign.end, style: style)),
            ],
          ),
        );

    return HoloCard(
      padding: EdgeInsets.symmetric(horizontal: rc.sm * 1.5, vertical: rc.sm),
      child: Column(
        children: [
          row('Finish', 'Won by', 'Lost to', style: head),
          for (final f in FinishType.values)
            row('${f.label} (${f.points})', '${record.finishesFor[f] ?? 0}',
                '${record.finishesAgainst[f] ?? 0}'),
          if (record.draws > 0)
            row('Draws', '${record.draws}', '',
                style: TextStyle(color: t.warning)),
        ],
      ),
    );
  }
}

// ── Add opponent ─────────────────────────────────────────────────────────────

typedef _OpponentDraft = ({
  String label,
  List<BeybladeLoadout> beys,
  String? launcherId,
});

class _OpponentSheet extends StatefulWidget {
  const _OpponentSheet({required this.beyCount});

  final int beyCount;

  static Future<_OpponentDraft?> show(BuildContext context,
          {required int beyCount}) =>
      showModalBottomSheet<_OpponentDraft>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => SafeArea(child: _OpponentSheet(beyCount: beyCount)),
      );

  @override
  State<_OpponentSheet> createState() => _OpponentSheetState();
}

class _OpponentSheetState extends State<_OpponentSheet> {
  late final List<BeybladeLoadout?> _beys =
      List<BeybladeLoadout?>.filled(widget.beyCount, null);
  final _label = TextEditingController();
  final _roller = RandomDeckRoller();
  bool _rolling = false;

  /// Their launcher (catalog accessory data id), optional.
  String? _launcherId;

  /// Working out a name from their builds.
  bool _naming = false;

  /// With no name typed, the opponent is named after their builds
  /// ("Phoenix Wing 3-60F / Wizard Rod 5-70DB"), not "Opponent 2".
  Future<void> _add() async {
    final beys = [for (final b in _beys) b!];
    var label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _naming = true);
      label = await opponentNameFromBuilds(beys);
      if (!mounted) return;
      setState(() => _naming = false);
    }
    Navigator.of(context)
        .pop((label: label, beys: beys, launcherId: _launcherId));
  }

  Future<void> _pickLauncher() async {
    final c = await AccessoryPickerSheet.show(context,
        type: AccessoryType.launcher,
        title: 'Their launcher',
        selectedId: _launcherId);
    if (c != null && mounted) setState(() => _launcherId = c.dataId);
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _build(int i) async {
    final l = await BeyBuilderSheet.show(context, initialLoadout: _beys[i]);
    if (l != null && mounted) setState(() => _beys[i] = l);
  }

  Future<void> _roll(int i) async {
    try {
      final one = await _roller.rollOne(RandomizerChoice.lastUsed, others: [
        for (var j = 0; j < _beys.length; j++)
          if (j != i && _beys[j] != null) _beys[j]!,
      ]);
      if (one != null && mounted) setState(() => _beys[i] = one);
    } catch (_) {}
  }

  Future<void> _rollAll() async {
    setState(() => _rolling = true);
    try {
      final deck =
          await _roller.roll(RandomizerChoice.lastUsed, widget.beyCount);
      if (deck != null && mounted) {
        setState(() {
          for (var i = 0; i < deck.length; i++) {
            _beys[i] = deck[i];
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _rolling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rc = ResponsiveProvider.config(context);
    final complete = _beys.every((b) => b != null);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          rc.horizontalPadding,
          0,
          rc.horizontalPadding,
          MediaQuery.viewInsetsOf(context).bottom + rc.md),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const HoloSectionLabel(title: 'Add opponent'),
            SizedBox(height: rc.md),
            TextField(
              controller: _label,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. Sam’s Phoenix Wing',
                helperText: 'Leave it empty to name them after their builds.',
              ),
            ),
            SizedBox(height: rc.md),
            HoloSubLabel(
              title: widget.beyCount == 1 ? 'Their combo' : 'Their deck',
              trailing: TextButton.icon(
                onPressed: _rolling ? null : _rollAll,
                icon: const Icon(Icons.casino_outlined, size: 18),
                label: Text(TrTokens.randomTxt.tr),
              ),
            ),
            SizedBox(height: rc.xs),
            for (var i = 0; i < _beys.length; i++) ...[
              BeySlotCard(
                index: i,
                loadout: _beys[i],
                onTap: () => _build(i),
                onRandom: () => _roll(i),
                onClear: () => setState(() => _beys[i] = null),
                showRandomButton: false,
              ),
              SizedBox(height: rc.sm),
            ],
            SetupTile(
              icon: Icons.rocket_launch_outlined,
              label: 'Their launcher',
              dataId: _launcherId,
              onTap: _pickLauncher,
            ),
            SizedBox(height: rc.sm),
            HoloActionButton(
              label: 'Add and start scoring',
              icon: Icons.play_arrow_rounded,
              expand: true,
              isLoading: _naming,
              onPressed: complete && !_naming ? _add : null,
            ),
          ],
        ),
      ),
    );
  }
}
