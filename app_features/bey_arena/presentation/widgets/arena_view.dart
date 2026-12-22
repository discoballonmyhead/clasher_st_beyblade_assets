import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import '../../data/arena_images.dart';
import '../../engine/config/arena_config.dart';
import '../../engine/core/geometry.dart';
import '../../data/arena_effects.dart';
import '../../engine/core/vec2.dart';
import '../../engine/mechanics/builtin_keywords.dart';
import '../../engine/model/part_spec.dart';
import '../../engine/sim/unit.dart';
import '../../engine/sim/zones.dart';
import '../../engine/stadium/stadium.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';

/// Colours of the battle view (fixed so beys read on any app theme).
class ArenaPalette {
  const ArenaPalette({
    this.floorCentre = const Color(0xFF1B2233),
    this.floorEdge = const Color(0xFF39455F),
    this.rail = const Color(0xFFC2414D),
    this.overPocket = const Color(0xFF07090E),
    this.xtremePocket = const Color(0xFF3A0B12),
    this.xtremeZone = const Color(0x55E0453A),
    this.decoration = const Color(0xFF3A4560),
    this.barrier = const Color(0xFF222938),
    this.obstruction = const Color(0xFF8A6A3A),
    this.auraBuff = const Color(0xFF5BE38C),
    this.auraDebuff = const Color(0xFFB57CFF),
    this.sides = const [Color(0xFF3D8BFF), Color(0xFFFF4D5E)],
  });

  final Color floorCentre;
  final Color floorEdge;
  final Color rail;
  final Color overPocket;
  final Color xtremePocket;
  final Color xtremeZone;
  final Color decoration;
  final Color barrier;
  final Color obstruction;
  final Color auraBuff;
  final Color auraDebuff;
  final List<Color> sides;

  Color side(int s) => sides[s.clamp(0, sides.length - 1)];
}

/// Maps stadium millimetres to the widget.
class ArenaTransform {
  /// Fits the whole stadium (platform, pockets, boundary) into [size].
  factory ArenaTransform(Size size, StadiumSpec stadium) {
    final b = stadium.bounds;
    final scale =
        math.min(size.width / b.width, size.height / b.height) * 0.97;
    return ArenaTransform._(
        scale,
        Offset(size.width / 2 - b.center.x * scale,
            size.height / 2 - b.center.y * scale));
  }

  ArenaTransform._(this.scale, this.centre);

  final double scale;

  /// Where the middle of the platform is.
  final Offset centre;

  Offset toPx(Vec2 mm) => centre + Offset(mm.x * scale, mm.y * scale);

  /// Screen point → stadium millimetres (for picking a drop point).
  Vec2 toMm(Offset px) => Vec2((px.dx - centre.dx) / scale, (px.dy - centre.dy) / scale);
}

/// The stadium, the beys and the hit effects. Runs [controller] with a
/// Ticker while mounted.
class ArenaView extends StatefulWidget {
  const ArenaView({
    super.key,
    required this.controller,
    required this.imageResolver,
    this.palette = const ArenaPalette(),
    this.effects,
    this.overlay,
  });

  final ArenaController controller;
  final ArenaImageResolver imageResolver;
  final ArenaPalette palette;

  /// Your sprite-sheet effects (spawn, hits, burst); null = built-in only.
  final ArenaEffects? effects;

  /// Drawn over the stadium, with its transform (the launch minigame).
  final Widget Function(BuildContext context, ArenaTransform tf)? overlay;

  @override
  State<ArenaView> createState() => _ArenaViewState();
}

