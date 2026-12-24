import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/entities/fill_proposal.dart';
import '../../domain/entities/open_point.dart';
import '../cubits/autofill/autofill_cubit.dart';
import '../cubits/autofill/autofill_state.dart';

/// Shows every value the engine can fill, lets the user untick some, applies the rest.
/// [point]: the suggestions for one kind of open point instead. [arena]: the Bey Arena uses this tab, so its usual values can be offered too.
Future<int?> showAutofillDialog(BuildContext context, String sheet, {bool arena = false, OpenPoint? point}) => showDialog<int>(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) => sl<AutofillCubit>()..load(sheet, point: point?.code),
    child: _AutofillDialog(sheet: sheet, arena: arena, point: point),
  ),
);

class _AutofillDialog extends StatelessWidget {
  const _AutofillDialog({required this.sheet, required this.arena, this.point});

  final String sheet;
  final bool arena;
  final OpenPoint? point;

  static String _about(OpenPoint p) => p.code == 'gameExtras'
      ? 'What the game uses by itself for these parts. Filling it in keeps it the same when parts are added later. '
            'Only empty cells are filled; undo with Ctrl+Z.'
      : 'A suggestion for each row: untick what is wrong. Undo with Ctrl+Z.';

  /// '#90 DranSword  parentPartId: 76 -> 70' for a fix, '#90  type = attack' for an empty cell.
  static String _line(FillProposal p) {
    final value = p.value == null || '${p.value}'.isEmpty ? '(empty)' : '${p.value}';
    final had = p.old != null && '${p.old}'.isNotEmpty;
    return '#${p.id}${p.name.isEmpty ? '' : ' ${p.name}'}  ${p.field}${had ? ': ${p.old} -> ' : ' = '}$value';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return BlocBuilder<AutofillCubit, AutofillState>(
      builder: (context, s) {
        final cubit = context.read<AutofillCubit>();
        final visible = s.visible.toList();
        return AlertDialog(
          title: Text(point?.title ?? 'Auto-fill $sheet'),
          content: DialogBody(
            width: 860,
            height: 520,
            minHeight: 460,
            child: s.loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        point != null
                            ? _about(point!)
                            : 'From a variant\'s parent row, from rows with the same name that all agree, '
                        'or derived from the row itself. Only empty cells are filled; undo with Ctrl+Z.',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (arena)
                            Tooltip(
                              message:
                                  'Balance, recoil and abilities the arena would guess for this kind of part. '
                                  'Sizes are never guessed: measure those.',
                              child: FilterChip(
                                avatar: s.arena ? null : const Icon(Icons.stadium_outlined, size: 16),
                                label: const Text("Also the arena's usual values"),
                                selected: s.arena,
                                onSelected: (v) => cubit.load(sheet, arena: v),
                              ),
                            ),
                          if (point == null)
                            for (final k in s.sourceKinds)
                              FilterChip(
                              label: Text(k),
                              selected: !s.hiddenSources.contains(k),
                              onSelected: (_) => cubit.toggleSource(k),
                            ),
                          if (s.proposals.isNotEmpty) ...[
                            TextButton(onPressed: () => cubit.selectAll(true), child: const Text('Tick all')),
                            TextButton(onPressed: () => cubit.selectAll(false), child: const Text('Untick all')),
                          ],
                        ],
                      ),
                      const Divider(),
                      Expanded(
                        child: s.proposals.isEmpty
                            ? Center(child: Text(s.error ?? 'Nothing can be filled automatically in this tab.'))
                            : ListView.builder(
                                itemCount: visible.length,
                                itemBuilder: (context, i) {
                                  final idx = visible[i];
                                  final p = s.proposals[idx];
                                  return CheckboxListTile(
                                    dense: true,
                                    value: s.selected.contains(idx),
                                    onChanged: (_) => cubit.toggle(idx),
                                    title: Text(
                                      _line(p),
                                      maxLines: point == null ? 1 : 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      p.source,
                                      maxLines: point == null ? 1 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: s.applying || s.selectedVisible == 0
                  ? null
                  : () async {
                      final n = await cubit.apply(sheet);
                      if (context.mounted && n != null) Navigator.pop(context, n);
                    },
              child: Text('Apply ${s.selectedVisible}'),
            ),
          ],
        );
      },
    );
  }
}
