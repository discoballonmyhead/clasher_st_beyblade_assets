import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/widgets/layout.dart';
import '../../../../core/widgets/split_panels.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/entities/workbook.dart';
import '../cubits/sheet/sheet_cubit.dart';
import '../cubits/sheet/sheet_state.dart';
import '../cubits/workbook/workbook_cubit.dart';
import '../cubits/workbook/workbook_state.dart';

/// Tabs of the workbook, then "missing per field" for the selected tab (click to filter rows). The line between
/// the two can be dragged.
class SheetSidebar extends StatelessWidget {
  const SheetSidebar({super.key, this.onPicked});

  /// A tab or a field was picked (the narrow window then shows the rows).
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) => FitOrScroll(
    minWidth: 170,
    minHeight: 280,
    child: BlocBuilder<WorkbookCubit, WorkbookState>(
      buildWhen: (a, b) => a.summary?.sheets != b.summary?.sheets,
      builder: (context, wb) => BlocBuilder<SheetCubit, SheetState>(
        builder: (context, st) => LayoutBuilder(
          builder: (context, c) {
            final sheets = [
              for (final s in wb.summary?.sheets ?? const <SheetInfo>[])
                if (s.belongsTo(st.generation)) s,
            ];
            return StackedPanels(
              id: 'sidebar',
              // all the tabs when they are few, else nearly half
              topSize: math.min(math.max(1, sheets.length) * 42.0 * textScaleOf(context) + 36, c.maxHeight * 0.45),
              top: _Tabs(sheets: sheets, state: st, onPicked: onPicked),
              bottom: _Fields(
                state: st,
                info: sheets.where((s) => s.name == st.sheet).firstOrNull,
                onPicked: onPicked,
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.sheets, required this.state, this.onPicked});

  final List<SheetInfo> sheets;
  final SheetState state;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Text('Tabs', style: Theme.of(context).textTheme.titleSmall),
        ),
        if (state.generation != null && sheets.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Text(
              'No ${state.generation} tabs in this workbook. Pick another generation, All, or another workbook of '
              'this hobby above.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        for (final s in sheets)
          ListTile(
            selected: s.name == state.sheet,
            title: Tooltip(
              message: s.name,
              waitDuration: const Duration(milliseconds: 600),
              child: Text(s.name.replaceFirst('Parts_', ''), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            trailing: state.scope == GapScope.arena
                ? (s.arenaMissing == null ? null : _Badge(gaps: s.arenaMissing!, total: s.rows, forWhat: 'the Bey Arena'))
                : _Badge(gaps: s.rowsWithMissing, total: s.rows),
            onTap: () {
              context.read<SheetCubit>().selectSheet(s.name);
              onPicked?.call();
            },
          ),
      ],
    );
  }
}

class _Fields extends StatelessWidget {
  const _Fields({required this.state, required this.info, this.onPicked});

  final SheetState state;
  final SheetInfo? info;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cubit = context.read<SheetCubit>();
    final a = state.analysis;
    final gaps = a?.withGaps ?? const [];
    final arena = state.scope == GapScope.arena;
    final arenaMissing = info?.arenaMissing;
    void pick(String? field) {
      cubit.selectField(field);
      onPicked?.call();
    }

    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                arena ? 'Missing for the Bey Arena' : 'Missing per field',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Tooltip(
                    message: 'Also count optional columns (variantLabel, description ...)',
                    child: FilterChip(
                      label: const Text('optional'),
                      visualDensity: VisualDensity.compact,
                      selected: state.scope == GapScope.optional,
                      onSelected: (_) => cubit.setScope(GapScope.optional),
                    ),
                  ),
                  if (arena || arenaMissing != null)
                    Tooltip(
                      message: 'Only what the Bey Arena needs: sizes, balance, tip shapes, abilities',
                      child: FilterChip(
                        label: const Text('Bey Arena'),
                        visualDensity: VisualDensity.compact,
                        selected: arena,
                        onSelected: (_) => cubit.setScope(GapScope.arena),
                      ),
                    ),
                ],
              ),
              if (arena && info != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    arenaMissing == null
                        ? "The arena doesn't use this tab."
                        : '${info!.rows - arenaMissing} of ${info!.rows} have everything. The arena guesses what is '
                              'missing on the others.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
        if (a != null) ...[
          ListTile(
            selected: state.field == null,
            title: const Text('All rows'),
            trailing: Text('${a.total}'),
            onTap: () => pick(null),
          ),
          if (gaps.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: cs.primary, size: 18),
                  const SizedBox(width: 6),
                  const Expanded(child: Text('Nothing missing in this tab')),
                ],
              ),
            ),
          for (final f in gaps)
            ListTile(
              selected: state.field == f.field,
              title: Text(
                f.field + (f.custom ? '  +' : '') + (f.never ? '  (never filled)' : ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: f.custom
                    ? TextStyle(color: cs.tertiary)
                    : f.never
                    ? TextStyle(color: cs.onSurfaceVariant)
                    : null,
              ),
              subtitle: LinearProgressIndicator(
                value: a.total == 0 ? 0 : f.missing / a.total,
                minHeight: 3,
                backgroundColor: cs.surfaceContainerHighest,
              ),
              trailing: Text('${f.missing}'),
              onTap: () => pick(f.field),
            ),
        ],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.gaps, required this.total, this.forWhat});

  final int gaps;
  final int total;
  final String? forWhat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: '$gaps of $total rows have something missing${forWhat == null ? '' : ' for $forWhat'}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: gaps == 0 ? cs.primaryContainer : cs.tertiaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(gaps == 0 ? '$total' : '$gaps/$total', style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
