import 'dart:convert';

import 'package:flutter/services.dart';

import '../engine/core/vec2.dart';
import '../engine/stadium/stadium.dart';

class StadiumInfo {
  const StadiumInfo({
    required this.id,
    required this.name,
    this.diameterMm = 420,
    this.concavity = 1,
    this.obstructions = const {},
    this.barrierRestitution = 0.55,
    this.description,
    this.floor = const FloorShape(),
    this.spawns,
  });
  final String id;
  final String name;
  final double diameterMm;
  final double concavity;

  /// stadium.json `obstructions`: SVG id or class → motion, restitution,
  /// damage (see ObstructionMotion.fromJson).
  final Map<String, Map<Object?, Object?>> obstructions;
  final double barrierRestitution;

  /// One line for the stadium picker.
  final String? description;

  /// How the floor falls: slant, dish, tilt (see FloorShape.fromJson).
  final FloorShape floor;

  /// Drop points in mm from the centre, side A first (null = left, right).
  final List<Vec2>? spawns;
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
    String? description;
    var floor = const FloorShape();
    List<Vec2>? spawns;
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map;
        name = '${j['name'] ?? id}';
        diameter = (j['diameterMm'] as num?)?.toDouble() ?? diameter;
        concavity = (j['concavity'] as num?)?.toDouble() ?? concavity;
        barrierRestitution = (j['barrierRestitution'] as num?)?.toDouble() ?? barrierRestitution;
        if (j['description'] is String) description = j['description'] as String;
        if (j['floor'] is Map) floor = FloorShape.fromJson(j['floor'] as Map);
        final sp = [
          if (j['spawns'] is List)
            for (final e in j['spawns'] as List)
              if (e is List && e.length >= 2 && e[0] is num && e[1] is num)
                Vec2((e[0] as num).toDouble(), (e[1] as num).toDouble()),
        ];
        if (sp.length >= 2) spawns = sp;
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
      description: description,
      floor: floor,
      spawns: spawns,
    );
  }

  /// The stadiums whose files are there.
  Future<List<StadiumInfo>> list() => _list ??= () async {
        final found = await Future.wait(ids.map((id) async =>
            await _maybe('$basePath/$id/platform.svg') == null
                ? null
                : await _info(id)));
        return found.whereType<StadiumInfo>().toList();
      }();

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
          floor: info.floor,
          spawnsMm: info.spawns,
        );
      }();
}
