import 'dart:math' as math;

import 'vec2.dart';

/// A closed polygon (the last point joins the first).
class Polygon {
  Polygon(List<Vec2> points, {this.id = '', this.tags = const {}})
      : points = List.unmodifiable(points);

  final List<Vec2> points;

  /// The SVG element's id (lower-case).
  final String id;

  /// Words from the SVG element's id, class and data-kind (lower-case).
  final Set<String> tags;

  bool hasTag(String t) => tags.contains(t) || id.contains(t);

  bool get isValid => points.length >= 3;

  double get signedArea {
    var a = 0.0;
    for (var i = 0; i < points.length; i++) {
      final p = points[i], q = points[(i + 1) % points.length];
      a += p.cross(q);
    }
    return a / 2;
  }

  double get area => signedArea.abs();

  Vec2 get centroid {
    final a = signedArea;
    if (a.abs() < 1e-9) {
      var sx = 0.0, sy = 0.0;
      for (final p in points) {
        sx += p.x;
        sy += p.y;
      }
      return Vec2(sx / points.length, sy / points.length);
    }
    var cx = 0.0, cy = 0.0;
    for (var i = 0; i < points.length; i++) {
      final p = points[i], q = points[(i + 1) % points.length];
      final f = p.cross(q);
      cx += (p.x + q.x) * f;
      cy += (p.y + q.y) * f;
    }
    return Vec2(cx / (6 * a), cy / (6 * a));
  }

  Rect2 get bounds => Rect2.of(points);

  /// Even-odd test.
  bool contains(Vec2 p) {
    var inside = false;
    for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
      final a = points[i], b = points[j];
      if ((a.y > p.y) != (b.y > p.y) &&
          p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// How often the outline winds around [p] (0 = outside).
  int windingAt(Vec2 p) {
    var w = 0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      final side = (b - a).cross(p - a);
      if (a.y <= p.y) {
        if (b.y > p.y && side > 0) w++;
      } else if (b.y <= p.y && side < 0) {
        w--;
      }
    }
    return w;
  }

  Iterable<Segment> get edges sync* {
    for (var i = 0; i < points.length; i++) {
      yield Segment(points[i], points[(i + 1) % points.length]);
    }
  }

  /// Closest point on the outline.
  Vec2 closestOnOutline(Vec2 p) {
    var best = points.first;
    var bestD = double.infinity;
    for (final e in edges) {
      final c = e.closest(p);
      final d = (c - p).length2;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    return best;
  }

  double distanceToOutline(Vec2 p) => (closestOnOutline(p) - p).length;

  Polygon map(Vec2 Function(Vec2) f) =>
      Polygon(points.map(f).toList(), id: id, tags: tags);
}

/// A filled area made of one or more rings, so it can have holes: a frame
/// around the stadium is one ring for its outside and one for the opening.
class Region {
  Region(List<Polygon> rings, {this.evenOdd = false, String? id, Set<String>? tags})
      : rings = List.unmodifiable(rings),
        id = id ?? (rings.isEmpty ? '' : rings.first.id),
        tags = tags ?? (rings.isEmpty ? const {} : rings.first.tags);

  final List<Polygon> rings;

  /// The SVG fill rule (false = nonzero, the SVG default).
  final bool evenOdd;
  final String id;
  final Set<String> tags;

  bool hasTag(String t) => tags.contains(t) || id.contains(t);
  bool get isValid => rings.any((r) => r.isValid);

  /// The biggest ring.
  Polygon get outer => rings.reduce((a, b) => a.area >= b.area ? a : b);
  Rect2 get bounds => rings.map((r) => r.bounds).reduce((a, b) => a.union(b));

  /// Whether [p] is on the filled part (false inside a hole).
  bool contains(Vec2 p) {
    if (evenOdd) {
      var inside = false;
      for (final r in rings) {
        if (r.contains(p)) inside = !inside;
      }
      return inside;
    }
    var w = 0;
    for (final r in rings) {
      w += r.windingAt(p);
    }
    return w != 0;
  }

  /// True when it surrounds [p] without covering it (a frame around it).
  bool surrounds(Vec2 p) => !contains(p) && outer.contains(p);

  Region map(Vec2 Function(Vec2) f) =>
      Region([for (final r in rings) r.map(f)], evenOdd: evenOdd, id: id, tags: tags);
}

class Segment {
  const Segment(this.a, this.b);

  final Vec2 a;
  final Vec2 b;

  Vec2 get mid => (a + b) * 0.5;
  Vec2 get dir => (b - a).normalized;
  double get length => (b - a).length;

  Vec2 closest(Vec2 p) {
    final ab = b - a;
    final l2 = ab.length2;
    if (l2 < 1e-12) return a;
    final t = ((p - a).dot(ab) / l2).clamp(0.0, 1.0);
    return a + ab * t;
  }
}

class Rect2 {
  const Rect2(this.left, this.top, this.right, this.bottom);

  factory Rect2.of(Iterable<Vec2> pts) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final p in pts) {
      l = math.min(l, p.x);
      t = math.min(t, p.y);
      r = math.max(r, p.x);
      b = math.max(b, p.y);
    }
    return Rect2(l, t, r, b);
  }

  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  Vec2 get center => Vec2((left + right) / 2, (top + bottom) / 2);

  Rect2 union(Rect2 o) => Rect2(math.min(left, o.left), math.min(top, o.top),
      math.max(right, o.right), math.max(bottom, o.bottom));
}