class _ArenaViewState extends State<ArenaView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Map<String, ImageProvider?> _images = {};

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) => widget.controller.onTick(d))..start();
  }

  @override
  void didUpdateWidget(ArenaView old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) _images.clear();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  ImageProvider? _imageFor(PartSpec part, ImageConfig cfg) =>
      _images.putIfAbsent(part.id, () => widget.imageResolver(part, cfg));

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      final tf = ArenaTransform(size, c.stadium);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                  painter: StadiumPainter(c.stadium, tf, widget.palette,
                      dishShare: c.config.physics.centerShare)),
            ),
          ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: c,
              builder: (context, _) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                        painter: _FxPainter(
                            c, tf, widget.palette, c.flashes.length, widget.effects)),
                  ),
                  for (final u in c.alive) _sprite(u, tf, c),
                  for (final d in c.debris) _piece(d, tf, c),
                  Positioned.fill(
                    child: IgnorePointer(
                        child: CustomPaint(painter: AbilityPainter(c, tf, widget.palette,
                            fontFamily: DefaultTextStyle.of(context).style.fontFamily))),
                  ),
                ],
              ),
            ),
          ),
          if (widget.overlay != null) Positioned.fill(child: widget.overlay!(context, tf)),
        ],
      );
    });
  }

  /// A part flying off after a burst.
  Widget _piece(ArenaDebris d, ArenaTransform tf, ArenaController c) {
    final size = d.sizeMm * tf.scale;
    final p = tf.toPx(d.pos);
    final img = _imageFor(d.part, c.config.images);
    final color = widget.palette.side(d.side);
    final Widget fallback = d.part.kind == PartKind.blade
        ? Image.asset(c.config.images.fallbackFor(d.part.archetype), fit: BoxFit.contain)
        : DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.55),
              border: Border.all(color: Colors.white70, width: 1),
            ),
          );
    return Positioned(
      left: p.dx - size / 2,
      top: p.dy - size / 2,
      width: size,
      height: size,
      child: IgnorePointer(
        child: Opacity(
          opacity: (1 - d.t).clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: d.angle,
            child: img == null
                ? fallback
                : Image(image: img, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback),
          ),
        ),
      ),
    );
  }

  Widget _sprite(BeyUnit u, ArenaTransform tf, ArenaController c) {
    final lift = 1 + 0.06 * c.stadium.heightAt(u.pos);
    final d = 2 * u.radius * tf.scale * lift;
    final p = tf.toPx(u.pos);
    Widget sprite = BeySprite(
      unit: u,
      image: _imageFor(u.build.blade, c.config.images),
      fallbackAsset: c.config.images.fallbackFor(u.build.blade.archetype),
      ring: widget.palette.side(u.side),
    );
    if (c.phase == ArenaPhase.spawn) {
      // Drop-in: falls from above (bigger) and lands with a little bounce.
      final t = c.phaseProgress;
      final fall = (t / 0.75).clamp(0.0, 1.0);
      final landed = Curves.easeIn.transform(fall);
      final bounce = t > 0.75 ? math.sin((t - 0.75) / 0.25 * math.pi) * 0.06 : 0.0;
      sprite = Opacity(
        opacity: (fall * 2).clamp(0.0, 1.0),
        child: Transform.scale(scale: 1 + 1.2 * (1 - landed) + bounce, child: sprite),
      );
    } else if (c.joinedAgo(u) case final ago? when ago < 0.45) {
      // Joined a running battle (next bey, minion, split half): a quick
      // drop-in of its own while the others keep going.
      final t = Curves.easeOut.transform((ago / 0.45).clamp(0.0, 1.0));
      sprite = Opacity(
        opacity: t,
        child: Transform.scale(scale: 1 + 0.9 * (1 - t), child: sprite),
      );
    }
    if (u.isIntangible) sprite = Opacity(opacity: 0.35, child: sprite);
    return Positioned(
      key: ValueKey(u.uid),
      left: p.dx - d / 2,
      top: p.dy - d / 2,
      width: d,
      height: d,
      child: sprite,
    );
  }
}

/// The blade spinning in its own direction (the catalog's spin; right when
/// unknown). No ring around it: the side's colour is a soft glow on the
/// floor underneath, so both teams read at a glance.
class BeySprite extends StatelessWidget {
  const BeySprite({
    super.key,
    required this.unit,
    required this.image,
    required this.fallbackAsset,
    required this.ring,
  });

  final BeyUnit unit;
  final ImageProvider? image;
  final String fallbackAsset;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(fallbackAsset,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => DecoratedBox(
            decoration: BoxDecoration(
                color: ring.withValues(alpha: 0.6), shape: BoxShape.circle)));
    final img = image == null
        ? fallback
        : Image(
            image: image!,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => fallback);
    final wobble = unit.spinShare < 0.2
        ? (0.2 - unit.spinShare) * 0.6 * math.sin(unit.angle * 0.7)
        : 0.0;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // The side's glow (and the Xtreme dash flare) under the blade.
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [ring.withValues(alpha: 0.42), ring.withValues(alpha: 0)],
              stops: const [0.55, 1],
            ),
            boxShadow: [
              if (unit.xtremeTime > 0)
                BoxShadow(
                    color: const Color(0xFFFF6A3D).withValues(alpha: 0.8),
                    blurRadius: 14),
            ],
          ),
        ),
        Transform.rotate(angle: unit.angle + wobble, child: img),
      ],
    );
  }
}

