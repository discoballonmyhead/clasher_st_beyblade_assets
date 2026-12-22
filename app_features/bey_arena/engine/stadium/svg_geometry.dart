import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';

/// One drawn element: its subpaths, and whether it is a line (stroke only)
/// or a filled area.
class SvgShape {
  const SvgShape({
    required this.lines,
    required this.closed,
    required this.id,
    required this.tags,
    required this.evenOdd,
    required this.isLine,
    required this.strokeWidth,
  });

  /// Points of each subpath, and whether it was closed.
  final List<List<Vec2>> lines;
  final List<bool> closed;
  final String id;
  final Set<String> tags;
  final bool evenOdd;

  /// Drawn as a stroke with no fill (a rail drawn as a line).
  final bool isLine;
  final double strokeWidth;

  List<Polygon> get polygons => [
        for (final l in lines)
          if (l.length >= 3) Polygon(l, id: id, tags: tags)
      ];

  /// The filled area with its holes (null when nothing is filled).
  Region? get region {
    final rings = polygons;
    return rings.isEmpty ? null : Region(rings, evenOdd: evenOdd, id: id, tags: tags);
  }
}

/// Reads the shapes of an SVG file. Supports polygon, polyline, line, rect,
/// circle, ellipse and path (M L H V C S Q T A Z, absolute and relative;
/// curves and arcs are flattened), fill rules, stroke-only lines and
/// transforms (matrix, translate, scale, rotate, skew) on groups and shapes.
/// Group ids and classes are inherited as tags. Anything inside defs,
/// clipPath, mask, symbol, pattern or marker isn't drawn, so it's skipped.
class SvgGeometry {
  SvgGeometry._(this.shapes, this.viewBox);

  final List<SvgShape> shapes;

  /// From the root viewBox, or the shapes' bounds when missing.
  final Rect2 viewBox;

  /// Every subpath as its own polygon.
  List<Polygon> get polygons => [for (final s in shapes) ...s.polygons];

  /// Every element as an area with its holes.
  List<Region> get regions => [
        for (final s in shapes)
          if (s.region case final r?) r
      ];

  static final _hidden = RegExp(
      r'<(defs|clipPath|mask|symbol|pattern|marker|title|desc|style)\b[^>]*?(?:/>|>[\s\S]*?</\1\s*>)',
      caseSensitive: false);

  static SvgGeometry parse(String svg, {double curveStepMm = 4}) {
    final text =
        svg.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '').replaceAll(_hidden, '');
    final shapes = <SvgShape>[];
    final groups = <_Style>[];
    var root = const _Style();
    final token = RegExp(
        r'<(/?)(g|polygon|polyline|line|rect|circle|ellipse|path|svg)\b([^>]*?)(/?)>',
        caseSensitive: false);
    Rect2? vb;
    for (final m in token.allMatches(text)) {
      final closing = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final attrs = _attrs(m.group(3) ?? '');
      final selfClosing = m.group(4) == '/';
      if (tag == 'svg') {
        if (!closing && vb == null) {
          vb = _viewBox(attrs['viewbox']);
          root = const _Style().child(attrs, const {});
        }
        continue;
      }
      if (tag == 'g') {
        if (closing) {
          if (groups.isNotEmpty) groups.removeLast();
        } else if (!selfClosing) {
          groups.add((groups.isEmpty ? root : groups.last).child(attrs, _tags(attrs)));
        }
        continue;
      }
      if (closing) continue;
      final st = (groups.isEmpty ? root : groups.last).child(attrs, _tags(attrs));
      final lines = <List<Vec2>>[];
      final closed = <bool>[];
      for (final (pts, shut) in _shape(tag, attrs, curveStepMm)) {
        final cleaned = _dedupe([for (final p in pts) st.apply(p)], shut);
        if (cleaned.length < 2) continue;
        lines.add(cleaned);
        closed.add(shut);
      }
      if (lines.isEmpty) continue;
      shapes.add(SvgShape(
        lines: lines,
        closed: closed,
        id: (attrs['id'] ?? '').toLowerCase(),
        tags: st.tags,
        evenOdd: st.evenOdd,
        isLine: tag == 'line' || (st.fill == 'none' && st.stroke != null && st.stroke != 'none'),
        strokeWidth: st.strokeWidth * st.scale,
      ));
    }
    Rect2? bounds;
    for (final s in shapes) {
      for (final l in s.lines) {
        final b = Rect2.of(l);
        bounds = bounds == null ? b : bounds.union(b);
      }
    }
    return SvgGeometry._(shapes, vb ?? bounds ?? const Rect2(0, 0, 1, 1));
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

  static List<Vec2> _dedupe(List<Vec2> pts, bool closed) {
    final out = <Vec2>[];
    for (final p in pts) {
      if (out.isEmpty || (out.last - p).length2 > 1e-10) out.add(p);
    }
    if (closed && out.length > 1 && (out.first - out.last).length2 < 1e-10) out.removeLast();
    return out;
  }

