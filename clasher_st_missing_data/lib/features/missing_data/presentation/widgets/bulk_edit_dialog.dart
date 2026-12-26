import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/services/data_change_notifier.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/usecases/row_usecases.dart';
import '../../domain/usecases/structure_usecases.dart';
import '../cubits/field_catalog/field_catalog_cubit.dart';
import '../cubits/workbook/workbook_cubit.dart';
import 'fields/field_editor.dart';
import 'fields/part_picker.dart';

/// 'blades' -> 'blade': the kind of part abilities are made for.
String? partKindOf(String? json) => switch (json) {
  'blades' => 'blade',
  'ratchets' => 'ratchet',
  'bits' => 'bit',
  _ => null,
};

/// Gives the ticked rows the same value in one column (one undo step).
Future<void> showBulkEditDialog(BuildContext context, String sheet, List<String> ids) {
  final catalog = context.read<FieldCatalogCubit>().state;
  final json = context
      .read<WorkbookCubit>()
      .state
      .summary
      ?.sheets
      .where((s) => s.name == sheet)
      .firstOrNull
      ?.json;
  return showDialog<void>(
    context: context,
    builder: (_) => _BulkDialog(sheet: sheet, ids: ids, catalog: catalog, partKind: partKindOf(json)),
  );
}

class _BulkDialog extends StatefulWidget {
  const _BulkDialog({required this.sheet, required this.ids, required this.catalog, this.partKind});

  final String sheet;
  final List<String> ids;
  final FieldCatalogState catalog;
  final String? partKind;

  @override
  State<_BulkDialog> createState() => _BulkDialogState();
}

class _BulkDialogState extends State<_BulkDialog> {
  List<String> _columns = const [];
  String? _field;
  String _value = '';

  /// The names behind the picked ids.
  String? _names;
  bool _onlyEmpty = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await sl<GetColumns>()(widget.sheet);
    if (!mounted) return;
    setState(() {
      _error = res.fold((f) => f.message, (_) => null);
      _columns = [
        for (final c in res.valueOrNull ?? const [])
          if (!c.isId && !c.isImage && c.name != 'updated_at') c.name,
      ];
    });
  }

  Future<void> _apply() async {
    setState(() => _busy = true);
    final res = await sl<UpdateRows>()(widget.sheet, widget.ids, {_field!: _value}, onlyEmpty: _onlyEmpty);
    if (!mounted) return;
    res.fold(
      (f) => setState(() {
        _busy = false;
        _error = f.message;
      }),
      (n) {
        sl<DataChangeNotifier>().notify(DataChange.filled);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('$_field set on $n row(s) - save to keep (Undo takes it back)')));
        Navigator.pop(context);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final infos = widget.catalog.of(widget.sheet);
    final field = _field;
    final info = field == null ? null : infos[field] ?? FieldInfo(name: field);
    final bad = info == null ? null : FieldEditor.problem(info, _value);
    return AlertDialog(
      title: Text('Set a value on ${widget.ids.length} rows'),
      content: DialogBody(
        width: 480,
        height: 420,
        child: ListView(
          children: [
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: field,
              decoration: const InputDecoration(labelText: 'Column'),
              items: [
                for (final c in _columns)
                  DropdownMenuItem(
                    value: c,
                    child: Text(
                      infos[c]?.label == null ? c : '${infos[c]!.label}  ($c)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() {
                _field = v;
                _value = '';
                _names = null;
                _error = null;
              }),
            ),
            if (info != null) ...[
              const SizedBox(height: 12),
              FieldEditor(
                key: ValueKey('bulk-$field'),
                info: info,
                value: _value,
                onChanged: (v) => setState(() {
                  _value = v;
                  _names = null;
                }),
                pickTooltip: 'Find the row',
                helper: _names,
                onPick: info.sheet == null
                    ? null
                    : () async {
                        final got = await pickRefs(context, info, _value);
                        if (got == null || !mounted) return;
                        setState(() {
                          _value = got.value;
                          _names = got.names;
                        });
                      },
                abilities: widget.catalog.arena.abilities,
                partKind: widget.partKind,
              ),
            ],
            CheckboxListTile(
              value: _onlyEmpty,
              onChanged: (v) => setState(() => _onlyEmpty = v ?? true),
              contentPadding: EdgeInsets.zero,
              title: const Text('Only where it is empty'),
              subtitle: const Text('Rows that already have a value keep it'),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: cs.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          // an empty value only makes sense when it may empty cells
          onPressed: _busy || field == null || bad != null || (_value.trim().isEmpty && _onlyEmpty) ? null : _apply,
          child: Text(_value.trim().isEmpty && !_onlyEmpty && field != null ? 'Empty them' : 'Set'),
        ),
      ],
    );
  }
}
