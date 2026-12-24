import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../../core/widgets/layout.dart';
import '../../../../core/widgets/split_panels.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/entities/open_point.dart';
import '../../domain/entities/workbook.dart';
import '../cubits/sheet/sheet_cubit.dart';
import '../cubits/sheet/sheet_state.dart';
import '../cubits/workbook/workbook_cubit.dart';
import '../cubits/workbook/workbook_state.dart';
import 'autofill_dialog.dart';
import 'combos_dialog.dart';
import 'move_gear.dart';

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
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.points > 0)
                  Tooltip(
                    message: '${s.points} rows to check',
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.error_outline, size: 16, color: cs.error),
                    ),
                  ),
                if (state.scope != GapScope.arena)
                  _Badge(gaps: s.rowsWithMissing, total: s.rows)
                else if (s.arenaMissing != null)
                  _Badge(gaps: s.arenaMissing!, total: s.rows, forWhat: 'the Bey Arena'),
              ],
            ),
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
        if ((info?.movable ?? 0) > 0) MoveGearCard(count: info!.movable),
        if (info?.combos ?? false) const FindCombosCard(),
        if (state.points.isNotEmpty) _ToCheck(state: state, onPicked: onPicked),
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
            selected: state.field == null && state.point == null,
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

/// The tab's open points; the heading folds them away.
class _ToCheck extends StatefulWidget {
  const _ToCheck({required this.state, this.onPicked});

  final SheetState state;
  final VoidCallback? onPicked;

  @override
  State<_ToCheck> createState() => _ToCheckState();
}

class _ToCheckState extends State<_ToCheck> {
  static const _id = 'sidebar.toCheck';

  Future<void> _fix(OpenPoint p) async {
    final n = await showAutofillDialog(context, widget.state.sheet!, point: p);
    if (n == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$n cells changed - save to keep (Ctrl+Z undoes)')));
  }

  @override
  Widget build(BuildContext context) {
    final settings = sl<AppSettings>();
    final open = settings.isOpen(_id);
    final rows = widget.state.points.where((p) => p.error).fold(0, (n, p) => n + p.rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => settings.setOpen(_id, !open)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
            child: Row(
              children: [
                Expanded(child: Text('To check', style: Theme.of(context).textTheme.titleSmall)),
                if (!open && rows > 0) Text('$rows'),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 20),
              ],
            ),
          ),
        ),
        if (open)
          for (final p in widget.state.points)
            _PointTile(
              point: p,
              selected: widget.state.point == p.code,
              onTap: () {
                context.read<SheetCubit>().selectPoint(p.code);
                widget.onPicked?.call();
              },
              onFix: () => _fix(p),
            ),
        const Divider(height: 9),
      ],
    );
  }
}

/// One kind of open point: click to list its rows, or open its suggestions.
class _PointTile extends StatelessWidget {
  const _PointTile({required this.point, required this.selected, required this.onTap, required this.onFix});

  final OpenPoint point;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      key: ValueKey('open-point-${point.code}'),
      selected: selected,
      title: Tooltip(
        message: point.error ? point.title : '${point.title} (nice to have)',
        waitDuration: const Duration(milliseconds: 600),
        child: Text(
          point.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: point.error ? null : TextStyle(color: cs.onSurfaceVariant),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (point.fixes > 0)
            IconButton(
              tooltip: 'See ${point.fixes} suggested ${point.fixes == 1 ? 'value' : 'values'}',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              onPressed: onFix,
            ),
          Text('${point.rows}'),
        ],
      ),
      onTap: onTap,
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
