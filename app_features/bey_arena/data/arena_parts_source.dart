import '../../beyblade/domain/entities/entities.dart' as cat;
import '../../beyblade/domain/repositories/beyblade_data_repo.dart';
import '../engine/data/part_mechanics.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';
import 'beyblade_adapter.dart';
import 'mechanics_loader.dart';

/// Where the arena gets its parts. The main app and the test app both use
/// [CatalogPartsSource]; tests can pass a fixed list.
abstract class ArenaPartsSource {
  Future<List<PartSpec>> blades();
  Future<List<PartSpec>> ratchets();
  Future<List<PartSpec>> bits();

  /// Ready-made beys: the player's saved combos first, then stock combos.
  Future<List<BeyBuild>> presets();

  /// A bey from part ids (null when a part is missing).
  Future<BeyBuild?> build({
    required String id,
    required String bladeId,
    String? ratchetId,
    required String bitId,
    Map<PartKind, int> modes = const {},
    int level = 1,
    String? name,
  });
}

/// Reads the beyblade feature's catalog (BeybladeDataRepo). Only unibody
/// blades are used (no CX breakdown parts).
class CatalogPartsSource implements ArenaPartsSource {
  CatalogPartsSource(this._repo, this._mechanics);

  final BeybladeDataRepo _repo;
  final MechanicsLoader _mechanics;

  Future<BeybladeAdapter>? _adapter;
  Future<List<PartSpec>>? _blades, _ratchets, _bits;

  Future<BeybladeAdapter> _ad() => _adapter ??= _mechanics.load().then(
        (PartMechanicsCatalog m) => BeybladeAdapter(mechanics: m),
      );

  static List<PartSpec> _sorted(Iterable<PartSpec> parts) =>
      parts.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Future<List<PartSpec>> blades() => _blades ??= () async {
        final a = await _ad();
        return linkSplitBlades(_sorted((await _repo.getAllBlades()).map(a.blade)));
      }();

  @override
  Future<List<PartSpec>> ratchets() => _ratchets ??= () async {
        final a = await _ad();
        return _sorted((await _repo.getAllRatchets()).map(a.ratchet));
      }();

  @override
  Future<List<PartSpec>> bits() => _bits ??= () async {
        final a = await _ad();
        return _sorted((await _repo.getAllBits()).map(a.bit));
      }();

  Future<PartSpec?> _find(Future<List<PartSpec>> list, String? id) async {
    if (id == null) return null;
    for (final p in await list) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<BeyBuild?> build({
    required String id,
    required String bladeId,
    String? ratchetId,
    required String bitId,
    Map<PartKind, int> modes = const {},
    int level = 1,
    String? name,
  }) async {
    final blade = await _find(blades(), bladeId);
    final bit = await _find(bits(), bitId);
    if (blade == null || bit == null || PartSpec.conflict(blade, bit)) return null;
    final builtIn = blade.integratedRatchet || bit.integratedRatchet;
    final ratchet = builtIn ? null : await _find(ratchets(), ratchetId);
    if (!builtIn && ratchetId != null && ratchet == null) return null;
    return BeyBuild(
      id: id,
      blade: blade,
      ratchet: ratchet,
      bit: bit,
      modes: modes,
      level: level,
      name: name,
    );
  }

  Future<BeyBuild?> _fromLoadout(String id, cat.BeybladeLoadout l, String? name) {
    final blade = l.bladeDataId;
    if (blade == null) return Future.value(null); // CX: not used here
    return build(
      id: id,
      bladeId: PartSpec.scopedId(PartKind.blade, blade),
      ratchetId: PartSpec.scopedIdOrNull(PartKind.ratchet, l.ratchetDataId),
      bitId: PartSpec.scopedId(PartKind.bit, l.bitDataId),
      name: name,
    );
  }

  @override
  Future<List<BeyBuild>> presets() async {
    final out = <BeyBuild>[];
    final seen = <String>{};
    void add(BeyBuild? b) {
      if (b == null) return;
      final key = '${b.blade.id}|${b.ratchet?.id}|${b.bit.id}';
      if (seen.add(key)) out.add(b);
    }

    try {
      for (final c in await _repo.getAllCombos()) {
        add(await _fromLoadout('combo:${c.id}', c.loadout, c.name));
      }
    } catch (_) {
      // No saved combos (signed out, or the test app): stock combos only.
    }
    try {
      for (final s in await _repo.getAllStockCombos()) {
        add(await _fromLoadout('stock:${s.stockComboId}', s.loadout, null));
      }
    } catch (_) {}
    return out;
  }
}

/// A fixed list of parts (tests, previews, or before the catalog syncs).
class StaticPartsSource implements ArenaPartsSource {
  StaticPartsSource(List<PartSpec> blades, this._ratchets, this._bits, [this._presets = const []])
      : _blades = linkSplitBlades(blades);

  final List<PartSpec> _blades, _ratchets, _bits;
  final List<BeyBuild> _presets;

  @override
  Future<List<PartSpec>> blades() async => _blades;
  @override
  Future<List<PartSpec>> ratchets() async => _ratchets;
  @override
  Future<List<PartSpec>> bits() async => _bits;
  @override
  Future<List<BeyBuild>> presets() async => _presets;

  @override
  Future<BeyBuild?> build({
    required String id,
    required String bladeId,
    String? ratchetId,
    required String bitId,
    Map<PartKind, int> modes = const {},
    int level = 1,
    String? name,
  }) async {
    PartSpec? f(List<PartSpec> l, String? i) => i == null ? null : l.where((p) => p.id == i || PartSpec.scopedId(p.kind, p.id) == i).firstOrNull;
    final b = f(_blades, bladeId), t = f(_bits, bitId);
    if (b == null || t == null || PartSpec.conflict(b, t)) return null;
    final r = b.integratedRatchet || t.integratedRatchet ? null : f(_ratchets, ratchetId);
    return BeyBuild(id: id, blade: b, ratchet: r, bit: t, modes: modes, level: level, name: name);
  }
}
