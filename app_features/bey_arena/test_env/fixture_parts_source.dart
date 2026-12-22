import 'package:get_it/get_it.dart';

import '../data/arena_parts_source.dart';
import '../data/mechanics_loader.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';

/// For `BeyArenaSetup.partsSource` in the test app:
/// `partsSource: fixturePartsSource`.
ArenaPartsSource fixturePartsSource(GetIt sl) => FixturePartsSource(sl<MechanicsLoader>());

/// A simulated catalog for the test app: fixed parts with test numbers, so
/// every install sees the same parts, with no network and no catalog sync.
/// No images on purpose: every bey shows its archetype fallback image.
///
/// The numbers are for testing only, not the real parts' stats.
class FixturePartsSource implements ArenaPartsSource {
  FixturePartsSource(this._mechanics);

  final MechanicsLoader _mechanics;
  Future<StaticPartsSource>? _inner;

  Future<StaticPartsSource> _src() => _inner ??= _mechanics.load().then((m) {
        // Mechanics first, then Bullet Griffon is linked to its halves (and
        // the halves are hidden).
        final blades = linkSplitBlades([for (final p in _blades) m.apply(p)]);
        final ratchets = [for (final p in _ratchets) m.apply(p)];
        final bits = [for (final p in _bits) m.apply(p)];
        PartSpec? find(List<PartSpec> list, String? id) =>
            id == null ? null : list.where((p) => p.id == id).firstOrNull;
        final presets = <BeyBuild>[];
        for (final c in _stock) {
          final blade = find(blades, c.$2), bit = find(bits, c.$4);
          if (blade == null || bit == null) continue;
          presets.add(BeyBuild(id: 'stock:${c.$1}', blade: blade, ratchet: find(ratchets, c.$3), bit: bit, name: c.$5));
        }
        return StaticPartsSource(blades, ratchets, bits, presets);
      });

  @override
  Future<List<PartSpec>> blades() async => (await _src()).blades();

  @override
  Future<List<PartSpec>> ratchets() async => (await _src()).ratchets();

  @override
  Future<List<PartSpec>> bits() async => (await _src()).bits();

  @override
  Future<List<BeyBuild>> presets() async => (await _src()).presets();

  @override
  Future<BeyBuild?> build({
    required String id,
    required String bladeId,
    String? ratchetId,
    required String bitId,
    Map<PartKind, int> modes = const {},
    int level = 1,
    String? name,
  }) async =>
      (await _src()).build(
        id: id,
        bladeId: bladeId,
        ratchetId: ratchetId,
        bitId: bitId,
        modes: modes,
        level: level,
        name: name,
      );
}

// ── Fixture data ────────────────────────────────────────────────────────
// Ids use the same `<kind>:<n>` shape as the real catalog.

String _b(String n) => PartSpec.scopedId(PartKind.blade, n);
String _r(String n) => PartSpec.scopedId(PartKind.ratchet, n);
String _t(String n) => PartSpec.scopedId(PartKind.bit, n);

PartSpec _blade(String n, String name, Archetype a, SpinDir spin,
        {required double atk,
        required double def,
        required double sta,
        double? bur,
        double? mass,
        double? diameter,
        int? points,
        double? unbalance,
        double? recoil,
        bool builtIn = false,
        String? splitTop,
        String? splitBottom}) =>
    PartSpec(
      id: _b(n),
      kind: PartKind.blade,
      name: name,
      archetype: a,
      spin: spin,
      massGrams: mass,
      diameterMm: diameter,
      contactPoints: points,
      unbalance: unbalance,
      recoil: recoil,
      integratedRatchet: builtIn,
      splitMode: splitTop == null ? null : 'topBottom',
      splitTopId: splitTop == null ? null : _b(splitTop),
      splitBottomId: splitBottom == null ? null : _b(splitBottom),
      stats: {
        PartStat.attack: PartStatValue.single(atk),
        PartStat.defense: PartStatValue.single(def),
        PartStat.stamina: PartStatValue.single(sta),
        if (bur != null) PartStat.burstRes: PartStatValue.single(bur),
      },
    );

PartSpec _ratchet(String n, String name, double height, {double? mass, int? points, double? unbalance}) =>
    PartSpec(
      id: _r(n),
      kind: PartKind.ratchet,
      name: name,
      heightMm: height,
      massGrams: mass,
      contactPoints: points,
      unbalance: unbalance,
    );

PartSpec _bit(String n, String name, Archetype a, Map<PartStat, PartStatValue> stats,
        {bool builtIn = false, double? mass, String? tip, double? aggression, double? unbalance}) =>
    PartSpec(
      id: _t(n),
      kind: PartKind.bit,
      name: name,
      archetype: a,
      stats: stats,
      massGrams: mass,
      integratedRatchet: builtIn,
      tipShape: tip,
      aggression: aggression,
      unbalance: unbalance,
    );

