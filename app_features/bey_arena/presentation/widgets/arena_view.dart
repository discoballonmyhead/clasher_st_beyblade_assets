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
import '../../engine/stadium/stadium.dart';
import '../../ui/arena_ui.dart';
import '../controller/arena_controller.dart';

/// Colours of the battle view (fixed so beys read on any app theme).
class ArenaPalette {
  const ArenaPalette({
    this.floorCentre = const Color(0xFF2A3348),
    this.floorEdge = const Color(0xFF161B27),
    this.rail = const Color(0xFF5B6475),
    this.overPocket = const Color(0xFF07090E),
    this.xtremePocket = const Color(0xFF3A0B12),
    this.xtremeZone = const Color(0x55E0453A),
    this.decoration = const Color(0xFF3A4560),
    this.barrier = const Color(0xFF4A5468),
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
  ArenaTransform(Size size, StadiumSpec stadium)
      : scale = math.min(size.width, size.height) / (stadium.diameterMm * 1.18),
        centre = Offset(size.width / 2, size.height / 2);

  final double scale;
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
                  painter: StadiumPainter(c.stadium, tf, widget.palette)),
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
  StadiumPainter(this.stadium, this.tf, this.palette);

  final StadiumSpec stadium;
  final ArenaTransform tf;
  final ArenaPalette palette;

  Path _path(Polygon p) {
    final path = Path();
    for (var i = 0; i < p.points.length; i++) {
      final o = tf.toPx(p.points[i]);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = stadium.radiusMm * tf.scale;
    // Rails (behind the floor so only the ring shows).
    if (stadium.rails.isNotEmpty) {
      final rail = Path()..fillType = PathFillType.evenOdd;
      for (final p in stadium.rails) {
        rail.addPath(_path(p), Offset.zero);
      }
      canvas.drawPath(rail, Paint()..color = palette.rail);
    } else {
      canvas.drawCircle(tf.centre, r * 1.05, Paint()..color = palette.rail);
    }
    // Pockets.
    for (final k in stadium.pockets) {
      canvas.drawPath(
          _path(k.shape),
          Paint()
            ..color = k.kind == PocketKind.xtreme
                ? palette.xtremePocket
                : palette.overPocket);
    }
    // Floor: a bowl gradient.
    canvas.drawPath(
      _path(stadium.platform),
      Paint()
        ..shader =
            RadialGradient(colors: [palette.floorCentre, palette.floorEdge])
                .createShader(Rect.fromCircle(center: tf.centre, radius: r)),
    );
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
    // Barriers: solid, with a lighter edge.
    final edge = Paint()
      ..color = Color.lerp(palette.barrier, Colors.white, 0.3)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final b in stadium.barriers) {
      final path = _path(b);
      canvas.drawPath(path, Paint()..color = palette.barrier);
      canvas.drawPath(path, edge);
    }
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

  @override
  bool shouldRepaint(_FxPainter old) => true;
}
