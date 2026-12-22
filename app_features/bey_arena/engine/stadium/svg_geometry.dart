import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';

/// Reads the shapes of an SVG file as polygons. Supports polygon, polyline,
/// rect, circle, ellipse and path (M L H V C S Q T A Z, absolute and
/// relative; curves and arcs are flattened). Group ids and classes are
/// inherited as tags. Transforms are NOT applied: export flattened shapes.
class SvgGeometry {
  SvgGeometry._(this.polygons, this.viewBox);

  final List<Polygon> polygons;

  /// From the root viewBox, or the shapes' bounds when missing.
  final Rect2 viewBox;

  static SvgGeometry parse(String svg, {double curveStepMm = 4}) {
    final polys = <Polygon>[];
    final groupTags = <Set<String>>[];
    final token = RegExp(
        r'<(/?)(g|polygon|polyline|rect|circle|ellipse|path|svg)\b([^>]*?)(/?)>',
        caseSensitive: false);
    Rect2? vb;
    for (final m in token.allMatches(svg)) {
      final closing = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final attrs = _attrs(m.group(3) ?? '');
      final selfClosing = m.group(4) == '/';
      if (tag == 'svg') {
        if (!closing && vb == null) vb = _viewBox(attrs['viewbox']);
        continue;
      }
      if (tag == 'g') {
        if (closing) {
          if (groupTags.isNotEmpty) groupTags.removeLast();
        } else if (!selfClosing) {
          groupTags.add(_tags(attrs));
        }
        continue;
      }
      if (closing) continue;
      final tags = <String>{for (final g in groupTags) ...g, ..._tags(attrs)};
      final id = (attrs['id'] ?? '').toLowerCase();
      for (final pts in _shape(tag, attrs, curveStepMm)) {
        final cleaned = _dedupe(pts);
        if (cleaned.length >= 3) polys.add(Polygon(cleaned, id: id, tags: tags));
      }
    }
    final bounds = polys.isEmpty
        ? const Rect2(0, 0, 1, 1)
        : polys.map((p) => p.bounds).reduce((a, b) => a.union(b));
    return SvgGeometry._(polys, vb ?? bounds);
  }

  static Map<String, String> _attrs(String s) {
    final out = <String, String>{};
    for (final m in RegExp(r'''([\w:.-]+)\s*=\s*("([^"]*)"|'([^']*)')''').allMatches(s)) {
      out[m.group(1)!.toLowerCase()] = m.group(3) ?? m.group(4) ?? '';
    }
    return out;
  }

  static Set<String> _tags(Map<String, String> a) {
    final words = [a['id'], a['class'], a['data-kind'], a['inkscape:label']]
        .whereType<String>()
        .join(' ')
        .toLowerCase();
    return words.split(RegExp(r'[\s,_-]+')).where((w) => w.isNotEmpty).toSet();
  }

  static Rect2? _viewBox(String? v) {
    if (v == null) return null;
    final n = _numbers(v);
    if (n.length != 4) return null;
    return Rect2(n[0], n[1], n[0] + n[2], n[1] + n[3]);
  }

  static List<double> _numbers(String s) => RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
      .allMatches(s)
      .map((m) => double.parse(m.group(0)!))
      .toList();

  static double _n(Map<String, String> a, String k, [double d = 0]) {
    final v = a[k];
    if (v == null) return d;
    final n = _numbers(v);
    return n.isEmpty ? d : n.first;
  }

  static List<Vec2> _dedupe(List<Vec2> pts) {
    final out = <Vec2>[];
    for (final p in pts) {
      if (out.isEmpty || (out.last - p).length2 > 1e-10) out.add(p);
    }
    if (out.length > 1 && (out.first - out.last).length2 < 1e-10) out.removeLast();
    return out;
  }

  static List<List<Vec2>> _shape(String tag, Map<String, String> a, double step) {
    switch (tag) {
      case 'polygon':
      case 'polyline':
        final n = _numbers(a['points'] ?? '');
        return [
          [for (var i = 0; i + 1 < n.length; i += 2) Vec2(n[i], n[i + 1])]
        ];
      case 'rect':
        final x = _n(a, 'x'), y = _n(a, 'y');
        final w = _n(a, 'width'), h = _n(a, 'height');
        if (w <= 0 || h <= 0) return const [];
        return [
          [Vec2(x, y), Vec2(x + w, y), Vec2(x + w, y + h), Vec2(x, y + h)]
        ];
      case 'circle':
        final r = _n(a, 'r');
        return r > 0 ? [_ellipse(_n(a, 'cx'), _n(a, 'cy'), r, r)] : const [];
      case 'ellipse':
        final rx = _n(a, 'rx'), ry = _n(a, 'ry');
        return rx > 0 && ry > 0 ? [_ellipse(_n(a, 'cx'), _n(a, 'cy'), rx, ry)] : const [];
      case 'path':
        return _path(a['d'] ?? '', step);
    }
    return const [];
  }