final _blades = <PartSpec>[
  // Feel ratings on a few parts; the rest fall back to their tip shape or type.
  _blade('1', 'Dran Sword', Archetype.attack, SpinDir.right,
      atk: 60, def: 25, sta: 20, mass: 35, diameter: 44, points: 3, unbalance: 7, recoil: 6),
  _blade('2', 'Shark Edge', Archetype.attack, SpinDir.right, atk: 55, def: 30, sta: 20),
  _blade('3', 'Phoenix Wing', Archetype.attack, SpinDir.right, atk: 65, def: 20, sta: 20, mass: 38),
  _blade('4', 'Cobalt Dragoon', Archetype.attack, SpinDir.left, atk: 58, def: 22, sta: 25),
  _blade('5', 'Knight Shield', Archetype.defense, SpinDir.right, atk: 25, def: 60, sta: 30, bur: 50),
  _blade('6', 'Leon Crest', Archetype.defense, SpinDir.left,
      atk: 25, def: 65, sta: 35, bur: 55, diameter: 46, points: 6, unbalance: 1.5, recoil: 2),
  _blade('7', 'Rhino Horn', Archetype.defense, SpinDir.right, atk: 30, def: 58, sta: 30),
  _blade('8', 'Wizard Arrow', Archetype.stamina, SpinDir.right, atk: 20, def: 30, sta: 60),
  _blade('9', 'Wizard Rod', Archetype.stamina, SpinDir.right, atk: 20, def: 35, sta: 65, mass: 36),
  _blade('10', 'Wyvern Gale', Archetype.stamina, SpinDir.left, atk: 25, def: 30, sta: 58),
  _blade('11', 'Hells Scythe', Archetype.balance, SpinDir.right, atk: 40, def: 40, sta: 35),
  _blade('12', 'Unicorn Sting', Archetype.balance, SpinDir.right, atk: 42, def: 38, sta: 36),
  // Comes apart at half HP: the top half attacks on alone, the bottom half
  // keeps the bit. The halves are hidden from every list.
  _blade('13', 'Bullet Griffon', Archetype.attack, SpinDir.right,
      atk: 50, def: 35, sta: 30, mass: 41, diameter: 45, builtIn: true, splitTop: '14', splitBottom: '15'),
  _blade('14', 'Bullet Griffon Top', Archetype.attack, SpinDir.right,
      atk: 70, def: 20, sta: 15, mass: 24, diameter: 45, points: 2, unbalance: 8.5, recoil: 7),
  _blade('15', 'Bullet Griffon Bottom', Archetype.unknown, SpinDir.right,
      atk: 20, def: 40, sta: 35, mass: 17, diameter: 34, points: 4, unbalance: 3),
];

final _ratchets = <PartSpec>[
  _ratchet('1', '3-60', 60, mass: 6.4, points: 3, unbalance: 6),
  _ratchet('2', '4-60', 60),
  _ratchet('3', '5-60', 60),
  _ratchet('4', '9-60', 60, points: 9, unbalance: 1),
  _ratchet('5', '1-60', 60),
  _ratchet('6', '3-80', 80),
  _ratchet('7', '4-80', 80),
  _ratchet('8', '5-70', 70),
];

final _bits = <PartSpec>[
  _bit('1', 'Flat', Archetype.attack, {PartStat.attack: const PartStatValue.single(35), PartStat.dash: const PartStatValue.single(50)},
      tip: 'flat'),
  // Same aggression as Flat but steady: settles into its orbit more often.
  _bit('2', 'Rush', Archetype.attack, {PartStat.attack: const PartStatValue.single(30), PartStat.dash: const PartStatValue.single(40)},
      tip: 'rush', aggression: 8, unbalance: 2.5),
  _bit('3', 'Needle', Archetype.defense, {PartStat.defense: const PartStatValue.single(35)}, tip: 'needle'),
  _bit('4', 'Point', Archetype.balance, {PartStat.attack: const PartStatValue.single(20), PartStat.defense: const PartStatValue.single(20)},
      tip: 'point'),
  _bit('5', 'Ball', Archetype.stamina, {PartStat.stamina: const PartStatValue.single(40)}, tip: 'ball'),
  _bit('6', 'Orb', Archetype.stamina, {PartStat.stamina: const PartStatValue.single(35)}, tip: 'orb'),
  _bit('7', 'Taper', Archetype.balance, {PartStat.attack: const PartStatValue.single(25), PartStat.stamina: const PartStatValue.single(20)},
      tip: 'taper'),
  // Dual mode: the mode is picked on the bey page.
  _bit('8', 'Operate', Archetype.balance, {
    PartStat.attack: const PartStatValue.dualMode(20, 40),
    PartStat.defense: const PartStatValue.dualMode(40, 20),
  }),
  // Ratchet built into the bit, and a dynamic stat: tests both paths.
  _bit('9', 'Turbo', Archetype.attack, {
    PartStat.attack: const PartStatValue.dynamic(25, 55),
    PartStat.dash: const PartStatValue.single(45),
  }, builtIn: true, tip: 'gear'),
];

/// (id, blade, ratchet, bit, name)
final _stock = <(String, String, String?, String, String?)>[
  ('dran', _b('1'), _r('1'), _t('1'), null),
  ('knight', _b('5'), _r('4'), _t('3'), null),
  ('wizard', _b('9'), _r('8'), _t('5'), null),
  ('hells', _b('11'), _r('2'), _t('4'), null),
  ('cobalt', _b('4'), null, _t('9'), 'Cobalt Turbo'),
  ('unicorn', _b('12'), _r('6'), _t('8'), null),
  ('griffon', _b('13'), null, _t('1'), null),
];
