import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';
import 'obstruction.dart';
import 'svg_geometry.dart';

/// A place on the rail.
class RailHit {
  const RailHit(this.at, this.point, this.distance);

  /// Distance along the rail in mm.
  final double at;
  final Vec2 point;
  final double distance;
}

/// The Xtreme rail: the line beys ride, lying on top of the platform. It
/// follows the drawn shape, whatever it is (a ring, a heart, an arc on one
/// side), instead of being guessed as a circle.
class RailPath {
  RailPath._(this.points, this.closed, this.widthMm, this.step)
      : _grid = SegmentGrid([
          for (var i = 0; i < points.length - (closed ? 0 : 1); i++)
            Segment(points[i], points[(i + 1) % points.length])
        ]),
        length = step * (points.length - (closed ? 0 : 1)) {
    final n = points.length;
    const reach = 3;
    for (var i = 0; i < n; i++) {
      if (!closed && (i < reach || i >= n - reach)) {
        _bend.add(0);
        continue;
      }
      final a = points[(i - reach + n) % n], b = points[i], c = points[(i + reach) % n];
      final t1 = b - a, t2 = c - b;
      final turn = math.atan2(t1.cross(t2), t1.dot(t2)) / (reach * step);
      _bend.add(turn * (t1.cross(-b) >= 0 ? 1 : -1));
    }
  }

  /// Evenly spaced points ([step] mm apart).
  final List<Vec2> points;

  /// A loop, or a rail with two ends.
  final bool closed;
  final double widthMm;
  final double step;
  final double length;
  final SegmentGrid _grid;
  final List<double> _bend = [];

  static const _stepMm = 4.0;

  /// From a line. [clear] moves a point off the walls (a bey's body has to
  /// fit between the rail and the wall behind it).
  static RailPath? fromLine(List<Vec2> line,
      {required bool closed, double widthMm = 6, Vec2 Function(Vec2)? clear}) {
    var pts = _resample(line, closed, _stepMm);
    if (pts == null) return null;
    if (clear != null) {
      // Spread the shift along the rail, so the line has no kink where a
      // wall ends (a pocket's mouth).
      final shift = _smooth([for (final p in pts) clear(p) - p], closed, 24);
      pts = [for (var i = 0; i < pts.length; i++) pts[i] + shift[i]];
    }
    pts = _smooth(pts, closed, 2);
    final again = _resample(pts, closed, _stepMm);
    if (again == null) return null;
    final total = _length(again, closed);
    return RailPath._(
        List.unmodifiable(again), closed, widthMm, total / (again.length - (closed ? 0 : 1)));
  }

  /// From a drawn shape: a stroke is the rail itself; a band is followed
  /// along its middle, between its two edges.
  static RailPath? fromShape(SvgShape s, Vec2 Function(Vec2) toMm, double mmPerUnit,
      {Vec2 Function(Vec2)? clear}) {
    List<Vec2> mm(List<Vec2> l) => [for (final p in l) toMm(p)];
    if (s.isLine) {
      final i = _longest(s.lines, s.closed);
      return fromLine(mm(s.lines[i]),
          closed: s.closed[i], widthMm: s.strokeWidth * mmPerUnit, clear: clear);
    }
    final rings = s.polygons.toList()..sort((a, b) => b.area.compareTo(a.area));
    if (rings.isEmpty) return null;
    if (rings.length >= 2) {
      final outer = _resample(mm(rings[0].points), true, _stepMm);
      final inner = Polygon(mm(rings[1].points));
      if (outer == null) return null;
      final mid = <Vec2>[];
      var width = 0.0;
      for (final p in outer) {
        final q = inner.closestOnOutline(p);
        width += (q - p).length;
        mid.add((p + q) * 0.5);
      }
      return fromLine(mid, closed: true, widthMm: width / outer.length, clear: clear);
    }
    // One outline: a strip (an arc with two ends) or a full disc, whose edge
    // is the rail.
    final ring = _resample(mm(rings[0].points), true, _stepMm);
    if (ring == null) return null;
    final area = Polygon(ring).area;
    final half = ring.length ~/ 2;
    final around = _length(ring, true);
    if (area / (around / 2) > around * 0.08) {
      return fromLine(ring, closed: true, clear: clear);
    }
    var bestCost = double.infinity;
    var bestAt = 0;
    for (var o = 0; o < half; o++) {
      var cost = 0.0;
      for (var k = 1; k < half; k += 3) {
        cost += (ring[(o + k) % ring.length] - ring[(o - k + ring.length) % ring.length]).length;
      }
      if (cost < bestCost) {
        bestCost = cost;
        bestAt = o;
      }
    }
    return fromLine([
      for (var k = 0; k <= half; k++)
        (ring[(bestAt + k) % ring.length] + ring[(bestAt - k + ring.length) % ring.length]) * 0.5
    ], closed: false, widthMm: area / (around / 2), clear: clear);
  }