  static List<(List<Vec2>, bool)> _shape(String tag, Map<String, String> a, double step) {
    switch (tag) {
      case 'polygon':
      case 'polyline':
        final n = _numbers(a['points'] ?? '');
        return [
          ([for (var i = 0; i + 1 < n.length; i += 2) Vec2(n[i], n[i + 1])], tag == 'polygon')
        ];
      case 'line':
        return [
          ([Vec2(_n(a, 'x1'), _n(a, 'y1')), Vec2(_n(a, 'x2'), _n(a, 'y2'))], false)
        ];
      case 'rect':
        final x = _n(a, 'x'), y = _n(a, 'y');
        final w = _n(a, 'width'), h = _n(a, 'height');
        if (w <= 0 || h <= 0) return const [];
        return [
          ([Vec2(x, y), Vec2(x + w, y), Vec2(x + w, y + h), Vec2(x, y + h)], true)
        ];
      case 'circle':
        final r = _n(a, 'r');
        return r > 0 ? [(_ellipse(_n(a, 'cx'), _n(a, 'cy'), r, r), true)] : const [];
      case 'ellipse':
        final rx = _n(a, 'rx'), ry = _n(a, 'ry');
        return rx > 0 && ry > 0 ? [(_ellipse(_n(a, 'cx'), _n(a, 'cy'), rx, ry), true)] : const [];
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

  static List<(List<Vec2>, bool)> _path(String d, double step) {
    final tokens = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
        .allMatches(d)
        .map((m) => m.group(0)!)
        .toList();
    final out = <(List<Vec2>, bool)>[];
    var cur = <Vec2>[];
    var p = Vec2.zero, start = Vec2.zero;
    Vec2? lastCtrl;
    String? lastCmd;
    var i = 0;
    String cmd = 'M';

    bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
    double next() => double.parse(tokens[i++]);
    bool hasNum() => i < tokens.length && !isCmd(tokens[i]);

    /// Arc flags are single digits and may be glued to the next number
    /// ("0 01.5" in minified files).
    bool flag() {
      final t = tokens[i];
      if (t.length > 1 && (t[0] == '0' || t[0] == '1')) {
        tokens[i] = t.substring(1);
      } else {
        i++;
      }
      return t[0] == '1';
    }

    void flush(bool closed) {
      if (cur.length >= 2) out.add((cur, closed));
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
          flush(false);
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
          final large = flag(), sweep = flag();
          final e = pt(next(), next());
          cur.addAll(_arc(p, e, rx, ry, rot, large, sweep, step));
          p = e;
          lastCtrl = null;
        case 'Z':
          flush(true);
          p = start;
          if (hasNum() || (i < tokens.length && tokens[i].toUpperCase() != 'M')) cur.add(p);
          lastCtrl = null;
        default:
          i++;
      }
      lastCmd = cmd;
      if (c == 'Z' && hasNum()) cmd = rel ? 'l' : 'L';
    }
    flush(false);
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

/// Inherited drawing attributes and the transform so far.
class _Style {
  const _Style({
    this.fill,
    this.stroke,
    this.strokeWidth = 1,
    this.evenOdd = false,
    this.tags = const {},
    this.m = const [1, 0, 0, 1, 0, 0],
  });

  final String? fill;
  final String? stroke;
  final double strokeWidth;
  final bool evenOdd;
  final Set<String> tags;

  /// SVG matrix a b c d e f.
  final List<double> m;

  double get scale => math.sqrt((m[0] * m[3] - m[1] * m[2]).abs());

  Vec2 apply(Vec2 p) =>
      Vec2(m[0] * p.x + m[2] * p.y + m[4], m[1] * p.x + m[3] * p.y + m[5]);

  _Style child(Map<String, String> attrs, Set<String> own) {
    final css = <String, String>{};
    for (final part in (attrs['style'] ?? '').split(';')) {
      final i = part.indexOf(':');
      if (i > 0) css[part.substring(0, i).trim().toLowerCase()] = part.substring(i + 1).trim();
    }
    String? a(String k) => (css[k] ?? attrs[k])?.trim().toLowerCase();
    final w = a('stroke-width');
    final t = attrs['transform'];
    return _Style(
      fill: a('fill') ?? fill,
      stroke: a('stroke') ?? stroke,
      strokeWidth: w == null ? strokeWidth : (SvgGeometry._numbers(w).firstOrNull ?? strokeWidth),
      evenOdd: a('fill-rule') == null ? evenOdd : a('fill-rule') == 'evenodd',
      tags: own.isEmpty ? tags : {...tags, ...own},
      m: t == null ? m : _mul(m, _transform(t)),
    );
  }

  static List<double> _mul(List<double> a, List<double> b) => [
        a[0] * b[0] + a[2] * b[1],
        a[1] * b[0] + a[3] * b[1],
        a[0] * b[2] + a[2] * b[3],
        a[1] * b[2] + a[3] * b[3],
        a[0] * b[4] + a[2] * b[5] + a[4],
        a[1] * b[4] + a[3] * b[5] + a[5],
      ];

  static List<double> _transform(String t) {
    var out = const <double>[1, 0, 0, 1, 0, 0];
    for (final f in RegExp(r'(\w+)\s*\(([^)]*)\)').allMatches(t)) {
      final n = SvgGeometry._numbers(f.group(2)!);
      double at(int i, [double d = 0]) => i < n.length ? n[i] : d;
      const deg = math.pi / 180;
      final next = switch (f.group(1)!.toLowerCase()) {
        'matrix' when n.length >= 6 => n.sublist(0, 6),
        'translate' => [1.0, 0.0, 0.0, 1.0, at(0), at(1)],
        'scale' => [at(0, 1), 0.0, 0.0, at(1, at(0, 1)), 0.0, 0.0],
        'rotate' => _mul(
            _mul([1.0, 0.0, 0.0, 1.0, at(1), at(2)], [
              math.cos(at(0) * deg),
              math.sin(at(0) * deg),
              -math.sin(at(0) * deg),
              math.cos(at(0) * deg),
              0.0,
              0.0,
            ]),
            [1.0, 0.0, 0.0, 1.0, -at(1), -at(2)]),
        'skewx' => [1.0, 0.0, math.tan(at(0) * deg), 1.0, 0.0, 0.0],
        'skewy' => [1.0, math.tan(at(0) * deg), 0.0, 1.0, 0.0, 0.0],
        _ => [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
      };
      out = _mul(out, next);
    }
    return out;
  }
}
