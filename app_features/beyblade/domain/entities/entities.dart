import 'dart:convert';

import 'package:equatable/equatable.dart';

// Consolidated domain entities — one file on request. Sectioned with
// banners. Comments kept minimal by request; see prior turns in this
// project's history for the fuller reasoning behind each design choice.

// ── SPIN DIRECTION ──────────────────────────────────────────────
enum SpinDirection {
  left,
  right,
  unknown;

  static SpinDirection parse(dynamic raw) {
    if (raw == null) return SpinDirection.unknown;
    final s = raw.toString().trim().toLowerCase();
    if (s == 'left' || s == 'l') return SpinDirection.left;
    if (s == 'right' || s == 'r') return SpinDirection.right;
    return SpinDirection.unknown;
  }
}

// ── WBO LEGALITY ────────────────────────────────────────────────
enum WboLegality {
  legal,
  illegal,
  unknown;

  static WboLegality parse(dynamic raw) {
    if (raw == null) return WboLegality.unknown;
    final s = raw.toString().trim().toLowerCase();
    if (s.isEmpty) return WboLegality.unknown;
    if (s == 'true' || s == '1' || s == 'yes' || s == 'legal') {
      return WboLegality.legal;
    }

    if (s == 'false' || s == '0' || s == 'no' || s == 'illegal') {
      return WboLegality.illegal;
    }

    return WboLegality.unknown;
  }
}

// ── BEYBLADE ARCHETYPE ──────────────────────────────────────────
/// Shared vocabulary across every `type`/`movementStyle` column
/// (Blade.archetype, Bit.movementStyle, and the over/metal/main/assist
/// blade `type` columns — all Beyblade X part-type columns use the same
/// attack/defense/stamina/balance set).
enum BeybladeArchetype {
  attack,
  defense,
  stamina,
  balance,
  unknown;

  static BeybladeArchetype parse(dynamic raw) {
    if (raw == null) return BeybladeArchetype.unknown;
    final s = raw.toString().trim().toLowerCase();
    return switch (s) {
      'attack' || 'a' => BeybladeArchetype.attack,
      'defense' || 'd' => BeybladeArchetype.defense,
      'stamina' || 's' => BeybladeArchetype.stamina,
      'balance' || 'b' => BeybladeArchetype.balance,
      _ => BeybladeArchetype.unknown,
    };
  }
}

// ── STATS ───────────────────────────────────────────────────────
/// The six stats every Beyblade X part reports (blank in the sheet = 0).
/// Weight is not a stat here: it is [BeybladePart.mass], shown on its own.
/// The order is the order of the radar's axes, clockwise from the top.
enum StatKey {
  attack,
  defense,
  stamina,
  height,
  dash,
  burstResistance;

  /// The packaged JSON column.
  String get column => switch (this) {
        StatKey.attack => 'attack',
        StatKey.defense => 'defense',
        StatKey.stamina => 'stamina',
        StatKey.height => 'height',
        StatKey.dash => 'dash',
        StatKey.burstResistance => 'burstRes',
      };

  String get label => switch (this) {
        StatKey.attack => 'Attack',
        StatKey.defense => 'Defense',
        StatKey.stamina => 'Stamina',
        StatKey.height => 'Height',
        StatKey.dash => 'Dash',
        StatKey.burstResistance => 'Burst Resistance',
      };

  /// For a graph's axis: [label], with Burst Resistance shortened.
  String get axisLabel =>
      this == StatKey.burstResistance ? 'Burst Res.' : label;

  /// Three letters, for the radar's axes and tight rows.
  String get shortLabel => switch (this) {
        StatKey.attack => 'ATK',
        StatKey.defense => 'DEF',
        StatKey.stamina => 'STA',
        StatKey.height => 'HGT',
        StatKey.dash => 'DSH',
        StatKey.burstResistance => 'BUR',
      };
}

/// How a stat holds its number(s).
enum StatMode {
  /// One number.
  single,

  /// Changes during the battle: from [StatValue.first] to [StatValue.second]
  /// (a gimmick). Stored as "25/55"; the row's `dynamicStat` flag is 1.
  dynamic,

  /// The part switches between two modes: [StatValue.first] in one,
  /// [StatValue.second] in the other. Stored as "25-55"; the row's `twoStat`
  /// flag is 1.
  dualMode,
}

/// One stat: a number, a dynamic pair or a dual-mode pair -- or nothing at
/// all ([none], which reads as 0 everywhere a number is needed).
class StatValue extends Equatable {
  const StatValue._(this.mode, this.first, this.second);

  /// Blank in the sheet. [value] is 0.
  static const StatValue none = StatValue._(StatMode.single, null, null);

  factory StatValue.single(double value) =>
      StatValue._(StatMode.single, value, null);

  /// Changes mid-battle from [from] to [to] ("25/55").
  factory StatValue.dynamic(double from, double to) =>
      StatValue._(StatMode.dynamic, from, to);

  /// One number per mode ("25-55").
  factory StatValue.dualMode(double a, double b) =>
      StatValue._(StatMode.dualMode, a, b);

  final StatMode mode;

  /// The only number, the starting number (dynamic) or the first mode's.
  final double? first;

  /// The ending number (dynamic) or the second mode's; null for one number.
  final double? second;

  bool get isProvided => first != null;
  bool get hasTwo => second != null;
  bool get isDynamic => hasTwo && mode == StatMode.dynamic;
  bool get isDualMode => hasTwo && mode == StatMode.dualMode;

  /// The number to plot when only one is wanted: [first], 0 when blank.
  double get value => first ?? 0;

  /// The second number, or [value] when there is only one.
  double get secondValue => second ?? value;

  double get low => hasTwo ? (first! < second! ? first! : second!) : value;
  double get high => hasTwo ? (first! > second! ? first! : second!) : value;
  double get average => hasTwo ? (first! + second!) / 2 : value;

  List<double> get values =>
      isProvided ? [first!, if (second != null) second!] : const [];

  static String _n(double v, [int fractionDigits = 1]) => v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(fractionDigits);

  /// "55", "25 › 55" (dynamic) or "25 | 55" (dual mode); [blank] when blank.
  /// (› rather than → : every font the app may use has it.)
  String format({int fractionDigits = 1, String blank = '—'}) {
    if (!isProvided) return blank;
    final a = _n(first!, fractionDigits);
    if (!hasTwo) return a;
    final b = _n(second!, fractionDigits);
    return mode == StatMode.dynamic ? '$a › $b' : '$a | $b';
  }

