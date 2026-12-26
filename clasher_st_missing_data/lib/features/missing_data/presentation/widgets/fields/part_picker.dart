import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/widgets/layout.dart';
import '../../../domain/entities/field_info.dart';
import '../../../domain/entities/row.dart';
import '../../../domain/usecases/sheet_usecases.dart';

/// Finds a row of [sheet] by name, code or id (a parent, a half of a blade that splits, a combo's part). The tab may
/// be in the workbook next to the open one.
Future<RowSummary?> pickRow(BuildContext context, {required String sheet, required String title, String? except}) =>
    showDialog<RowSummary>(
      context: context,
      builder: (_) => _RowPicker(sheet: sheet, title: title, except: except),
    );

/// For a [FieldKind.ref] column: one row, or several with ticks to set and take away. -> what goes into the cell
/// and the names behind it, or null.
Future<({String value, String names})?> pickRefs(BuildContext context, FieldInfo info, String value) async {
  final title = info.label ?? info.name;
  if (!info.several) {
    final r = await pickRow(context, sheet: info.sheet!, title: title);
    return r == null ? null : (value: r.id, names: r.name);
  }
  final now = value.split(RegExp(r'[,;\s]+')).where((x) => x.isNotEmpty);
  final got = await showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _RowPicker(sheet: info.sheet!, title: title, picked: {for (final id in now) id: '#$id'}),
  );
  return got == null ? null : (value: got.keys.join(', '), names: got.values.join(', '));
}

class _RowPicker extends StatefulWidget {
  const _RowPicker({required this.sheet, required this.title, this.except, this.picked});

  final String sheet;
  final String title;
  final String? except;

  /// Id -> name of what is ticked at first; null = one row is picked by clicking it.
  final Map<String, String>? picked;

  @override
  State<_RowPicker> createState() => _RowPickerState();
}

class _RowPickerState extends State<_RowPicker> {
  List<RowSummary>? _rows;
  int _total = 0;
  String? _error;
  String _query = '';
  Timer? _debounce;
  late final Map<String, String>? _picked = widget.picked == null ? null : {...widget.picked!};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final asked = _query;
    final res = await sl<LookupRows>()(widget.sheet, query: asked);
    if (!mounted || asked != _query) return;
    setState(() {
      _error = res.fold((f) => f.message, (_) => null);
      _total = res.valueOrNull?.total ?? 0;
      _rows = res.valueOrNull?.rows ?? const [];
      for (final r in _rows!) {
        if (_picked?.containsKey(r.id) ?? false) _picked![r.id] = r.name;
      }
    });
  }

  Widget _tile(RowSummary r) {
    final title = Text('${r.name}  #${r.id}');
    final subtitle = Text(
      [r.code, r.edition].where((x) => x.isNotEmpty).join('  -  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final picked = _picked;
    if (picked == null) return ListTile(title: title, subtitle: subtitle, onTap: () => Navigator.pop(context, r));
    return CheckboxListTile(
      title: title,
      subtitle: subtitle,
      value: picked.containsKey(r.id),
      onChanged: (on) => setState(() => on == true ? picked[r.id] = r.name : picked.remove(r.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _rows, picked = _picked;
    final rows = [
      for (final r in all ?? const <RowSummary>[])
        if (r.id != widget.except) r,
    ];
    return AlertDialog(
      title: Text(widget.title),
      content: DialogBody(
        width: 520,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search id, name, code'),
              onChanged: (v) {
                _query = v;
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 200), _load);
              },
              onSubmitted: (_) => picked == null && rows.length == 1 ? Navigator.pop(context, rows.single) : null,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: all == null
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                  ? Center(
                      child: Text(
                        _error ?? (_query.isEmpty ? '${widget.sheet} has no rows yet' : 'No row matches'),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(itemCount: rows.length, itemBuilder: (_, i) => _tile(rows[i])),
            ),
            if (all != null && _total > all.length)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'The first ${all.length} of $_total. Search to see the others.',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (picked != null)
          FilledButton(
            onPressed: () => Navigator.pop(context, picked),
            child: Text(picked.isEmpty ? 'None' : 'Use ${picked.length}'),
          ),
      ],
    );
  }
}
