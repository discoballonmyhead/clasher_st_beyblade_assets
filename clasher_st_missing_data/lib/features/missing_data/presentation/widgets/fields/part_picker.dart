import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/widgets/layout.dart';
import '../../../domain/entities/row.dart';
import '../../../domain/usecases/sheet_usecases.dart';

/// Finds a row of [sheet] by name, code or id (a parent, a half of a blade that splits).
Future<RowSummary?> pickRow(BuildContext context, {required String sheet, required String title, String? except}) =>
    showDialog<RowSummary>(
      context: context,
      builder: (_) => _RowPicker(sheet: sheet, title: title, except: except),
    );

class _RowPicker extends StatefulWidget {
  const _RowPicker({required this.sheet, required this.title, this.except});

  final String sheet;
  final String title;
  final String? except;

  @override
  State<_RowPicker> createState() => _RowPickerState();
}

class _RowPickerState extends State<_RowPicker> {
  List<RowSummary>? _rows;
  String? _error;
  String _query = '';
  Timer? _debounce;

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
    final res = await sl<ListRows>()(widget.sheet, query: asked);
    if (!mounted || asked != _query) return;
    setState(() {
      _error = res.fold((f) => f.message, (_) => null);
      _rows = [
        for (final r in res.valueOrNull?.rows ?? const <RowSummary>[])
          if (r.id != widget.except) r,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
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
              onSubmitted: (_) => rows?.length == 1 ? Navigator.pop(context, rows!.single) : null,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                  ? Center(child: Text(_error ?? 'No row matches'))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text('${rows[i].name}  #${rows[i].id}'),
                        subtitle: Text(
                          [rows[i].code, rows[i].edition].where((x) => x.isNotEmpty).join('  -  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(context, rows[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