  /// Plain-words explanation of a two-number stat, for tooltips and popups.
  String? get explanation {
    if (!hasTwo) return null;
    final a = _n(first!), b = _n(second!);
    return mode == StatMode.dynamic
        ? 'Changes during the battle: starts at $a and becomes $b.'
        : 'Two modes: $a in one, $b in the other.';
  }

  /// Adds two stats for a combo. Blank counts as 0; a pair stays a pair
  /// (first + first, second + second), keeping whichever two-number mode it
  /// had (dual mode wins when two parts disagree).
  StatValue operator +(StatValue other) {
    if (!isProvided && !other.isProvided) return none;
    if (!hasTwo && !other.hasTwo) return StatValue.single(value + other.value);
    final mode =
        isDualMode || other.isDualMode ? StatMode.dualMode : StatMode.dynamic;
    return StatValue._(
        mode, value + other.value, secondValue + other.secondValue);
  }

  /// Reads a stat cell. Two numbers are dynamic or dual mode: the row's flags
  /// decide when exactly one is set, otherwise the delimiter does ("/", ">",
  /// "→" dynamic; "-" dual mode). Unreadable text is [none].
  static StatValue parse(dynamic raw,
      {bool dynamicFlag = false, bool dualModeFlag = false}) {
    if (raw == null || raw is bool) return none;
    if (raw is num) return StatValue.single(raw.toDouble());
    final s = raw.toString().trim();
    if (s.isEmpty) return none;
    final one = double.tryParse(s);
    if (one != null) return StatValue.single(one);
    final m = _pair.firstMatch(s);
    if (m == null) return none;
    final a = double.parse(m.group(1)!), b = double.parse(m.group(3)!);
    final byDelimiter = _dualDelimiters.contains(m.group(2)!.trim())
        ? StatMode.dualMode
        : StatMode.dynamic;
    final mode = dynamicFlag != dualModeFlag
        ? (dynamicFlag ? StatMode.dynamic : StatMode.dualMode)
        : byDelimiter;
    return StatValue._(mode, a, b);
  }

  static final _pair = RegExp(
      r'^\s*(\d+(?:\.\d+)?)\s*(/|>|→|›|->|=>|»|-|–|—|~)\s*(\d+(?:\.\d+)?)\s*$');
  static const _dualDelimiters = {'-', '–', '—', '~'};

  @override
  List<Object?> get props => [mode, first, second];

  @override
  String toString() => 'StatValue(${format()})';
}

/// Kept so older call sites compile; use [StatValue].
@Deprecated('Use StatValue')
typedef StatSpread = StatValue;

/// A part's (or a combo's) six stats.
class StatBlock extends Equatable {
  const StatBlock(Map<StatKey, StatValue> values) : _values = values;
  const StatBlock.empty() : _values = const {};

  /// Reads the six stat columns and the two flags of a packaged row.
  factory StatBlock.fromRow(dynamic Function(String column) read,
      {bool dynamicFlag = false, bool dualModeFlag = false}) {
    return StatBlock({
      for (final k in StatKey.values)
        k: StatValue.parse(read(k.column),
            dynamicFlag: dynamicFlag, dualModeFlag: dualModeFlag),
    });
  }

  final Map<StatKey, StatValue> _values;

  StatValue operator [](StatKey key) => _values[key] ?? StatValue.none;

  /// The plotted number of [key], 0 when blank.
  double value(StatKey key) => this[key].value;

  StatBlock copyWithStat(StatKey key, StatValue value) {
    final next = Map<StatKey, StatValue>.from(_values);
    next[key] = value;
    return StatBlock(next);
  }

  /// Key-by-key [combine] over any number of blocks (blank sides are
  /// [StatValue.none]).
  static StatBlock combineAll(Iterable<StatBlock> blocks,
      StatValue Function(StatValue a, StatValue b) combine) {
    var result = const StatBlock.empty();
    for (final block in blocks) {
      result = StatBlock({
        for (final key in StatKey.values) key: combine(result[key], block[key]),
      });
    }
    return result;
  }

  /// A combo's stats: every part's stats added up (blank = 0).
  static StatBlock sum(Iterable<StatBlock> blocks) =>
      combineAll(blocks, (a, b) => a + b);

  Iterable<StatKey> get providedKeys =>
      StatKey.values.where((k) => this[k].isProvided);

  bool get isEmpty => providedKeys.isEmpty;
  bool get hasDynamic => StatKey.values.any((k) => this[k].isDynamic);
  bool get hasDualMode => StatKey.values.any((k) => this[k].isDualMode);
  bool get hasTwo => hasDynamic || hasDualMode;

  /// Every stat's first number (single values stay): the start of the battle,
  /// or the first mode.
  StatBlock get firstOnly => StatBlock({
        for (final k in StatKey.values)
          k: this[k].isProvided
              ? StatValue.single(this[k].value)
              : StatValue.none,
      });

  /// Every stat's second number (single values stay): the end of the battle,
  /// or the second mode.
  StatBlock get secondOnly => StatBlock({
        for (final k in StatKey.values)
          k: this[k].isProvided
              ? StatValue.single(this[k].secondValue)
              : StatValue.none,
      });

  /// The highest number on any axis (both numbers of a pair count).
  double get peak => StatKey.values
      .map((k) => this[k].high)
      .fold(0.0, (a, b) => a > b ? a : b);

  @override
  List<Object?> get props => [
        for (final k in StatKey.values) this[k],
      ];
}

// ── BEYBLADE PART (base) ────────────────────────────────────────
/// Fields every physical part shares. [stats] and [isIncomplete] are
/// abstract so any code holding a plain [BeybladePart] — search results,
/// the stats calculator, a legality badge — can read them without a type
/// switch. Parts with no real stat columns (LockChip) just report
/// [StatBlock.empty].
abstract class BeybladePart extends Equatable {
  const BeybladePart({
    required this.dataId,
    this.parentPartId,
    this.variantLabel,
    required this.manufacturer,
    required this.hobbyName,
    required this.hobbyGeneration,
    required this.code,
    required this.name,
    this.edition,
    this.imageUrl,
    this.imageHash,
    this.minifiedImageUrl,
    this.minifiedImageHash,
    this.model3dUrl,
    this.model3dHash,
    this.bladerIds = const [],
    this.credits,
    this.description,
    required this.mass,
    required this.legality,
    required this.isIncomplete,
  });

  final String dataId;

