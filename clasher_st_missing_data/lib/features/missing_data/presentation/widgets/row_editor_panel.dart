import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/entities/open_point.dart';
import '../../domain/entities/row.dart';
import '../../domain/entities/structure.dart';
import '../cubits/field_catalog/field_catalog_cubit.dart';
import '../cubits/row_editor/row_editor_cubit.dart';
import '../cubits/row_editor/row_editor_state.dart';
import '../cubits/sheet/sheet_cubit.dart';
import '../cubits/workbook/workbook_cubit.dart';
import 'bulk_edit_dialog.dart';
import 'delete_rows.dart';
import 'fields/field_editor.dart';
import 'fields/part_picker.dart';
import 'formatting.dart';
import 'new_row_dialog.dart';

const _optional = {
  'parentPartId',
  'variantLabel',
  'updated_at',
  'deleted',
  'incompleteData',
  'integratedRatchet',
  'twoStat',
  'parentProductId',
  'parentCardId',
  'parentSetId',
  'linkedPartType',
  'linkedPartDataID',
  'illustrator',
  'legality',
  'description',
  'subType',
  'model3d',
  'bladerIDs',
  'bladeDataID',
  'ratchetDataID',
  'lockChipDataID',
  'overBladeDataID',
  'metalBladeDataID',
  'mainBladeDataID',
  'assistBladeDataID',
  'arenaMedal',
  'arenaAttunements',
  'arenaStadiumId',
  'itemCost',
  'credits',
};

/// Columns that hold a 3D model file (.glb path or https link).
const _modelFields = {'model3d'};

/// Columns that hold the id of another row of the same tab.
const _rowLinks = {'parentPartId', 'parentProductId', 'parentCardId', 'splitTopDataId', 'splitBottomDataId'};

/// 'fullBodyImage' -> 'Full body image'.
String _pictureTitle(String field) {
  final words = field.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
  return words[0].toUpperCase() + words.substring(1);
}

/// The focused row: its pictures and every field in sections (missing ones highlighted), apply, next gap.
/// A wide panel shows the fields in two or three columns.
class RowEditorPanel extends StatefulWidget {
  const RowEditorPanel({super.key});

  @override
  State<RowEditorPanel> createState() => _RowEditorPanelState();
}

class _RowEditorPanelState extends State<RowEditorPanel> {
  AppSettings get _settings => sl<AppSettings>();
  late bool _onlyGaps = _settings.isOpen('editor.onlyGaps', fallback: false);
  String _find = '';

  /// (column, id) -> the name of a row picked but not applied yet.
  final _picked = <(String, String), String>{};