class StadiumPainter extends CustomPainter {
  StadiumPainter(this.stadium, this.tf, this.palette, {this.dishShare = 0.22});

  /// The dish of stadiums that don't set their own (physics.centerShare).
  final double dishShare;

  final StadiumSpec stadium;
  final ArenaTransform tf;
  final ArenaPalette palette;

  Path _line(List<Vec2> points, {bool closed = true}) {
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = tf.toPx(points[i]);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    if (closed) path.close();
    return path;
  }

  Path _path(Polygon p) => _line(p.points);

  /// An area with its holes.
  Path _area(Region r) {
    final path = Path()
      ..fillType = r.evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
    for (final ring in r.rings) {
      path.addPath(_path(ring), Offset.zero);
    }
    return path;
  }

  /// The platform's outline shrunk to [share]: a height line of the floor.
  Path _contour(double share) => _line([
        for (var i = 0; i < 120; i++)
          () {
            final d = Vec2.polar(1, i * math.pi / 60);
            return d * (stadium.rimAt(d) * share);
          }()
      ]);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final platform = _path(stadium.platform);

    // Everything around the platform, then the pockets sunk into it.
    canvas.drawPath(
        platform,
        Paint()
          ..color = palette.barrier
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 14 * tf.scale);
    for (final k in stadium.pockets) {
      final path = _path(k.shape);
      final color = k.kind == PocketKind.xtreme
          ? palette.xtremePocket
          : palette.overPocket;
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(
          path, line..color = Color.lerp(color, Colors.white, 0.25)!);
    }