  /// Null means this row IS the original -- the "element" in the
  /// element/isotope model. Non-null points at another row's dataId
  /// (within this same part type's collection) that this one is a
  /// variant of -- a different color, a Hasbro release, a reprint.
  final String? parentPartId;

  /// Pure display text describing what makes a variant different (e.g.
  /// "Gold Edition") -- not the relationship itself, parentPartId is.
  /// Null on an original.
  final String? variantLabel;

  /// "Takara-Tomy" or "Hasbro". Always set, on originals and variants alike.
  final String manufacturer;

  /// The overall franchise ("Beyblade") and the specific era/line within
  /// it ("X", "Burst", "Metal Fight") -- plain categorical fields, not a
  /// separate lookup entity.
  final String hobbyName;
  final String hobbyGeneration;

  final String code;
  final String name;
  final String? edition;

  final String? imageUrl;

  /// Short content hash of the image file at packaging time -- lets a
  /// consumer detect "this specific image actually changed" without
  /// comparing bytes, purely for download/cache decisions.
  final String? imageHash;

  /// A smaller, more compressed rendering of the same image, generated
  /// alongside the full one -- meant for list/thumbnail views where full
  /// resolution is wasted space. Same hash-tracking idea as imageUrl/imageHash.
  final String? minifiedImageUrl;
  final String? minifiedImageHash;

  /// Optional 3D model of the part: an https URL to a .glb file (served from the CDN like the images, or any
  /// https link the data team entered). Null when there's no model. [model3dHash] changes when the file
  /// changes, for cache decisions -- null for an external link.
  final String? model3dUrl;
  final String? model3dHash;
  bool get has3dModel => model3dUrl != null;

  /// The bladers (characters) who use this part in the show, as ids into the bladers sheet (see [Blader]).
  /// Mostly blades and lock chips; empty when nobody is linked. Resolve them with
  /// BeybladeDataRepo.getBladersForPart.
  final List<String> bladerIds;

  /// Who contributed this part's data or pictures (free text from the sheet's `credits` column, e.g.
  /// "@kai_photos (picture)"). Null when nobody is credited. Shown on the detail page.
  final String? credits;

  /// A short description of the part (sheet column `description`; the
  /// scraper takes it from the wiki page's lead paragraph). Null when unknown.
  final String? description;

  final double mass;
  final WboLegality legality;

  /// Sheet's `incompleteData` column — true means this row's data isn't
  /// fully verified yet. Surfaced in the UI as a caution marker, not
  /// hidden or excluded.
  final bool isIncomplete;

  StatBlock get stats;

  /// A stat changes during the battle ("25/55", flag `dynamicStat`).
  bool get isDynamicStat => stats.hasDynamic;

  /// A stat has two modes ("25-55", flag `twoStat`).
  bool get isDualMode => stats.hasDualMode;

  List<Object?> get baseProps => [
        dataId,
        parentPartId,
        variantLabel,
        manufacturer,
        hobbyName,
        hobbyGeneration,
        code,
        name,
        edition,
        imageUrl,
        imageHash,
        minifiedImageUrl,
        minifiedImageHash,
        model3dUrl,
        model3dHash,
        bladerIds,
        credits,
        description,
        mass,
        legality,
        isIncomplete,
      ];
}

// ── BLADE (unibody) ──────────────────────────────────────────────
class Blade extends BeybladePart {
  const Blade({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required this.archetype,
    required this.spinDirection,
    required this.stats,
    required this.hasIntegratedRatchet,
    this.requiresSimpleRatchet = false,
    this.diameterMm,
    this.contactPoints,
    this.unbalance,
    this.recoil,
    this.splitMode,
    this.splitTopDataId,
    this.splitBottomDataId,
    this.abilities,
  });

  final BeybladeArchetype archetype;
  final SpinDirection spinDirection;
  @override
  final StatBlock stats;
  final bool hasIntegratedRatchet;

  /// Only fits a simple ratchet ([Ratchet.isSimple]): the builder and the
  /// randomizer offer nothing else. Sheet column `requiresSimpleRatchet`.
  final bool requiresSimpleRatchet;

  // Bey Arena feel columns (blank = unknown). Ratings are 0-10.

  /// Widest point in mm (sheet `diameterMm`).
  final double? diameterMm;

  /// Main striking edges (sheet `contactPoints`).
  final int? contactPoints;

  /// How lopsided the blade is, 0-10 (sheet `unbalance`).
  final double? unbalance;

  /// How hard it bounces itself back on a hit, 0-10 (sheet `recoil`).
  final double? recoil;

  /// `topBottom` for blades that come apart, e.g. Bullet Griffon (sheet
  /// `splitMode`), with the halves' dataIDs (`splitTopDataId`,
  /// `splitBottomDataId`).
  final String? splitMode;
  final String? splitTopDataId;
  final String? splitBottomDataId;

  /// Bey Arena abilities (sheet `abilities`): ids with optional numbers, e.g.
  /// `harden; magnet(seconds=3)`. `none` = no ability, blank = not filled in.
  final String? abilities;

  @override
  List<Object?> get props => [
        ...baseProps,
        archetype,
        spinDirection,
        stats,
        hasIntegratedRatchet,
        requiresSimpleRatchet,
        diameterMm,
        contactPoints,
        unbalance,
        recoil,
        splitMode,
        splitTopDataId,
        splitBottomDataId,
        abilities,
      ];
}

// ── RATCHET ─────────────────────────────────────────────────────
class Ratchet extends BeybladePart {
  const Ratchet({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    this.protrusions,
    this.heightMm,
    required this.stats,
    this.isSimple = false,
    this.unbalance,
    this.diameterMm,
    this.abilities,
  });

  final int? protrusions;
  final double? heightMm;
  @override
  final StatBlock stats;

  /// A simple ratchet: the only kind a blade / assist blade with
  /// `requiresSimpleRatchet` accepts. Sheet column `simpleRatchet`.
  final bool isSimple;

  /// Bey Arena: how much it shifts the bey's weight off-centre, 0-10
  /// (sheet `unbalance`), and its widest point in mm (`diameterMm`).
  final double? unbalance;
  final double? diameterMm;

  /// Bey Arena abilities (sheet `abilities`): ids with optional numbers, e.g.
  /// `harden; magnet(seconds=3)`. `none` = no ability, blank = not filled in.
  final String? abilities;

  @override
  List<Object?> get props => [
        ...baseProps,
        protrusions,
        heightMm,
        stats,
        isSimple,
        unbalance,
        diameterMm,
        abilities,
      ];
}

