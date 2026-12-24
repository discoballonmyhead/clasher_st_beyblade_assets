import 'package:equatable/equatable.dart';

/// A value the engine can fill automatically, and why.
class FillProposal extends Equatable {
  const FillProposal({required this.row, required this.id, required this.field, required this.value, required this.source,
    this.name = '', this.replace = false, this.old});

  /// The row's name, when the engine sends it.
  final String name;

  /// A fix: replaces [old] (if it is still there) instead of only filling an empty cell.
  final bool replace;
  final Object? old;

  final int row;
  final String id;
  final String field;
  final Object? value;

  /// "parent #65", "same name: 2 other row(s) say so ...", "derive: ..."
  final String source;

  /// parent / same name / derive - for filtering in the preview.
  String get sourceKind => source.split(':').first.split(' #').first;

  @override
  List<Object?> get props => [row, id, field, value, source, name, replace, old];
}
