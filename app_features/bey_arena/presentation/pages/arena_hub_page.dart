import 'dart:math' as math;

import 'package:go_router/go_router.dart';

import '../../data/arena_profile_store.dart';
import '../../data/stadium_repository.dart';
import '../../di/bey_arena_dependencies.dart';
import '../../engine/config/arena_config.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/model/part_spec.dart';
import '../../progression/progression_rules.dart';
import '../../routes/bey_arena_routes.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/arena_view.dart';
import '../widgets/bey_picker.dart';
import '../widgets/how_to_play.dart';
import '../widgets/progress_widgets.dart';
import '../widgets/stadium_picker.dart';
import 'arena_battle_page.dart';

/// The game's home: progress, your team, battle, stages, roster, shop,
/// summon, and the free team (any parts, no rewards). The simulator is its
/// own entry in the host app's menu (BeyArenaRoutes.simulator).
class ArenaHubPage extends StatefulWidget {
  const ArenaHubPage({super.key});

  @override
  State<ArenaHubPage> createState() => _ArenaHubPageState();
}

class _ArenaHubPageState extends State<ArenaHubPage> {
  static const _teamId = 'default';
  List<BeyBuild> _team = [];
  bool _loading = true;
  List<StadiumInfo> _stadiums = [];

  /// The stadium to battle in (null = a random one), kept while the app runs.
  static String? _stadiumId;

  String _pickStadium(math.Random rng) {
    if (_stadiums.any((s) => s.id == _stadiumId)) return _stadiumId!;
    return _stadiums.isEmpty ? 'standard' : _stadiums[rng.nextInt(_stadiums.length)].id;
  }

  @override
  void initState() {
    super.initState();
    _load();
    Arena.progress.ensureLoaded();
  }

  Future<void> _load() async {
    try {
      _stadiums = await Arena.stadiums.list();
      final saved = (await Arena.profile.teams()).where((t) => t.id == _teamId).firstOrNull;
      if (saved != null) {
        final beys = <BeyBuild>[];
        for (var i = 0; i < saved.beys.length; i++) {
          final s = saved.beys[i];
          final b = await Arena.parts.build(
              id: 'team-$i', bladeId: s.bladeId, ratchetId: s.ratchetId, bitId: s.bitId, modes: s.modes, name: s.name);
          if (b != null) beys.add(b);
        }
        _team = beys;
      }
      if (_team.isEmpty) {
        try {
          _team = (await Arena.parts.presets()).take(3).toList();
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(List<BeyBuild> team) async {
    setState(() => _team = team);
    await Arena.profile.saveTeam(SavedTeam(
      id: _teamId,
      name: ArenaText.current.yourTeam,
      beys: [
        for (final b in team)
          SavedBey(bladeId: b.blade.id, ratchetId: b.ratchet?.id, bitId: b.bit.id, modes: b.modes, name: b.name),
      ],
    ));
  }

  Future<void> _quickBattle() async {
    final parts = Arena.parts;
    final rng = math.Random();
    final blades = await parts.blades();
    final ratchets = await parts.ratchets();
    final bits = await parts.bits();
    final opponents = [
      for (var i = 0; i < math.max(1, _team.length); i++) randomBey(rng, blades, ratchets, bits, 'cpu-$i'),
    ].whereType<BeyBuild>().toList();
    if (!mounted || _team.isEmpty || opponents.isEmpty) return;
    if (!mounted) return;
    context.push(
      BeyArenaRoutes.battle,
      extra: BattleSetup(
        teamA: _team,
        teamB: opponents,
        stadiumId: _pickStadium(rng),
      ),
    );
  }

  Future<void> _battle(ArenaProgress p) async {
    final text = ArenaText.current;
    final team = p.teamBuilds();
    if (team.isEmpty || team.length < p.profile.team.length) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(team.isEmpty ? text.teamEmpty : text.missingParts)));
      if (team.isEmpty) return;
    }
    final rng = math.Random();
    final opponents = p.opponents(rng, team.length);
    if (opponents.isEmpty) return;
    if (!mounted) return;
    context.push(
      BeyArenaRoutes.battle,
      extra: BattleSetup(
        teamA: team,
        teamB: opponents,
        stadiumId: _pickStadium(rng),
        mode: p.profile.gameMode ? ArenaMode.game : ArenaMode.simulation,
        auras: p.config.auras.list,
        auraLoadout: {...p.auraLoadout, 1: ArenaProgress.cpuAuras},
        auraLevels: p.auraLevels,
        onFinished: (outcome) async {
          final r = await p.recordBattle(outcome);
          return grantLines(p, r.grants.where((g) => g is! XpGrant || g.bladeId == null).toList());
        },
      ),
    );
  }

  Future<void> _rename(ArenaProgress p) async {
    final text = ArenaText.current;
    final ctrl = TextEditingController(text: p.profile.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(text.rename),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 24,
          decoration: InputDecoration(labelText: text.name),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(text.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, ctrl.text), child: Text(text.save)),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null) await p.rename(name);
  }