// ── BIT ─────────────────────────────────────────────────────────
class Bit extends BeybladePart {
  const Bit({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    required this.baseName,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required this.movementStyle,
    required this.stats,
    required this.isTwoStat,
    required this.hasIntegratedRatchet,
    this.tipShape,
    this.tipWidthMm,
    this.tipFriction,
    this.aggression,
    this.unbalance,
    this.orbitRadius,
    this.abilities,
  });

  final String baseName;
  final BeybladeArchetype movementStyle;
  @override
  final StatBlock stats;
  final bool isTwoStat;
  final bool hasIntegratedRatchet;

  // Bey Arena movement columns (blank = unknown). Ratings are 0-10.

  /// flat, rush, point, taper, needle, ball, orb, gear, rubber, hexa
  /// (sheet `tipShape`), and the tip's width in mm (`tipWidthMm`).
  final String? tipShape;
  final double? tipWidthMm;

  /// Floor grip (sheet `friction`).
  final double? tipFriction;

  /// How often it swings out to the rail (sheet `aggression`).
  final double? aggression;

  /// How erratic the movement is (sheet `unbalance`).
  final double? unbalance;

  /// Where it settles in the bowl, 0 centre to 10 rail (sheet `orbitRadius`).
  final double? orbitRadius;

  /// Bey Arena abilities (sheet `abilities`): ids with optional numbers, e.g.
  /// `harden; magnet(seconds=3)`. `none` = no ability, blank = not filled in.
  final String? abilities;

  @override
  List<Object?> get props => [
        ...baseProps,
        baseName,
        movementStyle,
        stats,
        isTwoStat,
        hasIntegratedRatchet,
        tipShape,
        tipWidthMm,
        tipFriction,
        aggression,
        unbalance,
        orbitRadius,
        abilities,
      ];
}

// ── LOCK CHIP ───────────────────────────────────────────────────
/// No stat columns on this sheet — [stats] is always empty. Sits at the
/// top of a separated build, above whichever [BladeCore] was chosen.
class LockChip extends BeybladePart {
  const LockChip({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
  });

  @override
  StatBlock get stats => const StatBlock.empty();

  @override
  List<Object?> get props => baseProps;
}

/// Shared shape for OverBlade/MetalBlade/MainBlade/AssistBlade — same
/// columns (type, spinDir, mass, attack/defense/stamina), kept as
/// separate classes rather than one parameterized type so call sites
/// stay type-safe about which slot a value came from.
abstract class _TypedStatPart extends BeybladePart {
  const _TypedStatPart({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required this.type,
    required this.spinDirection,
    required this.stats,
  });

  final BeybladeArchetype type;
  final SpinDirection spinDirection;
  @override
  final StatBlock stats;

  List<Object?> get typedProps => [...baseProps, type, spinDirection, stats];
}

// ── OVER BLADE ──────────────────────────────────────────────────
/// Paired with [MetalBlade] as one alternative for the middle of a
/// separated build — mutually exclusive with [MainBlade], never both.
class OverBlade extends _TypedStatPart {
  const OverBlade({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required super.type,
    required super.spinDirection,
    required super.stats,
  });

  @override
  List<Object?> get props => typedProps;
}

// ── METAL BLADE ─────────────────────────────────────────────────
class MetalBlade extends _TypedStatPart {
  const MetalBlade({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required super.type,
    required super.spinDirection,
    required super.stats,
  });

  @override
  List<Object?> get props => typedProps;
}

// ── MAIN BLADE ──────────────────────────────────────────────────
/// The other alternative for the middle of a separated build — mutually
/// exclusive with OverBlade+MetalBlade. See [BladeCore].
class MainBlade extends _TypedStatPart {
  const MainBlade({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required super.type,
    required super.spinDirection,
    required super.stats,
  });

  @override
  List<Object?> get props => typedProps;
}

// ── ASSIST BLADE ────────────────────────────────────────────────
/// Always present in a separated build regardless of which [BladeCore]
/// was chosen — sits below the core, above the ratchet.
class AssistBlade extends _TypedStatPart {
  const AssistBlade({
    required super.dataId,
    super.parentPartId,
    super.variantLabel,
    required super.manufacturer,
    required super.hobbyName,
    required super.hobbyGeneration,
    required super.code,
    required super.name,
    super.edition,
    super.imageUrl,
    super.imageHash,
    super.minifiedImageUrl,
    super.minifiedImageHash,
    super.model3dUrl,
    super.model3dHash,
    super.bladerIds,
    super.credits,
    super.description,
    required super.mass,
    required super.legality,
    required super.isIncomplete,
    required super.type,
    required super.spinDirection,
    required super.stats,
    this.requiresSimpleRatchet = false,
  });

  /// Only fits a simple ratchet ([Ratchet.isSimple]). Sheet column
  /// `requiresSimpleRatchet`.
  final bool requiresSimpleRatchet;

  @override
  List<Object?> get props => [...typedProps, requiresSimpleRatchet];
}

// ── BLADE CORE (sealed) ─────────────────────────────────────────
/// The middle section of a separated build — exactly one of these two
/// shapes, enforced at the type level so "both set at once" can't be
/// constructed at all, not just checked at runtime.
sealed class BladeCore extends Equatable {
  const BladeCore();
  List<BeybladePart> get parts;
}

class OverMetalCore extends BladeCore {
  const OverMetalCore({required this.overBlade, required this.metalBlade});
  final OverBlade overBlade;
  final MetalBlade metalBlade;

  @override
  List<BeybladePart> get parts => [overBlade, metalBlade];
  @override
  List<Object?> get props => [overBlade, metalBlade];
}

class MainCore extends BladeCore {
  const MainCore(this.mainBlade);
  final MainBlade mainBlade;

  @override
  List<BeybladePart> get parts => [mainBlade];
  @override
  List<Object?> get props => [mainBlade];
}

// ── BLADE ASSEMBLY (sealed) ─────────────────────────────────────
/// The whole top section of a build — either a single unibody [Blade]
/// (the basic/original case) or a separated stack (lockChip + core +
/// assistBlade). Beyblade.stackedParts switches on this exhaustively,
/// so a new variant here is a compile error everywhere it's not handled
/// yet, not a silent gap.
sealed class BladeAssembly extends Equatable {
  const BladeAssembly();
  List<BeybladePart> get parts;
  double get mass => parts.fold(0, (sum, p) => sum + p.mass);
}

class UnibodyAssembly extends BladeAssembly {
  const UnibodyAssembly(this.blade);
  final Blade blade;

  @override
  List<BeybladePart> get parts => [blade];
  @override
  List<Object?> get props => [blade];
}

