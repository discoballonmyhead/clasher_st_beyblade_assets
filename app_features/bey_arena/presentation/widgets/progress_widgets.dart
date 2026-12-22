import '../../di/bey_arena_dependencies.dart';
import '../../engine/model/part_spec.dart';
import '../../progression/bey_arena_progression.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';

/// Waits for [ArenaProgress] to load, shows a retry on failure, then
/// rebuilds [builder] whenever progress changes.
class ProgressScope extends StatefulWidget {
  const ProgressScope({super.key, required this.builder});
  final Widget Function(BuildContext context, ArenaProgress progress) builder;

  @override
  State<ProgressScope> createState() => _ProgressScopeState();
}

class _ProgressScopeState extends State<ProgressScope> {
  final ArenaProgress _progress = Arena.progress;

  @override
  void initState() {
    super.initState();
    _progress.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _progress,
        builder: (context, _) {
          final text = ArenaText.current;
          if (_progress.isReady) return widget.builder(context, _progress);
          if (_progress.error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(text.loadFailed, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: _progress.reload, child: Text(text.retry)),
                ]),
              ),
            );
          }
          return const Center(child: CircularProgressIndicator());
        },
      );
}

/// Formats a cost like "150 Coins + 5 Spirits".
String costText(ArenaProgress p, Cost cost) => cost.entries
    .map((e) => '${e.value} ${p.config.currencyName(e.key)}')
    .join(' + ');

String partName(ArenaProgress p, String id) => p.part(id)?.name ?? id;

List<String> grantLines(ArenaProgress p, List<Grant> grants) => [
      for (final g in grants)
        ArenaText.current.grant(g,
            part: (id) => partName(p, id), currencyName: p.config.currencyName),
    ];

/// Shows an error message, or the rewards when [showGrants] is set.
Future<void> showRuleResult(BuildContext context, ArenaProgress p, RuleResult r,
    {bool showGrants = false}) async {
  if (!r.ok) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(r.error!)));
    return;
  }
  if (showGrants && r.grants.isNotEmpty)
    await showRewards(context, p, r.grants);
}

Future<void> showRewards(
    BuildContext context, ArenaProgress p, List<Grant> grants) {
  final text = ArenaText.current;
  final lines = grantLines(p, grants);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(text.youGot,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final l in lines)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(l)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(text.ok)),
              ]),
        ),
      ),
    ),
  );
}

/// A blade's picture (catalog image, else the archetype fallback).
class BladeAvatar extends StatelessWidget {
  const BladeAvatar(
      {super.key, required this.blade, this.size = 48, this.dim = false});
  final PartSpec? blade;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final b = blade;
    final settings = Arena.settings;
    final images = settings.config.images;
    final fallback = images.fallbackFor(b?.archetype ?? Archetype.unknown);
    final provider = b == null ? null : settings.imageResolver(b, images);
    Widget fallbackImage() => fallback.isEmpty
        ? Icon(Icons.blur_circular, size: size * 0.8)
        : Image.asset(fallback,
            width: size,
            height: size,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                Icon(Icons.blur_circular, size: size * 0.8));
    final img = provider == null
        ? fallbackImage()
        : Image(
            image: provider,
            width: size,
            height: size,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallbackImage());
    return SizedBox(
      width: size,
      height: size,
      child: Opacity(opacity: dim ? 0.35 : 1, child: ClipOval(child: img)),
    );
  }
}

/// A combo at a glance: the blade large, with the ratchet and the bit small
/// in its top-right corner, one under the other. When the blade or the bit
/// has the ratchet built in, a link badge takes the ratchet's place.
class ComboAvatar extends StatelessWidget {
  const ComboAvatar({
    super.key,
    required this.blade,
    this.ratchet,
    this.bit,
    this.size = 72,
    this.dim = false,
  });

  final PartSpec? blade;
  final PartSpec? ratchet;
  final PartSpec? bit;

