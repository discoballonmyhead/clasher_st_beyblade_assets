import '../../../../core/error/failure.dart';
import '../entities/field_info.dart';
import '../entities/open_point.dart';
import '../entities/row.dart';
import '../entities/sheet_analysis.dart';
import '../repositories/missing_data_repository.dart';

class AnalyzeSheet {
  const AnalyzeSheet(this._repo);
  final MissingDataRepository _repo;
  Future<Result<SheetAnalysis>> call(String sheet, {GapScope scope = GapScope.usual}) =>
      _repo.analyze(sheet, scope: scope);
}

class ListRows {
  const ListRows(this._repo);
  final MissingDataRepository _repo;
  Future<Result<RowsPage>> call(String sheet,
          {String? field,
          String query = '',
          RowSort sort = RowSort.sheet,
          GapScope scope = GapScope.usual,
          String? generation,
          String? point}) =>
      _repo.rows(sheet,
          field: field, query: query, sort: sort, scope: scope, generation: generation, point: point);
}

/// What to look at on a tab (variants without a label, two originals with the same name ...).
class GetOpenPoints {
  const GetOpenPoints(this._repo);
  final MissingDataRepository _repo;
  Future<Result<List<OpenPoint>>> call(String sheet) => _repo.openPoints(sheet);
}

/// How each column of a tab is edited (dropdowns, sliders, units, sections).
class GetFieldInfo {
  const GetFieldInfo(this._repo);
  final MissingDataRepository _repo;
  Future<Result<Map<String, FieldInfo>>> call(String sheet) => _repo.fieldInfo(sheet);
}

/// The abilities a part can have in the Bey Arena.
class GetArenaInfo {
  const GetArenaInfo(this._repo);
  final MissingDataRepository _repo;
  Future<Result<ArenaInfo>> call() => _repo.arenaInfo();
}

/// Rows of any tab, also of the workbook next to this one, to pick an id from.
class LookupRows {
  const LookupRows(this._repo);
  final MissingDataRepository _repo;
  Future<Result<RowsPage>> call(String sheet, {String query = ''}) => _repo.lookup(sheet, query: query);
}
