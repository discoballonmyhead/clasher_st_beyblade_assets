import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../di/bey_arena_dependencies.dart';
import '../../engine/config/arena_config.dart';
import '../../engine/sim/stage_run.dart';
import '../../progression/bey_arena_progression.dart';
import '../../routes/bey_arena_routes.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/progress_widgets.dart';
import 'arena_battle_page.dart';

/// Roguelike stages from stages.json, by chapter. A stage opens once the
/// one before it is cleared; the team fights every wave in a row.
class ArenaStagesPage extends StatefulWidget {
  const ArenaStagesPage({super.key});

  @override
  State<ArenaStagesPage> createState() => _ArenaStagesPageState();
}

class _ArenaStagesPageState extends State<ArenaStagesPage> {
  late final Future<StageCatalog> _catalog = Arena.stages();

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.stages)),
      body: SafeArea(
        child: FutureBuilder<StageCatalog>(
          future: _catalog,
          builder: (context, snap) {
            final cat = snap.data;
            if (cat == null)
              return const Center(child: CircularProgressIndicator());
            if (cat.stages.isEmpty) return Center(child: Text(text.noStages));
            return ProgressScope(builder: (context, p) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      WalletRow(progress: p),
                      for (final ch in cat.chapters)
                        if (ch.stages.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                            child: Text(ch.name,
                                style: Theme.of(context).textTheme.titleMedium),
                          ),
                          for (final s in ch.stages)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _StageCard(
                                stage: s,
                                progress: p,
                                unlocked:
                                    cat.isUnlocked(s, p.profile.clearedStages),
                                onStart: () => _start(cat, s, p),
                              ),
                            ),
                        ],
                    ],
                  ),
                ),
              );
            });
          },
        ),
      ),
    );
  }

  Future<void> _start(StageCatalog cat, StageDef s, ArenaProgress p) async {
    final text = ArenaText.current;
    final team = p.teamBuilds();
    if (team.isEmpty) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text.needTeam)));
      return;
    }
    final stadiums = await Arena.stadiums.list();
    if (!mounted) return;
    final known = stadiums.map((x) => x.id).toSet();
    final wanted = s.stadiumId ?? cat.defaultStadium;
    final stadiumId =
        known.contains(wanted) || known.isEmpty ? wanted : stadiums.first.id;
    // The waves don't depend on the seed's battle part, only on the stage,
    // so a retry meets the same enemies.
    final waves = cat.resolveWaves(
      s,
      blades: p.blades,
      ratchets: p.ratchets,
      bits: p.bits,
      seed: s.id.hashCode,
      log: (m) => debugPrint('[bey_arena] $m'),
    );
    if (waves.isEmpty) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text.noParts)));
      return;
    }
    context.push(
      BeyArenaRoutes.battle,
      extra: BattleSetup(
        teamA: team,
        teamB: const [],
        stadiumId: stadiumId,
        mode: p.profile.gameMode ? ArenaMode.game : ArenaMode.simulation,
        auras: p.config.auras.list,
        stage: (config, stadium, seed) => StageRun(
          id: s.id,
          config: config,
          stadium: stadium,
          team: team,
          waves: waves,
          seed: seed,
          auraLoadout: p.auraLoadout,
          auraLevels: p.auraLevels,
        ),
        onFinished: (o) async {
          final r = await p.recordStage(StageSummary(
            stageId: s.id,
            cleared: o.winnerSide == 0,
            knockOuts: o.knockOuts,
            fought: o.fought,
            xp: s.xp,
            rewards: s.rewards,
            firstClear: s.firstClear,
          ));
          return grantLines(
              p,
              r.grants
                  .where((g) => g is! XpGrant || g.bladeId == null)
                  .toList());
        },
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard(
      {required this.stage,
      required this.progress,
      required this.unlocked,
      required this.onStart});
  final StageDef stage;
  final ArenaProgress progress;
  final bool unlocked;
  final VoidCallback onStart;

  String _waveLine(StageWaveDef w) {
    final text = ArenaText.current;
    String label(String? role) => switch (role) {
          'megaBoss' => text.megaBoss,
          'boss' => text.boss,
          'rival' => text.rival,
          'minion' => text.minions,
          _ => text.opponent,
        };
    final parts = <String>[if (w.name.isNotEmpty) w.name];
    for (final role in w.enemies.map((e) => e.role).toSet()) {
      final n = w.enemies.where((e) => e.role == role).length;
      parts.add(n > 1 ? '${label(role)} ×$n' : label(role));
    }
    final h = w.horde;
    if (h != null) parts.add('${text.minions} ×${h.count}');
    return parts.join(' - ');
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final theme = Theme.of(context);
    final clears = progress.profile.clearedStages[stage.id] ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(stage.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text(text.stageClears(clears), style: theme.textTheme.labelSmall),
          ]),
          if (stage.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(stage.description, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 6),
          for (var i = 0; i < stage.waves.length; i++)
            Text(
                '${text.stageWave(i + 1, stage.waves.length)}: ${_waveLine(stage.waves[i])}',
                style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (stage.rewards.isNotEmpty)
                  Chip(label: Text(costText(progress, stage.rewards))),
                if (clears == 0 && stage.firstClear.isNotEmpty)
                  Chip(
                      label: Text(
                          '${text.firstClearBonus}: ${costText(progress, stage.firstClear)}')),
              ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: unlocked
                ? FilledButton.icon(
                    onPressed: onStart,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(text.stageStart),
                  )
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_outline, size: 18),
                    const SizedBox(width: 6),
                    Flexible(child: Text(text.stageLocked)),
                  ]),
          ),
        ]),
      ),
    );
  }
}