class SeparatedAssembly extends BladeAssembly {
  const SeparatedAssembly(
      {required this.lockChip, required this.core, required this.assistBlade});
  final LockChip lockChip;
  final BladeCore core;
  final AssistBlade assistBlade;

  @override
  List<BeybladePart> get parts => [lockChip, ...core.parts, assistBlade];
  @override
  List<Object?> get props => [lockChip, core, assistBlade];
}

// ── BEYBLADE LOADOUT ────────────────────────────────────────────
/// Minimal persisted/shared reference: just dataIds. Flat and nullable
/// rather than mirroring [BladeAssembly]'s sealed shape on purpose — this
/// is a JSON-friendly bag of ids for storage/share-codes, not a place to
/// enforce the mutual-exclusion rule. That rule is enforced procedurally
/// where it actually matters: BeyBuilderCubit (can't populate both paths
/// from the UI) and ResolveBeybladeUseCase (ignores an inconsistent mix
/// rather than guessing).
class BeybladeLoadout extends Equatable {
  const BeybladeLoadout({
    this.bladeDataId,
    this.ratchetDataId,
    required this.bitDataId,
    this.lockChipDataId,
    this.overBladeDataId,
    this.metalBladeDataId,
    this.mainBladeDataId,
    this.assistBladeDataId,
  });

  /// Set for a unibody build; null for a separated one.
  final String? bladeDataId;

  /// Null when the ratchet slot is disabled (integrated ratchet).
  final String? ratchetDataId;

  final String bitDataId;

  /// Separated-build fields — lockChipDataId set alongside either
  /// (overBladeDataId + metalBladeDataId) or mainBladeDataId, never both
  /// pairs at once.
  final String? lockChipDataId;
  final String? overBladeDataId;
  final String? metalBladeDataId;
  final String? mainBladeDataId;
  final String? assistBladeDataId;

  Map<String, dynamic> toJson() => {
        'bladeDataId': bladeDataId,
        'ratchetDataId': ratchetDataId,
        'bitDataId': bitDataId,
        'lockChipDataId': lockChipDataId,
        'overBladeDataId': overBladeDataId,
        'metalBladeDataId': metalBladeDataId,
        'mainBladeDataId': mainBladeDataId,
        'assistBladeDataId': assistBladeDataId,
      };

  factory BeybladeLoadout.fromJson(Map<String, dynamic> json) =>
      BeybladeLoadout(
        bladeDataId: json['bladeDataId'] as String?,
        ratchetDataId: json['ratchetDataId'] as String?,
        bitDataId: json['bitDataId'] as String,
        lockChipDataId: json['lockChipDataId'] as String?,
        overBladeDataId: json['overBladeDataId'] as String?,
        metalBladeDataId: json['metalBladeDataId'] as String?,
        mainBladeDataId: json['mainBladeDataId'] as String?,
        assistBladeDataId: json['assistBladeDataId'] as String?,
      );

  String toShareCode() => base64Url.encode(utf8.encode(jsonEncode(toJson())));

  factory BeybladeLoadout.fromShareCode(String code) {
    try {
      final json = jsonDecode(utf8.decode(base64Url.decode(code.trim())))
          as Map<String, dynamic>;
      return BeybladeLoadout.fromJson(json);
    } catch (e) {
      throw FormatException('Not a valid build code: $e');
    }
  }

  @override
  List<Object?> get props => [
        bladeDataId,
        ratchetDataId,
        bitDataId,
        lockChipDataId,
        overBladeDataId,
        metalBladeDataId,
        mainBladeDataId,
        assistBladeDataId,
      ];
}

// ── BEYBLADE (resolved) ─────────────────────────────────────────
/// Fully-resolved, display-ready build. Never persisted directly —
/// re-derived from a [BeybladeLoadout] + current part data every time,
/// so a data update is instantly reflected anywhere a saved loadout is
/// shown.
class Beyblade extends Equatable {
  const Beyblade({
    required this.loadout,
    required this.assembly,
    this.ratchet,
    required this.bit,
    required this.combinedStats,
    required this.totalMass,
    required this.archetype,
    required this.spinDirection,
    required this.legality,
  });

  final BeybladeLoadout loadout;
  final BladeAssembly assembly;
  final Ratchet? ratchet;
  final Bit bit;

  /// Every stat-bearing part's contribution summed key-by-key; a part
  /// with nothing for a given key contributes 0 to that key. See
  /// BeybladeStatsCalculator.
  final StatBlock combinedStats;

  final double totalMass;

  /// = bit.movementStyle.
  final BeybladeArchetype archetype;

  /// = the unibody blade's spin, or the lock chip core's — whichever
  /// assembly is active.
  final SpinDirection spinDirection;

  /// Worst-of across every part actually in the build.
  final WboLegality legality;

  /// Ordered top-to-bottom for rendering: assembly parts (already in the
  /// right internal order), then ratchet (if not disabled), then bit.
  List<BeybladePart> get stackedParts =>
      [...assembly.parts, if (ratchet != null) ratchet!, bit];

  /// The short, official-style name — Blade + Ratchet + Bit's base name
  /// for a unibody build; Lock Chip + Main Blade (or Lock Chip + Metal
  /// Blade) + Ratchet + Bit's base name for a separated one. Over Blade
  /// and Assist Blade are deliberately never included here — that's the
  /// real naming convention, not a gap. Ratchet is skipped only when
  /// there genuinely isn't one (integrated), not otherwise.
  String get nomenclatureName {
    final parts = <String>[];
    switch (assembly) {
      case UnibodyAssembly(:final blade):
        parts.add(blade.name);
      case SeparatedAssembly(:final lockChip, :final core):
        parts.add(lockChip.name);
        switch (core) {
          case MainCore(:final mainBlade):
            parts.add(mainBlade.name);
          case OverMetalCore(:final metalBlade):
            parts.add(metalBlade.name); // overBlade deliberately omitted
        }
    }
    if (ratchet != null) parts.add(ratchet!.name);
    parts.add(bit.baseName);
    return parts.join(' ');
  }

  @override
  List<Object?> get props => [
        loadout,
        assembly,
        ratchet,
        bit,
        combinedStats,
        totalMass,
        archetype,
        spinDirection,
        legality
      ];
}

