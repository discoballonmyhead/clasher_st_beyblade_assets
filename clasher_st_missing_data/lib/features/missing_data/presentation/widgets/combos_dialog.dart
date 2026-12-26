import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/entities/combo_proposal.dart';
import '../cubits/combos/combos_cubit.dart';
import '../cubits/combos/combos_state.dart';

/// On the StockCombos tab: offers to put the combos together from the products and the parts.
class FindCombosCard extends StatelessWidget {
  const FindCombosCard({super.key});

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final n = await showDialog<int>(
      context: context,
      builder: (_) => BlocProvider(create: (_) => sl<CombosCubit>()..load(), child: const _CombosDialog()),
    );
    if (n == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$n ${n == 1 ? 'combo' : 'combos'} added - save to keep (Ctrl+Z undoes)')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Combos can be put together from the products and the releases your parts name. You see each one first.',
              style: TextStyle(fontSize: 12, color: cs.onSecondaryContainer),
            ),
            const SizedBox(height: 4),
            FilledButton(onPressed: () => _open(context), child: const Text('Find combos')),
          ],
        ),
      ),
    );
  }
}

class _CombosDialog extends StatelessWidget {
  const _CombosDialog();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return BlocBuilder<CombosCubit, CombosState>(
      builder: (context, s) {
        final cubit = context.read<CombosCubit>();
        final visible = s.visible;
        return AlertDialog(
          title: const Text('Stock combos'),
          content: DialogBody(
            width: 860,
            height: 560,
            // the filters take several lines in a narrow window
            minHeight: MediaQuery.textScalerOf(context).scale(MediaQuery.sizeOf(context).width < 640 ? 640 : 460),
            child: s.loading
                ? const Center(child: CircularProgressIndicator())
                : s.items.isEmpty
                ? Center(
                    child: Text(
                      s.error ?? 'Every product whose parts are known has its combos.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Combos your products don\'t have yet. The certain ones are ticked: every part is from that '
                        'exact release. Look at the others before you tick them.',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Search product, combo, part',
                          isDense: true,
                        ),
                        onChanged: cubit.search,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final f in ComboFilter.values)
                            if (f == ComboFilter.all || s.count(f) > 0)
                              ChoiceChip(
                                label: Text('${f.label} ${s.count(f)}'),
                                selected: s.filter == f,
                                onSelected: (_) => cubit.show(f),
                              ),
                          TextButton(onPressed: () => cubit.tickShown(true), child: const Text('Tick these')),
                          TextButton(onPressed: () => cubit.tickShown(false), child: const Text('Untick these')),
                        ],
                      ),
                      if (s.error != null) Text(s.error!, style: TextStyle(color: cs.error)),
                      const Divider(),
                      Expanded(
                        child: visible.isEmpty
                            ? const Center(child: Text('No combo matches'))
                            : ListView.builder(
                                itemCount: visible.length,
                                itemBuilder: (_, i) => _ComboTile(
                                  combo: s.items[visible[i]],
                                  ticked: s.selected.contains(visible[i]),
                                  onTap: () => cubit.toggle(visible[i]),
                                ),
                              ),
                      ),
                      const Divider(height: 9),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: s.contents,
                        onChanged: (v) => cubit.fillContents(v ?? true),
                        title: const Text('Also add the parts to the box contents'),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: s.adding || s.selected.isEmpty
                  ? null
                  : () async {
                      final n = await cubit.add();
                      if (context.mounted && n != null) Navigator.pop(context, n);
                    },
              child: Text('Add ${s.selected.length}'),
            ),
          ],
        );
      },
    );
  }
}

class _ComboTile extends StatelessWidget {
  const _ComboTile({required this.combo, required this.ticked, required this.onTap});

  final ComboProposal combo;
  final bool ticked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final note = combo.complete
        ? combo.why.join('; ')
        : 'No ${combo.missing.join(' or ')} for it on the parts tabs yet. Add that part first.';
    return CheckboxListTile(
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: ticked,
      onChanged: combo.complete ? (_) => onTap() : null,
      title: Text(
        combo.product.contains(combo.name) ? combo.product : '${combo.name}  -  ${combo.product}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            combo.parts.join(', '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          if (note.isNotEmpty)
            Text(
              note,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: combo.complete ? cs.tertiary : cs.error),
            ),
        ],
      ),
    );
  }
}
