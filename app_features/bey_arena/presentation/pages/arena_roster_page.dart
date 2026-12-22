import 'package:go_router/go_router.dart';

import '../../engine/model/part_spec.dart';
import '../../routes/bey_arena_routes.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_progress.dart';
import '../widgets/progress_widgets.dart';

/// Owned beys (tap for details) and locked ones (unlock with spirits).
class ArenaRosterPage extends StatefulWidget {
  const ArenaRosterPage({super.key});

  @override
  State<ArenaRosterPage> createState() => _ArenaRosterPageState();
}

class _ArenaRosterPageState extends State<ArenaRosterPage> {
  bool _locked = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Scaffold(
      appBar: AppBar(title: Text(text.roster)),
      body: SafeArea(
        child: ProgressScope(builder: (context, p) {
          final q = _query.toLowerCase();
          bool match(PartSpec b) =>
              q.isEmpty || b.name.toLowerCase().contains(q);
          final owned = [
            for (final id in p.profile.roster.keys)
              if (p.part(id) case final b? when match(b)) b,
          ]..sort((a, b) => a.name.compareTo(b.name));
          final locked = p.blades
              .where((b) => !p.profile.roster.containsKey(b.id) && match(b))
              .toList()
            ..sort((a, b) {
              final s = (p.profile.spirits[b.id] ?? 0)
                  .compareTo(p.profile.spirits[a.id] ?? 0);
              return s != 0 ? s : a.name.compareTo(b.name);
            });
          final list = _locked ? locked : owned;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search),
                          hintText: text.search,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                            value: false,
                            label: Text(
                                '${text.owned} ${p.profile.roster.length}')),
                        ButtonSegment(value: true, label: Text(text.locked)),
                      ],
                      selected: {_locked},
                      onSelectionChanged: (s) =>
                          setState(() => _locked = s.first),
                    ),
                  ]),
                ),
                Expanded(
                  child: list.isEmpty
                      ? Center(
                          child: Text(p.blades.isEmpty ? text.noParts : '—'))
                      : GridView.builder(
                          padding: const EdgeInsets.all(16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisExtent: 196,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                          itemCount: list.length,
                          itemBuilder: (context, i) => _locked
                              ? _LockedCard(progress: p, blade: list[i])
                              : _OwnedCard(progress: p, blade: list[i]),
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

class _OwnedCard extends StatelessWidget {
  const _OwnedCard({required this.progress, required this.blade});
  final ArenaProgress progress;
  final PartSpec blade;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final o = progress.profile.roster[blade.id]!;
    final inTeam = progress.profile.team.contains(blade.id);
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: inTeam
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.primary, width: 2),
            )
          : null,
      child: InkWell(
        onTap: () => context.push(BeyArenaRoutes.beyPath(blade.id)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ComboAvatar(
                blade: blade,
                ratchet: progress.part(o.ratchetId),
                bit: progress.part(o.bitId),
                size: 56,
              ),
              const Spacer(),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(text.beyLevel(progress.rules.beyLevel(o)),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                if (o.mastery > 0)
                  Text(text.masteryN(o.mastery),
                      style: theme.textTheme.labelSmall),
                if (inTeam)
                  Icon(Icons.groups_2_outlined,
                      size: 18, color: theme.colorScheme.primary),
              ]),
            ]),
            const SizedBox(height: 8),
            Text(blade.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(
              [
                // A built-in ratchet has no part of its own to name.
                if (PartSpec.carrier(blade, progress.part(o.bitId)) == null)
                  progress.missingRatchet(blade.id)
                      ? text.needsRatchet
                      : partName(progress, o.ratchetId ?? ''),
                partName(progress, o.bitId ?? ''),
              ].where((s) => s.isNotEmpty).join(' - '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: progress.missingRatchet(blade.id)
                  ? theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error)
                  : theme.textTheme.bodySmall,
            ),
            const Spacer(),
            BeyXpBar(progress: progress, bey: o),
          ]),
        ),
      ),
    );
  }
}

class _LockedCard extends StatelessWidget {
  const _LockedCard({required this.progress, required this.blade});
  final ArenaProgress progress;
  final PartSpec blade;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final have = progress.profile.spirits[blade.id] ?? 0;
    final need = progress.config.unlockSpirits;
    final rarity = progress.rules.rarityOf(blade);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            BladeAvatar(blade: blade, size: 56, dim: have < need),
            const Spacer(),
            Text(text.rarity(rarity.name),
                style: Theme.of(context).textTheme.labelSmall),
          ]),
          const SizedBox(height: 8),
          Text(blade.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(text.needSpirits(have, need),
              style: Theme.of(context).textTheme.bodySmall),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: have < need
                  ? null
                  : () async {
                      final r = await progress.unlockBlade(blade);
                      if (context.mounted)
                        await showRuleResult(context, progress, r,
                            showGrants: true);
                    },
              child: Text(text.unlock),
            ),
          ),
        ]),
      ),
    );
  }
}