// ── SYNC METADATA ───────────────────────────────────────────────
/// What BeybladeSyncCubit tracks about the ONE thing left to sync:
/// bundled metadata. hasMetadata is the only fact this app's lifecycle
/// actually needs -- there's no "check for updates" concept anymore
/// (metadata only ever changes with a new app version), so this is
/// deliberately much smaller than it used to be.
class SyncMetadata extends Equatable {
  const SyncMetadata({
    this.lastMetadataSyncAt,
    this.catalogVersion,
    this.catalogSha256,
  });

  static const SyncMetadata initial = SyncMetadata();

  /// Null until metadata has been loaded at least once.
  final DateTime? lastMetadataSyncAt;

  /// Which catalog is in the boxes: `'bundled'` for the JSON shipped in
  /// the app, otherwise the release version string it was downloaded
  /// from. Null on data written before this field existed.
  final String? catalogVersion;

  /// SHA-256 of the catalog.zip that was applied. Compared against the
  /// published release to decide whether an update exists. Null for the
  /// bundled catalog, which is why the first online launch always
  /// fetches once.
  final String? catalogSha256;

  bool get hasMetadata => lastMetadataSyncAt != null;
  bool get isBundled => catalogSha256 == null;

  SyncMetadata copyWith({
    DateTime? lastMetadataSyncAt,
    String? catalogVersion,
    String? catalogSha256,
  }) =>
      SyncMetadata(
        lastMetadataSyncAt: lastMetadataSyncAt ?? this.lastMetadataSyncAt,
        catalogVersion: catalogVersion ?? this.catalogVersion,
        catalogSha256: catalogSha256 ?? this.catalogSha256,
      );

  @override
  List<Object?> get props =>
      [lastMetadataSyncAt, catalogVersion, catalogSha256];
}

// ── SYNC PROGRESS ───────────────────────────────────────────────
/// Emitted by BeybladeSyncRepository.loadBundledMetadata() so the UI can
/// show progress (the actual off-thread work happens via `compute()` in
/// the repository implementation — this type is just the
/// progress-reporting shape).
sealed class SyncProgress {
  const SyncProgress();
}

class SyncStarted extends SyncProgress {
  const SyncStarted();
}

class SyncInProgress extends SyncProgress {
  const SyncInProgress({required this.fraction, required this.message});

  /// 0.0–1.0, coarse — this isn't meant to be a precise progress bar, just
  /// enough to keep a spinner/label honest.
  final double fraction;
  final String message;
}

class SyncCompleted extends SyncProgress {
  const SyncCompleted({required this.summary});
  final SyncSummary summary;
}

class SyncFailed extends SyncProgress {
  const SyncFailed({required this.message});
  final String message;
}

class SyncSummary extends Equatable {
  const SyncSummary({required this.totalRecords, required this.syncedAt});

  final int totalRecords;
  final DateTime syncedAt;

  @override
  List<Object?> get props => [totalRecords, syncedAt];
}

// ── DECK SLOT (raw, unresolved) ─────────────────────────────────────
/// One of exactly 3 fixed local slots -- just the stored loadout (or
/// nothing), before it's been resolved into a live Beyblade. What
/// DeckSlotsRepository.getAllSlots() returns straight from storage.
/// Feeds the tournament flow: converting to a PlayerDeck is just
/// `loadout.toShareCode()` -- nothing here needs to change shape for that.
class DeckSlot extends Equatable {
  const DeckSlot({required this.index, required this.loadout});

  /// Always 0, 1, or 2 -- there are exactly 3 slots, not a growable list.
  final int index;
  final BeybladeLoadout? loadout;

  @override
  List<Object?> get props => [index, loadout];
}

// ── RESOLVED DECK SLOT ───────────────────────────────────────────────
/// The UI-ready version DeckSlotsCubit actually emits -- loadout already
/// resolved into a live Beyblade (null for an empty slot, or one whose
/// loadout no longer resolves), so the page never has to resolve
/// anything itself.
class ResolvedDeckSlot extends Equatable {
  const ResolvedDeckSlot({required this.index, required this.beyblade});

  final int index;
  final Beyblade? beyblade;

  bool get isEmpty => beyblade == null;

  @override
  List<Object?> get props => [index, beyblade];
}

// ── COMBO ───────────────────────────────────────────────────────
/// One saved, named build -- unbounded count, unlike DeckSlot's fixed 3.
class Combo extends Equatable {
  const Combo(
      {required this.id,
      required this.name,
      required this.loadout,
      required this.createdAt});
  final String id;
  final String name;
  final BeybladeLoadout loadout;
  final DateTime createdAt;

  @override
  List<Object?> get props => [id, name, loadout, createdAt];
}

// ── DECK (named group of combos) ─────────────────────────────────
/// A named group of 3+ Combos -- separate, higher-level concept from a
/// Combo itself. References Combos by id, not by embedding their
/// loadouts directly, so editing/deleting a Combo has one source of truth.
class Deck extends Equatable {
  const Deck(
      {required this.id,
      required this.name,
      required this.comboIds,
      required this.createdAt});
  final String id;
  final String name;
  final List<String> comboIds;
  final DateTime createdAt;

  @override
  List<Object?> get props => [id, name, comboIds, createdAt];
}

// ── PRODUCT ───────────────────────────────────────────────────────────
/// The physical box/packaging a set of parts ships in -- its own image,
/// own price. Deliberately not itself a BeybladePart -- a box isn't a
/// performance part, so forcing it into that hierarchy just to reuse
/// stat fields it doesn't have would be the wrong shape.
class Product extends Equatable {
  const Product({
    required this.productId,
    required this.manufacturer,
    required this.hobbyName,
    required this.hobbyGeneration,
    required this.productName,
    this.productType,
    this.releaseDate,
    this.itemCost,
    this.boxImageUrl,
    this.boxImageHash,
    this.minifiedBoxImageUrl,
    this.minifiedBoxImageHash,
    this.sku,
    this.description,
    this.credits,
    required this.isIncomplete,
  });

  final String productId;
  final String manufacturer;
  final String hobbyName;
  final String hobbyGeneration;
  final String productName;
  final String? productType;
  final DateTime? releaseDate;
  final double? itemCost;
  final String? boxImageUrl;
  final String? boxImageHash;
  final String? minifiedBoxImageUrl;
  final String? minifiedBoxImageHash;
  final String? sku;
  final String? description;

  /// Who contributed this product's data or pictures (`credits` column).
  final String? credits;
  final bool isIncomplete;

  @override
  List<Object?> get props => [
        productId,
        manufacturer,
        hobbyName,
        hobbyGeneration,
        productName,
        productType,
        releaseDate,
        itemCost,
        boxImageUrl,
        boxImageHash,
        minifiedBoxImageUrl,
        minifiedBoxImageHash,
        sku,
        description,
        credits,
        isIncomplete,
      ];
}