  @override
  Widget build(BuildContext context) => BlocBuilder<FieldCatalogCubit, FieldCatalogState>(
    builder: (context, catalog) => BlocBuilder<RowEditorCubit, RowEditorState>(
      builder: (context, s) {
        final arenaFirst = context.select((SheetCubit c) => c.state.scope == GapScope.arena);
        final d = s.detail;
        if (s.loading && d == null) return const Center(child: CircularProgressIndicator());
        if (d == null) {
          return const Center(child: Text('Click a row to edit it', textAlign: TextAlign.center));
        }
        return FitOrScroll(
          minWidth: 220,
          minHeight: 300,
          child: LayoutBuilder(
            builder: (context, c) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(context, s, d),
                _filter(context),
                Expanded(
                  child: ListView(
                    key: const ValueKey('editor-fields'),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    children: _sections(context, s, d, catalog, c.maxWidth - 24, arenaFirst: arenaFirst),
                  ),
                ),
                const Divider(height: 1),
                ConstrainedBox(
                  // the buttons wrap; on a low window they scroll instead of pushing the fields away
                  constraints: BoxConstraints(maxHeight: c.maxHeight * 0.35),
                  child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: _buttons(context, s, d)),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _title(BuildContext context, RowEditorState s, RowDetail d) {
    final cs = Theme.of(context).colorScheme;
    final sheet = context.read<SheetCubit>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '#${d.id}  ${d.display('name').isEmpty ? d.display('productName') : d.display('name')}',
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    d.missing.isEmpty ? 'complete' : '${d.missing.length} missing',
                    if (d.arenaMissing.isNotEmpty) '${d.arenaMissing.length} for the arena',
                    if (d.parentId != null) 'variant of ${d.linkNames['parentPartId'] ?? ''} #${d.parentId}',
                    'last edited ${formatWhen(d.updatedAt)}',
                  ].join('  -  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Previous row (Alt+Up)',
            visualDensity: VisualDensity.compact,
            onPressed: () => sheet.step(-1),
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            tooltip: 'Next row (Alt+Down)',
            visualDensity: VisualDensity.compact,
            onPressed: () => sheet.step(1),
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
    );
  }

  Widget _filter(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('find-field'),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.filter_list, size: 18),
              hintText: 'Find a field',
              hintMaxLines: 1,
              contentPadding: EdgeInsets.symmetric(vertical: 8),
            ),
            onChanged: (v) => setState(() => _find = v.trim().toLowerCase()),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: _onlyGaps ? 'Show every field' : 'Show only what is missing',
          isSelected: _onlyGaps,
          onPressed: () {
            setState(() => _onlyGaps = !_onlyGaps);
            _settings.setOpen('editor.onlyGaps', _onlyGaps);
          },
          icon: const Icon(Icons.rule),
          selectedIcon: Icon(Icons.rule, color: Theme.of(context).colorScheme.primary),
        ),
      ],
    ),
  );

  bool _open(String section) => _find.isNotEmpty || _onlyGaps || _settings.isOpen('editor.$section');

  Widget _heading(BuildContext context, String id, String title, int gaps) {
    final cs = Theme.of(context).colorScheme;
    final open = _open(id);
    return InkWell(
      key: ValueKey('section-$id'),
      onTap: () => setState(() => _settings.setOpen('editor.$id', !_settings.isOpen('editor.$id'))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (gaps > 0) Text('$gaps missing', style: TextStyle(fontSize: 12, color: cs.tertiary)),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    RowEditorState s,
    RowDetail d,
    FieldCatalogState catalog,
    double width, {
    required bool arenaFirst,
  }) {
    final infos = catalog.of(s.sheet);
    final gaps = {...d.missing, ...d.arenaMissing};
    // the parent as it is now, typed or saved: picking one swaps the original's columns for the variant's
    final variant = s.valueOf('parentPartId').trim().isNotEmpty;
    bool shown(String f) {
      final info = infos[f];
      // a column that isn't for this kind of row only shows to be emptied
      if (info != null && !info.suits(variant: variant) && d.display(f).isEmpty && s.valueOf(f).trim().isEmpty) {
        return false;
      }
      if (_onlyGaps && !gaps.contains(f) && !s.drafts.containsKey(f)) return false;
      return _find.isEmpty || '$f ${info?.label ?? ''} ${info?.hint ?? ''}'.toLowerCase().contains(_find);
    }

    final byGroup = <FieldGroup, List<String>>{};
    for (final f in d.fields) {
      byGroup.putIfAbsent(infos[f]?.group ?? FieldGroup.details, () => []).add(f);
    }
    // the arena section leads while the arena's gaps are being filled
    final order = [
      if (arenaFirst) FieldGroup.arena,
      for (final g in FieldGroup.values)
        if (g != FieldGroup.arena) g,
      if (!arenaFirst) FieldGroup.arena,
    ];
    final columns = (width / (300 * math.max(1, textScaleOf(context)))).floor().clamp(1, 3);
    final out = <Widget>[];
    void pictures() {
      if (_find.isNotEmpty || _onlyGaps) return;
      out.add(_heading(context, 'pictures', 'Pictures', 0));
      if (!_open('pictures')) return;
      out.add(_ImageBox(state: s));
      for (final f in d.extraImages.keys) {
        out.add(Padding(padding: const EdgeInsets.only(top: 8), child: _ImageBox(state: s, field: f)));
      }
    }

    if (_find.isEmpty) {
      for (final p in d.points) {
        // the nice-to-have ones show as empty fields further down
        if (p.error) out.add(_PointCard(point: p, state: s));
      }
    }
    if (!arenaFirst) pictures();
    for (final g in order) {
      final fields = [
        for (final f in byGroup[g] ?? const <String>[])
          if (shown(f)) f,
      ];
      if (fields.isEmpty) continue;
      out.add(_heading(context, g.name, g.title, fields.where(gaps.contains).length));
      if (_open(g.name)) out.addAll(_grid(fields, infos, columns, (f) => _editor(context, s, d, f, catalog)));
    }
    if (arenaFirst) pictures();
    if (out.isEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _find.isEmpty ? 'Nothing is missing on this row.' : 'No field matches.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return out;
  }

  /// The fields in [columns] columns; long texts, abilities and file fields get a whole line.
  List<Widget> _grid(
    List<String> fields,
    Map<String, FieldInfo> infos,
    int columns,
    Widget Function(String field) editor,
  ) {
    bool whole(String f) =>
        _modelFields.contains(f) || infos[f]?.kind == FieldKind.long || infos[f]?.kind == FieldKind.abilities;
    final out = <Widget>[];
    var line = <String>[];
    void flush() {
      if (line.isEmpty) return;
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: columns == 1 || line.length == 1 && whole(line.single)
              ? editor(line.single)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < columns; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: i < line.length ? editor(line[i]) : const SizedBox.shrink()),
                    ],
                  ],
                ),
        ),
      );
      line = [];
    }

    for (final f in fields) {
      if (whole(f)) flush();
      line.add(f);
      if (whole(f) || line.length == columns) flush();
    }
    flush();
    return out;
  }

  Widget _editor(BuildContext context, RowEditorState s, RowDetail d, String f, FieldCatalogState catalog) {
    final cubit = context.read<RowEditorCubit>();
    final info = catalog.of(s.sheet)[f] ?? FieldInfo(name: f);
    final model = _modelFields.contains(f);
    final ref = info.sheet != null;
    final link = ref || _rowLinks.contains(f) || info.kind == FieldKind.part;
    final linked = s.drafts.containsKey(f) ? _picked[(f, s.valueOf(f))] : d.linkNames[f];
    final variant = s.valueOf('parentPartId').trim().isNotEmpty;
    return FieldEditor(
      key: ValueKey('${s.sheet}-${d.id}-$f'),
      info: info,
      value: s.valueOf(f),
      onChanged: (v) => cubit.edit(f, v),
      onSubmit: cubit.apply,
      missing: (d.missing.contains(f) || d.arenaMissing.contains(f)) && s.valueOf(f).trim().isEmpty,
      changed: s.drafts.containsKey(f),
      custom: d.customFields.contains(f),
      optional: _optional.contains(f),
      helper: model
          ? '.glb file (relative to the workbook folder) or https link'
          : link && linked != null
          ? linked
          : !info.suits(variant: variant)
          ? 'Only for ${variant ? 'originals' : 'variants'}: empty it'
          : null,
      pickTooltip: model
          ? 'Choose a .glb file'
          : info.several
          ? 'Choose the rows'
          : 'Find the row',
      pickIcon: model ? Icons.view_in_ar_outlined : Icons.search,
      onPick: model
          ? () => cubit.pickModel3d(context.read<WorkbookCubit>().state.summary?.path, field: f)
          : link
          ? () async {
              if (ref) {
                final got = await pickRefs(context, info, s.valueOf(f));
                if (got == null) return;
                _picked[(f, got.value)] = got.names;
                cubit.edit(f, got.value);
                return;
              }
              final r = await pickRow(context, sheet: s.sheet!, title: info.label ?? f, except: d.id);
              if (r == null) return;
              _picked[(f, r.id)] = r.name;
              cubit.edit(f, r.id);
            }
          : null,
      abilities: catalog.arena.abilities,
      partKind: partKindOf(
        context.read<WorkbookCubit>().state.summary?.sheets.where((x) => x.name == s.sheet).firstOrNull?.json,
      ),
      arenaPick: d.arenaPick,
      gamePick: info.suits(variant: variant) ? d.gamePicks[f] : null,
    );
  }

  Widget _buttons(BuildContext context, RowEditorState s, RowDetail d) {
    final cs = Theme.of(context).colorScheme;
    final cubit = context.read<RowEditorCubit>();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: s.hasDrafts && !s.saving ? cubit.apply : null,
          icon: const Icon(Icons.check),
          label: Text(s.hasDrafts ? 'Apply ${s.drafts.length}' : 'Apply'),
        ),
        if (s.hasDrafts) TextButton(onPressed: cubit.discard, child: const Text('Discard')),
        Tooltip(
          message: 'Next row with gaps (Ctrl+Enter)',
          child: OutlinedButton.icon(
            onPressed: () => context.read<SheetCubit>().nextGap(),
            icon: const Icon(Icons.skip_next),
            label: const Text('Next gap'),
          ),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Row actions',
          onSelected: (run) => run(),
          itemBuilder: (_) => [
            for (final (icon, label, hint, run) in <(IconData, String, String?, VoidCallback)>[
              (
                Icons.copy_all_outlined,
                'Duplicate as variant',
                'Shared fields (type, spin, stats ...) and parent #${d.parentId ?? d.id}',
                () => _newFrom(context, s.sheet!, d.id, NewRowMode.variant),
              ),
              (Icons.content_copy, 'Copy row', null, () => _newFrom(context, s.sheet!, d.id, NewRowMode.copy)),
              (Icons.delete_outline, 'Delete row', null, () => deleteRowsWithConfirm(context, s.sheet!, [d.id])),
            ])
              PopupMenuItem(
                value: run,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon),
                  title: Text(label),
                  subtitle: hint == null ? null : Text(hint),
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Row', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
                Icon(Icons.arrow_drop_down, color: cs.primary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Something about the row that can't be right, with the values that settle it. The button fills them in as if
/// they were typed: Apply (or another row) keeps them, Discard doesn't.
class _PointCard extends StatelessWidget {
  const _PointCard({required this.point, required this.state});

  final RowPoint point;
  final RowEditorState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cubit = context.read<RowEditorCubit>();
    final done = point.fix.isNotEmpty && point.fix.entries.every((e) => state.valueOf(e.key).trim() == e.value.trim());
    return Card(
      key: ValueKey('point-${point.code}'),
      color: cs.tertiaryContainer,
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(point.message, style: TextStyle(color: cs.onTertiaryContainer)),
            if (point.fix.isNotEmpty)
              done
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Filled in below. Apply to keep it.',
                        style: TextStyle(fontSize: 12, color: cs.onTertiaryContainer),
                      ),
                    )
                  : TextButton.icon(
                      onPressed: () => point.fix.forEach(cubit.edit),
                      icon: const Icon(Icons.auto_fix_high, size: 18),
                      label: Text(point.fixLabel ?? 'Fix'),
                    ),
          ],
        ),
      ),
    );
  }
}

