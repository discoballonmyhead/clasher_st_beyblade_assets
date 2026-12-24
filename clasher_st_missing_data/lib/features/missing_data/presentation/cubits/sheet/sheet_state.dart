import 'package:equatable/equatable.dart';

import '../../../domain/entities/field_info.dart';
import '../../../domain/entities/open_point.dart';
import '../../../domain/entities/row.dart';
import '../../../domain/entities/sheet_analysis.dart';

class SheetState extends Equatable {
  const SheetState({
    this.sheet,
    this.analysis,
    this.rows = const [],
    this.total = 0,
    this.field,
    this.query = '',
    this.sort = RowSort.sheet,
    this.scope = GapScope.usual,
    this.loading = false,
    this.selected = const {},
    this.focusedId,
    this.error,
    this.generation,
    this.points = const [],
    this.point,
  });

  /// What to look at on the tab.
  final List<OpenPoint> points;

  /// Only rows with this kind of open point (its code).
  final String? point;

  OpenPoint? get openPoint => points.where((p) => p.code == point).firstOrNull;

  final String? sheet;
  final SheetAnalysis? analysis;
  final List<RowSummary> rows;
  final int total;

  /// Only rows missing this field (null = all rows).
  final String? field;
  final String query;
  final RowSort sort;

  /// Which columns count as missing.
  final GapScope scope;
  final bool loading;

  /// Row ids ticked for bulk actions (fill from wiki).
  final Set<String> selected;

  /// The row open in the editor.
  final String? focusedId;
  final String? error;

  /// Only this generation's rows in tabs that hold several (Products, Accessories ...); null = all.
  final String? generation;

  SheetState copyWith({
    String? sheet,
    SheetAnalysis? analysis,
    List<RowSummary>? rows,
    int? total,
    String? Function()? field,
    String? query,
    RowSort? sort,
    GapScope? scope,
    bool? loading,
    Set<String>? selected,
    String? Function()? focusedId,
    String? error,
    String? Function()? generation,
    List<OpenPoint>? points,
    String? Function()? point,
  }) =>
      SheetState(
        sheet: sheet ?? this.sheet,
        analysis: analysis ?? this.analysis,
        rows: rows ?? this.rows,
        total: total ?? this.total,
        field: field != null ? field() : this.field,
        query: query ?? this.query,
        sort: sort ?? this.sort,
        scope: scope ?? this.scope,
        loading: loading ?? this.loading,
        selected: selected ?? this.selected,
        focusedId: focusedId != null ? focusedId() : this.focusedId,
        error: error,
        generation: generation != null ? generation() : this.generation,
        points: points ?? this.points,
        point: point != null ? point() : this.point,
      );

  @override
  List<Object?> get props =>
      [sheet, analysis, rows, total, field, query, sort, scope, loading, selected, focusedId, error, generation, points, point];
}