    // The floor: height lines from the edge down to the dish, so the slant
    // and the concave middle read at a glance.
    canvas.save();
    canvas.clipPath(platform);
    canvas.drawPath(platform, Paint()..color = palette.floorEdge);
    const steps = 22;
    for (var i = steps; i > 0; i--) {
      final share = i / steps;
      final h = (stadium.heightAt(Vec2(stadium.rimAt(const Vec2(1, 0)) * share, 0)) /
              math.max(0.01, stadium.concavity))
          .clamp(0.0, 1.0);
      canvas.drawPath(
          _contour(share),
          Paint()
            ..color = Color.lerp(palette.floorCentre, palette.floorEdge, h)!);
    }
    final dish = _contour(stadium.floor.dishRadius ?? dishShare);
    final box = dish.getBounds();
    // Lit from above: the dish is dark on the near side and light on the
    // far one, the opposite of a bump.
    canvas.drawPath(
        dish,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.black.withValues(alpha: 0.38),
              Colors.transparent,
              Colors.white.withValues(alpha: 0.14)
            ],
          ).createShader(box));
    canvas.drawPath(dish, line..color = Colors.white.withValues(alpha: 0.12));
    for (final z in stadium.xtremeZones) {
      canvas.drawPath(_path(z), Paint()..color = palette.xtremeZone);
    }
    final deco = Paint()
      ..color = palette.decoration
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final d in stadium.decorations) {
      canvas.drawPath(_path(d), deco);
    }
    canvas.restore();

    _rail(canvas);

    // Barriers and the boundary, with a lighter edge where beys hit.
    for (final b in stadium.barriers) {
      final path = _area(b);
      canvas.drawPath(path, Paint()..color = palette.barrier);
      canvas.drawPath(
          path,
          line..color = Color.lerp(palette.barrier, Colors.white, 0.3)!);
    }
    // The lip of each pocket, where there is no wall.
    for (final k in stadium.pockets) {
      canvas.save();
      canvas.clipPath(_path(k.shape));
      canvas.drawPath(
          platform,
          Paint()
            ..color = (k.kind == PocketKind.xtreme
                    ? const Color(0xFFE0453A)
                    : const Color(0xFFFFB020))
                .withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5);
      canvas.restore();
    }
  }

  /// The rail lies on top of the platform: a shadow under it, a metal band
  /// and its teeth.
  void _rail(Canvas canvas) {
    final shadow = Paint()..color = Colors.black.withValues(alpha: 0.35);
    final fill = Paint()..color = palette.rail;
    final shine = Paint()
      ..color = Color.lerp(palette.rail, Colors.white, 0.45)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final lift = Offset(1.5, 2.5) * math.max(0.5, tf.scale);
    for (final r in stadium.rails) {
      final path = _area(r);
      canvas.drawPath(path.shift(lift), shadow);
      canvas.drawPath(path, fill);
      _teeth(canvas, path);
      canvas.drawPath(path, shine);
    }
    for (final (points, closed, width) in stadium.railLines) {
      final path = _line(points, closed: closed);
      Paint stroke(Color c, double w) => Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = w;
      final w = math.max(3.0, width * tf.scale);
      canvas.drawPath(path.shift(lift), stroke(shadow.color, w));
      canvas.drawPath(path, stroke(shine.color, w));
      canvas.drawPath(path, stroke(palette.rail, w * 0.7));
    }
  }

  void _teeth(Canvas canvas, Path band) {
    final rail = stadium.rail;
    if (rail == null || tf.scale < 0.5) return;
    canvas.save();
    canvas.clipPath(band);
    final tooth = Paint()
      ..color = Colors.black.withValues(alpha: 0.35)
      ..strokeWidth = 1.2 * tf.scale;
    final reach = rail.widthMm + 14;
    for (var at = 0.0; at < rail.length; at += 5) {
      final p = rail.pointAt(at), n = rail.tangentAt(at).perp;
      canvas.drawLine(tf.toPx(p - n * reach), tf.toPx(p + n * reach), tooth);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StadiumPainter old) =>
      !identical(old.stadium, stadium) ||
      old.tf.scale != tf.scale ||
      old.tf.centre != tf.centre;
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.c, this.tf, this.palette, this.count, this.effects);

  final ArenaController c;
  final ArenaTransform tf;
  final ArenaPalette palette;
  final int count;
  final ArenaEffects? effects;

  /// Draws a sprite-sheet frame; false when the event has no effect.
  bool _sprite(Canvas canvas, ArenaFlash f, Offset p) {
    final def = effects?.forEvent(f.key);
    if (def == null) return false;
    final w = def.sizeMm * f.size * tf.scale;
    final h = w * def.frameHeight / def.frameWidth;
    canvas.save();
    canvas.translate(p.dx, p.dy);
    if (def.rotate) canvas.rotate(f.angle);
    canvas.drawImageRect(
      def.image,
      def.frameAt(f.age),
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      Paint()
        ..blendMode = def.blend
        ..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    return true;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Obstructions where they are at this moment of the round.
    if (c.stadium.obstructions.isNotEmpty) {
      final t = c.roundTime;
      final fill = Paint()..color = palette.obstruction;
      final edge = Paint()
        ..color = Color.lerp(palette.obstruction, Colors.white, 0.35)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (final o in c.stadium.obstructions) {
        final pose = o.poseAt(t);
        final path = Path();
        final pts = o.shape.points;
        for (var i = 0; i < pts.length; i++) {
          final q = tf.toPx(o.toWorld(pts[i], pose));
          i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        path.close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, edge);
      }
    }
    _zones(canvas);
    // Aura rings: green for buffs on allies, purple for debuffs on enemies.
    for (final u in c.alive) {
      for (final k in u.keywords) {
        if (k is! Aura || !k.affectsOthers || k.reachMm <= 0) continue;
        final color = k.target == 'enemies' ? palette.auraDebuff : palette.auraBuff;
        final p = tf.toPx(u.pos);
        final r = (k.reachMm + u.radius) * tf.scale;
        canvas.drawCircle(p, r, Paint()..color = color.withValues(alpha: 0.08));
        canvas.drawCircle(
            p,
            r,
            Paint()
              ..color = color.withValues(alpha: 0.35)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2);
      }
    }
    // Shadows on the floor, offset by bowl height.
    for (final u in c.alive) {
      final p = tf.toPx(u.pos);
      final h = c.stadium.heightAt(u.pos);
      canvas.drawCircle(
          p + Offset(3 + 4 * h, 4 + 4 * h),
          u.radius * tf.scale * 0.95,
          Paint()..color = Colors.black.withValues(alpha: 0.28));
      // Spin trail.
      final v = u.vel;
      if (v.length > 300) {
        final tail = tf.toPx(u.pos - v.normalized * (u.radius * 1.6));
        canvas.drawLine(
            tail,
            p,
            Paint()
              ..color = palette.side(u.side).withValues(alpha: 0.35)
              ..strokeWidth = u.radius * tf.scale * 0.9
              ..strokeCap = StrokeCap.round);
      }
    }
    for (final f in c.flashes) {
      final p = tf.toPx(f.pos);
      if (_sprite(canvas, f, p)) continue;
      final t = f.t;
      final color = switch (f.kind) {
        FlashKind.hit => const Color(0xFFFFF3B0),
        FlashKind.hitStrong => const Color(0xFFFFB347),
        FlashKind.pierce => const Color(0xFF7CF2FF),
        FlashKind.xtreme => const Color(0xFFFF6A3D),
        FlashKind.burst => const Color(0xFFFFD84D),
        FlashKind.out => const Color(0xFFB8C2D6),
        FlashKind.spawn => const Color(0xFFD9E6FF),
        FlashKind.wave => const Color(0xFFFFE08A),
      };
      final radius = (8 + 22 * f.size * t) * tf.scale * 2;
      canvas.drawCircle(
        p,
        radius,
        Paint()
          ..color = color.withValues(alpha: (1 - t) * 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - t) + 1,
      );
      if (f.kind == FlashKind.burst) {
        final rays = Paint()
          ..color = color.withValues(alpha: 1 - t)
          ..strokeWidth = 2;
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final dir = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(p + dir * radius * 0.5, p + dir * radius * 1.2, rays);
        }
      }
    }
  }

  /// Patches on the floor: ice, fire, tar, whirlpools and magnet fields.
  void _zones(Canvas canvas) {
    final zones = c.battle?.zones ?? const <FloorZone>[];
    if (zones.isEmpty) return;
    // They lie on the floor: nothing outside the platform.
    final floor = Path();
    final outline = c.stadium.platform.points;
    for (var i = 0; i < outline.length; i++) {
      final o = tf.toPx(outline[i]);
      i == 0 ? floor.moveTo(o.dx, o.dy) : floor.lineTo(o.dx, o.dy);
    }
    canvas.save();
    canvas.clipPath(floor..close());
    for (final z in zones) {
      final p = tf.toPx(z.pos);
      final r = z.radius * tf.scale;
      // A big field is only a tint.
      final big = z.kind == 'magnet' ? 0.4 : 1.0;
      final fade = math.min(1.0, z.share * 3) * big;
      final color = switch (z.kind) {
        'frost' => const Color(0xFF9BE7FF),
        'blaze' => const Color(0xFFFF7A2F),
        'tar' => const Color(0xFF4A3B2A),
        'whirlpool' => const Color(0xFF3FA9FF),
        _ => const Color(0xFFD58BFF),
      };
      final spin = c.roundTime * 5;
      canvas.drawCircle(
          p,
          r,
          Paint()
            ..shader = RadialGradient(colors: [
              color.withValues(alpha: 0.5 * fade),
              color.withValues(alpha: 0.28 * fade),
              color.withValues(alpha: 0),
            ], stops: const [0, 0.75, 1]).createShader(Rect.fromCircle(center: p, radius: r)));
      final line = Paint()
        ..color = color.withValues(alpha: 0.7 * fade)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6;
      switch (z.kind) {
        case 'whirlpool' || 'magnet':
          // Arcs turning inward.
          for (var i = 0; i < 6; i++) {
            final share = 0.3 + 0.65 * (((i / 6) - c.roundTime * 0.6) % 1.0);
            canvas.drawArc(Rect.fromCircle(center: p, radius: r * share),
                spin + i * 1.3, 1.5, false, line);
          }
        case 'frost':
          for (var i = 0; i < 3; i++) {
            final d = Offset(math.cos(i * math.pi / 3), math.sin(i * math.pi / 3)) * (r * 0.5);
            canvas.drawLine(p - d, p + d, line);
          }
        case 'blaze':
          for (var i = 0; i < 5; i++) {
            final a = i * 1.257 + z.pos.x;
            final up = (c.roundTime * 1.6 + i * 0.37) % 1.0;
            canvas.drawCircle(
                p + Offset(math.cos(a) * r * 0.5, math.sin(a) * r * 0.5 - up * r * 0.5),
                r * 0.16 * (1 - up),
                Paint()..color = const Color(0xFFFFD25E).withValues(alpha: fade * (1 - up)));
          }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FxPainter old) => true;
}

/// Over the beys: what their statuses look like, and the names of the
/// abilities they use.
class AbilityPainter extends CustomPainter {
  AbilityPainter(this.c, this.tf, this.palette, {this.fontFamily});

  final String? fontFamily;

  final ArenaController c;
  final ArenaTransform tf;
  final ArenaPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    for (final u in c.alive) {
      if (u.statuses.isEmpty) continue;
      final p = tf.toPx(u.pos);
      final r = u.radius * tf.scale;
      for (final s in u.statuses) {
        // Blinks when it is about to end.
        if (s.remaining < 0.5 && (s.remaining * 12).floor().isOdd) continue;
        _status(canvas, s.def.id, p, r, u.angle);
      }
    }
    for (final o in c.callouts) {
      final t = o.t;
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        text: TextSpan(
          text: ArenaText.current.keywordLabel(o.keywordId).toUpperCase(),
          style: TextStyle(
            fontSize: (15 * tf.scale).clamp(10.0, 17.0),
            fontFamily: fontFamily,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            color: Color.lerp(palette.side(o.unit.side), Colors.white, 0.55)!
                .withValues(alpha: t < 0.7 ? 1 : (1 - t) / 0.3),
            shadows: const [Shadow(blurRadius: 4), Shadow(blurRadius: 2)],
          ),
        ),
      )..layout();
      final p = tf.toPx(o.unit.pos);
      final at = Offset(p.dx - tp.width / 2,
          p.dy - o.unit.radius * tf.scale - tp.height - 4 - 14 * t);
      tp.paint(
          canvas,
          Offset(at.dx.clamp(0.0, math.max(0.0, size.width - tp.width)),
              at.dy.clamp(0.0, math.max(0.0, size.height - tp.height))));
      tp.dispose();
    }
  }

  void _status(Canvas canvas, String id, Offset p, double r, double angle) {
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    void polygon(int sides, double radius, double turn, Paint paint) {
      final path = Path();
      for (var i = 0; i < sides; i++) {
        final a = turn + i * 2 * math.pi / sides;
        final o = p + Offset(math.cos(a), math.sin(a)) * radius;
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path..close(), paint);
    }

    switch (id) {
      case 'hardened':
        polygon(6, r * 1.08, 0.3, Paint()..color = const Color(0x66C9D3E0));
        polygon(6, r * 1.12, 0.3, line(const Color(0xFFE8EEF6), 2.4));
      case 'braced' || 'shielded':
        canvas.drawCircle(p, r * 1.12, line(const Color(0xFFB9C7FF), 2));
      case 'bubbled':
        canvas.drawCircle(p, r * 1.25, Paint()..color = const Color(0x334FD8FF));
        canvas.drawCircle(p, r * 1.25, line(const Color(0xFF9BEBFF), 2));
        canvas.drawArc(Rect.fromCircle(center: p, radius: r), -2.4, 0.8, false,
            line(const Color(0xCCFFFFFF), 2.5));
      case 'spiked':
        for (var i = 0; i < 10; i++) {
          final a = angle * 0.3 + i * math.pi / 5;
          final d = Offset(math.cos(a), math.sin(a)), n = Offset(-d.dy, d.dx);
          canvas.drawPath(
              Path()
                ..moveTo((p + d * r * 1.38).dx, (p + d * r * 1.38).dy)
                ..lineTo((p + d * r * 0.98 + n * r * 0.12).dx, (p + d * r * 0.98 + n * r * 0.12).dy)
                ..lineTo((p + d * r * 0.98 - n * r * 0.12).dx, (p + d * r * 0.98 - n * r * 0.12).dy)
                ..close(),
              Paint()..color = const Color(0xFFD7DEE8));
        }
      case 'anchored':
        polygon(4, r * 1.2, math.pi / 4, line(const Color(0xFFFFC857), 3));
      case 'burning':
        canvas.drawCircle(
            p,
            r * 1.05,
            Paint()
              ..color = const Color(0x88FF6A1F)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      case 'slipping':
        canvas.drawCircle(p, r, Paint()..color = const Color(0x449BE7FF));
      case 'stuck':
        canvas.drawCircle(p, r, Paint()..color = const Color(0x552C2115));
      case 'charged' || 'hasted':
        canvas.drawArc(Rect.fromCircle(center: p, radius: r * 1.15), angle, 2, false,
            line(const Color(0xFFFFE45E), 2.5));
        canvas.drawArc(Rect.fromCircle(center: p, radius: r * 1.15), angle + math.pi, 2,
            false, line(const Color(0xFFFFE45E), 2.5));
      case 'stunned' || 'silenced':
        for (var i = 0; i < 3; i++) {
          final a = angle * 0.15 + i * 2 * math.pi / 3;
          canvas.drawCircle(p + Offset(math.cos(a), math.sin(a) * 0.5) * r + Offset(0, -r * 0.6),
              2.5, Paint()..color = const Color(0xFFFFE45E));
        }
    }
  }

  @override
  bool shouldRepaint(AbilityPainter old) => true;
}