  static int _longest(List<List<Vec2>> lines, List<bool> closed) {
    var best = 0;
    for (var i = 1; i < lines.length; i++) {
      if (_length(lines[i], closed[i]) > _length(lines[best], closed[best])) best = i;
    }
    return best;
  }

  static double _length(List<Vec2> l, bool closed) {
    var sum = 0.0;
    for (var i = 1; i < l.length; i++) {
      sum += (l[i] - l[i - 1]).length;
    }
    return closed && l.length > 1 ? sum + (l.first - l.last).length : sum;
  }

  static List<Vec2>? _resample(List<Vec2> line, bool closed, double step) {
    final total = _length(line, closed);
    if (line.length < 2 || total < step * 8) return null;
    final n = (total / step).round();
    final d = total / n;
    final src = closed ? [...line, line.first] : line;
    final out = <Vec2>[];
    var seg = 1;
    var walked = 0.0;
    for (var k = 0; k < (closed ? n : n + 1); k++) {
      final want = d * k;
      while (seg < src.length - 1 && walked + (src[seg] - src[seg - 1]).length < want) {
        walked += (src[seg] - src[seg - 1]).length;
        seg++;
      }
      final a = src[seg - 1], b = src[seg];
      final l = (b - a).length;
      out.add(l < 1e-9 ? a : a + (b - a) * ((want - walked) / l).clamp(0.0, 1.0));
    }
    return out;
  }

  static List<Vec2> _smooth(List<Vec2> p, bool closed, int passes) {
    var cur = p;
    final n = p.length;
    for (var k = 0; k < passes; k++) {
      cur = [
        for (var i = 0; i < n; i++)
          !closed && (i == 0 || i == n - 1)
              ? cur[i]
              : cur[(i - 1 + n) % n] * 0.25 + cur[i] * 0.5 + cur[(i + 1) % n] * 0.25
      ];
    }
    return cur;
  }

  double _wrap(double at) {
    if (!closed) return at.clamp(0.0, length);
    final m = at % length;
    return m < 0 ? m + length : m;
  }

  Vec2 pointAt(double at) {
    final f = _wrap(at) / step;
    final i = f.floor();
    final n = points.length;
    if (!closed && i >= n - 1) return points.last;
    return points[i % n] + (points[(i + 1) % n] - points[i % n]) * (f - i);
  }

  /// Unit direction of growing [at].
  Vec2 tangentAt(double at) => (closed
          ? pointAt(at + step) - pointAt(at - step)
          : pointAt(math.min(length, at + step)) - pointAt(math.max(0, at - step)))
      .normalized;

  /// How the rail turns at [at], in 1/mm: positive where it curls around the
  /// centre and holds the bey, negative where it bends the other way (a
  /// notch), where the bey shoots off it.
  double bendAt(double at) => _bend[(_wrap(at) / step).round() % points.length];

  /// Whether a bey riding in direction [sign] leaves the rail at [at]: at an
  /// end, or where the rail turns away tighter than [radiusMm].
  bool exitsAt(double at, double sign, double radiusMm) {
    if (!closed && (sign > 0 ? at >= length - step : at <= step)) return true;
    return bendAt(at) < -1 / radiusMm;
  }

  RailHit _hit(int i, Vec2 p) {
    final a = points[i], b = points[(i + 1) % points.length];
    final ab = b - a;
    final l2 = ab.length2;
    final t = l2 < 1e-12 ? 0.0 : ((p - a).dot(ab) / l2).clamp(0.0, 1.0);
    final c = a + ab * t;
    return RailHit((i + t) * step, c, (c - p).length);
  }

  /// The nearest place on the rail within [reach] of [p], or null.
  RailHit? near(Vec2 p, double reach) {
    RailHit? best;
    for (final i in _grid.near(p, reach)) {
      final h = _hit(i, p);
      if (h.distance <= reach && (best == null || h.distance < best.distance)) best = h;
    }
    return best;
  }

  /// The nearest place on the whole rail.
  RailHit closest(Vec2 p) {
    var best = _hit(0, p);
    for (var i = 1; i < _grid.segments.length; i++) {
      final h = _hit(i, p);
      if (h.distance < best.distance) best = h;
    }
    return best;
  }
}
