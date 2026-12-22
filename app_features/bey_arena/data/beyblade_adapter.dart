// Catalog parts (features/beyblade) -> engine PartSpec / BeyBuild.
//
// Relative import on purpose: copy `bey_arena/` next to `beyblade/` in any
// project and this keeps working whatever the package is called.
import '../../beyblade/domain/entities/entities.dart' as cat;
import '../engine/data/part_mechanics.dart';
import '../engine/mechanics/keyword_spec.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';

/// Missing catalog numbers become null here (the engine fills them from
/// config). A mass of 0 means unknown.
class BeybladeAdapter {
  const BeybladeAdapter({PartMechanicsCatalog? mechanics})
      : _mechanics = mechanics;

  final PartMechanicsCatalog? _mechanics;

  PartMechanicsCatalog get mechanics => _mechanics ?? PartMechanicsCatalog.empty;

  static Archetype _arch(cat.BeybladeArchetype a) => switch (a) {
        cat.BeybladeArchetype.attack => Archetype.attack,
        cat.BeybladeArchetype.defense => Archetype.defense,
        cat.BeybladeArchetype.stamina => Archetype.stamina,
        cat.BeybladeArchetype.balance => Archetype.balance,
        cat.BeybladeArchetype.unknown => Archetype.unknown,
      };

  static SpinDir _spin(cat.SpinDirection s) => switch (s) {
        cat.SpinDirection.left => SpinDir.left,
        cat.SpinDirection.right => SpinDir.right,
        cat.SpinDirection.unknown => SpinDir.unknown,
      };

  static PartStatValue _value(cat.StatValue v) {
    if (!v.isProvided) return const PartStatValue.unknown();
    if (v.isDynamic) return PartStatValue.dynamic(v.first, v.second);
    if (v.isDualMode) return PartStatValue.dualMode(v.first, v.second);
    return PartStatValue.single(v.first);
  }

  static Map<PartStat, PartStatValue> _stats(cat.StatBlock b) => {
        PartStat.attack: _value(b[cat.StatKey.attack]),
        PartStat.defense: _value(b[cat.StatKey.defense]),
        PartStat.stamina: _value(b[cat.StatKey.stamina]),
        PartStat.dash: _value(b[cat.StatKey.dash]),
        PartStat.burstRes: _value(b[cat.StatKey.burstResistance]),
        PartStat.height: _value(b[cat.StatKey.height]),
      };

  static double? _mass(double m) => m > 0 ? m : null;

  /// Blank or 0 sizes are unknown.
  static double? _size(double? mm) => mm != null && mm > 0 ? mm : null;

  PartSpec blade(cat.Blade b) => mechanics.apply(PartSpec(
        id: PartSpec.scopedId(PartKind.blade, b.dataId),
        kind: PartKind.blade,
        name: b.name,
        archetype: _arch(b.archetype),
        spin: _spin(b.spinDirection),
        massGrams: _mass(b.mass),
        stats: _stats(b.stats),
        imageUrl: b.imageUrl,
        minifiedImageUrl: b.minifiedImageUrl,
        integratedRatchet: b.hasIntegratedRatchet,
        diameterMm: _size(b.diameterMm),
        contactPoints: b.contactPoints,
        unbalance: b.unbalance,
        recoil: b.recoil,
        splitMode: b.splitMode,
        splitTopId: b.splitTopDataId == null ? null : PartSpec.scopedId(PartKind.blade, b.splitTopDataId!),
        splitBottomId:
            b.splitBottomDataId == null ? null : PartSpec.scopedId(PartKind.blade, b.splitBottomDataId!),
        abilities: KeywordSpec.parseList(b.abilities),
      ));

  PartSpec ratchet(cat.Ratchet r) => mechanics.apply(PartSpec(
        id: PartSpec.scopedId(PartKind.ratchet, r.dataId),
        kind: PartKind.ratchet,
        name: r.name,
        massGrams: _mass(r.mass),
        heightMm: r.heightMm,
        stats: _stats(r.stats),
        imageUrl: r.imageUrl,
        minifiedImageUrl: r.minifiedImageUrl,
        contactPoints: r.protrusions,
        unbalance: r.unbalance,
        diameterMm: _size(r.diameterMm),
        abilities: KeywordSpec.parseList(r.abilities),
      ));

  PartSpec bit(cat.Bit b) => mechanics.apply(PartSpec(
        id: PartSpec.scopedId(PartKind.bit, b.dataId),
        kind: PartKind.bit,
        name: b.name,
        archetype: _arch(b.movementStyle),
        massGrams: _mass(b.mass),
        stats: _stats(b.stats),
        imageUrl: b.imageUrl,
        minifiedImageUrl: b.minifiedImageUrl,
        integratedRatchet: b.hasIntegratedRatchet,
        tipShape: b.tipShape,
        tipWidthMm: _size(b.tipWidthMm),
        grip: b.tipFriction,
        aggression: b.aggression,
        unbalance: b.unbalance,
        orbitRadius: b.orbitRadius,
        abilities: KeywordSpec.parseList(b.abilities),
      ));

  /// A catalog combo as a playable bey. Null for CX (separated) blades,
  /// which the arena doesn't use.
  BeyBuild? build(
    cat.Beyblade bey, {
    required String id,
    Map<PartKind, int> modes = const {},
    int level = 1,
  }) {
    final assembly = bey.assembly;
    if (assembly is! cat.UnibodyAssembly) return null;
    final bl = blade(assembly.blade), bt = bit(bey.bit);
    if (PartSpec.conflict(bl, bt)) return null;
    return BeyBuild(
      id: id,
      blade: bl,
      // Built-in ratchet (e.g. Bullet Griffon): the blade goes straight on the bit.
      ratchet: bey.ratchet == null || bl.integratedRatchet || bt.integratedRatchet ? null : ratchet(bey.ratchet!),
      bit: bt,
      modes: modes,
      level: level,
    );
  }
}
