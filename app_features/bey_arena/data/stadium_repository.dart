import 'dart:convert';

import 'package:flutter/services.dart';

import '../engine/stadium/stadium.dart';

class StadiumInfo {
  const StadiumInfo({
    required this.id,
    required this.name,
    this.diameterMm = 420,
    this.concavity = 1,
    this.obstructions = const {},
    this.barrierRestitution = 0.55,
  });
  final String id;
  final String name;
  final double diameterMm;
  final double concavity;

  /// stadium.json `obstructions`: SVG id or class → motion, restitution,
  /// damage (see ObstructionMotion.fromJson).
  final Map<String, Map<Object?, Object?>> obstructions;
  final double barrierRestitution;
}

/// Stadiums from `assets/bey_arena/stadiums/<id>/`: platform.svg (required),
/// rail.svg, pockets.svg, xtreme.svg, decorations.svg, barriers.svg,
/// obstructions.svg and stadium.json.
class StadiumRepository {
  StadiumRepository(this._bundle, {required this.ids, this.basePath = 'assets/bey_arena/stadiums'});

  final AssetBundle _bundle;
  final List<String> ids;
  final String basePath;
  final Map<String, Future<StadiumSpec>> _cache = {};
  Future<List<StadiumInfo>>? _list;

  Future<String?> _maybe(String path) async {
    try {
      return await _bundle.loadString(path);
    } catch (_) {
      return null;
    }
  }

  Future<StadiumInfo> _info(String id) async {
    final raw = await _maybe('$basePath/$id/stadium.json');
    var name = id;
    var diameter = 420.0, concavity = 1.0, barrierRestitution = 0.55;
    final obstructions = <String, Map<Object?, Object?>>{};
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map;
        name = '${j['name'] ?? id}';
        diameter = (j['diameterMm'] as num?)?.toDouble() ?? diameter;
        concavity = (j['concavity'] as num?)?.toDouble() ?? concavity;
        barrierRestitution = (j['barrierRestitution'] as num?)?.toDouble() ?? barrierRestitution;
        final o = j['obstructions'];
        if (o is Map) {
          o.forEach((k, v) {
            if (v is Map) obstructions['$k'] = Map<Object?, Object?>.from(v);
          });
        }
      } catch (_) {}
    }
    return StadiumInfo(
      id: id,
      name: name,
      diameterMm: diameter,
      concavity: concavity,
      obstructions: obstructions,
      barrierRestitution: barrierRestitution,
    );
  }

  Future<List<StadiumInfo>> list() => _list ??= Future.wait(ids.map(_info));

  Future<StadiumSpec> load(String id) => _cache[id] ??= () async {
        final info = await _info(id);
        final platform = await _maybe('$basePath/$id/platform.svg');
        if (platform == null) {
          throw StateError('Stadium "$id" has no platform.svg.');
        }
        return StadiumSpec.fromLayers(
          StadiumLayers(
            platform: platform,
            rail: await _maybe('$basePath/$id/rail.svg'),
            pockets: await _maybe('$basePath/$id/pockets.svg'),
            xtreme: await _maybe('$basePath/$id/xtreme.svg'),
            decorations: await _maybe('$basePath/$id/decorations.svg'),
            barriers: await _maybe('$basePath/$id/barriers.svg'),
            obstructions: await _maybe('$basePath/$id/obstructions.svg'),
          ),
          id: id,
          name: info.name,
          diameterMm: info.diameterMm,
          concavity: info.concavity,
          obstructionConfig: info.obstructions,
          barrierRestitution: info.barrierRestitution,
        );
      }();
}
