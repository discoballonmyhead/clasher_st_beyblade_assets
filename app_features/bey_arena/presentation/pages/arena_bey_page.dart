import '../../engine/model/part_spec.dart';
import '../../progression/bey_arena_progression.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/ability_list.dart';
import '../widgets/progress_widgets.dart';

/// One owned bey: level, mastery, spirits, parts, modes and skill tree.
class ArenaBeyPage extends StatelessWidget {
  const ArenaBeyPage({super.key, required this.bladeId});
  final String bladeId;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.roster)),
      body: SafeArea(
        child: ProgressScope(builder: (context, p) {
          final blade = p.part(bladeId);
          final owned = p.profile.roster[bladeId];
          if (blade == null || owned == null)
            return Center(child: Text(text.locked));
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _Header(progress: p, blade: blade, bey: owned),
                  const SizedBox(height: 12),
                  _Parts(progress: p, blade: blade, bey: owned),
                  const SizedBox(height: 12),
                  _Crafter(progress: p, blade: blade, bey: owned),
                  const SizedBox(height: 12),
                  _Skills(progress: p, blade: blade, bey: owned),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(
      {required this.progress, required this.blade, required this.bey});
  final ArenaProgress progress;
  final PartSpec blade;
  final OwnedBey bey;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final theme = Theme.of(context);
    final inTeam = progress.profile.team.contains(blade.id);
    final full = progress.profile.team.length >= 3;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ComboAvatar(
              blade: blade,
              ratchet: progress.part(bey.ratchetId),
              bit: progress.part(bey.bitId),
              size: 72,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(blade.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    Text(
                      [
                        text.beyLevel(progress.rules.beyLevel(bey)),
                        text.masteryN(bey.mastery),
                        text.rarity(progress.rules.rarityOf(blade).name),
                        text.spirits(progress.profile.spirits[blade.id] ?? 0),
                      ].join(' - '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ]),
            ),
          ]),
          const SizedBox(height: 12),
          BeyXpBar(progress: progress, bey: bey),
          const SizedBox(height: 12),
          AbilityList(parts: [
            blade,
            for (final p in [progress.part(bey.ratchetId), progress.part(bey.bitId)])
              if (p != null) p,
          ]),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: inTeam
                ? OutlinedButton.icon(
                    icon: const Icon(Icons.group_remove_outlined),
                    label: Text(text.removeFromTeam),
                    onPressed: () => progress.toggleTeam(blade.id),
                  )
                : FilledButton.tonalIcon(
                    icon: const Icon(Icons.group_add_outlined),
                    label: Text(full ? text.teamFull : text.addToTeam),
                    onPressed:
                        full ? null : () => progress.toggleTeam(blade.id),
                  ),
          ),
        ]),
      ),
    );
  }
}

class _Parts extends StatelessWidget {
  const _Parts(
      {required this.progress, required this.blade, required this.bey});
  final ArenaProgress progress;
  final PartSpec blade;
  final OwnedBey bey;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final owned = progress.profile.parts;
    final ratchets =
        progress.ratchets.where((r) => owned.contains(r.id)).toList();
    final bits = progress.bits
        .where((b) => owned.contains(b.id) && !PartSpec.conflict(blade, b))
        .toList();
    final bit = progress.part(bey.bitId);
    final carrier = PartSpec.carrier(blade, bit);
    final ratchet = carrier != null ? null : progress.part(bey.ratchetId);

    Future<void> equip(
        {String? ratchetId,
        bool clearRatchet = false,
        String? bitId,
        Map<PartKind, int>? modes}) async {
      final r = await progress.equip(blade.id,
          ratchetId: ratchetId,
          clearRatchet: clearRatchet,
          bitId: bitId,
          modes: modes);
      if (context.mounted) await showRuleResult(context, progress, r);
    }

