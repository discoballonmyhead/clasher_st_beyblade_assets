import 'package:clasher_st/core/responsive/responsive.dart';
import 'package:clasher_st/core/widgets/app_beyblade_loading_indicator.dart';
import 'package:clasher_st/core/widgets/app_info_chip.dart';
import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/test_session_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/widgets/test_setup_widgets.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/resolved_bey_thumb.dart';
import 'package:clasher_st/features/community/community_models.dart';
import 'package:clasher_st/features/community/pages/compose_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

/// Records battles for one opponent. Built for speed at the stadium: big
/// buttons, one tap per battle, instant feedback, undo always one tap away.
///
/// Each tap saves a full battle: who won, the finish, both builds (part
/// data ids), stadium, launchers and launch side. Tap a battle in the log
/// to fix its result, side or note.
class MatchupScorePage extends StatefulWidget {
  const MatchupScorePage({super.key, required this.matchupId});

  final String matchupId;

  @override
  State<MatchupScorePage> createState() => _MatchupScorePageState();
}

class _MatchupScorePageState extends State<MatchupScorePage> {
  int _myBey = 0;
  int _theirBey = 0;

  /// Your launch side for the next battle; null = not tracked.
  LaunchSide? _side;

  /// Flip [_side] after each battle (players often swap sides).
  bool _swapSides = false;

  /// Your launch for the next battles (flat unless changed).
  LaunchType _launch = LaunchType.flat;

  void _record(BattleOutcome outcome, [FinishType? finish]) {
    HapticFeedback.mediumImpact();
    context.read<TestSessionCubit>().recordBattle(
          widget.matchupId,
          outcome: outcome,
          finish: finish,
          myBeyIndex: _myBey,
          opponentBeyIndex: _theirBey,
          launchSide: _side,
          launchType: _launch,
        );
    if (_swapSides && _side != null) {
      setState(() => _side = _side!.other);
    }
  }

  /// This matchup as a card for a Socials post (kept on the phone, so it
  /// shows as the poster's own notes).
  static ShareCard _shareCard(TestSession s, TestMatchup m, String opponent) {
    final r = m.record;
    final rate = r.battles == 0 ? 0 : (r.wins * 100 / r.battles).round();
    final launches = <LaunchType, int>{};
    for (final b in m.battles) {
      launches[b.launchType] = (launches[b.launchType] ?? 0) + 1;
    }
    return ShareCard(
      kind: 'bey_test',
      title: '${s.title} vs $opponent',
      subtitle: '${r.wins}W ${r.losses}L ${r.draws}D - $rate% wins',
      verified: false,
      lines: [
        '${r.battles} battles - points ${r.pointsFor}–${r.pointsAgainst}',
        if (launches.length > 1 || !launches.containsKey(LaunchType.flat))
          'Launches: ${launches.entries.map((e) => '${e.key.label} ${e.value}').join(', ')}',
      ],
    );
  }

