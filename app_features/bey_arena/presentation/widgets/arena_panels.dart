import '../../engine/config/arena_config.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/sim/events.dart';
import '../../engine/sim/resolver.dart';
import '../../engine/stats/stat_sheet.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import 'ability_list.dart';
import '../controller/arena_controller.dart';

/// The event log, newest at the bottom.
class ArenaEventLog extends StatelessWidget {
  const ArenaEventLog({super.key, required this.controller});
  final ArenaController controller;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final lines = [
          for (final e in controller.log)
            if (text.describe(e) case final s?) (e, s),
        ];
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.all(8),
          itemCount: lines.length,
          itemBuilder: (context, i) {
            final (e, s) = lines[lines.length - 1 - i];
            final strong = e is KnockedOut ||
                e is RoundStarted ||
                e is RoundEnded ||
                e is MatchEnded;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                s,
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                  color: e is KnockedOut
                      ? cs.error
                      : (strong ? cs.primary : cs.onSurface),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Each bey's resolved numbers, its mechanics and which values came from
/// config defaults (missing catalog data).
class ArenaStatsPanel extends StatelessWidget {
  const ArenaStatsPanel({super.key, required this.config, required this.teams});
  final ArenaConfig config;
  final List<List<BeyBuild>> teams;

  static const _rows = [
    (StatId.maxHp, 'HP'),
    (StatId.attack, 'ATK'),
    (StatId.defense, 'DEF'),
    (StatId.stamina, 'STA'),
    (StatId.burstRes, 'BUR'),
    (StatId.dash, 'DSH'),
    (StatId.height, 'HGT'),
    (StatId.massGrams, 'g'),
    (StatId.maxSpin, 'Spin'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = ArenaText.current;
    final resolver = BeyResolver(config);
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        for (var side = 0; side < teams.length; side++)
          for (final b in teams[side])
            () {
              final r = resolver.resolve(b);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${side == 0 ? text.sideA : text.sideB} - ${b.displayName}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 12, runSpacing: 4, children: [
                        for (final (id, label) in _rows)
                          Text(
                              '$label ${r.base[id]!.toStringAsFixed(id == StatId.massGrams ? 1 : 0)}',
                              style: const TextStyle(
                                  fontSize: 12, fontFamily: 'monospace')),
                      ]),
                      if (r.keywords.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                            '${text.keywords}: ${r.keywords.map((k) => text.keywordLabel(k.id)).toSet().join(', ')}',
                            style: const TextStyle(fontSize: 12)),
                      ],
                      const SizedBox(height: 6),
                      AbilityList(parts: b.parts),
                      if (r.filledIn.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                            '${text.filledFromDefaults}: ${r.filledIn.join(', ')}',
                            style: TextStyle(
                                fontSize: 11, color: cs.onSurfaceVariant)),
                      ],
                    ],
                  ),
                ),
              );
            }(),
      ],
    );
  }
}
