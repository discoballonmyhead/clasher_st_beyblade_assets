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
  abilities;

  static FieldKind of(Object? name) => values.firstWhere((k) => k.name == '$name', orElse: () => text);
}

/// Sections of the row editor, in the order they are shown.
enum FieldGroup {
  arena('Bey Arena'),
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
  final double? max;
  final double? step;
  final List<String> choices;

  /// The catalog needs it.
  final bool required;

  /// The Bey Arena needs it.
  final bool essential;

  @override
  List<Object?> get props =>
      [name, label, kind, group, hint, unit, min, max, step, choices, required, essential];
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
