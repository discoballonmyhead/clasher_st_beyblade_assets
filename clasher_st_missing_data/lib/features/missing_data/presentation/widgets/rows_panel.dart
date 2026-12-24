import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/widgets/layout.dart';
import '../../domain/entities/row.dart';
import '../cubits/sheet/sheet_cubit.dart';
import '../cubits/sheet/sheet_state.dart';
import 'bulk_edit_dialog.dart';
import 'delete_rows.dart';
import 'formatting.dart';
import 'new_row_dialog.dart';

/// Search, sort and the rows of the tab. Tick rows for bulk actions; click a row to edit it. Columns that don't
/// fit are left out, the least useful first.
class RowsPanel extends StatelessWidget {
  const RowsPanel({super.key, required this.searchFocus, this.onPicked});

  final FocusNode searchFocus;

  /// A row was clicked (the narrow window then shows the editor).
  final VoidCallback? onPicked;

  static const _sorts = {
    RowSort.sheet: 'Sheet order',
    RowSort.missing: 'Most gaps',
    RowSort.updated: 'Last edited',
  };

  @override
  Widget build(BuildContext context) => FitOrScroll(
    minWidth: 220,
    minHeight: 260,
    child: LayoutBuilder(
      builder: (context, c) {
        final columns = _Columns.of(context, c.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _searchBar(context, c.maxWidth),
            _actions(context, c.maxWidth),
            _header(context, columns),
            const Divider(height: 1),
            Expanded(child: _rows(context, columns)),
          ],
        );
      },
    ),
  );

  Widget _searchBar(BuildContext context, double width) {
    final cubit = context.read<SheetCubit>();
    final style = Theme.of(context).textTheme.labelLarge;
    final sortWidth = _sorts.values.fold(0.0, (w, l) => w + textWidth(context, l, style) + 44);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              focusNode: searchFocus,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search id, name, code (Ctrl+F)',
                hintMaxLines: 1,
              ),
              onChanged: cubit.search,
            ),
          ),
          const SizedBox(width: 8),
          BlocBuilder<SheetCubit, SheetState>(
            buildWhen: (a, b) => a.sort != b.sort,
            builder: (context, st) => sortWidth + 220 > width
                ? PopupMenuButton<RowSort>(
                    tooltip: 'Sort: ${_sorts[st.sort]}',
                    icon: const Icon(Icons.sort),
                    onSelected: cubit.sortBy,
                    itemBuilder: (_) => [
                      for (final e in _sorts.entries)
                        CheckedPopupMenuItem(value: e.key, checked: st.sort == e.key, child: Text(e.value)),
                    ],
                  )
                : SegmentedButton<RowSort>(
                    segments: [
                      for (final e in _sorts.entries) ButtonSegment(value: e.key, label: Text(e.value, maxLines: 1)),
                    ],
                    selected: {st.sort},
                    onSelectionChanged: (s) => cubit.sortBy(s.first),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context, double width) {
    final cs = Theme.of(context).colorScheme;
    final cubit = context.read<SheetCubit>();
    return BlocBuilder<SheetCubit, SheetState>(
      buildWhen: (a, b) =>
          a.total != b.total || a.field != b.field || a.point != b.point || a.points != b.points || a.selected != b.selected || a.loading != b.loading,
      builder: (context, st) {
        final ticked = st.selected.length;
        final text = ticked > 0
            ? '$ticked ticked'
            : '${st.total} ${st.total == 1 ? 'row' : 'rows'}${st.field != null ? ' missing ${st.field}' : ''}'
                  '${st.openPoint != null ? ': ${st.openPoint!.title}' : ''}';
        final label = math.min(textWidth(context, text) + 8, width * 0.45);
        return Container(
          color: ticked > 0 ? cs.secondaryContainer : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (st.loading)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              FoldingActions(
                width: width - 24 - label - 16,
                actions: [
                  if (ticked > 0) ...[
                    BarAction(
                      Icons.edit_note,
                      'Set a value',
                      () => showBulkEditDialog(context, st.sheet!, st.selected.toList()),
                      wide: true,
                      tooltip: 'Give all ticked rows the same value',
                    ),
                    BarAction(
                      Icons.delete_outline,
                      'Delete ticked',
                      () => deleteRowsWithConfirm(context, st.sheet!, st.selected.toList()),
                      wide: true,
                    ),
                    BarAction(Icons.close, 'Untick all', cubit.clearSelection),
                  ] else
                    BarAction(
                      Icons.playlist_add,
                      'New row',
                      st.sheet == null
                          ? null
                          : () async {
                              final id = await addRowWithPrompt(context, st.sheet!);
                              if (id != null) cubit.focus(id);
                            },
                      wide: true,
                    ),
                  BarAction(
                    Icons.checklist,
                    'Tick all listed',
                    st.rows.isEmpty ? null : cubit.selectAllListed,
                    wide: true,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, _Columns columns) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold);
    Widget cell(String t) => Text(t, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 6),
      child: columns.row(
        tick: const SizedBox.shrink(),
        id: cell('id'),
        name: cell('name'),
        code: cell('code'),
        edition: cell('edition / label'),
        edited: cell('last edited'),
        missing: cell('missing'),
      ),
    );
  }

  Widget _rows(BuildContext context, _Columns columns) => BlocBuilder<SheetCubit, SheetState>(
    buildWhen: (a, b) =>
        a.rows != b.rows || a.selected != b.selected || a.focusedId != b.focusedId || a.sheet != b.sheet,
    builder: (context, st) {
      if (st.sheet == null) return const Center(child: Text('Pick a tab on the left'));
      if (st.rows.isEmpty && !st.loading) return const Center(child: Text('No rows match'));
      return ListView.builder(
        itemCount: st.rows.length,
        itemExtent: 44 * math.max(1, textScaleOf(context)),
        itemBuilder: (context, i) => _RowTile(
          row: st.rows[i],
          odd: i.isOdd,
          ticked: st.selected.contains(st.rows[i].id),
          focused: st.focusedId == st.rows[i].id,
          columns: columns,
          onPicked: onPicked,
        ),
      );
    },
  );
}

/// Which columns fit in the panel.
class _Columns {
  const _Columns({required this.scale, required this.code, required this.edition, required this.edited});

  factory _Columns.of(BuildContext context, double width) {
    final scale = math.max(1.0, textScaleOf(context));
    final w = width / scale;
    return _Columns(scale: scale, code: w >= 440, edited: w >= 580, edition: w >= 700);
  }

  final double scale;
  final bool code;
  final bool edition;
  final bool edited;

  Widget row({
    required Widget tick,
    required Widget id,
    required Widget name,
    required Widget code,
    required Widget edition,
    required Widget edited,
    required Widget missing,
  }) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Row(
      children: [
        SizedBox(width: 40, child: tick),
        SizedBox(width: 48 * scale, child: id),
        Expanded(flex: 3, child: name),
        const SizedBox(width: 6),
        if (this.code) ...[Expanded(flex: 2, child: code), const SizedBox(width: 6)],
        if (this.edition) ...[Expanded(flex: 3, child: edition), const SizedBox(width: 6)],
        if (this.edited) SizedBox(width: 130 * scale, child: edited),
        Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: missing)),
      ],
    ),
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.row,
    required this.odd,
    required this.ticked,
    required this.focused,
    required this.columns,
    this.onPicked,
  });

  final RowSummary row;
  final bool odd;
  final bool ticked;
  final bool focused;
  final _Columns columns;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cubit = context.read<SheetCubit>();
    Widget text(String t, [TextStyle? style]) => Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    return Material(
      color: focused ? cs.primaryContainer : (odd ? cs.surfaceContainerLow : null),
      child: InkWell(
        onTap: () {
          cubit.focus(row.id);
          onPicked?.call();
        },
        child: columns.row(
          tick: Checkbox(value: ticked, onChanged: (_) => cubit.toggleSelected(row.id)),
          id: text(row.id),
          name: text(row.name),
          code: text(row.code),
          edition: text(row.edition),
          edited: text(
            formatWhen(row.updatedAt),
            TextStyle(fontSize: 12, color: row.updatedAt == null ? cs.outline : null),
          ),
          missing: row.missing.isEmpty
              ? Icon(Icons.check, size: 16, color: cs.primary)
              : Tooltip(
                  message: row.missing.join(', '),
                  waitDuration: const Duration(milliseconds: 600),
                  child: text(row.missing.join(', '), TextStyle(color: cs.tertiary, fontSize: 12)),
                ),
        ),
      ),
    );
  }
}
