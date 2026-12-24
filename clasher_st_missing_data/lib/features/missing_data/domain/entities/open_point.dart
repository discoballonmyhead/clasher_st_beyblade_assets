import 'package:equatable/equatable.dart';

/// One kind of thing to look at on a tab (variants without a label, two originals with the same name ...).
class OpenPoint extends Equatable {
  const OpenPoint({required this.code, required this.title, this.error = false, this.rows = 0, this.fixes = 0});

  final String code;
  final String title;

  /// Has to be fixed; otherwise it is only nice to have.
  final bool error;

  /// How many rows have it.
  final int rows;

  /// How many of them come with a suggestion.
  final int fixes;

  @override
  List<Object?> get props => [code, title, error, rows, fixes];
}

/// An open point of one row, with the values that settle it when the engine knows them.
class RowPoint extends Equatable {
  const RowPoint({required this.code, required this.message, this.error = false, this.fix = const {}, this.fixLabel});

  final String code;
  final String message;
  final bool error;

  /// Column -> value ('' = empty the cell).
  final Map<String, String> fix;
  final String? fixLabel;

  @override
  List<Object?> get props => [code, message, error, fix, fixLabel];
}

/// What moving the launchers, grips and stadiums out of Accessories did.
class GearMove extends Equatable {
  const GearMove({this.moved = const {}, this.left = 0});

  /// Tab -> rows that went there.
  final Map<String, int> moved;

  /// Rows that stayed in Accessories.
  final int left;

  int get total => moved.values.fold(0, (a, b) => a + b);

  @override
  List<Object?> get props => [moved, left];
}
