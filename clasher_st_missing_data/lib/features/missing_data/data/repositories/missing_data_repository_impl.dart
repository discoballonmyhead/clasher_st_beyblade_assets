import 'dart:typed_data';

import '../../../../core/bridge/engine_bridge.dart';
import '../../../../core/error/failure.dart';
import '../../domain/entities/field_info.dart';
import '../../domain/entities/combo_proposal.dart';
import '../../domain/entities/fill_proposal.dart';
import '../../domain/entities/open_point.dart';
import '../../domain/entities/row.dart';
import '../../domain/entities/row_lifecycle.dart';
import '../../domain/entities/sheet_analysis.dart';
import '../../domain/entities/structure.dart';
import '../../domain/entities/workbook.dart';
import '../../domain/repositories/missing_data_repository.dart';
import '../datasources/engine_data_source.dart';
import '../models/mappers.dart';

class MissingDataRepositoryImpl implements MissingDataRepository {
  MissingDataRepositoryImpl(this._ds);

  final EngineDataSource _ds;

  /// Every call goes through here: engine/IO errors become a [Failure] with a readable message.
  Future<Result<T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Ok(await body());
    } on EngineException catch (e) {
      return Err(Failure(_clean(e.message)));
    } catch (e) {
      return Err(Failure(_clean('$e')));
    }
  }

  static String _clean(String m) =>
      m.replaceFirst(RegExp(r'^(ValueError|RuntimeError|KeyError): '), '');

  @override
  Future<Result<WorkbookSummary>> open(String path) => _guard(() async {
    // A new engine, or one that stopped (crash, closed window), loads the workbook again: its recovery journal
    // then offers the unsaved edits back. A running one keeps its in-memory edits.
    final fresh = _ds.engines.activate(path) || !_ds.engines.bridge.isRunning;
    return workbookFromJson(fresh ? await _ds.open(path) : await _ds.summary());
  });

  @override
  Future<Result<void>> close(String path) => _guard(() => _ds.engines.close(path));

  @override
  Future<Result<WorkbookSummary>> summary() =>
      _guard(() async => workbookFromJson(await _ds.summary()));

  @override
  Future<Result<SheetAnalysis>> analyze(
    String sheet, {
    GapScope scope = GapScope.usual,
  }) => _guard(() async => analysisFromJson(await _ds.analyze(sheet, scope)));

  @override
  Future<Result<Map<String, FieldInfo>>> fieldInfo(String sheet) =>
      _guard(() async => fieldInfoFromJson(await _ds.fieldInfo(sheet)));

  @override
  Future<Result<ArenaInfo>> arenaInfo() => _guard(() async => arenaInfoFromJson(await _ds.arena()));

  @override
  Future<Result<int>> updateRows(
    String sheet,
    List<String> ids,
    Map<String, String> values, {
    bool onlyEmpty = false,
  }) => _guard(
    () async => ((await _ds.setMany(sheet, ids, values, onlyEmpty))['changed'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<RowsPage>> rows(
    String sheet, {
    String? field,
    String query = '',
    RowSort sort = RowSort.sheet,
    GapScope scope = GapScope.usual,
    String? generation,
    String? point,
  }) => _guard(
    () async => rowsPageFromJson(
      await _ds.rows(sheet, field, query, sort, scope, generation, point),
    ),
  );

  @override
  Future<Result<List<OpenPoint>>> openPoints(String sheet) =>
      _guard(() async => [for (final p in await _ds.points(sheet)) openPointFromJson(p)]);

  @override
  Future<Result<List<FillProposal>>> pointFixes(String sheet, String code) =>
      _guard(() async => [for (final p in await _ds.pointFixes(sheet, code)) proposalFromJson(p)]);

  @override
  Future<Result<GearMove>> moveGear() => _guard(() async => gearMoveFromJson(await _ds.moveGear()));

  @override
  Future<Result<RowsPage>> lookup(String sheet, {String query = ''}) =>
      _guard(() async => rowsPageFromJson(await _ds.lookup(sheet, query)));

  @override
  Future<Result<List<ComboProposal>>> comboProposals() =>
      _guard(() async => [for (final p in await _ds.comboProposals()) comboFromJson(p)]);

  @override
  Future<Result<int>> addCombos(List<ComboProposal> items, {bool contents = true}) => _guard(
    () async => ((await _ds.addCombos([for (final i in items) i.raw], contents))['added'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<RowDetail>> row(String sheet, String id) =>
      _guard(() async => rowDetailFromJson(await _ds.row(sheet, id)));

  @override
  Future<Result<int>> updateRow(
    String sheet,
    String id,
    Map<String, String> values,
  ) => _guard(
    () async =>
        ((await _ds.set(sheet, id, values))['changed'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<List<FillProposal>>> proposals(
    String sheet, {
    bool parent = true,
    bool siblings = true,
    bool derive = true,
    bool arena = false,
  }) => _guard(
    () async => [
      for (final p in await _ds.proposals(sheet, parent, siblings, derive, arena))
        proposalFromJson(p),
    ],
  );

  @override
  Future<Result<int>> applyProposals(String sheet, List<FillProposal> items) =>
      _guard(
        () async =>
            ((await _ds.apply(sheet, [
                          for (final p in items) proposalToJson(p),
                        ]))['filled']
                        as num? ??
                    0)
                .toInt(),
      );

  @override
  Future<Result<void>> setImage(String sheet, String id, Uint8List bytes, {String? field}) =>
      _guard(() => _ds.image(sheet, id, bytes, field: field));

  @override
  Future<Result<void>> setImageFromUrl(String sheet, String id, String url, {String? field}) =>
      _guard(() => _ds.imageUrl(sheet, id, url, field: field));

  @override
  Future<Result<Uint8List?>> parentImage(String sheet, String id) => _guard(
    () async => bytesFromBase64((await _ds.parentImage(sheet, id))['image']),
  );

  @override
  Future<Result<String?>> undo() =>
      _guard(() async => (await _ds.undo())['undone'] as String?);

  @override
  Future<Result<void>> save() => _guard(() => _ds.save());

  @override
  Future<Result<List<RecentEdit>>> recentEdits({int limit = 50}) => _guard(
    () async => [
      for (final e in await _ds.recent(limit)) recentEditFromJson(e),
    ],
  );

  @override
  Future<Result<int>> fillFromWiki(String sheet, List<String> ids) => _guard(
    () async => ((await _ds.wiki(sheet, ids))['pages'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<void>> stopWiki() => _guard(() => _ds.stopWiki());

  @override
  Future<Result<void>> addColumn({
    required List<String> sheets,
    required String name,
    bool optional = false,
    bool inherit = false,
    String? defaultValue,
    String note = '',
  }) => _guard(
    () => _ds.addColumn(
      sheets,
      name,
      optional,
      inherit,
      (defaultValue?.trim().isEmpty ?? true) ? null : defaultValue!.trim(),
      note,
    ),
  );

  @override
  Future<Result<String>> addRow(
    String sheet, {
    Map<String, String>? values,
    String? copyFrom,
    NewRowMode mode = NewRowMode.empty,
  }) => _guard(
    () async =>
        '${(await _ds.addRow(sheet, values, copyFrom, mode.name))['id']}',
  );

  @override
  Future<Result<List<ColumnInfo>>> columns(String sheet) => _guard(
    () async => [
      for (final c
          in ((await _ds.columns(sheet))['columns'] as List? ?? const []))
        columnFromJson(Map<String, dynamic>.from(c as Map)),
    ],
  );

  @override
  Future<Result<EditLogPage>> editLog({
    int limit = 500,
    String? sheet,
    String query = '',
  }) => _guard(
    () async => editLogFromJson(await _ds.editLog(limit, sheet, query)),
  );

  @override
  Future<Result<DeleteResult>> deleteRows(String sheet, List<String> ids) =>
      _guard(
        () async => deleteResultFromJson(await _ds.deleteRows(sheet, ids)),
      );

  @override
  Future<Result<List<DeletedRow>>> deletedRows() => _guard(
    () async => [for (final e in await _ds.deleted()) deletedRowFromJson(e)],
  );

  @override
  Future<Result<List<RestoredRow>>> restoreDeleted(List<String> keys) => _guard(
    () async => [
      for (final e in await _ds.undelete(keys)) restoredRowFromJson(e),
    ],
  );

  @override
  Future<Result<int>> purgeDeleted({List<String>? keys}) => _guard(
    () async => ((await _ds.purgeDeleted(keys))['purged'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<List<IdIssue>>> idCheck() => _guard(
    () async => [for (final e in await _ds.idCheck()) idIssueFromJson(e)],
  );

  @override
  Future<Result<RenumberResult>> renumber(String sheet) =>
      _guard(() async => renumberResultFromJson(await _ds.renumber(sheet)));

  @override
  Future<Result<int>> recoverUnsaved() => _guard(
    () async => ((await _ds.recover())['recovered'] as num? ?? 0).toInt(),
  );

  @override
  Future<Result<void>> discardUnsaved() => _guard(() => _ds.discardUnsaved());

  @override
  Stream<String> get logLines => _ds.log;
}
