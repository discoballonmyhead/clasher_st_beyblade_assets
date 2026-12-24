import 'dart:convert';
import 'dart:typed_data';

import '../../domain/entities/combo_proposal.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/entities/fill_proposal.dart';
import '../../domain/entities/open_point.dart';
import '../../domain/entities/row.dart';
import '../../domain/entities/row_lifecycle.dart';
import '../../domain/entities/sheet_analysis.dart';
import '../../domain/entities/structure.dart';
import '../../domain/entities/workbook.dart';

/// Engine JSON -> domain entities. Tolerant: missing keys get safe defaults.
typedef Json = Map<String, dynamic>;

String _s(Object? v) => v == null ? '' : '$v';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
DateTime? _date(Object? v) {
  final s = _s(v);
  if (s.isEmpty) return null;
  return DateTime.tryParse(
    s.contains('T') || s.contains('+') ? s : s.replaceFirst(' ', 'T'),
  );
}

WorkbookSummary workbookFromJson(Json j) => WorkbookSummary(
  path: _s(j['path']),
  kind: _s(j['kind']),
  sheets: [
    for (final s in (j['sheets'] as List? ?? const []))
      SheetInfo(
        name: _s((s as Json)['name']),
        rows: _i(s['rows']),
        rowsWithMissing: _i(s['rowsWithMissing']),
        hasImages: s['hasImages'] == true,
        generation: s['generation'] == null ? null : _s(s['generation']),
        generations: [for (final g in (s['generations'] as List? ?? const [])) '$g'],
        hobby: s['hobby'] == null ? null : _s(s['hobby']),
        json: s['json'] == null ? null : _s(s['json']),
        arenaMissing: s['arenaMissing'] == null ? null : _i(s['arenaMissing']),
        points: _i(s['points']),
        movable: _i(s['movable']),
        combos: s['combos'] == true,
      ),
  ],
  dirty: j['dirty'] == true,
  undoSteps: _i(j['undo']),
  lastSaved: j['lastSaved'] is num
      ? DateTime.fromMillisecondsSinceEpoch(
          ((j['lastSaved'] as num) * 1000).round(),
        )
      : null,
  logEntries: _i(j['logEntries']),
  customColumns: _i(j['customColumns']),
  addedColumns: [
    for (final c in (j['addedColumns'] as List? ?? const [])) _s(c),
  ],
  unsavedEntries: _i((j['unsavedFromLastTime'] as Map?)?['entries']),
  unsavedLast: _date((j['unsavedFromLastTime'] as Map?)?['last']),
);

SheetAnalysis analysisFromJson(Json j) => SheetAnalysis(
  sheet: _s(j['sheet']),
  total: _i(j['total']),
  fields: [
    for (final f in (j['fields'] as List? ?? const []))
      FieldGap(
        field: _s((f as Json)['field']),
        missing: _i(f['missing']),
        ids: [for (final id in (f['ids'] as List? ?? const [])) _s(id)],
        never: f['never'] == true,
        custom: f['custom'] == true,
      ),
  ],
);

RowSummary rowSummaryFromJson(Json j) => RowSummary(
  row: _i(j['row']),
  id: _s(j['id']),
  name: _s(j['name']),
  code: _s(j['code']),
  edition: _s(j['edition']),
  updatedAt: _date(j['updatedAt']),
  missing: [for (final m in (j['missing'] as List? ?? const [])) _s(m)],
  hasImage: j['hasImage'] == true,
);

RowsPage rowsPageFromJson(Json j) => RowsPage(
  total: _i(j['total']),
  rows: [
    for (final r in (j['rows'] as List? ?? const []))
      rowSummaryFromJson(r as Json),
  ],
);

Uint8List? bytesFromBase64(Object? v) =>
    v is String && v.isNotEmpty ? base64Decode(v) : null;

RowDetail rowDetailFromJson(Json j) => RowDetail(
  row: _i(j['row']),
  id: _s(j['id']),
  parentId: j['parentId'] == null ? null : _s(j['parentId']),
  updatedAt: _date(j['updatedAt']),
  fields: [for (final f in (j['fields'] as List? ?? const [])) _s(f)],
  values: Map<String, Object?>.from(j['values'] as Map? ?? const {}),
  missing: [for (final m in (j['missing'] as List? ?? const [])) _s(m)],
  image: bytesFromBase64(j['image']),
  extraImages: {
    for (final e in (j['extraImages'] as List? ?? const []))
      if (e is Map) '${e['field']}': bytesFromBase64(e['image']),
  },
  customFields: [
    for (final f in (j['customFields'] as List? ?? const [])) _s(f),
  ],
  arenaMissing: _strings(j['arenaMissing']),
  arenaPick: _opt(j['arenaPick']),
  linkNames: {
    for (final e in (j['linkNames'] as Map? ?? const {}).entries)
      if (e.value != null) '${e.key}': '${e.value}',
  },
  points: [
    for (final p in (j['points'] as List? ?? const []))
      if (p is Map)
        RowPoint(
          code: _s(p['code']),
          message: _s(p['message']),
          error: p['error'] == true,
          fix: {for (final e in (p['fix'] as Map? ?? const {}).entries) '${e.key}': _s(e.value)},
          fixLabel: _opt(p['fixLabel']),
        ),
  ],
  gamePicks: {
    for (final e in (j['gamePicks'] as Map? ?? const {}).entries)
      if (e.value != null) '${e.key}': '${e.value}',
  },
);

OpenPoint openPointFromJson(Json j) => OpenPoint(
  code: _s(j['code']),
  title: _s(j['title']),
  error: j['error'] == true,
  rows: _i(j['rows']),
  fixes: _i(j['fixes']),
);

