import 'package:clasher_st/core/constants/trc_constant_tokens.dart';
import 'package:clasher_st/core/responsive/responsive.dart';
import 'package:clasher_st/core/services/translation/translation_helper.dart';
import 'package:clasher_st/core/widgets/app_beyblade_loading_indicator.dart';
import 'package:clasher_st/core/widgets/app_info_chip.dart';
import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:clasher_st/features/bey_testing/bt_routes/bey_test_routes.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/bey_tests_cubit.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/bey_builder_sheet.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/bey_slot_card.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/randomizer_sheet.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/resolved_bey_thumb.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// "just now", "5 min ago", "3 h ago", "2 d ago".
String testAgo(DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

const _localInfo = InfoChip(
  title: 'Your tests',
  popupIcon: Icons.science_outlined,
  details: 'Tests are saved on this device only. Every battle you record is '
      'saved right away, so nothing is lost if the app closes.\n\nBackup '
      '(the cloud button) uploads a private copy to your account, so you can '
      'restore your tests on another phone. Nobody else can see them.',
);

class BeyTestsHomePage extends StatelessWidget {
  const BeyTestsHomePage({super.key});

  Future<void> _newTest(BuildContext context) async {
    final cubit = context.read<BeyTestsCubit>();
    final draft = await _NewTestSheet.show(context);
    if (draft == null || !context.mounted) return;
    final session = await cubit.create(
        kind: draft.kind, title: draft.title, myBeys: draft.beys);
    if (context.mounted) context.push(BeyTestRoutes.session(session.id));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);

    return DefaultTabController(
      length: 2,
      child: BlocConsumer<BeyTestsCubit, BeyTestsState>(
        listenWhen: (a, b) => b.message != null && a.message != b.message,
        listener: (context, s) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(s.message!)));
          context.read<BeyTestsCubit>().clearMessage();
        },
        builder: (context, s) {
          return ResponsiveScaffold(
            backgroundColor: cs.surface,
            appBar: AppBar(
              title: Text(TrTokens.testingCardTitle.tr),
              actions: [
                IconButton(
                  tooltip: TrTokens.colBackup.tr,
                  onPressed: () => _BackupSheet.show(context),
                  icon: Badge(
                    isLabelVisible: s.pendingBackup > 0,
                    label: Text('${s.pendingBackup}'),
                    child: const Icon(Icons.cloud_upload_outlined),
                  ),
                ),
                // 'New test' button moved to the AppBar actions area
                IconButton(
                  tooltip: 'New test',
                  onPressed: () => _newTest(context),
                  icon: const Icon(Icons.add),
                ),
                SizedBox(width: rc.xs),
              ],
            ),
            body: s.loading
                ? const Center(child: BeybladeSpinner())
                : Padding(
                    padding:
                        EdgeInsets.symmetric(horizontal: rc.horizontalPadding),
                    child: Column(
                      children: [
                        const HoloTabBar(
                          tabs: [
                            HoloTab('Combo tests', icon: Icons.blur_circular),
                            HoloTab('Deck tests', icon: Icons.style_outlined),
                          ],
                          padding: EdgeInsets.zero,
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              _SessionList(kind: TestKind.combo, sessions: [
                                for (final x in s.sessions)
                                  if (x.kind == TestKind.combo) x
                              ]),
                              _SessionList(kind: TestKind.deck, sessions: [
                                for (final x in s.sessions)
                                  if (x.kind == TestKind.deck) x
                              ]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}

class _SessionList extends StatelessWidget {
  const _SessionList({required this.kind, required this.sessions});

  final TestKind kind;
  final List<TestSession> sessions;

  @override
  Widget build(BuildContext context) {
    final rc = ResponsiveProvider.config(context);

    return BlocBuilder<BeyTestsCubit, BeyTestsState>(
      builder: (context, s) {
        return ListView(
          padding: EdgeInsets.fromLTRB(0, rc.md, 0, rc.xxl * 3),
          children: [
            HoloSectionLabel(
              title: kind == TestKind.combo ? 'Combo tests' : 'Deck tests',
              subtitle: kind == TestKind.combo
                  ? 'One combo against many opponents.'
                  : 'A full deck against other decks.',
              info: _localInfo,
              alignInfoEnd: true,
              // Backup button placed in the trailing spot next to info widget
            ),
            SizedBox(height: rc.md),
            if (sessions.isEmpty)
              HoloEmptyState(
                icon: Icons.science_outlined,
                title:
                    'No ${kind == TestKind.combo ? 'combo' : 'deck'} tests yet',
                message: 'Tap New test, pick what you want to test, then add '
                    'opponents and record battles.',
              )
            else
              for (final ses in sessions) ...[
                _SessionCard(session: ses),
                SizedBox(height: rc.sm),
              ],
          ],
        );
      },
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session});

  final TestSession session;

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this test?'),
        content: Text('"${session.title}" and all its battles are removed '
            'from this device and from your backup.'),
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
    if (ok == true && context.mounted) {
      await context.read<BeyTestsCubit>().delete(session.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final t = HoloTokens.of(context);
    final r = session.record;

    return HoloCard(
      onTap: () => context.push(BeyTestRoutes.session(session.id)),
      padding: EdgeInsets.fromLTRB(rc.sm * 1.5, rc.sm, rc.xs, rc.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: rc.body, fontWeight: FontWeight.w800)),
                SizedBox(height: rc.xs),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final b in session.myBeys.take(5))
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: ResolvedBeyNameChip(loadout: b),
                      ),
                  ],
                ),
                SizedBox(height: rc.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    HoloPill(
                        label: r.battles == 0 ? 'No battles' : r.wld,
                        color: r.battles == 0
                            ? cs.onSurfaceVariant
                            : (r.winRate >= 0.5 ? t.success : t.danger)),
                    if (r.battles > 0)
                      HoloPill(
                          label: r.winRateLabel,
                          color: AppTheme.primaryText(cs)),
                    Text(
                      '${session.matchups.length} opponent'
                      '${session.matchups.length == 1 ? '' : 's'} - '
                      '${testAgo(session.updatedAt)}',
                      style: TextStyle(
                          fontSize: rc.bodySM, color: cs.onSurfaceVariant),
                    ),
                    Tooltip(
                      message: session.needsBackup
                          ? 'Changed since last backup'
                          : 'Backed up',
                      child: Icon(
                        session.needsBackup
                            ? Icons.cloud_upload_outlined
                            : Icons.cloud_done_outlined,
                        size: 16,
                        color: session.needsBackup
                            ? cs.onSurfaceVariant
                            : t.success,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete test',
            icon: Icon(Icons.delete_outline, color: cs.onSurfaceVariant),
            onPressed: () => _confirmDelete(context),
          ),
        ],
      ),
    );
  }
}

// ── New test ─────────────────────────────────────────────────────────────────

typedef _TestDraft = ({
  TestKind kind,
  String title,
  List<BeybladeLoadout> beys
});

class _NewTestSheet extends StatefulWidget {
  const _NewTestSheet();

  static Future<_TestDraft?> show(BuildContext context) =>
      showModalBottomSheet<_TestDraft>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => SafeArea(child: const _NewTestSheet()),
      );

  @override
  State<_NewTestSheet> createState() => _NewTestSheetState();
}

class _NewTestSheetState extends State<_NewTestSheet> {
  //PROPERLY DONE
  TestKind _kind = TestKind.combo;
  int _deckSize = 3;
  List<BeybladeLoadout?> _beys = [null];
  final _title = TextEditingController();
  final _roller = RandomDeckRoller();
  bool _rolling = false;

  int get _count => _kind == TestKind.combo ? 1 : _deckSize;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _resize() {
    final next = List<BeybladeLoadout?>.filled(_count, null);
    for (var i = 0; i < next.length && i < _beys.length; i++) {
      next[i] = _beys[i];
    }
    _beys = next;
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
      final deck = await _roller.roll(RandomizerChoice.lastUsed, _count);
      if (deck != null && mounted) setState(() => _beys = [...deck]);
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
            const HoloSectionLabel(title: 'New test'),
            SizedBox(height: rc.md),
            HoloSegmented<TestKind>(
              value: _kind,
              onChanged: (k) => setState(() {
                _kind = k;
                _resize();
              }),
              options: const [
                HoloOption(TestKind.combo, 'Combo', icon: Icons.blur_circular),
                HoloOption(TestKind.deck, 'Deck', icon: Icons.style_outlined),
              ],
            ),
            if (_kind == TestKind.deck) ...[
              SizedBox(height: rc.sm),
              HoloSegmented<int>(
                value: _deckSize,
                onChanged: (n) => setState(() {
                  _deckSize = n;
                  _resize();
                }),
                options: const [
                  HoloOption(3, '3 beys'),
                  HoloOption(5, '5 beys'),
                ],
              ),
            ],
            SizedBox(height: rc.md),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Name (optional)',
                hintText: _kind == TestKind.combo
                    ? 'e.g. Wizard Rod stamina'
                    : 'e.g. Regional deck',
              ),
            ),
            SizedBox(height: rc.md),
            HoloSubLabel(
              title: _kind == TestKind.combo ? 'Your combo' : 'Your deck',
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
                showRandomButton: _kind == TestKind.deck,
              ),
              SizedBox(height: rc.sm),
            ],
            SizedBox(height: rc.sm),
            HoloActionButton(
              label: 'Create test',
              icon: Icons.science_outlined,
              expand: true,
              onPressed: complete
                  ? () => Navigator.of(context).pop((
                        kind: _kind,
                        title: _title.text,
                        beys: [for (final b in _beys) b!],
                      ))
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Backup ───────────────────────────────────────────────────────────────────

class _BackupSheet extends StatelessWidget {
  const _BackupSheet();

  static Future<void> show(BuildContext context) {
    final cubit = context.read<BeyTestsCubit>();
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      // Its own route: hand it the cubit explicitly.
      builder: (_) =>
          BlocProvider.value(value: cubit, child: const _BackupSheet()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    final cubit = context.read<BeyTestsCubit>();

    return BlocBuilder<BeyTestsCubit, BeyTestsState>(
      builder: (context, s) => Padding(
        padding: EdgeInsets.fromLTRB(
            rc.horizontalPadding, 0, rc.horizontalPadding, rc.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const HoloSectionLabel(
              title: 'Backup',
              info: InfoChip(
                title: 'Test backup',
                popupIcon: Icons.cloud_outlined,
                details: 'Your tests are stored on this device. Back up '
                    'uploads a private copy to your account; Restore brings '
                    'back any test that is newer in the backup than on this '
                    'device (a newer copy on the device is never '
                    'overwritten).',
              ),
              alignInfoEnd: true,
            ),
            SizedBox(height: rc.md),
            Text(
              !cubit.signedIn
                  ? 'Sign in to back up your tests.'
                  : s.pendingBackup == 0
                      ? 'All ${s.sessions.length} tests are backed up.'
                      : '${s.pendingBackup} test${s.pendingBackup == 1 ? '' : 's'} '
                          'changed since the last backup.',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
            SizedBox(height: rc.md),
            HoloActionButton(
              label: 'Back up now',
              icon: Icons.cloud_upload_outlined,
              expand: true,
              isLoading: s.backupBusy,
              onPressed: cubit.signedIn && !s.backupBusy
                  ? () {
                      Navigator.of(context).pop(); // Close sheet first
                      cubit.backup();
                    }
                  : null,
            ),
            SizedBox(height: rc.sm),
            HoloActionButton(
              label: 'Restore from backup',
              icon: Icons.cloud_download_outlined,
              variant: HoloButtonVariant.outline,
              expand: true,
              onPressed: cubit.signedIn && !s.backupBusy
                  ? () {
                      Navigator.of(context).pop(); // Close sheet first
                      cubit.restore();
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