  static List<Vec2> _ellipse(double cx, double cy, double rx, double ry) {
    const n = 64;
    return [
      for (var i = 0; i < n; i++)
        Vec2(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n))
    ];
  }

  static List<List<Vec2>> _path(String d, double step) {
    final tokens = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
        .allMatches(d)
        .map((m) => m.group(0)!)
        .toList();
    final out = <List<Vec2>>[];
    var cur = <Vec2>[];
    var p = Vec2.zero, start = Vec2.zero;
    Vec2? lastCtrl;
    String? lastCmd;
    var i = 0;
    String cmd = 'M';

    bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
    double next() => double.parse(tokens[i++]);
    bool hasNum() => i < tokens.length && !isCmd(tokens[i]);

    void flush() {
      if (cur.length >= 3) out.add(cur);
      cur = <Vec2>[];
    }

    void addCubic(Vec2 c1, Vec2 c2, Vec2 e) {
      final len = (c1 - p).length + (c2 - c1).length + (e - c2).length;
      final n = math.max(2, (len / step).ceil()).clamp(2, 64);
      for (var k = 1; k <= n; k++) {
        final t = k / n, u = 1 - t;
        cur.add(p * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + e * (t * t * t));
      }
    }

    void addQuad(Vec2 c, Vec2 e) {
      final len = (c - p).length + (e - c).length;
      final n = math.max(2, (len / step).ceil()).clamp(2, 64);
      for (var k = 1; k <= n; k++) {
        final t = k / n, u = 1 - t;
        cur.add(p * (u * u) + c * (2 * u * t) + e * (t * t));
      }
    }

    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i++];
      } else if (lastCmd == null) {
        break;
      }
      final rel = cmd == cmd.toLowerCase();
      final c = cmd.toUpperCase();
      Vec2 pt(double x, double y) => rel ? p + Vec2(x, y) : Vec2(x, y);
      switch (c) {
        case 'M':
          if (!hasNum()) break;
          flush();
          p = pt(next(), next());
          start = p;
          cur.add(p);
          cmd = rel ? 'l' : 'L';
          lastCtrl = null;
        case 'L':
          if (!hasNum()) break;
          p = pt(next(), next());
          cur.add(p);
          lastCtrl = null;
        case 'H':
          if (!hasNum()) break;
          final x = next();
          p = Vec2(rel ? p.x + x : x, p.y);
          cur.add(p);
          lastCtrl = null;
        case 'V':
          if (!hasNum()) break;
          final y = next();
          p = Vec2(p.x, rel ? p.y + y : y);
          cur.add(p);
          lastCtrl = null;
        case 'C':
          if (!hasNum()) break;
          final c1 = pt(next(), next()), c2 = pt(next(), next()), e = pt(next(), next());
          addCubic(c1, c2, e);
          lastCtrl = c2;
          p = e;
        case 'S':
          if (!hasNum()) break;
          final c1 = (lastCtrl != null && 'CS'.contains(lastCmd!.toUpperCase()))
              ? p * 2 - lastCtrl
              : p;
          final c2 = pt(next(), next()), e = pt(next(), next());
          addCubic(c1, c2, e);
          lastCtrl = c2;
          p = e;
        case 'Q':
          if (!hasNum()) break;
          final q = pt(next(), next()), e = pt(next(), next());
          addQuad(q, e);
          lastCtrl = q;
          p = e;
        case 'T':
          if (!hasNum()) break;
          final q = (lastCtrl != null && 'QT'.contains(lastCmd!.toUpperCase()))
              ? p * 2 - lastCtrl
              : p;
          final e = pt(next(), next());
          addQuad(q, e);
          lastCtrl = q;
          p = e;
        case 'A':
          if (!hasNum()) break;
          final rx = next().abs(), ry = next().abs(), rot = next();
          final large = next() != 0, sweep = next() != 0;
          final e = pt(next(), next());
          cur.addAll(_arc(p, e, rx, ry, rot, large, sweep, step));
          p = e;
          lastCtrl = null;
        case 'Z':
          p = start;
          flush();
          lastCtrl = null;
        default:
          i++;
      }
      lastCmd = cmd;
      if (c == 'Z' && hasNum()) cmd = rel ? 'l' : 'L';
    }
    flush();
    return out;
  }

  /// SVG arc (endpoint form) flattened to points, excluding the start.
  static List<Vec2> _arc(Vec2 p0, Vec2 p1, double rx, double ry, double rotDeg,
      bool large, bool sweep, double step) {
    if (rx < 1e-9 || ry < 1e-9) return [p1];
    final phi = rotDeg * math.pi / 180;
    final cphi = math.cos(phi), sphi = math.sin(phi);
    final dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2;
    final x1 = cphi * dx + sphi * dy, y1 = -sphi * dx + cphi * dy;
    var lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry);
    if (lambda > 1) {
      final s = math.sqrt(lambda);
      rx *= s;
      ry *= s;
      lambda = 1;
    }
    final num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1;
    final den = rx * rx * y1 * y1 + ry * ry * x1 * x1;
    var coef = den == 0 ? 0.0 : math.sqrt(math.max(0, num / den));
    if (large == sweep) coef = -coef;
    final cx1 = coef * rx * y1 / ry, cy1 = -coef * ry * x1 / rx;
    final cx = cphi * cx1 - sphi * cy1 + (p0.x + p1.x) / 2;
    final cy = sphi * cx1 + cphi * cy1 + (p0.y + p1.y) / 2;
    double ang(double ux, double uy, double vx, double vy) {
      final a = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy);
      return a;
    }

    final t1 = ang(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry);
    var dt = ang((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry);
    if (!sweep && dt > 0) dt -= 2 * math.pi;
    if (sweep && dt < 0) dt += 2 * math.pi;
    final arcLen = dt.abs() * math.max(rx, ry);
    final n = math.max(2, (arcLen / step).ceil()).clamp(2, 128);
    return [
      for (var k = 1; k <= n; k++)
        () {
          final t = t1 + dt * k / n;
          final x = rx * math.cos(t), y = ry * math.sin(t);
          return Vec2(cphi * x - sphi * y + cx, sphi * x + cphi * y + cy);
        }()
    ];
  }
}
