import 'package:flutter/services.dart';

import '../engine/data/ability_catalog.dart';
import '../engine/data/part_mechanics.dart';

/// Loads `part_mechanics.json` and `abilities.json` once. A missing or broken file gives no
/// mechanics instead of an error, so battles still run.
class MechanicsLoader {
  MechanicsLoader(this._bundle,
      {this.path = 'assets/bey_arena/config/part_mechanics.json',
      this.abilitiesPath = 'assets/bey_arena/config/abilities.json'});

  final AssetBundle _bundle;
  final String path, abilitiesPath;
  Future<PartMechanicsCatalog>? _future;

  Future<PartMechanicsCatalog> load() => _future ??= () async {
        final parts = await _read(path, PartMechanicsCatalog.fromJsonString);
        final abilities = await _read(abilitiesPath, AbilityCatalog.fromJsonString);
        return (parts ?? PartMechanicsCatalog.empty)
            .withAbilities(abilities ?? AbilityCatalog.empty);
      }();

  Future<T?> _read<T>(String path, T Function(String) parse) async {
    try {
      return parse(await _bundle.loadString(path));
    } catch (_) {
      return null;
    }
  }
}
