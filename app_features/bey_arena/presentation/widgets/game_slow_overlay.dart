import 'dart:math' as math;

import '../../engine/core/vec2.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import 'arena_view.dart';

/// v5 game mode: shown over the stadium while an X-Dash time slow runs.
/// The player draws a path with a finger (the gauge drains as the line
/// grows, like a wizard's spell) and can fire carried auras. When time runs
/// again the bey follows the smoothed path.
class GameSlowOverlay extends StatefulWidget {
  const GameSlowOverlay(
      {super.key, required this.controller, required this.tf, this.side = 0});

  final ArenaController controller;
  final ArenaTransform tf;
  final int side;

  @override
  State<GameSlowOverlay> createState() => _GameSlowOverlayState();
}

class _GameSlowOverlayState extends State<GameSlowOverlay> {
  final List<Vec2> _stroke = [];
  double _strokeLen = 0;

  ArenaController get c => widget.controller;

  /// Gauge left after the stroke so far (the controller refunds an old path
  /// when a new one is drawn).
  double get _budgetMm {
    final g = c.config.game;
    final old = c.pendingPath(widget.side);
    var gauge = c.gaugeOf(widget.side);
    if (old != null) gauge += _len(old) * g.gaugePerMm;
    return g.gaugePerMm <= 0 ? double.infinity : gauge / g.gaugePerMm;
  }

  static double _len(List<Vec2> p) {
    var l = 0.0;
    for (var i = 1; i < p.length; i++) {
      l += (p[i] - p[i - 1]).length;
    }
    return l;
  }

  void _start(Offset px) {
    setState(() {
      _stroke
        ..clear()
        ..add(widget.tf.toMm(px));
      _strokeLen = 0;
    });
  }

  void _add(Offset px) {
    if (_stroke.isEmpty) return;
    final p = widget.tf.toMm(px);
    final step = (p - _stroke.last).length;
    if (step < c.config.game.pathMinPointMm) return;
    if (_strokeLen + step > _budgetMm) return; // out of gauge
    setState(() {
      _stroke.add(p);
      _strokeLen += step;
    });
  }

  void _end() {
    if (_stroke.length >= 2) c.drawPath(widget.side, List.of(_stroke));
    setState(() {
      _stroke.clear();
      _strokeLen = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final g = c.config.game;
    final mine = c.slowSide == widget.side;
    final max = c.gaugeMaxOf(widget.side);
    final usedLive = _strokeLen * g.gaugePerMm;
    final gaugeNow = math.max(
        0.0,
        (_stroke.isEmpty
            ? c.gaugeOf(widget.side)
            : (_budgetMm - _strokeLen) * g.gaugePerMm));
    final share = max <= 0 ? 0.0 : (gaugeNow / max).clamp(0.0, 1.0);
    final timeShare =
        g.slowSeconds <= 0 ? 0.0 : (c.slowLeft / g.slowSeconds).clamp(0.0, 1.0);
    final left = c.aurasLeft(widget.side);
    final carried = c.carriedAuras(widget.side);
    return Stack(children: [
      // Tint and the drawing surface.
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => _start(d.localPosition),
          onPanUpdate: (d) => _add(d.localPosition),
          onPanEnd: (_) => _end(),
          onPanCancel: _end,
          child: CustomPaint(
            painter: _PathPainter(
              tf: widget.tf,
              stroke: List.of(_stroke),
              mine: c.pendingPath(widget.side),
              theirs: c.pendingPath(1 - widget.side),
            ),
          ),
        ),
      ),
      Positioned(
        left: 8,
        right: 8,
        top: 8,
        child: IgnorePointer(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(mine ? text.timeSlow : '${text.timeSlow} - ${text.opponent}',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2)),
            const SizedBox(height: 4),
            _Bar(value: timeShare, color: Colors.white70),
            const SizedBox(height: 4),
            Row(children: [
              Text(text.gauge,
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
              const SizedBox(width: 6),
              Expanded(
                  child: _Bar(
                      value: share,
                      color: usedLive > 0
                          ? Colors.amberAccent
                          : Colors.lightBlueAccent)),
            ]),
            const SizedBox(height: 2),
            Text(text.drawPath,
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ]),
        ),
      ),
      if (carried.isNotEmpty)
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final id in carried)
                  ActionChip(
                    avatar: Icon(_icon(id), size: 16),
                    label: Text(text.auraName(id),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    onPressed: left.contains(id)
                        ? () => c.fireAura(widget.side, id)
                        : null,
                  ),
              ]),
        ),
    ]);
  }

  static IconData _icon(String id) => id.startsWith('stun')
      ? Icons.pause_circle_outline
      : id.startsWith('slow')
          ? Icons.slow_motion_video
          : Icons.bolt;
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: value,
          minHeight: 6,
          color: color,
          backgroundColor: Colors.white12,
        ),
      );
}

class _PathPainter extends CustomPainter {
  _PathPainter(
      {required this.tf, required this.stroke, this.mine, this.theirs});

  final ArenaTransform tf;
  final List<Vec2> stroke;
  final List<Vec2>? mine;
  final List<Vec2>? theirs;

  void _line(Canvas canvas, List<Vec2> pts, Paint paint) {
    if (pts.length < 2) return;
    final path = Path()..moveTo(tf.toPx(pts.first).dx, tf.toPx(pts.first).dy);
    for (final p in pts.skip(1)) {
      final o = tf.toPx(p);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0x332196F3));
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final t = theirs;
    if (t != null)
      _line(
          canvas,
          t,
          base
            ..color = const Color(0x99FF5252)
            ..strokeWidth = 3);
    final m = mine;
    if (m != null)
      _line(
          canvas,
          m,
          base
            ..color = const Color(0xFF40C4FF)
            ..strokeWidth = 4);
    _line(
        canvas,
        stroke,
        base
          ..color = const Color(0xCCFFFFFF)
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_PathPainter old) => true;
}