Future<void> _newFrom(
  BuildContext context,
  String sheet,
  String id,
  NewRowMode mode,
) async {
  final sheetCubit = context.read<SheetCubit>();
  final newId = await addRowWithPrompt(
    context,
    sheet,
    mode: mode,
    copyFrom: id,
  );
  if (newId != null) sheetCubit.focus(newId);
}

class _ImageBox extends StatefulWidget {
  const _ImageBox({required this.state, this.field});

  final RowEditorState state;

  /// A second kind of picture (fullBodyImage ...); null = the row's main picture.
  final String? field;

  @override
  State<_ImageBox> createState() => _ImageBoxState();
}

class _ImageBoxState extends State<_ImageBox> {
  final _url = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Widget _pic(Uint8List? bytes, String label) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Container(
            height: 120,
            decoration: BoxDecoration(
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(8),
              color: cs.surfaceContainerLowest,
            ),
            alignment: Alignment.center,
            child: bytes == null
                ? Icon(Icons.image_not_supported_outlined, color: cs.outline)
                : Padding(
                    padding: const EdgeInsets.all(4),
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final field = widget.field;
    final cubit = context.read<RowEditorCubit>();
    final current = field == null ? s.detail?.image : s.detail?.extraImages[field];
    final pending = s.imageField == field ? s.newImage : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (field != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${_pictureTitle(field)} (optional)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            Row(
              children: [
                _pic(current, 'current'),
                if (pending != null) ...[const SizedBox(width: 8), _pic(pending, 'new')],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  key: ValueKey('pick-image-${field ?? 'main'}'),
                  onPressed: () => cubit.pickImage(field: field),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('File'),
                ),
                if (field == null)
                  OutlinedButton.icon(
                    onPressed: s.detail?.parentId == null
                        ? null
                        : cubit.useParentImage,
                    icon: const Icon(Icons.family_restroom, size: 18),
                    label: const Text('Parent image'),
                  ),
                if (pending != null)
                  FilledButton.icon(
                    key: ValueKey('put-image-${field ?? 'main'}'),
                    onPressed: s.saving ? null : () => cubit.putImage(),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Put on row'),
                  ),
                if (pending != null)
                  TextButton(
                    onPressed: cubit.clearNewImage,
                    child: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _url,
                    decoration: const InputDecoration(
                      hintText: 'Image URL',
                      suffixIcon: Tooltip(
                        message: 'Images are trimmed, fitted in 600 px + a 128 px copy, stored as WebP.',
                        child: Icon(Icons.info_outline, size: 18),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'Download and put on row',
                  onPressed: () {
                    final u = _url.text.trim();
                    if (u.isNotEmpty) cubit.putImage(url: u, field: field);
                  },
                  icon: const Icon(Icons.download),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