  Future<void> _reset(ArenaProgress p) async {
    final text = ArenaText.current;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(text.resetAsk),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(text.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(text.reset)),
        ],
      ),
    );
    if (yes == true) await p.resetProgress();
  }

  List<Widget> _progressSection(BuildContext context, ArenaProgress p) {
    final text = ArenaText.current;
    final team = p.profile.team.map(p.part).whereType<PartSpec>().toList();
    return [
      ProgressHeader(progress: p, onRename: () => _rename(p)),
      const SizedBox(height: 12),
      // v5: simulation or game mode for hub battles and stages.
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(text.modeLabel, style: Theme.of(context).textTheme.labelLarge),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(text.modeSimulation)),
            ButtonSegment(value: true, label: Text(text.modeGame)),
          ],
          selected: {p.profile.gameMode},
          onSelectionChanged: (v) => p.setGameMode(v.first),
        ),
      ]),
      if (p.profile.gameMode)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(text.modeGameHint, style: Theme.of(context).textTheme.bodySmall),
        ),
      const SizedBox(height: 12),
      Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(BeyArenaRoutes.roster),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text.team, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (team.isEmpty)
                Text(text.teamEmpty)
              else
                Wrap(spacing: 12, runSpacing: 8, children: [
                  for (final b in team)
                    SizedBox(
                      width: 96,
                      child: Column(children: [
                        ComboAvatar(
                          blade: b,
                          ratchet: p.part(p.profile.roster[b.id]?.ratchetId),
                          bit: p.part(p.profile.roster[b.id]?.bitId),
                          size: 56,
                        ),
                        const SizedBox(height: 4),
                        Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                        Text(text.beyLevel(p.rules.beyLevel(p.profile.roster[b.id]!)),
                            style: Theme.of(context).textTheme.labelSmall),
                      ]),
                    ),
                ]),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: StadiumPicker(
          stadiums: _stadiums,
          value: _stadiumId,
          allowRandom: true,
          onChanged: (v) => setState(() => _stadiumId = v),
        ),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.sports_mma_outlined,
        title: text.battle,
        subtitle: text.battleSub,
        onTap: p.profile.team.isEmpty ? null : () => _battle(p),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.flag_outlined,
        title: text.stages,
        subtitle: text.stagesSub,
        onTap: () => context.push(BeyArenaRoutes.stages),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.auto_fix_high_outlined,
        title: text.auras,
        subtitle: text.aurasSub,
        onTap: () => context.push(BeyArenaRoutes.auras),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.inventory_2_outlined,
        title: text.roster,
        subtitle: text.rosterSub,
        onTap: () => context.push(BeyArenaRoutes.roster),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.storefront_outlined,
        title: text.shop,
        subtitle: text.shopSub,
        onTap: () => context.push(BeyArenaRoutes.shop),
      ),
      const SizedBox(height: 12),
      _EntryCard(
        icon: Icons.auto_awesome_outlined,
        title: text.summon,
        subtitle: text.summonSub,
        onTap: () => context.push(BeyArenaRoutes.summon),
      ),
      if (Arena.settings.isTest) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(text.testMode, style: Theme.of(context).textTheme.bodySmall)),
          TextButton(onPressed: () => _reset(p), child: Text(text.reset)),
        ]),
      ],
      const SizedBox(height: 12),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.title), actions: [
        IconButton(
          tooltip: text.howToPlay,
          icon: const Icon(Icons.help_outline),
          onPressed: () => showHowToPlay(context),
        ),
      ]),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      ListenableBuilder(
                        listenable: Arena.progress,
                        builder: (context, _) {
                          final p = Arena.progress;
                          if (p.isReady) {
                            return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: _progressSection(context, p));
                          }
                          if (p.error != null) {
                            return ListTile(
                              title: Text(text.loadFailed),
                              trailing: TextButton(onPressed: p.reload, child: Text(text.retry)),
                            );
                          }
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        },
                      ),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: ExpansionTile(
                          leading: const Icon(Icons.tune),
                          title: Text(text.freeTeam, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(text.freeTeamSub),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          expandedCrossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(text.yourTeamSub, style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 8),
                            TeamEditor(
                              title: text.yourTeam,
                              team: _team,
                              parts: Arena.parts,
                              color: const ArenaPalette().side(0),
                              onChanged: _save,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _EntryCard(
                        icon: Icons.sports_mma_outlined,
                        title: text.quickBattle,
                        subtitle: text.quickBattleSub,
                        onTap: _team.isEmpty ? null : _quickBattle,
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({required this.icon, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Icon(icon, size: 32),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          enabled: onTap != null,
          onTap: onTap,
        ),
      );
}
