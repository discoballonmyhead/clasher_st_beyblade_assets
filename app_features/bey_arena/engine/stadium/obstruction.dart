import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';

/// How an obstruction moves. Both parts are optional and add up: a spin
/// around a pivot, then a back-and-forth slide. All functions of battle
/// time, so a seeded match replays exactly.
class ObstructionMotion {
  const ObstructionMotion({
    this.spinRadPerSec = 0,
    this.pivot,
    this.spinPhase = 0,
    this.slide = Vec2.zero,
    this.slidePeriod = 0,
    this.slidePhase = 0,
  });

  /// Rotation speed (radians/s, + = clockwise on screen) around [pivot]
  /// (stadium mm; null = the shape's own centre).
  final double spinRadPerSec;
  final Vec2? pivot;
  final double spinPhase;

  /// Slide amplitude (mm) and period (s): offset = slide × sin(2πt/period).
  final Vec2 slide;
  final double slidePeriod;
  final double slidePhase;

  bool get isStatic => spinRadPerSec == 0 && (slidePeriod <= 0 || slide == Vec2.zero);

  static const none = ObstructionMotion();

  /// From stadium.json: `{"rotate": {"speed": 60, "pivot": "self" | "centre"
  /// | [x, y], "phase": 0}, "slide": {"x": 0, "y": 40, "period": 3,
  /// "phase": 0}}`. Speeds in degrees/s, phases in degrees, sizes in mm.
  factory ObstructionMotion.fromJson(Map<Object?, Object?> j) {
    double n(Object? v, [double d = 0]) => v is num ? v.toDouble() : d;
    const deg = math.pi / 180;
    final rot = j['rotate'];
    final sl = j['slide'];
    var spin = 0.0, spinPhase = 0.0;
    Vec2? pivot;
    if (rot is Map) {
      spin = n(rot['speed']) * deg;
      spinPhase = n(rot['phase']) * deg;
      final p = rot['pivot'];
      if (p is List && p.length >= 2) {
        pivot = Vec2(n(p[0]), n(p[1]));
      } else if (p == 'centre' || p == 'center') {
        pivot = Vec2.zero;
      }
    }
    var slide = Vec2.zero;
    var period = 0.0, slidePhase = 0.0;
    if (sl is Map) {
      slide = Vec2(n(sl['x']), n(sl['y']));
      period = n(sl['period']);
      slidePhase = n(sl['phase']) * deg;
    }
    return ObstructionMotion(
      spinRadPerSec: spin,
      pivot: pivot,
      spinPhase: spinPhase,
      slide: slide,
      slidePeriod: period,
      slidePhase: slidePhase,
    );
  }
}

/// Where an obstruction is at one moment.
class ObstructionPose {
  const ObstructionPose(this.angle, this.offset, this.angularVel, this.linearVel);
  final double angle;
  final Vec2 offset;
  final double angularVel;
  final Vec2 linearVel;
}

/// A moving (or still) shape beys bounce off. [shape] is its rest position
/// in stadium millimetres.
class Obstruction {
  Obstruction({
    required this.id,
    required this.shape,
    this.motion = ObstructionMotion.none,
    this.restitution = 0.7,
    this.damage = 0,
  })  : edges = List.unmodifiable(shape.edges),
        centre = shape.centroid {
    var r = 0.0;
    for (final p in shape.points) {
      r = math.max(r, (p - centre).length);
    }
    boundRadius = r;
  }

  final String id;
  final Polygon shape;
  final List<Segment> edges;
  final ObstructionMotion motion;

  /// Bounciness of hits on it (0-1).
  final double restitution;

  /// HP taken per hit at 1000 mm/s into it (0 = none).
  final double damage;

  final Vec2 centre;
  late final double boundRadius;

  Vec2 get pivot => motion.pivot ?? centre;

  ObstructionPose poseAt(double t) {
    final m = motion;
    final angle = m.spinRadPerSec * t + m.spinPhase;
    var offset = Vec2.zero;
    var lin = Vec2.zero;
    if (m.slidePeriod > 0) {
      final w = 2 * math.pi / m.slidePeriod;
      offset = m.slide * math.sin(w * t + m.slidePhase);
      lin = m.slide * (w * math.cos(w * t + m.slidePhase));
    }
    return ObstructionPose(angle, offset, m.spinRadPerSec, lin);
  }

  /// Rest-position point → where it is now.
  Vec2 toWorld(Vec2 rest, ObstructionPose pose) =>
      pivot + (rest - pivot).rotate(pose.angle) + pose.offset;

  /// Where a point is now → rest position.
  Vec2 toRest(Vec2 world, ObstructionPose pose) =>
      pivot + (world - pose.offset - pivot).rotate(-pose.angle);

  /// Velocity of the obstruction's surface at a world point.
  Vec2 surfaceVelocity(Vec2 world, ObstructionPose pose) {
    final r = world - pose.offset - pivot;
    return Vec2(-pose.angularVel * r.y, pose.angularVel * r.x) + pose.linearVel;
  }
}

/// Segments bucketed into square cells, so a bey only tests the walls near
/// it instead of all of them.
class SegmentGrid {
  SegmentGrid(this.segments, {this.cell = 32}) : _seen = List.filled(segments.length, 0) {
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      final x0 = (math.min(s.a.x, s.b.x) / cell).floor(), x1 = (math.max(s.a.x, s.b.x) / cell).floor();
      final y0 = (math.min(s.a.y, s.b.y) / cell).floor(), y1 = (math.max(s.a.y, s.b.y) / cell).floor();
      for (var x = x0; x <= x1; x++) {
        for (var y = y0; y <= y1; y++) {
          (_cells[_key(x, y)] ??= <int>[]).add(i);
        }
      }
    }
  }

  final List<Segment> segments;
  final double cell;
  final Map<int, List<int>> _cells = {};
  final List<int> _seen;
  int _stamp = 0;

  static int _key(int x, int y) => (x + 32768) * 65536 + (y + 32768);

  /// Indexes of the segments in the cells within [radius] of [p], each once.
  List<int> near(Vec2 p, double radius) {
    _stamp++;
    final out = <int>[];
    final x0 = ((p.x - radius) / cell).floor(), x1 = ((p.x + radius) / cell).floor();
    final y0 = ((p.y - radius) / cell).floor(), y1 = ((p.y + radius) / cell).floor();
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        final list = _cells[_key(x, y)];
        if (list == null) continue;
        for (final i in list) {
          if (_seen[i] == _stamp) continue;
          _seen[i] = _stamp;
          out.add(i);
        }
      }
    }
    return out;
  }
}
