import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';
import 'obstruction.dart';
import 'svg_geometry.dart';

export 'obstruction.dart';

enum PocketKind { over, xtreme }

class Pocket {
  const Pocket(this.shape, this.kind);
  final Polygon shape;
  final PocketKind kind;
}

/// The raw layer SVGs, all drawn in the same viewBox.
class StadiumLayers {
  const StadiumLayers({
    required this.platform,
    this.rail,
    this.pockets,
    this.xtreme,
    this.decorations,
    this.barriers,
    this.obstructions,
  });

  final String platform;
  final String? rail;
  final String? pockets;
  final String? xtreme;
  final String? decorations;

  /// Still shapes beys bounce off (inside the platform).
  final String? barriers;

  /// Shapes that can move (see stadium.json `obstructions`).
  final String? obstructions;
}

/// A stadium in millimetres, centred on the platform (0, 0 is the middle;
/// y grows downwards like the SVG).
class StadiumSpec {
  StadiumSpec._({
    required this.id,
    required this.name,
    required this.layers,
    required this.platform,
    required this.rails,
    required this.pockets,
    required this.xtremeZones,
    required this.decorations,
    required this.walls,
    required this.radiusMm,
    required this.diameterMm,
    required this.concavity,
    required this.svgViewBox,
    required this.svgCenter,
    required this.mmPerUnit,
    required this.spawns,
    required this.barriers,
    required this.obstructions,
    required this.colliders,
    required this.colliderOwner,
    required this.barrierRestitution,
    required double innerRadius,
    this.railBandMm,
  })  : grid = SegmentGrid(colliders),
        _inner2 = innerRadius * innerRadius;

  /// The Xtreme rail as a ring on the platform (inner, outer radius in mm),
  /// from the rail layer, else the Xtreme zones; null when neither exists
  /// (the battle then uses `XtremeConfig.railShare`). The rail is part of the
  /// floor, not a wall: touching it can catch the bey.
  final (double, double)? railBandMm;

  final String id;
  final String name;
  final StadiumLayers layers;
  final Polygon platform;
  final List<Polygon> rails;
  final List<Pocket> pockets;
  final List<Polygon> xtremeZones;
  final List<Polygon> decorations;

  /// Platform outline minus the pocket gaps: where beys bounce.
  final List<Segment> walls;

  /// Farthest outline point from the centre.
  final double radiusMm;
  final double diameterMm;

  /// Bowl depth factor (1 = standard).
  final double concavity;

  /// For renderers drawing the original SVGs: svg = center + mm / mmPerUnit.
  final Rect2 svgViewBox;
  final Vec2 svgCenter;
  final double mmPerUnit;

  final List<Vec2> spawns;

  /// Still shapes inside the platform that beys bounce off.
  final List<Polygon> barriers;

  /// Shapes that may move; positions are functions of battle time.
  final List<Obstruction> obstructions;

  /// Every static segment a bey can hit: the platform walls, then the
  /// barrier edges. [colliderOwner] is -1 for a platform wall, else the
  /// barrier's index.
  final List<Segment> colliders;
  final List<int> colliderOwner;
  final double barrierRestitution;

  /// [colliders] bucketed by area, for fast lookups.
  final SegmentGrid grid;

  /// Squared radius of the circle around the centre that is surely on the
  /// platform (skips the polygon test for most of the bowl).
  final double _inner2;

  Vec2 toSvg(Vec2 mm) => svgCenter + mm / mmPerUnit;
  Vec2 fromSvg(Vec2 svg) => (svg - svgCenter) * mmPerUnit;