    Widget mode(PartKind kind, PartSpec? part) {
      if (part == null || !part.hasDualMode) return const SizedBox.shrink();
      final labels = part.modeLabels;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(
              child: Text('${part.name} - ${text.mode}',
                  style: Theme.of(context).textTheme.bodySmall)),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                  value: 0, label: Text(labels.isNotEmpty ? labels[0] : '1')),
              ButtonSegment(
                  value: 1, label: Text(labels.length > 1 ? labels[1] : '2')),
            ],
            selected: {bey.modes[kind] ?? 0},
            onSelectionChanged: (s) =>
                equip(modes: {...bey.modes, kind: s.first}),
          ),
        ]),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(text.parts, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          // Blade + ratchet + bit, unless the blade or the bit carries the
          // ratchet: then the slot names that part and can't be changed.
          if (carrier != null)
            InputDecorator(
              decoration: InputDecoration(
                labelText: text.ratchet,
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: const Icon(Icons.link),
              ),
              child: Text(text.builtInto(carrier.name),
                  overflow: TextOverflow.ellipsis),
            )
          else
            DropdownButtonFormField<String>(
              key: ValueKey('ratchet:${ratchet?.id}'),
              initialValue:
                  ratchets.any((r) => r.id == ratchet?.id) ? ratchet?.id : null,
              isExpanded: true,
              hint: Text(text.pickRatchet, overflow: TextOverflow.ellipsis),
              decoration: InputDecoration(
                labelText: text.ratchet,
                border: const OutlineInputBorder(),
                isDense: true,
                errorText:
                    ratchet == null && bit != null ? text.needsRatchet : null,
              ),
              items: [
                for (final r in ratchets)
                  DropdownMenuItem(
                      value: r.id,
                      child: Text(r.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => v == null ? null : equip(ratchetId: v),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('bit:${bit?.id}'),
            initialValue: bit?.id,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: text.bit,
              border: const OutlineInputBorder(),
              isDense: true,
              helperText: bit == null ? text.noBit : null,
            ),
            items: [
              for (final b in bits)
                DropdownMenuItem(
                    value: b.id,
                    child: Text(b.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => v == null ? null : equip(bitId: v),
          ),
          mode(PartKind.blade, blade),
          mode(PartKind.ratchet, ratchet),
          mode(PartKind.bit, bit),
        ]),
      ),
    );
  }
}

class _Crafter extends StatelessWidget {
  const _Crafter(
      {required this.progress, required this.blade, required this.bey});
  final ArenaProgress progress;
  final PartSpec blade;
  final OwnedBey bey;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final cost = progress.rules.nextMasteryCost(bey);
    final spirits = progress.profile.spirits[blade.id] ?? 0;
    final maxed = bey.xp >= progress.config.beyCurve.maxXp;

    Future<void> run(Future<RuleResult> Function() action) async {
      final r = await action();
      if (context.mounted)
        await showRuleResult(context, progress, r, showGrants: true);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${text.mastery} - ${text.spirits(spirits)}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            cost == null ? text.masteryMaxed : costText(progress, cost),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: cost == null
                  ? null
                  : () => run(() => progress.raiseMastery(blade.id)),
              child: Text(text.raiseMastery),
            ),
            for (final n in const [1, 5])
              OutlinedButton(
                onPressed: maxed || spirits < n
                    ? null
                    : () => run(() => progress.feedSpirits(blade.id, n)),
                child: Text(
                    '${text.feed} ×$n (+${n * progress.config.spiritXp} XP)'),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _Skills extends StatelessWidget {
  const _Skills(
      {required this.progress, required this.blade, required this.bey});
  final ArenaProgress progress;
  final PartSpec blade;
  final OwnedBey bey;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final tree = progress.rules.trees.treeFor(blade);
    final theme = Theme.of(context);
    final nodes = [...tree.nodes]..sort((a, b) => a.tier.compareTo(b.tier));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(text.skills,
                    style: const TextStyle(fontWeight: FontWeight.w800))),
            Icon(WalletRow.iconFor('sp'), size: 16),
            const SizedBox(width: 4),
            Text(
                '${progress.profile.coins('sp')} ${progress.config.currencyName('sp')}',
                style: theme.textTheme.labelMedium),
          ]),
          const SizedBox(height: 8),
          if (nodes.isEmpty) Text(text.noSkills),
          for (final n in nodes) ...[
            const Divider(height: 20),
            Builder(builder: (context) {
              final unlocked = bey.nodes.contains(n.id);
              final block =
                  progress.rules.nodeBlocker(progress.profile, bey, tree, n);
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(
                        unlocked
                            ? Icons.check_circle
                            : (n.isActive
                                ? Icons.bolt_outlined
                                : Icons.shield_outlined),
                        size: 20,
                        color: unlocked ? theme.colorScheme.primary : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(n.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      Text('T${n.tier}', style: theme.textTheme.labelSmall),
                    ]),
                    if (n.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 28, top: 2),
                        child: Text(n.description,
                            style: theme.textTheme.bodySmall),
                      ),
                    if (!unlocked)
                      Padding(
                        padding: const EdgeInsets.only(left: 28, top: 6),
                        child: block != null
                            ? Text(block,
                                style: theme.textTheme.labelSmall
                                    ?.copyWith(color: theme.colorScheme.error))
                            : Wrap(spacing: 8, runSpacing: 6, children: [
                                for (var i = 0;
                                    i < (n.costs.isEmpty ? 1 : n.costs.length);
                                    i++)
                                  OutlinedButton(
                                    onPressed: () async {
                                      final r = await progress.unlockNode(
                                          blade, n.id, i);
                                      if (context.mounted)
                                        await showRuleResult(
                                            context, progress, r);
                                    },
                                    child: Text(n.costs.isEmpty
                                        ? text.unlock
                                        : costText(progress, n.costs[i])),
                                  ),
                              ]),
                      ),
                  ]);
            }),
          ],
        ]),
      ),
    );
  }
}