  /// The blade's size; the small parts are about a third of it.
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final chip = size * 0.36;
    final carrier = PartSpec.carrier(blade, bit);
    final r = ratchet;
    final b = bit;
    return SizedBox(
      width: size + chip * 0.4,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
            left: 0,
            top: 0,
            child: BladeAvatar(blade: blade, size: size, dim: dim)),
        Positioned(
          right: 0,
          top: 0,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (carrier != null)
              _PartChip(
                  size: chip,
                  icon: Icons.link,
                  tooltip: ArenaText.current.builtInto(carrier.name))
            else if (r != null)
              _PartChip(size: chip, part: r),
            if (b != null) ...[
              SizedBox(height: chip * 0.08),
              _PartChip(size: chip, part: b),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// A small round picture of one part (or an icon), with its name as a
/// tooltip.
class _PartChip extends StatelessWidget {
  const _PartChip({required this.size, this.part, this.icon, this.tooltip});

  final double size;
  final PartSpec? part;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pt = part;
    final settings = Arena.settings;
    final provider =
        pt == null ? null : settings.imageResolver(pt, settings.config.images);
    final placeholder = Icon(icon ?? Icons.circle_outlined,
        size: size * 0.55, color: cs.onSurfaceVariant);
    final img = provider == null
        ? placeholder
        : Image(
            image: provider,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => placeholder);
    return Tooltip(
      message: tooltip ?? pt?.name ?? '',
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.1),
        decoration: BoxDecoration(
          color: cs.surface,
          shape: BoxShape.circle,
          border: Border.all(color: cs.outlineVariant),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 3,
                offset: const Offset(0, 1))
          ],
        ),
        child: Center(child: img),
      ),
    );
  }
}

/// Wallet chips (every currency in the config).
class WalletRow extends StatelessWidget {
  const WalletRow({super.key, required this.progress});
  final ArenaProgress progress;

  static IconData iconFor(String id) => switch (id) {
        'mc' || 'coins' => Icons.monetization_on_outlined,
        'sp' => Icons.auto_awesome_outlined,
        'gems' => Icons.diamond_outlined,
        'tokens' => Icons.confirmation_number_outlined,
        _ => Icons.toll_outlined,
      };

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final c in progress.config.currencies)
            Tooltip(
              message: c.name,
              child: Chip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(iconFor(c.id), size: 18),
                label: Text('${progress.profile.coins(c.id)}'),
              ),
            ),
        ],
      );
}

/// Name, level, bracket, XP bar, wallet and record.
class ProgressHeader extends StatelessWidget {
  const ProgressHeader({super.key, required this.progress, this.onRename});
  final ArenaProgress progress;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final p = progress.profile;
    final (into, need) = progress.levelProgress;
    final max = progress.isMaxLevel;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      if (onRename != null)
                        IconButton(
                          tooltip: text.rename,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: onRename,
                        ),
                    ]),
                    Text(
                      [
                        text.level(progress.level),
                        if (progress.bracket case final b?) b,
                        text.record(p.wins, p.losses)
                      ].join(' - '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ]),
            ),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
                value: max || need <= 0 ? 1 : into / need, minHeight: 8),
          ),
          const SizedBox(height: 4),
          Text(max ? text.maxLevel : text.xpOf(into, need),
              style: theme.textTheme.labelSmall),
          const SizedBox(height: 10),
          WalletRow(progress: progress),
        ]),
      ),
    );
  }
}

/// Small XP bar for a bey.
class BeyXpBar extends StatelessWidget {
  const BeyXpBar({super.key, required this.progress, required this.bey});
  final ArenaProgress progress;
  final OwnedBey bey;

  @override
  Widget build(BuildContext context) {
    final curve = progress.config.beyCurve;
    final (into, need) = curve.progress(bey.xp);
    final max = progress.rules.beyLevel(bey) >= curve.maxLevel;
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: max || need <= 0 ? 1 : into / need, minHeight: 5),
          ),
          const SizedBox(height: 2),
          Text(
              max
                  ? ArenaText.current.maxLevel
                  : ArenaText.current.xpOf(into, need),
              style: Theme.of(context).textTheme.labelSmall),
        ]);
  }
}
