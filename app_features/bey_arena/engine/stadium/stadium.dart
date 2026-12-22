import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';
import 'bowl.dart';
import 'obstruction.dart';
import 'rail.dart';
import 'svg_geometry.dart';

export 'bowl.dart';
export 'obstruction.dart';
export 'rail.dart';

enum PocketKind { over, xtreme }

class Pocket {
  const Pocket(this.shape, this.kind);
  final Polygon shape;
  final PocketKind kind;
}

/// How the floor falls (stadium.json `floor`). Null = the physics config's.
class FloorShape {
  const FloorShape({this.slant, this.dishRadius, this.dishDepth, this.tilt = Vec2.zero});

  /// 0 = a round bowl (steeper toward the edge), 1 = a straight slant all
  /// the way down to the dish.
  final double? slant;

  /// The concave dish in the middle: its share of the way to the edge, and
  /// how much deeper it is than the slant around it.
  final double? dishRadius;
  final double? dishDepth;

  /// The whole platform leaning one way: direction downhill, length = share
  /// of the slant's pull.
  final Vec2 tilt;

  /// `{"slant": 0.7, "dish": {"radius": 0.22, "depth": 2}, "tilt":
  /// {"towards": 90, "amount": 0.1}}` (degrees, 0 = right, 90 = down).
  factory FloorShape.fromJson(Map<Object?, Object?> j) {
    double? n(Object? v) => v is num ? v.toDouble() : null;
    final dish = j['dish'], tilt = j['tilt'];
    return FloorShape(
      slant: n(j['slant'])?.clamp(0.0, 1.0),
      dishRadius: dish is Map ? n(dish['radius'])?.clamp(0.0, 0.9) : null,
      dishDepth: dish is Map ? n(dish['depth'])?.clamp(0.0, 10.0) : null,
      tilt: tilt is Map
          ? Vec2.polar((n(tilt['amount']) ?? 0).clamp(0.0, 0.8),
              (n(tilt['towards']) ?? 0) * math.pi / 180)
          : Vec2.zero,
    );
  }
}

