import 'dart:math' as math;

import '../core/vec2.dart';

/// v5 game mode: turns a finger-drawn path (jagged, with sharp corners)
/// into a smooth curve a bey can follow. Pure; the battle screen uses it
/// for the live preview and the battle for the real path.
class PathTools {
  const PathTools._();

  /// The path to follow: close points dropped, simplified
  /// (Ramer–Douglas–Peucker, [simplifyMm]), corners rounded (Chaikin) until
  /// no turn is tighter than [minTurnRadiusMm], kept inside [maxRadiusMm]
  /// of the centre, and cut at [maxLengthMm] (what the gauge pays for).
  static List<Vec2> prepare(
    List<Vec2> raw, {
    required double minPointMm,
    required double simplifyMm,
    required double minTurnRadiusMm,
    required double maxLengthMm,
    double? maxRadiusMm,
  }) {
    if (raw.length < 2 || maxLengthMm <= 0) return const [];
    var pts = <Vec2>[raw.first];
    for (final p in raw.skip(1)) {
      if ((p - pts.last).length >= minPointMm) pts.add(p);
    }
    if (pts.length < 2) return const [];
    if (maxRadiusMm != null) {
      pts = [for (final p in pts) p.length > maxRadiusMm ? p.normalized * maxRadiusMm : p];
    }
    pts = simplify(pts, simplifyMm);
    pts = round(pts, minTurnRadiusMm);
    return cut(pts, maxLengthMm);
  }

  static double length(List<Vec2> pts) {
    var l = 0.0;
    for (var i = 1; i < pts.length; i++) {
      l += (pts[i] - pts[i - 1]).length;
    }
    return l;
  }

  /// Ramer–Douglas–Peucker.
  static List<Vec2> simplify(List<Vec2> pts, double eps) {
    if (pts.length < 3 || eps <= 0) return pts;
    final keep = List<bool>.filled(pts.length, false);
    keep[0] = true;
    keep[pts.length - 1] = true;
    final stack = <(int, int)>[(0, pts.length - 1)];
    while (stack.isNotEmpty) {
      final (a, b) = stack.removeLast();
      var best = -1.0;
      var at = -1;
      for (var i = a + 1; i < b; i++) {
        final d = _distToSegment(pts[i], pts[a], pts[b]);
        if (d > best) {
          best = d;
          at = i;
        }
      }
      if (at >= 0 && best > eps) {
        keep[at] = true;
        stack.add((a, at));
        stack.add((at, b));
      }
    }
    return [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
  }

  /// Chaikin corner cutting until every turn is gentler than a circle of
  /// [minRadius] (checked as turn angle per segment length), at most 6
  /// passes. The ends stay where they are.
  static List<Vec2> round(List<Vec2> pts, double minRadius) {
    var out = pts;
    for (var pass = 0; pass < 6 && out.length >= 3; pass++) {
      if (maxCurvature(out) <= 1 / minRadius) break;
      final next = <Vec2>[out.first];
      for (var i = 0; i < out.length - 1; i++) {
        final p = out[i], q = out[i + 1];
        next.add(p * 0.75 + q * 0.25);
        next.add(p * 0.25 + q * 0.75);
      }
      next.add(out.last);
      out = next;
    }
    return out;
  }

  /// Largest turn angle divided by the mean length of the two segments.
  static double maxCurvature(List<Vec2> pts) {
    var k = 0.0;
    for (var i = 1; i < pts.length - 1; i++) {
      final u = pts[i] - pts[i - 1], v = pts[i + 1] - pts[i];
      final lu = u.length, lv = v.length;
      if (lu < 1e-9 || lv < 1e-9) continue;
      final cos = (u.dot(v) / (lu * lv)).clamp(-1.0, 1.0);
      final turn = math.acos(cos);
      k = math.max(k, turn / (0.5 * (lu + lv)));
    }
    return k;
  }

  /// The first [maxLength] mm of the path.
  static List<Vec2> cut(List<Vec2> pts, double maxLength) {
    if (pts.length < 2) return pts;
    final out = <Vec2>[pts.first];
    var left = maxLength;
    for (var i = 1; i < pts.length; i++) {
      final seg = (pts[i] - pts[i - 1]).length;
      if (seg <= left) {
        out.add(pts[i]);
        left -= seg;
      } else {
        if (seg > 0 && left > 0) out.add(pts[i - 1] + (pts[i] - pts[i - 1]) * (left / seg));
        break;
      }
    }
    return out.length < 2 ? const [] : out;
  }

  static double _distToSegment(Vec2 p, Vec2 a, Vec2 b) {
    final ab = b - a;
    final l2 = ab.length2;
    if (l2 < 1e-12) return (p - a).length;
    final t = ((p - a).dot(ab) / l2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).length;
  }
}
