/// The deck formats the image supports and how each one spends the space.
/// Same look for all; only the canvas height and the row sizes change.
enum DeckExportFormat {
  /// Up to 3 beys (1080 × 1350, 4:5).
  three(rows: 3, reserve: 0, height: 450),

  /// 3 beys plus a reserve / substitute (1080 × 1620, 2:3).
  threePlusOne(rows: 3, reserve: 1, height: 540),

  /// 5 beys (1080 × 1920, 9:16).
  five(rows: 5, reserve: 0, height: 640);

  const DeckExportFormat({required this.rows, required this.reserve, required this.height});

  /// Main rows and reserve rows.
  final int rows;
  final int reserve;

  /// Logical canvas height at [width]; exported at ×3 (1080 px wide).
  final double height;

  static const double width = 360;
  static const double pixelRatio = 3;

  int get total => rows + reserve;

  /// 4 beys = 3 + 1 reserve, 5 = five, else three.
  static DeckExportFormat forCount(int n) => n >= 5
      ? five
      : n == 4
          ? threePlusOne
          : three;

  /// Header, footer and gaps; the rest goes to the rows (a reserve row is
  /// 80% of a main row).
  double get headerHeight => this == five ? 46 : 52;
  double get footerHeight => 34;
  double get gap => this == five ? 6 : 8;
  double get rowLabelHeight => this == five ? 13 : 15;

  double get mainRowHeight {
    final free = height - headerHeight - footerHeight - 20 - gap * (total - 1);
    final units = rows + 0.8 * reserve;
    return free / units;
  }

  double get reserveRowHeight => mainRowHeight * 0.8;
}
