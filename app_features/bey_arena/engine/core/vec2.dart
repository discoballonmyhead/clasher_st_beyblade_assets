import 'dart:math' as math;

/// Immutable 2D vector (millimetres in the sim, user units in SVG).
class Vec2 {
  const Vec2(this.x, this.y);

  final double x;
  final double y;

  static const zero = Vec2(0, 0);

  static Vec2 polar(double length, double angle) =>
      Vec2(length * math.cos(angle), length * math.sin(angle));

  Vec2 operator +(Vec2 o) => Vec2(x + o.x, y + o.y);
  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);
  Vec2 operator *(double k) => Vec2(x * k, y * k);
  Vec2 operator /(double k) => Vec2(x / k, y / k);
  Vec2 operator -() => Vec2(-x, -y);

  double dot(Vec2 o) => x * o.x + y * o.y;
  double cross(Vec2 o) => x * o.y - y * o.x;

  double get length2 => x * x + y * y;
  double get length => math.sqrt(length2);
  double get angle => math.atan2(y, x);

  Vec2 get normalized {
    final l = length;
    return l < 1e-12 ? Vec2.zero : Vec2(x / l, y / l);
  }

  /// Rotated 90 degrees counter-clockwise (y up) / clockwise on screen.
  Vec2 get perp => Vec2(-y, x);

  Vec2 rotate(double a) {
    final c = math.cos(a), s = math.sin(a);
    return Vec2(x * c - y * s, x * s + y * c);
  }

  Vec2 clampLength(double max) {
    final l = length;
    return l > max && l > 0 ? this * (max / l) : this;
  }

  double distanceTo(Vec2 o) => (this - o).length;

  @override
  bool operator ==(Object other) =>
      other is Vec2 && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Vec2(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
}
