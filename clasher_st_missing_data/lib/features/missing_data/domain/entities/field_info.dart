import 'package:equatable/equatable.dart';

/// What counts as missing: the ordinary columns, every column, or only what the Bey Arena needs.
enum GapScope { usual, optional, arena }

/// How a column is edited.
enum FieldKind {
  text,
  long,
  stat,
  flag,
  choice,
  number,
  integer,
  rating,
  part,
  abilities,

  /// Several of a list, comma-separated in the cell.
  choices,

  /// YYYY-MM-DD
  date,

  /// A web address.
  link,

  /// Ids of rows on another tab ([FieldInfo.sheet]), maybe in the other workbook.
  ref;

  static FieldKind of(Object? name) => values.firstWhere((k) => k.name == '$name', orElse: () => text);
}

/// Sections of the row editor, in the order they are shown.
enum FieldGroup {
  arena('Bey Arena'),
  refs('Linked to'),
  details('Details'),
  stats('Stats'),
  flags('Yes / no'),
  links('Variant of');

  const FieldGroup(this.title);
  final String title;

  static FieldGroup of(Object? name) => values.firstWhere((g) => g.name == '$name', orElse: () => details);
}

/// What the engine knows about one column.
class FieldInfo extends Equatable {
  const FieldInfo({
    required this.name,
    this.label,
    this.kind = FieldKind.text,
    this.group = FieldGroup.details,
    this.hint = '',
    this.unit = '',
    this.min,
    this.max,
    this.step,
    this.choices = const [],
    this.choiceLabels = const {},
    this.only,
    this.sheet,
    this.several = false,
    this.required = false,
    this.essential = false,
  });

  final String name;

  /// A readable name; null = the column name is shown.
  final String? label;
  final FieldKind kind;
  final FieldGroup group;
  final String hint;
  final String unit;
  final double? min;

  /// The highest number; for [FieldKind.choices] how many can be picked.
  final double? max;
  final double? step;
  final List<String> choices;

  /// How a choice reads ('fire' -> 'Fire power'); a choice without one is shown as it is.
  final Map<String, String> choiceLabels;

  /// 'original' or 'variant': the only rows this column is for; null = every row.
  final String? only;

  /// For [FieldKind.ref]: the tab the ids are on, and whether the cell takes several (comma-separated).
  final String? sheet;
  final bool several;

  String choiceLabel(String choice) => choiceLabels[choice] ?? choice;

  /// Whether a row uses this column: some are only for originals, some only for variants.
  bool suits({required bool variant}) => only == null || only == (variant ? 'variant' : 'original');

  /// The catalog needs it.
  final bool required;

  /// The Bey Arena needs it.
  final bool essential;

  @override
  List<Object?> get props =>
      [name, label, kind, group, hint, unit, min, max, step, choices, choiceLabels, only, sheet, several, required, essential];
}

/// A number an ability can be given (seconds, pull ...).
class AbilityParam extends Equatable {
  const AbilityParam({required this.name, required this.usual, this.min, this.max});

  final String name;
  final double usual;
  final double? min;
  final double? max;

  @override
  List<Object?> get props => [name, usual, min, max];
}

/// A whacky power a part can have in the Bey Arena.
class AbilityInfo extends Equatable {
  const AbilityInfo({
    required this.id,
    required this.name,
    this.description = '',
    this.parts = const [],
    this.params = const [],
  });

  final String id;
  final String name;
  final String description;

  /// blade / ratchet / bit
  final List<String> parts;
  final List<AbilityParam> params;

  @override
  List<Object?> get props => [id, name, description, parts, params];
}

class ArenaInfo extends Equatable {
  const ArenaInfo({this.abilities = const []});

  final List<AbilityInfo> abilities;

  @override
  List<Object?> get props => [abilities];
}