// ── PRODUCT CONTENT ───────────────────────────────────────────────────
/// One row of "this part is inside this box, this many times". partType
/// names the SHEET a part belongs to (e.g. "blades"), not a Dart type --
/// resolving that string to an actual BeybladePart is the repository's
/// job, since only it knows how to route by sheet name to the right
/// datasource method. A product has many of these; the same part can
/// appear across several products over time (a re-release, a different
/// bundling) -- that's why this is its own join entity, not a "which
/// box" field directly on the part itself.
class ProductContent extends Equatable {
  const ProductContent({
    required this.productId,
    required this.partType,
    required this.partDataId,
    required this.quantity,
  });

  final String productId;
  final String partType;
  final String partDataId;
  final int quantity;

  @override
  List<Object?> get props => [productId, partType, partDataId, quantity];
}

// ── STOCK COMBO ───────────────────────────────────────────────────────
/// A combo exactly as it comes out of the box: one row per bey in a product (a set with two beys has two).
/// The parts are a [BeybladeLoadout], so a stock combo resolves, saves and shares like any user build
/// (ResolveBeybladeUseCase, BeybladeLoadout.toShareCode). Sheet `stockCombos`.
class StockCombo extends Equatable {
  const StockCombo({
    required this.stockComboId,
    required this.productId,
    required this.name,
    required this.loadout,
    this.hobbyName,
    this.hobbyGeneration,
    this.model3dUrl,
    this.model3dHash,
    this.description,
    this.credits,
    this.isIncomplete = false,
  });

  final String stockComboId;
  final String productId;

  /// e.g. "Dran Sword 3-60F".
  final String name;
  final BeybladeLoadout loadout;
  final String? hobbyName;
  final String? hobbyGeneration;

  /// Optional 3D model of the assembled combo (.glb over https), like [BeybladePart.model3dUrl].
  final String? model3dUrl;
  final String? model3dHash;
  bool get has3dModel => model3dUrl != null;
  final String? description;

  /// Who contributed this combo's data or 3D model (`credits` column).
  final String? credits;
  final bool isIncomplete;

  /// (part sheet key, dataId) of every part in the combo, top to bottom.
  List<(String, String)> get partRefs => [
        if (loadout.bladeDataId != null) ('blades', loadout.bladeDataId!),
        if (loadout.lockChipDataId != null)
          ('lockChips', loadout.lockChipDataId!),
        if (loadout.overBladeDataId != null)
          ('overBlades', loadout.overBladeDataId!),
        if (loadout.metalBladeDataId != null)
          ('metalBlades', loadout.metalBladeDataId!),
        if (loadout.mainBladeDataId != null)
          ('mainBlades', loadout.mainBladeDataId!),
        if (loadout.assistBladeDataId != null)
          ('assistBlades', loadout.assistBladeDataId!),
        if (loadout.ratchetDataId != null) ('ratchets', loadout.ratchetDataId!),
        ('bits', loadout.bitDataId),
      ];

  /// True when the part [dataId] of sheet [partTypeKey] is in this combo.
  bool usesPart(String partTypeKey, String dataId) =>
      partRefs.any((r) => r.$1 == partTypeKey && r.$2 == dataId);

  @override
  List<Object?> get props => [
        stockComboId,
        productId,
        name,
        loadout,
        hobbyName,
        hobbyGeneration,
        model3dUrl,
        model3dHash,
        description,
        credits,
        isIncomplete,
      ];
}

// ── BLADER ────────────────────────────────────────────────────────────
/// A character who uses parts in the show. Parts point at bladers with [BeybladePart.bladerIds]. Two
/// optional pictures, each with a smaller copy for lists: a portrait ([imageUrl]) and a full-body picture
/// ([fullBodyImageUrl]). URLs are https (CDN); the hashes change when a picture changes. Sheet `bladers`.
class Blader extends Equatable {
  const Blader({
    required this.bladerId,
    required this.name,
    this.hobbyName,
    this.hobbyGeneration,
    this.description,
    this.imageUrl,
    this.imageHash,
    this.minifiedImageUrl,
    this.minifiedImageHash,
    this.fullBodyImageUrl,
    this.fullBodyImageHash,
    this.minifiedFullBodyImageUrl,
    this.minifiedFullBodyImageHash,
    this.credits,
    this.isIncomplete = false,
  });

  final String bladerId;
  final String name;
  final String? hobbyName;
  final String? hobbyGeneration;
  final String? description;

  /// Portrait.
  final String? imageUrl;
  final String? imageHash;
  final String? minifiedImageUrl;
  final String? minifiedImageHash;

  /// Full-body picture.
  final String? fullBodyImageUrl;
  final String? fullBodyImageHash;
  final String? minifiedFullBodyImageUrl;
  final String? minifiedFullBodyImageHash;

  /// Who contributed this blader's pictures or data (`credits` column).
  final String? credits;
  final bool isIncomplete;

  /// Best picture for a small avatar: the small portrait, then the portrait, then the full body.
  String? get avatarUrl =>
      minifiedImageUrl ??
      imageUrl ??
      minifiedFullBodyImageUrl ??
      fullBodyImageUrl;

  @override
  List<Object?> get props => [
        bladerId,
        name,
        hobbyName,
        hobbyGeneration,
        description,
        imageUrl,
        imageHash,
        minifiedImageUrl,
        minifiedImageHash,
        fullBodyImageUrl,
        fullBodyImageHash,
        minifiedFullBodyImageUrl,
        minifiedFullBodyImageHash,
        credits,
        isIncomplete,
      ];
}

// ── ACCESSORY ─────────────────────────────────────────────────────────
enum AccessoryType {
  stadium,
  launcher,
  grip,
  deckBox,
  battlePass,
  unknown;

  static AccessoryType parse(dynamic raw) {
    final s = raw?.toString().trim().toLowerCase() ?? '';
    return switch (s) {
      'stadium' => AccessoryType.stadium,
      'launcher' => AccessoryType.launcher,
      'grip' => AccessoryType.grip,
      'deckbox' => AccessoryType.deckBox,
      'battlepass' => AccessoryType.battlePass,
      _ => AccessoryType.unknown,
    };
  }
}

