import '../../engine/config/arena_config.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/progress_widgets.dart';

/// v5 game mode auras as a skill tree: unlock and level each aura with
/// skill points, pick up to 3 to carry into battle.
class ArenaAurasPage extends StatelessWidget {
  const ArenaAurasPage({super.key});

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.auras)),
      body: SafeArea(
        child: ProgressScope(builder: (context, p) {
          final rules = p.config.auras;
          final groups = <AuraEffect, List<AuraDef>>{};
          for (final a in rules.list) {
            (groups[a.effect] ??= []).add(a);
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Row(children: [
                    Icon(WalletRow.iconFor('sp'), size: 18),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                          '${p.profile.coins('sp')} ${p.config.currencyName('sp')}',
                          style: Theme.of(context).textTheme.titleSmall),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(text.aurasSub,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Text(
                      '${text.carried}: ${p.profile.auraLoadout.length}/${rules.maxCarried}',
                      style: Theme.of(context).textTheme.labelLarge),
                  for (final e in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                      child: Text(_groupName(e.key),
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final a in e.value)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _AuraCard(aura: a, progress: p),
                      ),
                  ],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  static String _groupName(AuraEffect e) => switch (e) {
        AuraEffect.stun => 'Stun',
        AuraEffect.slow => 'Slow',
        AuraEffect.haste => 'Haste',
      };
}

class _AuraCard extends StatelessWidget {
  const _AuraCard({required this.aura, required this.progress});
  final AuraDef aura;
  final ArenaProgress progress;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final p = progress;
    final lv = p.rules.auraLevel(p.profile, aura.id);
    final cost = p.config.auras.costFrom(aura.id, lv);
    final carried = p.profile.auraLoadout.contains(aura.id);
    final shown = lv == 0 ? 1 : lv;
    final detail = aura.effect == AuraEffect.stun
        ? '${aura.secondsAt(shown).toStringAsFixed(2)} s'
        : '${aura.secondsAt(shown).toStringAsFixed(2)} s - '
            '${aura.effect == AuraEffect.slow ? '−' : '+'}${(aura.powerAt(shown) * 100).round()}% speed';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(aura.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text(
                lv == 0
                    ? text.locked
                    : '${text.auraLevelText(lv)}/${aura.maxLevel}',
                style: Theme.of(context).textTheme.labelMedium),
          ]),
          const SizedBox(height: 4),
          Text(detail, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                if (lv > 0)
                  FilterChip(
                    label: Text(carried ? text.carried : text.carry),
                    selected: carried,
                    onSelected: (on) async {
                      final ids = List.of(p.profile.auraLoadout);
                      if (on) {
                        ids.add(aura.id);
                      } else {
                        ids.remove(aura.id);
                      }
                      final r = await p.setAuraLoadout(ids);
                      if (context.mounted && !r.ok)
                        await showRuleResult(context, p, r);
                    },
                  ),
                FilledButton.tonal(
                  onPressed: cost == null || p.profile.coins('sp') < cost
                      ? null
                      : () async {
                          final r = await p.raiseAura(aura.id);
                          if (context.mounted && !r.ok)
                            await showRuleResult(context, p, r);
                        },
                  child: Text(cost == null
                      ? text.maxed
                      : '${lv == 0 ? text.unlockAura : text.levelUp} - $cost ${p.config.currencyName('sp')}'),
                ),
              ]),
        ]),
      ),
    );
  }
}