  /// Builds a stadium from its layer SVGs. The platform's longer side is
  /// scaled to [diameterMm].
  factory StadiumSpec.fromLayers(
    StadiumLayers layers, {
    String id = 'stadium',
    String name = 'Stadium',
    double diameterMm = 420,
    double concavity = 1,
    double wallStepMm = 8,
    List<Vec2>? spawnsMm,
    Map<String, Map<Object?, Object?>> obstructionConfig = const {},
    double barrierRestitution = 0.55,
  }) {
    final plat = SvgGeometry.parse(layers.platform);
    if (plat.polygons.isEmpty) {
      throw const FormatException('platform.svg has no shape.');
    }
    final platformSvg = plat.polygons.reduce((a, b) => a.area >= b.area ? a : b);
    final b = platformSvg.bounds;
    final mmPerUnit = diameterMm / math.max(b.width, b.height);
    final center = b.center;
    Vec2 toMm(Vec2 v) => (v - center) * mmPerUnit;
    List<Polygon> layer(String? svg) => svg == null
        ? const []
        : SvgGeometry.parse(svg).polygons.map((p) => p.map(toMm)).toList();

    final platform = platformSvg.map(toMm);
    final pockets = [
      for (final p in layer(layers.pockets))
        Pocket(p, (p.hasTag('xtreme') || p.hasTag('extreme')) ? PocketKind.xtreme : PocketKind.over),
    ];

    final walls = <Segment>[];
    for (final e in platform.edges) {
      final n = math.max(1, (e.length / wallStepMm).ceil());
      for (var k = 0; k < n; k++) {
        final a = e.a + (e.b - e.a) * (k / n);
        final c = e.a + (e.b - e.a) * ((k + 1) / n);
        final mid = (a + c) * 0.5;
        if (pockets.any((p) => p.shape.contains(mid))) continue;
        walls.add(Segment(a, c));
      }
    }
    final radius = platform.points.map((p) => p.length).reduce(math.max);
    var inner = double.infinity;
    for (final e in platform.edges) {
      inner = math.min(inner, e.closest(Vec2.zero).length);
    }
    if (!platform.contains(Vec2.zero)) inner = 0;

    final barriers = layer(layers.barriers).where((p) => p.isValid).toList();
    final colliders = List<Segment>.of(walls);
    final owner = List<int>.filled(walls.length, -1, growable: true);
    for (var i = 0; i < barriers.length; i++) {
      for (final e in barriers[i].edges) {
        colliders.add(e);
        owner.add(i);
      }
    }

    final obstructions = <Obstruction>[];
    for (final p in layer(layers.obstructions)) {
      if (!p.isValid) continue;
      Map<Object?, Object?>? cfg;
      for (final entry in obstructionConfig.entries) {
        final key = entry.key.toLowerCase();
        if (p.id == key || p.hasTag(key)) {
          cfg = entry.value;
          break;
        }
      }
      double numOr(Object? v, double d) => v is num ? v.toDouble() : d;
      obstructions.add(Obstruction(
        id: p.id,
        shape: p,
        motion: cfg == null ? ObstructionMotion.none : ObstructionMotion.fromJson(cfg),
        restitution: numOr(cfg?['restitution'], 0.7).clamp(0.0, 1.0),
        damage: math.max(0.0, numOr(cfg?['damage'], 0)),
      ));
    }

    return StadiumSpec._(
      id: id,
      name: name,
      layers: layers,
      platform: platform,
      rails: layer(layers.rail),
      pockets: pockets,
      xtremeZones: layer(layers.xtreme),
      decorations: layer(layers.decorations),
      walls: walls,
      radiusMm: radius,
      diameterMm: diameterMm,
      concavity: concavity,
      svgViewBox: plat.viewBox,
      svgCenter: center,
      mmPerUnit: mmPerUnit,
      spawns: spawnsMm ??
          [
            Vec2(-radius * 0.45, 0),
            Vec2(radius * 0.45, 0),
            Vec2(0, -radius * 0.45),
            Vec2(0, radius * 0.45),
          ],
      barriers: barriers,
      obstructions: obstructions,
      colliders: colliders,
      colliderOwner: owner,
      barrierRestitution: barrierRestitution,
      innerRadius: inner,
      railBandMm: _band(layer(layers.rail)) ?? _band(layer(layers.xtreme)),
    );
  }

  static (double, double)? _band(List<Polygon> shapes) {
    var lo = double.infinity, hi = 0.0;
    for (final p in shapes) {
      for (final v in p.points) {
        final r = v.length;
        if (r < lo) lo = r;
        if (r > hi) hi = r;
      }
    }
    if (hi <= 0 || lo >= hi) return null;
    return (lo, hi);
  }

  /// The rail ring in mm: [railBandMm], else [fallbackShare] of the radius.
  (double, double) railBand((double, double) fallbackShare) =>
      railBandMm ?? (fallbackShare.$1 * radiusMm, fallbackShare.$2 * radiusMm);

  /// Whether a bey of radius [margin] at [p] touches the rail ring.
  bool touchesRail(Vec2 p, (double, double) band, {double margin = 0}) {
    final r = p.length;
    return r >= band.$1 - margin && r <= band.$2 + margin;
  }

  /// Bowl height (0 in the middle, [concavity] at the rim).
  double heightAt(Vec2 p) {
    final r = (p.length / radiusMm).clamp(0.0, 1.2);
    return concavity * r * r;
  }

  /// Slope acceleration toward the middle, for a pull of [pull] at the rim.
  /// The centre circle ([centerShare] of the radius) is more concave: its
  /// slope is [centerBoost] times steeper, fading to the outer bowl's at its
  /// edge.
  Vec2 slopeAccel(Vec2 p, double pull, {double centerShare = 0, double centerBoost = 0}) {
    final r = p.length / radiusMm;
    if (r < 1e-6) return Vec2.zero;
    var k = pull * concavity * math.min(r, 1.2);
    if (centerShare > 0 && centerBoost > 0 && r < centerShare) {
      // Extra pull peaks halfway out and is 0 at the centre and the edge,
      // so there is no step in force at the rim of the dish.
      final t = r / centerShare;
      k += pull * concavity * centerBoost * centerShare * 4 * t * (1 - t);
    }
    return p.normalized * -k;
  }

  bool onPlatform(Vec2 p) => p.length2 < _inner2 || platform.contains(p);

  Pocket? pocketAt(Vec2 p) {
    for (final k in pockets) {
      if (k.shape.contains(p)) return k;
    }
    return null;
  }

  bool inXtreme(Vec2 p, {double margin = 0}) {
    for (final z in xtremeZones) {
      if (z.contains(p)) return true;
      if (margin > 0 && z.distanceToOutline(p) <= margin) return true;
    }
    return false;
  }

  /// Nearest point of the Xtreme zones (for the X-Dash), or null.
  Vec2? nearestXtreme(Vec2 p) {
    Vec2? best;
    var bestD = double.infinity;
    for (final z in xtremeZones) {
      final c = z.centroid;
      final d = (c - p).length2;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    return best;
  }

  /// Direction along the rail at [p] (unit vector, counter-clockwise on
  /// screen when [sign] is +1).
  Vec2 railTangent(Vec2 p, double sign) {
    final radial = p.normalized;
    return Vec2(-radial.y, radial.x) * sign;
  }
}