/// Stadiums, launchers, grips, deck boxes, and battle passes -- none of
/// these have performance stats, so they don't extend BeybladePart at
/// all. One shared entity with an accessoryType field rather than five
/// near-identical classes.
class Accessory extends Equatable {
  const Accessory({
    required this.dataId,
    required this.accessoryType,
    this.subType,
    required this.manufacturer,
    required this.hobbyName,
    required this.hobbyGeneration,
    required this.name,
    this.itemCost,
    this.imageUrl,
    this.imageHash,
    this.minifiedImageUrl,
    this.minifiedImageHash,
    this.description,
    this.credits,
    required this.isIncomplete,
  });

  final String dataId;
  final AccessoryType accessoryType;
  final String? subType;
  final String manufacturer;
  final String hobbyName;
  final String hobbyGeneration;
  final String name;
  final double? itemCost;
  final String? imageUrl;
  final String? imageHash;
  final String? minifiedImageUrl;
  final String? minifiedImageHash;
  final String? description;

  /// Who contributed this accessory's data or pictures (`credits` column).
  final String? credits;
  final bool isIncomplete;

  @override
  List<Object?> get props => [
        dataId,
        accessoryType,
        subType,
        manufacturer,
        hobbyName,
        hobbyGeneration,
        name,
        itemCost,
        imageUrl,
        imageHash,
        minifiedImageUrl,
        minifiedImageHash,
        description,
        credits,
        isIncomplete,
      ];
}

// ── Part compatibility ──────────────────────────────────────────────────
/// A blade with a built-in ratchet (e.g. Bullet Griffon) and a bit with a
/// built-in ratchet (e.g. Turbo, Operate) can't go on the same bey: each
/// one takes the ratchet's place. Every place that builds or rolls a bey
/// checks this.
bool integratedRatchetConflict(Blade? blade, Bit? bit) =>
    (blade?.hasIntegratedRatchet ?? false) &&
    (bit?.hasIntegratedRatchet ?? false);

/// Some blades (single-blade builds) and assist blades (lock chip builds) only
/// fit a simple ratchet. True when the top of the build needs one.
bool needsSimpleRatchet({Blade? blade, AssistBlade? assistBlade}) =>
    (blade?.requiresSimpleRatchet ?? false) ||
    (assistBlade?.requiresSimpleRatchet ?? false);

/// [ratchet] can't go on this top: it needs a simple ratchet and this isn't
/// one. Every place that builds or rolls a bey checks this.
bool simpleRatchetConflict(Ratchet? ratchet,
        {Blade? blade, AssistBlade? assistBlade}) =>
    ratchet != null &&
    !ratchet.isSimple &&
    needsSimpleRatchet(blade: blade, assistBlade: assistBlade);

/// Where combo, deck and deck-slot changes go to reach the account.
///
/// The beyblade feature saves on the phone first (works offline), then
/// hands the change here. The collection's sync (user_collection) owns the
/// outbox and the push/pull, so this feature never imports it: the
/// collection registers its implementation in DI (ComboSyncBridge).
/// Until it does, [NoComboSyncOutbox] keeps everything on the phone, which
/// is exactly the old behaviour.
abstract class ComboSyncOutbox {
  /// [row] is ComboModel.toJson().
  Future<void> upsertCombo(Map<String, dynamic> row);

  /// [row] is DeckModel.toJson().
  Future<void> upsertDeck(Map<String, dynamic> row);

  Future<void> upsertDeckSlot(int index, String shareCode);

  /// [table] is 'combos', 'decks' or 'deckSlots' (the id of a slot is its
  /// index).
  Future<void> delete(String table, String id);

  /// Sends what is queued now. Returns how many changes are still waiting
  /// (0 = the account has everything this phone has).
  Future<int> flush();
}

class NoComboSyncOutbox implements ComboSyncOutbox {
  const NoComboSyncOutbox();

  @override
  Future<void> upsertCombo(Map<String, dynamic> row) async {}

  @override
  Future<void> upsertDeck(Map<String, dynamic> row) async {}

  @override
  Future<void> upsertDeckSlot(int index, String shareCode) async {}

  @override
  Future<void> delete(String table, String id) async {}

  @override
  Future<int> flush() async => 0;
}

/// One page of a list, newest first.
class ItemsPage<T> {
  const ItemsPage({
    required this.items,
    required this.nextCursor,
    required this.total,
    this.fromDevice = false,
  });

  final List<T> items;

  /// Pass back to get the next page; null when this was the last one.
  final String? nextCursor;

  /// How many match the current search, across all pages.
  final int total;

  /// Read from the copy on this phone (offline, or changes still waiting
  /// to upload) instead of the account.
  final bool fromDevice;

  bool get hasMore => nextCursor != null;
}

/// A deck with its combos already attached, in the deck's order, so a
/// deck card can show its beys without loading every combo.
class DeckEntry extends Equatable {
  const DeckEntry({required this.deck, required this.combos, this.missing = 0});

  final Deck deck;
  final List<Combo> combos;

  /// Combo ids in the deck that no longer exist (deleted elsewhere).
  final int missing;

  DeckEntry withoutCombo(String comboId) {
    if (!deck.comboIds.contains(comboId)) return this;
    return DeckEntry(
      deck: Deck(
        id: deck.id,
        name: deck.name,
        comboIds: [
          for (final c in deck.comboIds)
            if (c != comboId) c
        ],
        createdAt: deck.createdAt,
      ),
      combos: [
        for (final c in combos)
          if (c.id != comboId) c
      ],
      missing: missing,
    );
  }

  /// A combo was edited: the deck shows its new name and parts.
  DeckEntry withCombo(Combo combo) {
    if (!combos.any((c) => c.id == combo.id)) return this;
    return DeckEntry(
      deck: deck,
      combos: [for (final c in combos) c.id == combo.id ? combo : c],
      missing: missing,
    );
  }

  @override
  List<Object?> get props => [deck, combos, missing];
}

/// The Combos & Decks page and the combo picker read through this:
/// pages from the account when it's up to date, else from the phone.
abstract class CombosDecksRepository {
  Future<ItemsPage<Combo>> combos(
      {String? cursor, String query = '', int limit = 20});

  Future<ItemsPage<DeckEntry>> decks(
      {String? cursor, String query = '', int limit = 20});

  Future<Combo> createCombo(String name, BeybladeLoadout loadout);

  Future<void> deleteCombo(String id);

  /// Same id, new name and / or parts.
  Future<Combo> updateCombo(Combo combo);

  Future<Deck> createDeck(String name, List<String> comboIds);

  Future<void> deleteDeck(String id);

  /// Same id, new name and / or combos (3 or more).
  Future<Deck> updateDeck(Deck deck);
}
