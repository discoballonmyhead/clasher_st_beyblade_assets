import '../../engine/model/part_spec.dart';
import '../../progression/bey_arena_progression.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/progress_widgets.dart';

/// Blades (when the config prices them), ratchets and bits (no CX parts),
/// each with alternative prices, and the MC exchange for gems and tokens.
class ArenaShopPage extends StatefulWidget {
  const ArenaShopPage({super.key});

  @override
  State<ArenaShopPage> createState() => _ArenaShopPageState();
}

class _ArenaShopPageState extends State<ArenaShopPage> {
  PartKind _kind = PartKind.ratchet;
  List<ShopItem>? _items;

  List<ShopItem> _itemsOf(ArenaProgress p) =>
      _items ??= p.rules.shopItems(p.ratchets, p.bits, blades: p.blades);

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.shop)),
      body: SafeArea(
        child: ProgressScope(builder: (context, p) {
          final level = p.level;
          final all = _itemsOf(p);
          final sellsBlades = all.any((i) => i.part.kind == PartKind.blade);
          final kind = !sellsBlades && _kind == PartKind.blade ? PartKind.ratchet : _kind;
          final items = all.where((i) => i.part.kind == kind).toList();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: WalletRow(progress: p),
                    ),
                    if (p.config.exchange.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: _ExchangeRow(progress: p),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: SegmentedButton<PartKind>(
                        showSelectedIcon: false,
                        segments: [
                          if (sellsBlades)
                            ButtonSegment(
                                value: PartKind.blade,
                                label: Text(text.bladesTab)),
                          ButtonSegment(
                              value: PartKind.ratchet,
                              label: Text(text.ratchets)),
                          ButtonSegment(
                              value: PartKind.bit, label: Text(text.bits)),
                        ],
                        selected: {kind},
                        onSelectionChanged: (s) =>
                            setState(() => _kind = s.first),
                      ),
                    ),
                    Expanded(
                      child: items.isEmpty
                          ? Center(child: Text(text.noParts))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, i) => _ItemCard(
                                  progress: p, item: items[i], level: level),
                            ),
                    ),
                  ]),
            ),
          );
        }),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(
      {required this.progress, required this.item, required this.level});
  final ArenaProgress progress;
  final ShopItem item;
  final int level;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final theme = Theme.of(context);
    final owned = progress.rules.owns(progress.profile, item.part);
    final locked = level < item.unlockLevel;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(item.part.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis),
            ),
            if (item.part.archetype != Archetype.unknown)
              Text(item.part.archetype.name, style: theme.textTheme.labelSmall),
          ]),
          const SizedBox(height: 8),
          if (owned)
            Row(children: [
              Icon(Icons.check_circle,
                  size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Text(text.owned),
            ])
          else if (locked)
            Row(children: [
              const Icon(Icons.lock_outline, size: 18),
              const SizedBox(width: 6),
              Text(text.unlocksAt(item.unlockLevel)),
            ])
          else
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (var i = 0; i < item.prices.length; i++)
                OutlinedButton(
                  onPressed: () async {
                    final r = await progress.buy(item, i);
                    if (context.mounted)
                      await showRuleResult(context, progress, r,
                          showGrants: true);
                  },
                  child: Text(costText(progress, item.prices[i])),
                ),
            ]),
        ]),
      ),
    );
  }
}

/// Buy gems and tokens with MC at the config rates (packs of 1 and 10).
class _ExchangeRow extends StatelessWidget {
  const _ExchangeRow({required this.progress});
  final ArenaProgress progress;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final cfg = progress.config;
    return Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(text.exchange, style: Theme.of(context).textTheme.labelLarge),
      for (final e in cfg.exchange.entries)
        if (e.key != 'mc' && e.value > 0)
          for (final n in const [1, 10])
            OutlinedButton.icon(
              icon: Icon(WalletRow.iconFor(e.key), size: 16),
              onPressed: progress.profile.coins('mc') < e.value * n
                  ? null
                  : () async {
                      final r = await progress.exchange(e.key, n);
                      if (context.mounted) await showRuleResult(context, progress, r);
                    },
              label: Text(text.exchangeOffer(n, cfg.currencyName(e.key), e.value * n, cfg.currencyName('mc'))),
            ),
    ]);
  }
}