  /// Rename the opponent; empty names them after their builds.
  Future<void> _rename(TestSessionCubit cubit, TestMatchup m) async {
    final ctrl = TextEditingController(
        text:
            isPlaceholderOpponentLabel(m.opponentLabel) ? '' : m.opponentLabel);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename opponent'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name',
            helperText: 'Leave it empty to name them after their builds.',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null) return;
    var label = name.trim();
    if (label.isEmpty) label = await opponentNameFromBuilds(m.opponentBeys);
    if (label.isNotEmpty) cubit.renameMatchup(widget.matchupId, label);
  }

  Future<void> _pickAccessory({
    required AccessoryType type,
    required String title,
    required String? current,
    required void Function(String? id) onPicked,
  }) async {
    final choice = await AccessoryPickerSheet.show(context,
        type: type, title: title, selectedId: current);
    if (choice != null) onPicked(choice.dataId);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    return BlocBuilder<TestSessionCubit, TestSessionState>(
      builder: (context, st) {
        final s = st.session;
        final m = s?.matchup(widget.matchupId);
        if (st.loading) {
          return const Scaffold(body: Center(child: BeybladeSpinner()));
        }
        if (s == null || m == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const HoloEmptyState(
                icon: Icons.search_off, title: 'Opponent not found'),
          );
        }
        final cubit = context.read<TestSessionCubit>();
        final deck = s.kind == TestKind.deck;

        return ResponsiveScaffold(
          backgroundColor: cs.surface,
          appBar: AppBar(
            // Their name, or their builds' names for a made-up "Opponent N".
            title: OpponentName(
                label: m.opponentLabel, beys: m.opponentBeys, prefix: 'vs '),
            actions: [
              IconButton(
                tooltip: 'Rename opponent',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _rename(cubit, m),
              ),
              IconButton(
                tooltip: 'Share to Socials',
                icon: const Icon(Icons.ios_share),
                onPressed: m.battles.isEmpty
                    ? null
                    : () async {
                        final name = await opponentDisplayName(
                            m.opponentLabel, m.opponentBeys);
                        if (!context.mounted) return;
                        ComposePage.open(context,
                            share: _shareCard(s, m, name));
                      },
              ),
              IconButton(
                tooltip: 'Undo last battle',
                icon: const Icon(Icons.undo_rounded),
                onPressed: m.battles.isEmpty
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        cubit.undoLastBattle(widget.matchupId);
                      },
              ),
            ],
          ),
          body: Padding(
            padding: EdgeInsets.fromLTRB(
                rc.horizontalPadding, 12, rc.horizontalPadding, 0),
            child: ListView(
              // padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
              children: [
                _Scoreboard(record: m.record),
                const SizedBox(height: 12),
                _SetupPanel(
                  session: s,
                  matchup: m,
                  side: _side,
                  swapSides: _swapSides,
                  onSide: (v) => setState(() => _side = v),
                  onSwapSides: (v) => setState(() => _swapSides = v),
                  launch: _launch,
                  onLaunch: (v) => setState(() => _launch = v),
                  onStadium: () => _pickAccessory(
                    type: AccessoryType.stadium,
                    title: 'Stadium',
                    current: s.stadiumDataId,
                    onPicked: cubit.setStadium,
                  ),
                  onMyLauncher: () => _pickAccessory(
                    type: AccessoryType.launcher,
                    title: 'Your launcher',
                    current: s.myLauncherDataId,
                    onPicked: cubit.setMyLauncher,
                  ),
                  onTheirLauncher: () => _pickAccessory(
                    type: AccessoryType.launcher,
                    title: 'Their launcher',
                    current: m.opponentLauncherDataId,
                    onPicked: (id) =>
                        cubit.setOpponentLauncher(widget.matchupId, id),
                  ),
                ),
                if (deck) ...[
                  const SizedBox(height: 16),
                  _BeyPicker(
                    title: 'Your bey',
                    beys: s.myBeys,
                    selected: _myBey,
                    onSelect: (i) => setState(() => _myBey = i),
                  ),
                  const SizedBox(height: 8),
                  _BeyPicker(
                    title: 'Their bey',
                    beys: m.opponentBeys,
                    selected: _theirBey,
                    onSelect: (i) => setState(() => _theirBey = i),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _OutcomeColumn(
                        title: 'You won by',
                        color: HoloTokens.of(context).success,
                        onFinish: (f) => _record(BattleOutcome.win, f),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _OutcomeColumn(
                        title: 'They won by',
                        color: HoloTokens.of(context).danger,
                        onFinish: (f) => _record(BattleOutcome.loss, f),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: () => _record(BattleOutcome.draw),
                    icon: const Icon(Icons.drag_handle_rounded),
                    label: const Text('Draw (no points)'),
                  ),
                ),
                if (deck && m.battles.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const HoloSectionLabel(
                    title: 'Bey vs bey',
                    info: InfoChip(
                      title: 'Head to head',
                      popupIcon: Icons.grid_on,
                      details: 'Each cell is your bey (row) against their bey '
                          '(column): wins-losses, draws after a second dash.',
                    ),
                    alignInfoEnd: true,
                  ),
                  const SizedBox(height: 8),
                  _HeadToHead(session: s, matchup: m),
                ],
                const SizedBox(height: 20),
                HoloSectionLabel(
                  title: 'Battles (${m.battles.length})',
                  info: const InfoChip(
                    title: 'Battle log',
                    popupIcon: Icons.list_alt,
                    details:
                        'Newest first. Each battle keeps the exact builds, '
                        'stadium, launchers and side it was recorded with, so '
                        'changing your setup later never changes old '
                        'battles.\n\nTap a battle to fix its result, side or '
                        'note.',
                  ),
                  alignInfoEnd: true,
                ),
                const SizedBox(height: 8),
                if (m.battles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text('Tap a result above after each battle.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant)),
                  )
                else
                  for (var i = m.battles.length - 1; i >= 0; i--)
                    _BattleRow(
                      number: i + 1,
                      battle: m.battles[i],
                      myBey: s.myBeyOf(m.battles[i]),
                      theirBey: m.opponentBeyOf(m.battles[i]),
                      onTap: () => _BattleEditSheet.show(
                        context,
                        cubit: cubit,
                        matchupId: widget.matchupId,
                        number: i + 1,
                        battle: m.battles[i],
                        myBey: s.myBeyOf(m.battles[i]),
                        theirBey: m.opponentBeyOf(m.battles[i]),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ── Scoreboard ───────────────────────────────────────────────────────────────

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.record});
  final TestRecord record;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = HoloTokens.of(context);
    TextStyle big(Color c) => TextStyle(
        fontSize: 44,
        fontWeight: FontWeight.w900,
        color: c,
        fontFeatures: const [FontFeature.tabularFigures()]);

    return HoloCard(
      highlight: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('POINTS',
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurfaceVariant)),
              ),
              const InfoChip(
                title: 'Scoring',
                popupIcon: Icons.scoreboard_outlined,
                details: 'Spin finish 1 point, Over finish 2, Burst finish 2, '
                    'Xtreme finish 3. A draw scores nothing.\n\nEvery battle '
                    'is saved on this device the moment you tap it.',
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Column(children: [
                Text('${record.pointsFor}', style: big(t.success)),
                Text('You', style: TextStyle(color: cs.onSurfaceVariant)),
              ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('–', style: big(cs.onSurfaceVariant)),
              ),
              Column(children: [
                Text('${record.pointsAgainst}', style: big(t.danger)),
                Text('Them', style: TextStyle(color: cs.onSurfaceVariant)),
              ]),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            record.battles == 0
                ? 'No battles yet'
                : '${record.wins} won - ${record.losses} lost'
                    '${record.draws > 0 ? ' - ${record.draws} drawn' : ''}'
                    ' - ${record.winRateLabel}',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ── Setup: stadium, launchers, side ──────────────────────────────────────────

class _SetupPanel extends StatelessWidget {
  const _SetupPanel({
    required this.session,
    required this.matchup,
    required this.side,
    required this.swapSides,
    required this.onSide,
    required this.onSwapSides,
    this.launch = LaunchType.flat,
    required this.onLaunch,
    required this.onStadium,
    required this.onMyLauncher,
    required this.onTheirLauncher,
  });

  final TestSession session;
  final TestMatchup matchup;
  final LaunchSide? side;
  final bool swapSides;
  final ValueChanged<LaunchSide?> onSide;
  final ValueChanged<bool> onSwapSides;

  /// Your launch type (flat by default).
  final LaunchType launch;
  final ValueChanged<LaunchType> onLaunch;
  final VoidCallback onStadium;
  final VoidCallback onMyLauncher;
  final VoidCallback onTheirLauncher;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summaryStyle = TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant);
    return HoloCard(
      padding: EdgeInsets.zero,
      child: Theme(
        // No divider lines from ExpansionTile inside the card.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
          leading: Icon(Icons.tune, color: cs.primary),
          title: const Text('Battle setup',
              style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Row(
            children: [
              Flexible(
                child: AccessoryName(
                  dataId: session.stadiumDataId,
                  fallback: 'No stadium set',
                  style: summaryStyle,
                ),
              ),
              Text(side == null ? '' : ' - ${side!.label} side',
                  style: summaryStyle),
            ],
          ),
          children: [
            SetupTile(
              icon: Icons.stadium_outlined,
              label: 'Stadium',
              dataId: session.stadiumDataId,
              onTap: onStadium,
            ),
            SetupTile(
              icon: Icons.rocket_launch_outlined,
              label: 'Your launcher',
              dataId: session.myLauncherDataId,
              onTap: onMyLauncher,
            ),
            SetupTile(
              icon: Icons.rocket_launch_outlined,
              label: 'Their launcher',
              dataId: matchup.opponentLauncherDataId,
              onTap: onTheirLauncher,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('Your side',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                const SizedBox(width: 12),
                Expanded(
                  child: HoloSegmented<LaunchSide?>(
                    options: const [
                      HoloOption(null, 'Off'),
                      HoloOption(LaunchSide.left, 'Left'),
                      HoloOption(LaunchSide.right, 'Right'),
                    ],
                    value: side,
                    onChanged: onSide,
                  ),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              dense: true,
              value: swapSides,
              onChanged: side == null ? null : onSwapSides,
              title: const Text('Swap sides after each battle'),
            ),
            Row(
              children: [
                Text('Your launch',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                const SizedBox(width: 12),
                Expanded(
                  child: HoloSegmented<LaunchType>(
                    options: [
                      for (final l in LaunchType.values) HoloOption(l, l.label)
                    ],
                    value: launch,
                    onChanged: onLaunch,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Result buttons ───────────────────────────────────────────────────────────

class _OutcomeColumn extends StatelessWidget {
  const _OutcomeColumn({
    required this.title,
    required this.color,
    required this.onFinish,
  });

  final String title;
  final Color color;
  final ValueChanged<FinishType> onFinish;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title.toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w800,
                color: color)),
        const SizedBox(height: 6),
        for (final f in FinishType.values) ...[
          _BigButton(
            label: f.label,
            points: f.points,
            color: color,
            onTap: () => onFinish(f),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// 64 px tall: easy to hit with a thumb, even mid-tournament.
class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.label,
    required this.points,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int points;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: color.withValues(alpha: 0.12),
      shape: ChamferBorder.tab(
          cut: 10, side: BorderSide(color: color.withValues(alpha: 0.6))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: color.withValues(alpha: 0.25),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface)),
                ),
                Text('+$points',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BeyPicker extends StatelessWidget {
  const _BeyPicker({
    required this.title,
    required this.beys,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final List<BeybladeLoadout> beys;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: beys.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final on = i == selected;
              return Material(
                color: on ? cs.primary : Colors.transparent,
                shape: ChamferBorder.tab(
                    cut: 8,
                    side: on ? BorderSide.none : BorderSide(color: cs.outline)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelect(i);
                  },
                  child: Container(
                    width: 132,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.centerLeft,
                    child: ResolvedBeyBuilder(
                      loadout: beys[i],
                      builder: (context, b) => Text(
                        '${i + 1}. ${b.nomenclatureName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: on ? cs.onPrimary : cs.onSurface),
                      ),
                      loading: (_) => Text('${i + 1}',
                          style: TextStyle(
                              color: on ? cs.onPrimary : cs.onSurface)),
                      failed: (_) => Text('${i + 1}. Unavailable',
                          style: TextStyle(
                              color: on ? cs.onPrimary : cs.onSurface)),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── Head to head (deck tests) ────────────────────────────────────────────────

class _HeadToHead extends StatelessWidget {
  const _HeadToHead({required this.session, required this.matchup});

  final TestSession session;
  final TestMatchup matchup;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = HoloTokens.of(context);
    final mine = session.myBeys.length;
    final theirs = matchup.opponentBeys.length;
    const cellW = 64.0;
    const nameW = 120.0;
    final head = TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: cs.onSurfaceVariant);

    Widget cell(TestRecord r) {
      final decided = r.wins + r.losses;
      final color = r.battles == 0
          ? cs.onSurfaceVariant
          : decided == 0
              ? t.warning
              : (r.wins >= r.losses ? t.success : t.danger);
      return SizedBox(
        width: cellW,
        child: Text(r.battles == 0 ? '-' : r.wld,
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w800, color: color)),
      );
    }

    return HoloCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              SizedBox(width: nameW, child: Text('You ↓  Them →', style: head)),
              for (var j = 0; j < theirs; j++)
                SizedBox(
                  width: cellW,
                  child: TestBeyName(
                    loadout: matchup.opponentBeys[j],
                    prefix: '${j + 1}. ',
                    style: head,
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            for (var i = 0; i < mine; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  SizedBox(
                    width: nameW,
                    child: TestBeyName(
                      loadout: session.myBeys[i],
                      prefix: '${i + 1}. ',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                  for (var j = 0; j < theirs; j++)
                    cell(matchup.headToHead(i, j)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Battle log ───────────────────────────────────────────────────────────────

class _BattleRow extends StatelessWidget {
  const _BattleRow({
    required this.number,
    required this.battle,
    required this.myBey,
    required this.theirBey,
    required this.onTap,
  });

  final int number;
  final TestBattle battle;
  final BeybladeLoadout? myBey;
  final BeybladeLoadout? theirBey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = HoloTokens.of(context);
    final b = battle;
    final (label, color) = switch (b.outcome) {
      BattleOutcome.win => (
          'You won - ${b.finish?.label ?? ''} finish +${b.awardedPoints}',
          t.success
        ),
      BattleOutcome.loss => (
          'They won - ${b.finish?.label ?? ''} finish +${b.awardedPoints}',
          t.danger
        ),
      BattleOutcome.draw => ('Draw', t.warning),
    };
    final sub = TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant);
    final details = [
      if (b.launchSide != null) '${b.launchSide!.label} side',
      if (b.launchType != LaunchType.flat) '${b.launchType.label} launch',
      DateFormat('h:mm a').format(b.at),
    ].join(' - ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 36,
              child: Text('#$number',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  // Who battled whom; the winner first.
                  Row(children: [
                    Flexible(
                        child: TestBeyName(
                            loadout: b.isLoss ? theirBey : myBey, style: sub)),
                    Text(b.isDraw ? '  vs  ' : '  beat  ', style: sub),
                    Flexible(
                        child: TestBeyName(
                            loadout: b.isLoss ? myBey : theirBey, style: sub)),
                  ]),
                  Text(details, style: sub),
                  if (b.note != null && b.note!.isNotEmpty)
                    Text('“${b.note}”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sub.copyWith(fontStyle: FontStyle.italic)),
                ],
              ),
            ),
            Icon(Icons.edit_outlined, size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

// ── Edit one battle ──────────────────────────────────────────────────────────

class _BattleEditSheet extends StatefulWidget {
  const _BattleEditSheet({
    required this.cubit,
    required this.matchupId,
    required this.number,
    required this.battle,
    this.myBey,
    this.theirBey,
  });

  final TestSessionCubit cubit;
  final String matchupId;
  final int number;
  final TestBattle battle;

  /// The builds, resolved by the page (snapshot, or deck position for
  /// battles recorded before snapshots existed).
  final BeybladeLoadout? myBey;
  final BeybladeLoadout? theirBey;

  static Future<void> show(
    BuildContext context, {
    required TestSessionCubit cubit,
    required String matchupId,
    required int number,
    required TestBattle battle,
    BeybladeLoadout? myBey,
    BeybladeLoadout? theirBey,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: _BattleEditSheet(
            cubit: cubit,
            matchupId: matchupId,
            number: number,
            battle: battle,
            myBey: myBey,
            theirBey: theirBey,
          ),
        ),
      );

  @override
  State<_BattleEditSheet> createState() => _BattleEditSheetState();
}

class _BattleEditSheetState extends State<_BattleEditSheet> {
  late BattleOutcome _outcome = widget.battle.outcome;
  late FinishType? _finish = widget.battle.finish;
  late LaunchSide? _side = widget.battle.launchSide;
  late LaunchType _launch = widget.battle.launchType;
  late final _note = TextEditingController(text: widget.battle.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _valid => _outcome == BattleOutcome.draw || _finish != null;

  void _save() {
    widget.cubit.updateBattle(
      widget.matchupId,
      widget.battle.id,
      outcome: _outcome,
      finish: _finish,
      launchSide: _side,
      clearLaunchSide: _side == null,
      launchType: _launch,
      note: _note.text,
    );
    Navigator.of(context).pop();
  }

  void _delete() {
    widget.cubit.deleteBattle(widget.matchupId, widget.battle.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final b = widget.battle;
    final setupStyle = TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          rc.horizontalPadding,
          0,
          rc.horizontalPadding,
          MediaQuery.viewInsetsOf(context).bottom + rc.horizontalPadding),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HoloSectionLabel(title: 'Battle #${widget.number}'),
            const SizedBox(height: 14),
            const HoloSubLabel(title: 'Result'),
            const SizedBox(height: 6),
            HoloSegmented<BattleOutcome>(
              options: const [
                HoloOption(BattleOutcome.win, 'You won'),
                HoloOption(BattleOutcome.loss, 'They won'),
                HoloOption(BattleOutcome.draw, 'Draw'),
              ],
              value: _outcome,
              onChanged: (v) => setState(() => _outcome = v),
            ),
            const SizedBox(height: 14),
            const HoloSubLabel(title: 'Finish'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in FinishType.values)
                  ChoiceChip(
                    label: Text('${f.label} +${f.points}'),
                    selected: _outcome != BattleOutcome.draw && _finish == f,
                    onSelected: _outcome == BattleOutcome.draw
                        ? null
                        : (_) => setState(() => _finish = f),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const HoloSubLabel(title: 'Your side'),
            const SizedBox(height: 6),
            HoloSegmented<LaunchSide?>(
              options: const [
                HoloOption(null, 'Not tracked'),
                HoloOption(LaunchSide.left, 'Left'),
                HoloOption(LaunchSide.right, 'Right'),
              ],
              value: _side,
              onChanged: (v) => setState(() => _side = v),
            ),
            const SizedBox(height: 14),
            const HoloSubLabel(title: 'Your launch'),
            const SizedBox(height: 6),
            HoloSegmented<LaunchType>(
              options: [
                for (final l in LaunchType.values) HoloOption(l, l.label)
              ],
              value: _launch,
              onChanged: (v) => setState(() => _launch = v),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. launched weak, hit the rail',
              ),
            ),
            const SizedBox(height: 14),
            // Recorded with (read-only): changing these here would rewrite
            // history, so they stay as recorded.
            HoloCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Recorded with', style: setupStyle),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text('You: ', style: setupStyle),
                    Flexible(child: TestBeyName(loadout: widget.myBey)),
                  ]),
                  Row(children: [
                    Text('Them: ', style: setupStyle),
                    Flexible(child: TestBeyName(loadout: widget.theirBey)),
                  ]),
                  Row(children: [
                    Text('Stadium: ', style: setupStyle),
                    Flexible(
                        child: AccessoryName(
                            dataId: b.stadiumDataId, fallback: 'Not set')),
                  ]),
                  Row(children: [
                    Text('Launchers: ', style: setupStyle),
                    Flexible(
                        child: AccessoryName(
                            dataId: b.myLauncherDataId, fallback: '—')),
                    Text(' / ', style: setupStyle),
                    Flexible(
                        child: AccessoryName(
                            dataId: b.opponentLauncherDataId, fallback: '—')),
                  ]),
                  Text(DateFormat('MMM d, h:mm a').format(b.at),
                      style: setupStyle),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                HoloActionButton(
                  label: 'Delete',
                  icon: Icons.delete_outline,
                  variant: HoloButtonVariant.danger,
                  onPressed: _delete,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: HoloActionButton(
                    label: 'Save',
                    icon: Icons.check,
                    expand: true,
                    onPressed: _valid ? _save : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