GearMove gearMoveFromJson(Json j) => GearMove(
  moved: {for (final e in (j['moved'] as Map? ?? const {}).entries) '${e.key}': _i(e.value)},
  left: (j['left'] as List? ?? const []).length,
);

ComboProposal comboFromJson(Json j) => ComboProposal(
  product: _s(j['product']),
  productId: _s(j['productID']),
  name: _s(j['name']),
  parts: [for (final p in (j['partNames'] as Map? ?? const {}).values) '$p'],
  sure: j['sure'] == true,
  why: _strings(j['why']),
  missing: _strings(j['missing']),
  raw: j,
);

double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

Map<String, FieldInfo> fieldInfoFromJson(Json j) => {
  for (final e in (j['fields'] as Map? ?? const {}).entries)
    if (e.value is Map)
      '${e.key}': FieldInfo(
        name: '${e.key}',
        label: _opt((e.value as Map)['label']),
        kind: FieldKind.of(e.value['kind']),
        group: FieldGroup.of(e.value['group']),
        hint: _s(e.value['hint']),
        unit: _s(e.value['unit']),
        min: _d(e.value['min']),
        max: _d(e.value['max']),
        step: _d(e.value['step']),
        choices: _strings(e.value['choices']),
        choiceLabels: {for (final c in (e.value['choiceLabels'] as Map? ?? const {}).entries) '${c.key}': '${c.value}'},
        only: _opt(e.value['on']),
        sheet: _opt(e.value['sheet']),
        several: e.value['several'] == true,
        required: e.value['required'] == true,
        essential: e.value['essential'] == true,
      ),
};

ArenaInfo arenaInfoFromJson(Json j) => ArenaInfo(
  abilities: [
    for (final a in (j['abilities'] as List? ?? const []))
      if (a is Map)
        AbilityInfo(
          id: _s(a['id']),
          name: _s(a['name']),
          description: _s(a['description']),
          parts: _strings(a['for']),
          params: [
            for (final p in (a['params'] as List? ?? const []))
              if (p is Map)
                AbilityParam(name: _s(p['name']), usual: _d(p['usual']) ?? 0, min: _d(p['min']), max: _d(p['max'])),
          ],
        ),
  ],
);

FillProposal proposalFromJson(Json j) => FillProposal(
  row: _i(j['row']),
  id: _s(j['id']),
  field: _s(j['field']),
  value: j['value'],
  source: _s(j['source']),
  name: _s(j['name']),
  replace: j['replace'] == true,
  old: j['old'],
);

/// id and source go along so the change log says where each value came from.
Json proposalToJson(FillProposal p) => {
  'row': p.row,
  'id': p.id,
  'field': p.field,
  'value': p.value,
  'source': p.source,
  if (p.replace) ...{'replace': true, 'old': p.old},
};

ColumnInfo columnFromJson(Json j) => ColumnInfo(
  name: _s(j['name']),
  custom: j['custom'] == true,
  optional: j['optional'] == true,
  inherit: j['inherit'] == true,
  note: _s(j['note']),
  isImage: j['image'] == true,
  isId: j['id'] == true,
);

String? _opt(Object? v) => v == null || '$v'.isEmpty ? null : '$v';

EditLogEntry editLogEntryFromJson(Json j) => EditLogEntry(
  at: _date(j['at']),
  source: _s(j['source']),
  action: _s(j['action']),
  sheet: _s(j['sheet']),
  rowId: _opt(j['rowId']),
  field: _opt(j['field']),
  oldValue: _opt(j['oldValue']),
  newValue: _opt(j['newValue']),
  note: _opt(j['note']),
);

EditLogPage editLogFromJson(Json j) => EditLogPage(
  total: _i(j['total']),
  entries: [
    for (final e in (j['entries'] as List? ?? const []))
      editLogEntryFromJson(e as Json),
  ],
);

RecentEdit recentEditFromJson(Json j) => RecentEdit(
  sheet: _s(j['sheet']),
  id: _s(j['id']),
  name: _s(j['name']),
  updatedAt: _date(j['updatedAt']),
);

List<String> _strings(Object? v) => [
  for (final x in (v as List? ?? const [])) '$x',
];

DeletedRow deletedRowFromJson(Json j) => DeletedRow(
  key: _s(j['key']),
  sheet: _s(j['sheet']),
  rowId: _s(j['rowId']),
  name: _s(j['name']),
  deletedAt: _date(j['deletedAt']),
  source: _s(j['source']),
  hasImage: j['hasImage'] == true,
);

DeleteResult deleteResultFromJson(Json j) => DeleteResult(
  deleted: _strings(j['deleted']),
  orphans: _strings(j['orphans']),
);

RestoredRow restoredRowFromJson(Json j) =>
    RestoredRow(sheet: _s(j['sheet']), id: _s(j['id']), oldId: _s(j['oldId']));

IdIssue idIssueFromJson(Json j) => IdIssue(
  sheet: _s(j['sheet']),
  rows: _i(j['rows']),
  max: _i(j['max']),
  gaps: _strings(j['gaps']),
  gapCount: _i(j['gapCount']),
  duplicates: _strings(j['duplicates']),
  nonNumeric: _i(j['nonNumeric']),
  released: _i(j['released']),
  fingerprint: _s(j['fingerprint']),
);

RenumberResult renumberResultFromJson(Json j) => RenumberResult(
  sheet: _s(j['sheet']),
  changed: _i(j['changed']),
  references: {
    for (final e in (j['references'] as Map? ?? const {}).entries)
      '${e.key}': _i(e.value),
  },
  cleared: {
    for (final e in (j['cleared'] as Map? ?? const {}).entries)
      '${e.key}': _strings(e.value),
  },
  pendingFiles: _strings(j['pendingFiles']),
);
