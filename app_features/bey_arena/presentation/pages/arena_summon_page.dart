import '../../progression/bey_arena_progression.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/progress_widgets.dart';

/// Spirit summons: spirits unlock beys, raise mastery and feed XP.
class ArenaSummonPage extends StatelessWidget {
  const ArenaSummonPage({super.key});

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.summon)),
      body: SafeArea(
        child: ProgressScope(builder: (context, p) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  WalletRow(progress: p),
                  const SizedBox(height: 12),
                  for (final b in p.config.banners) ...[
                    _BannerCard(progress: p, banner: b),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.progress, required this.banner});
  final ArenaProgress progress;
  final BannerDef banner;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final theme = Theme.of(context);
    final total = banner.weights.values.fold<int>(0, (a, b) => a + b);
    final pity = progress.profile.pity[banner.id] ?? 0;
    final cost10 = banner.cost10.isNotEmpty
        ? banner.cost10
        : {for (final e in banner.cost.entries) e.key: e.value * 10};

    Future<void> pull(int n) async {
      final r = await progress.summon(banner, n);
      if (context.mounted)
        await showRuleResult(context, progress, r, showGrants: true);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(banner.name,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(text.summonSub, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final r in BladeRarity.values)
              if ((banner.weights[r] ?? 0) > 0)
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${text.rarity(r.name)} '
                      '${total == 0 ? 0 : ((banner.weights[r]! * 100) / total).toStringAsFixed(0)}% - '
                      '×${banner.spirits[r] ?? 1}'),
                ),
          ]),
          const SizedBox(height: 8),
          Text(
              '${text.pity}: ${text.pityLeft((banner.pityEvery - pity).clamp(1, banner.pityEvery))}',
              style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(
              onPressed: () => pull(1),
              child: Text(
                  '${text.summonOne} - ${costText(progress, banner.cost)}'),
            ),
            FilledButton(
              onPressed: () => pull(10),
              child: Text('${text.summonTen} - ${costText(progress, cost10)}'),
            ),
          ]),
        ]),
      ),
    );
  }
}