/// The raw layer SVGs. Draw them all in the same viewBox; a layer with
/// another one is fitted into the platform's, like an image would be.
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

  /// Still shapes beys bounce off. A shape with a hole around the middle is
  /// the stadium's boundary: the walls are the edges of its opening.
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
    required this.bowl,
    required this.floor,
    required this.rail,
    required this.railLines,
    required this.bounds,
    this.railBandMm,
  })  : grid = SegmentGrid(colliders),
        _inner2 = innerRadius * innerRadius;

  /// The rail beys ride, following the drawn one (null = no rail layer).
  final RailPath? rail;

  /// The slanted floor and its dish.
  final BowlShape bowl;
  final FloorShape floor;

  /// Everything there is to draw, in mm.
  final Rect2 bounds;

  /// Nearest and farthest the drawn rail gets from the centre. LEGACY: the
  /// battle rides [rail]; this is only a summary.
  final (double, double)? railBandMm;

  final String id;
  final String name;
  final StadiumLayers layers;
  final Polygon platform;
  /// Rails drawn as a band.
  final List<Region> rails;

  /// Rails drawn as a line: points, closed, width in mm.
  final List<(List<Vec2>, bool, double)> railLines;
  final List<Pocket> pockets;

  /// xtreme.svg shapes that lie on the platform (just drawn). One that
  /// reaches over its edge is the Xtreme pocket instead, in [pockets].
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

  /// Still shapes that beys bounce off, and the boundary around the
  /// platform and its pockets.
  final List<Region> barriers;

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
    FloorShape floor = const FloorShape(),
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

    /// A layer's shapes and its own way to mm (it may use another viewBox).
    (SvgGeometry, Vec2 Function(Vec2), double)? read(String? svg) {
      if (svg == null) return null;
      final g = SvgGeometry.parse(svg);
      final from = g.viewBox, to = plat.viewBox;
      if (from.width <= 0 || from.height <= 0) return (g, toMm, mmPerUnit);
      final k = math.min(to.width / from.width, to.height / from.height);
      return (g, (v) => toMm(to.center + (v - from.center) * k), k * mmPerUnit);
    }

    List<Polygon> polygons(String? svg) {
      final l = read(svg);
      return l == null ? const [] : [for (final p in l.$1.polygons) p.map(l.$2)];
    }

    List<Region> regions(String? svg) {
      final l = read(svg);
      return l == null ? const [] : [for (final r in l.$1.regions) r.map(l.$2)];
    }

    final platform = platformSvg.map(toMm);
    final barriers = regions(layers.barriers).where((r) => r.isValid).toList();

    bool reachesOver(Polygon p) =>
        p.points.any((v) => !platform.contains(v) && platform.distanceToOutline(v) > 6);
    final xtremeZones = <Polygon>[];
    final pockets = [
      for (final p in polygons(layers.pockets))
        Pocket(p, (p.hasTag('xtreme') || p.hasTag('extreme')) ? PocketKind.xtreme : PocketKind.over),
    ];
    for (final p in polygons(layers.xtreme)) {
      if (reachesOver(p)) {
        pockets.add(Pocket(p, PocketKind.xtreme));
      } else {
        xtremeZones.add(p);
      }
    }

    // The platform's edge is a wall, open where a pocket is attached.
    final walls = <Segment>[];
    for (final e in platform.edges) {
      final n = math.max(1, (e.length / wallStepMm).ceil());
      final out = e.dir.perp;
      for (var k = 0; k < n; k++) {
        final a = e.a + (e.b - e.a) * (k / n);
        final c = e.a + (e.b - e.a) * ((k + 1) / n);
        final mid = (a + c) * 0.5;
        final open = pockets.any((p) =>
            p.shape.contains(mid) ||
            p.shape.contains(mid + out * pocketGapMm) ||
            p.shape.contains(mid - out * pocketGapMm));
        if (open || barriers.any((w) => w.contains(mid))) continue;
        walls.add(Segment(a, c));
      }
    }
    final radius = platform.points.map((p) => p.length).reduce(math.max);
    var inner = double.infinity;
    for (final e in platform.edges) {
      inner = math.min(inner, e.closest(Vec2.zero).length);
    }
    if (!platform.contains(Vec2.zero)) inner = 0;

    final colliders = List<Segment>.of(walls);
    final owner = List<int>.filled(walls.length, -1, growable: true);
    final openings = <Polygon>[];
    for (var i = 0; i < barriers.length; i++) {
      final w = barriers[i];
      final frame = w.surrounds(Vec2.zero);
      final outer = w.outer;
      for (final ring in w.rings) {
        if (frame && identical(ring, outer)) continue; // the far side
        if (frame && ring.contains(Vec2.zero)) openings.add(ring);
        for (final e in ring.edges) {
          colliders.add(e);
          owner.add(i);
        }
      }
    }
    final bowl = BowlShape.of([platform, ...openings], radius);

    /// Where a bey's body fits: off the walls by its radius.
    final wallGrid = SegmentGrid(colliders);
    Vec2 clear(Vec2 p) {
      var q = p;
      for (var pass = 0; pass < 3; pass++) {
        for (final i in wallGrid.near(q, railClearanceMm)) {
          final d = q - colliders[i].closest(q);
          final dist = d.length;
          if (dist >= railClearanceMm || dist < 1e-9) continue;
          final inSolid =
              owner[i] < 0 ? !platform.contains(q) : barriers[owner[i]].contains(q);
          q = q + d / dist * (inSolid ? -(dist + railClearanceMm) : railClearanceMm - dist);
        }
      }
      return q;
    }

    RailPath? rail;
    final rails = <Region>[];
    final railLines = <(List<Vec2>, bool, double)>[];
    if (read(layers.rail) case final layer?) {
      final (g, map, scale) = layer;
      for (final s in g.shapes) {
        final path = RailPath.fromShape(s, map, scale, clear: clear);
        if (path != null && (rail == null || path.length > rail.length)) rail = path;
        if (s.isLine) {
          for (var i = 0; i < s.lines.length; i++) {
            railLines.add((
              [for (final p in s.lines[i]) map(p)],
              s.closed[i],
              s.strokeWidth * scale,
            ));
          }
        } else if (s.region case final band?) {
          rails.add(band.map(map));
        }
      }
    }

    final obstructions = <Obstruction>[];
    for (final p in polygons(layers.obstructions)) {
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

    var bounds = platform.bounds;
    for (final p in pockets) {
      bounds = bounds.union(p.shape.bounds);
    }
    for (final w in barriers) {
      bounds = bounds.union(w.bounds);
    }

    return StadiumSpec._(
      id: id,
      name: name,
      layers: layers,
      platform: platform,
      rails: rails,
      railLines: railLines,
      pockets: pockets,
      xtremeZones: xtremeZones,
      decorations: polygons(layers.decorations),
      walls: walls,
      radiusMm: radius,
      diameterMm: diameterMm,
      concavity: concavity,
      svgViewBox: plat.viewBox,
      svgCenter: center,
      mmPerUnit: mmPerUnit,
      spawns: spawnsMm ??
          [
            for (final d in const [Vec2(-1, 0), Vec2(1, 0), Vec2(0, -1), Vec2(0, 1)])
              d * (bowl.rimAt(d) * 0.45),
          ],
      barriers: barriers,
      obstructions: obstructions,
      colliders: colliders,
      colliderOwner: owner,
      barrierRestitution: barrierRestitution,
      innerRadius: inner,
      bowl: bowl,
      floor: floor,
      rail: rail,
      bounds: bounds,
      railBandMm: rail == null ? null : _band(rail.points),
    );
  }

  /// A pocket this close to the platform's edge is attached to it.
  static const pocketGapMm = 6.0;

  /// Room a riding bey needs between the rail and the wall behind it.
  static const railClearanceMm = 22.0;

  static (double, double)? _band(List<Vec2> points) {
    var lo = double.infinity, hi = 0.0;
    for (final v in points) {
      final r = v.length;
      if (r < lo) lo = r;
      if (r > hi) hi = r;
    }
    if (hi <= 0 || lo >= hi) return null;
    return (lo, hi);
  }

  /// The rail beys ride: the drawn one, or (without a rail layer) a loop
  /// along the platform's edge at [share] of the way out.
  RailPath? railOr((double, double) share) => rail ?? (_edgeRail ??= RailPath.fromLine([
        for (var i = 0; i < 180; i++)
          () {
            final d = Vec2.polar(1, i * math.pi / 90);
            return d * (bowl.rimAt(d) * 0.5 * (share.$1 + share.$2));
          }()
      ], closed: true));
  RailPath? _edgeRail;

  /// Distance from the centre to the platform's edge in [p]'s direction.
  double rimAt(Vec2 p) => bowl.rimAt(p);

  /// Bowl height (0 in the middle, [concavity] at the edge).
  double heightAt(Vec2 p) {
    final t = bowl.shareAt(p).clamp(0.0, 1.2);
    final k = floor.slant ?? 0.6;
    return concavity * ((1 - k) * t * t + k * t) - p.dot(floor.tilt) / bowl.meanRadius;
  }

  /// Slope acceleration downhill, for a pull of [pull] at the edge. The
  /// floor slants down from every edge of the platform ([slant]: 0 = a bowl
  /// that flattens toward the middle, 1 = an even slant) into a dish
  /// ([centerShare] of the way out) that is up to [centerBoost] times deeper,
  /// so beys settle in the middle. The stadium's own [floor] comes first.
  Vec2 slopeAccel(Vec2 p, double pull,
      {double centerShare = 0, double centerBoost = 0, double slant = 0}) {
    final lean = floor.tilt * (pull * concavity);
    final t = bowl.shareAt(p);
    if (t < 1e-6) return lean;
    final dish = floor.dishRadius ?? centerShare;
    final boost = floor.dishDepth ?? centerBoost;
    final k = floor.slant ?? slant;
    final even = dish > 0 ? math.min(1.0, t / dish) : 1.0;
    var a = pull * concavity * ((1 - k) * math.min(t, 1.2) + k * slantLevel * even);
    if (t < dish && boost > 0) {
      // The extra pull is strongest halfway out of the dish and gone at its
      // centre and its rim, so there is no step in force.
      final u = t / dish;
      a += pull * concavity * boost * dish * 4 * u * (1 - u);
    }
    return bowl.uphill(p) * -a + lean;
  }

  /// An even slant pulls this share of what the bowl pulls at its edge, all
  /// the way in.
  static const slantLevel = 0.6;

  bool onPlatform(Vec2 p) => p.length2 < _inner2 || platform.contains(p);

  Pocket? pocketAt(Vec2 p) {
    for (final k in pockets) {
      if (k.shape.contains(p)) return k;
    }
    return null;
  }
}
