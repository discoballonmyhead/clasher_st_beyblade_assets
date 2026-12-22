import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';

/// The platform's floor in the third dimension: a slant that falls from the
/// edge toward the middle, and a concave dish in the middle. It follows the
/// platform's outline, so an oval, a triangle or a hexagon slants from every
/// one of its own edges instead of from an imaginary circle.
class BowlShape {
  BowlShape._(this._rim, this.meanRadius);

  /// [outline]s limit the floor from the centre: the platform, and a frame's
  /// opening when it covers part of the platform.
  factory BowlShape.of(List<Polygon> outlines, double fallbackRadius) {
    final raw = List<double>.generate(_n, (i) {
      final dir = Vec2.polar(1, 2 * math.pi * i / _n);
      var r = double.infinity;
      for (final o in outlines) {
        var far = 0.0;
        for (final e in o.edges) {
          final ab = e.b - e.a;
          final den = dir.cross(ab);
          if (den.abs() < 1e-12) continue;
          final t = e.a.cross(ab) / den;
          final s = e.a.cross(dir) / den;
          if (t > far && s >= 0 && s <= 1) far = t;
        }
        if (far > 0) r = math.min(r, far);
      }
      return r.isFinite ? r : fallbackRadius;
    });
    // Round the corners off so the slant turns smoothly across them.
    var cur = raw;
    for (var k = 0; k < 3; k++) {
      cur = [
        for (var i = 0; i < _n; i++)
          () {
            var sum = 0.0;
            for (var j = -5; j <= 5; j++) {
              sum += cur[(i + j + _n) % _n];
            }
            return sum / 11;
          }()
      ];
    }
    return BowlShape._(cur, cur.reduce((a, b) => a + b) / _n);
  }

  static const _n = 360;
  final List<double> _rim;
  final double meanRadius;

  /// Distance from the centre to the edge in the direction of [p].
  double rimAt(Vec2 p) {
    if (p.length2 < 1e-12) return meanRadius;
    var a = p.angle / (2 * math.pi) * _n;
    if (a < 0) a += _n;
    final i = a.floor();
    final f = a - i;
    return _rim[i % _n] * (1 - f) + _rim[(i + 1) % _n] * f;
  }

  /// 0 at the centre, 1 at the edge.
  double shareAt(Vec2 p) => p.length / rimAt(p);

  /// Uphill direction at [p], longer where the floor rises over a shorter
  /// distance (1 = the mean radius).
  Vec2 uphill(Vec2 p) {
    final r = p.length;
    if (r < 1e-6) return Vec2.zero;
    final rim = rimAt(p);
    final radial = p / r;
    const d = 2 * math.pi / _n;
    final slope = (rimAt(p.rotate(d)) - rimAt(p.rotate(-d))) / (2 * d);
    return (radial * (1 / rim) + radial.perp * (-slope / (rim * rim))) * meanRadius;
  }
}
