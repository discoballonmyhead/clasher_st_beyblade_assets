import 'package:flutter/services.dart';

import '../engine/data/part_mechanics.dart';

/// Loads `part_mechanics.json` once. A missing or broken file gives no
/// mechanics instead of an error, so battles still run.
class MechanicsLoader {
  MechanicsLoader(this._bundle, {this.path = 'assets/bey_arena/config/part_mechanics.json'});

  final AssetBundle _bundle;
  final String path;
  Future<PartMechanicsCatalog>? _future;

  Future<PartMechanicsCatalog> load() => _future ??= () async {
        try {
          return PartMechanicsCatalog.fromJsonString(await _bundle.loadString(path));
        } catch (_) {
          return PartMechanicsCatalog.empty;
        }
      }();
}
