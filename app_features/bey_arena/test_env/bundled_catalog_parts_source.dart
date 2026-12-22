import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';

import '../../beyblade/data/models/models.dart';
import '../data/arena_parts_source.dart';
import '../data/beyblade_adapter.dart';
import '../data/mechanics_loader.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';

/// For `BeyArenaSetup.partsSource` in the test app:
/// `partsSource: bundledCatalogPartsSource`.
ArenaPartsSource bundledCatalogPartsSource(GetIt sl) =>
    BundledCatalogPartsSource(rootBundle, sl<MechanicsLoader>());

/// The real catalog from the JSON sheets the main app bundles
/// (`assets/beyblade_data/`), with no Supabase, sign-in or sync. Rows go
/// through the main app's own models, so they read exactly as in the app.
///
/// Needs `blades.json`, `ratchets.json` and `bits.json`; `stockCombos.json`
/// is optional (presets). A row that can't be read is skipped.
class BundledCatalogPartsSource implements ArenaPartsSource {
  BundledCatalogPartsSource(this._bundle, this._mechanics, {this.basePath = 'assets/beyblade_data'});

  final AssetBundle _bundle;
  final MechanicsLoader _mechanics;
  final String basePath;
  Future<StaticPartsSource>? _inner;

  Future<List<Map<String, dynamic>>> _rows(String sheet, {bool optional = false}) async {
    final String raw;
    try {
      raw = await _bundle.loadString('$basePath/$sheet.json');
    } catch (_) {
      if (optional) return const [];
      rethrow;
    }
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final e in decoded)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  static List<PartSpec> _sorted(List<PartSpec> parts) =>
      parts..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Future<StaticPartsSource> _src() => _inner ??= () async {
        final a = BeybladeAdapter(mechanics: await _mechanics.load());
        final blades = <PartSpec>[], ratchets = <PartSpec>[], bits = <PartSpec>[];
        for (final r in await _rows('blades')) {
          try {
            blades.add(a.blade(BladeModel.fromSheetJson(r).toEntity()));
          } catch (_) {}
        }
        for (final r in await _rows('ratchets')) {
          try {
            ratchets.add(a.ratchet(RatchetModel.fromSheetJson(r).toEntity()));
          } catch (_) {}
        }
        for (final r in await _rows('bits')) {
          try {
            bits.add(a.bit(BitModel.fromSheetJson(r).toEntity()));
          } catch (_) {}
        }
        _sorted(blades);
        _sorted(ratchets);
        _sorted(bits);

        final parts = StaticPartsSource(blades, ratchets, bits);
        final presets = <BeyBuild>[];
        for (final r in await _rows('stockCombos', optional: true)) {
          try {
            final s = StockComboModel.fromSheetJson(r).toEntity();
            final blade = s.loadout.bladeDataId;
            if (blade == null) continue; // CX: not used in the arena
            final b = await parts.build(
              id: 'stock:${s.stockComboId}',
              bladeId: PartSpec.scopedId(PartKind.blade, blade),
              ratchetId: PartSpec.scopedIdOrNull(PartKind.ratchet, s.loadout.ratchetDataId),
              bitId: PartSpec.scopedId(PartKind.bit, s.loadout.bitDataId),
            );
            if (b != null) presets.add(b);
          } catch (_) {}
        }
        return StaticPartsSource(blades, ratchets, bits, presets);
      }();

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
