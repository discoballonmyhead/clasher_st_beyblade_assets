import 'dart:async';
import 'dart:math' as math;

import '../../engine/config/arena_config.dart';
import '../../engine/core/vec2.dart';
import '../../engine/sim/battle.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import 'arena_view.dart';

/// 3-2-1-GO, then a swipe whose speed sets the launch RPM. Calls [onRpm]
/// once, after showing the result. Used by the battle (inside
/// [LaunchMinigame]) and by the simulator's RPM selector.
class LaunchSwipe extends StatefulWidget {
  const LaunchSwipe({
    super.key,
    required this.config,
    required this.onRpm,
    this.countFrom = 3,
    this.timeoutSeconds = 3,
  });

  final LaunchConfig config;
  final ValueChanged<double> onRpm;
  final int countFrom;

  /// After GO: no swipe within this long is a weak launch.
  final double timeoutSeconds;

  @override
  State<LaunchSwipe> createState() => _LaunchSwipeState();
}

enum _Stage { count, go, result }

class _LaunchSwipeState extends State<LaunchSwipe> {
  _Stage _stage = _Stage.count;
  late int _count = widget.countFrom;
  Timer? _timer;
  String? _note;
  double? _rpm;
  final Stopwatch _clock = Stopwatch()..start();
  final List<(Duration, Offset)> _samples = [];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    if (_count > 1) {
      setState(() => _count--);
      return;
    }
    _timer?.cancel();
    setState(() {
      _stage = _Stage.go;
      _note = null;
    });
    _timer = Timer(
        Duration(milliseconds: (widget.timeoutSeconds * 1000).round()), () {
      if (mounted && _stage == _Stage.go) {
        _finish(widget.config.minRpm, note: ArenaText.current.launchTimeout);
      }
    });
  }

  void _down(PointerDownEvent e) {
    if (_stage == _Stage.count) {
      setState(() => _note = ArenaText.current.launchTooEarly);
      return;
    }
    _samples
      ..clear()
      ..add((_clock.elapsed, e.localPosition));
  }

  void _move(PointerMoveEvent e) {
    if (_stage != _Stage.go) return;
    _samples.add((_clock.elapsed, e.localPosition));
    // Keep the last 150 ms: the launch counts the fastest part of the pull.
    final cutoff = _clock.elapsed - const Duration(milliseconds: 150);
    while (_samples.length > 2 && _samples.first.$1 < cutoff) {
      _samples.removeAt(0);
    }
  }

  void _up(PointerUpEvent e) {
    if (_stage != _Stage.go || _samples.length < 2) return;
    _samples.add((_clock.elapsed, e.localPosition));
    var path = 0.0;
    for (var i = 1; i < _samples.length; i++) {
      path += (_samples[i].$2 - _samples[i - 1].$2).distance;
    }
    final span = (_samples.last.$1 - _samples.first.$1).inMicroseconds / 1e6;
    final side = MediaQuery.sizeOf(context).shortestSide;
    if (side <= 0 || path < side * 0.12) {
      setState(() => _note = ArenaText.current.launchSwipeHint);
      return;
    }
    final speed = path / math.max(span, 1 / 60); // px/s
    _finish(widget.config.rpmFromSwipe(speed / side));
  }

  void _finish(double rpm, {String? note}) {
    _timer?.cancel();
    setState(() {
      _stage = _Stage.result;
      _rpm = rpm;
      _note = note;
    });
    _timer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) widget.onRpm(rpm);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final cfg = widget.config;
    final Widget main;
    switch (_stage) {
      case _Stage.count:
        main = _Big(
            key: ValueKey('c$_count'), text: '$_count', color: Colors.white);
      case _Stage.go:
        main = Column(mainAxisSize: MainAxisSize.min, children: [
          _Big(
              key: const ValueKey('go'),
              text: text.launchGo,
              color: const Color(0xFFFFB347)),
          const SizedBox(height: 8),
          const Icon(Icons.swipe_rounded, color: Colors.white70, size: 40),
          Text(text.launchSwipeHint,
              style: const TextStyle(color: Colors.white70)),
        ]);
      case _Stage.result:
        final rpm = _rpm ?? cfg.minRpm;
        final share =
            ((rpm - cfg.minRpm) / (cfg.maxRpm - cfg.minRpm)).clamp(0.0, 1.0);
        main = Column(mainAxisSize: MainAxisSize.min, children: [
          _Big(
              key: const ValueKey('rpm'),
              text: text.launchRpm(rpm.round()),
              color: Colors.white),
          const SizedBox(height: 6),
          Text(text.launchRating(share),
              style: const TextStyle(
                  color: Color(0xFFFFD84D), fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SizedBox(
            width: 200,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 10,
                backgroundColor: Colors.white24,
                color: Color.lerp(
                    const Color(0xFF7CF2FF), const Color(0xFFFF6A3D), share),
              ),
            ),
          ),
        ]);
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.4),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, a) =>
                    ScaleTransition(scale: a, child: child),
                child: main,
              ),
              if (_note != null) ...[
                const SizedBox(height: 10),
                Text(_note!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFFF8A8A))),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Big, responsive headline text.
class _Big extends StatelessWidget {
  const _Big({super.key, required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320, maxHeight: 96),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: TextStyle(
                color: color,
                fontSize: 72,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
                shadows: const [Shadow(blurRadius: 12, color: Colors.black54)],
              )),
        ),
      );
}

/// The battle's launch: pick where to drop the next bey, then
/// [LaunchSwipe]. The match is paused while it is open; the result goes to
/// [ArenaController.submitLaunch].
class LaunchMinigame extends StatefulWidget {
  const LaunchMinigame(
      {super.key,
      required this.controller,
      required this.tf,
      required this.side});

  final ArenaController controller;
  final ArenaTransform tf;
  final int side;

  @override
  State<LaunchMinigame> createState() => _LaunchMinigameState();
}

class _LaunchMinigameState extends State<LaunchMinigame> {
  late Vec2 _drop = widget.controller.defaultDrop(widget.side);
  bool _picking = true;
  String? _warn;

  ArenaController get c => widget.controller;
  Vec2 get _other => c.defaultDrop(1 - widget.side);

  void _pick(Vec2 mm) {
    final lc = c.config.launch;
    final max = c.stadium.rimAt(mm) * lc.dropMaxRadius;
    final p = mm.length > max ? mm.normalized * max : mm;
    if (!c.stadium.onPlatform(p)) {
      setState(() => _warn = ArenaText.current.launchOffStadium);
      return;
    }
    if (p.distanceTo(_other) <
        lc.dropMinGapRadii * c.config.physics.beyRadiusMm) {
      setState(() => _warn = ArenaText.current.launchTooClose);
      return;
    }
    setState(() {
      _drop = p;
      _warn = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    if (!_picking) {
      return LaunchSwipe(
        config: c.config.launch,
        onRpm: (rpm) =>
            c.submitLaunch(widget.side, LaunchInput(rpm: rpm, dropAt: _drop)),
      );
    }
    final next = c.nextBuild(widget.side);
    final colour = const ArenaPalette().side(widget.side);
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _pick(widget.tf.toMm(d.localPosition)),
          child: CustomPaint(
            painter: _DropPainter(
              tf: widget.tf,
              drop: _drop,
              other: _other,
              maxRadius: (dir) =>
                  c.stadium.rimAt(dir) * c.config.launch.dropMaxRadius,
              beyRadius: c.config.physics.beyRadiusMm,
              colour: colour,
              otherColour: const ArenaPalette().side(1 - widget.side),
            ),
          ),
        ),
      ),
      Positioned(
        top: 8,
        left: 8,
        right: 8,
        child: Column(children: [
          if (next != null)
            Text(text.launchNext(next.displayName),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
          Text(text.launchPickDrop,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70)),
          if (_warn != null)
            Text(_warn!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFF8A8A))),
        ]),
      ),
      Positioned(
        bottom: 12,
        left: 0,
        right: 0,
        child: Center(
          child: FilledButton(
            style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 32, vertical: 14)),
            onPressed: () => setState(() => _picking = false),
            child: Text(text.launchReady,
                style: const TextStyle(
                    fontWeight: FontWeight.w900, letterSpacing: 1)),
          ),
        ),
      ),
    ]);
  }
}

class _DropPainter extends CustomPainter {
  _DropPainter({
    required this.tf,
    required this.drop,
    required this.other,
    required this.maxRadius,
    required this.beyRadius,
    required this.colour,
    required this.otherColour,
  });

  final ArenaTransform tf;
  final Vec2 drop, other;
  final double Function(Vec2 dir) maxRadius;
  final double beyRadius;
  final Color colour, otherColour;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size,
        Paint()..color = Colors.black.withValues(alpha: 0.25));
    // Where drops are allowed.
    final area = Path();
    for (var i = 0; i < 90; i++) {
      final d = Vec2.polar(1, i * math.pi / 45);
      final o = tf.toPx(d * maxRadius(d));
      i == 0 ? area.moveTo(o.dx, o.dy) : area.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
        area..close(),
        Paint()
          ..color = Colors.white24
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    // The other side's drop.
    final o = tf.toPx(other);
    canvas.drawCircle(o, beyRadius * tf.scale,
        Paint()..color = otherColour.withValues(alpha: 0.35));
    // Yours: a ring and a cross.
    final p = tf.toPx(drop);
    final r = beyRadius * tf.scale;
    canvas.drawCircle(p, r, Paint()..color = colour.withValues(alpha: 0.35));
    final line = Paint()
      ..color = colour
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(p, r, line);
    canvas.drawLine(p - Offset(r * 1.4, 0), p + Offset(r * 1.4, 0), line);
    canvas.drawLine(p - Offset(0, r * 1.4), p + Offset(0, r * 1.4), line);
  }

  @override
  bool shouldRepaint(_DropPainter old) =>
      old.drop != drop || old.tf.scale != tf.scale;
}

/// The simulator's launch selector for one side: full spin, a fixed RPM
/// from the slider, or one set by swiping ([LaunchSwipe] in a dialog).
class LaunchRpmPicker extends StatelessWidget {
  const LaunchRpmPicker({
    super.key,
    required this.label,
    required this.config,
    required this.rpm,
    required this.onChanged,
    this.color,
  });

  final String label;
  final LaunchConfig config;

  /// Null = full spin (no launch RPM).
  final double? rpm;
  final ValueChanged<double?> onChanged;
  final Color? color;

  Future<void> _swipe(BuildContext context) async {
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 360,
          height: 360,
          child: LaunchSwipe(
              config: config, onRpm: (v) => Navigator.of(ctx).pop(v)),
        ),
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final value = rpm;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('$label - ${text.launchRpmLabel}',
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.w600)),
                  Text(value == null
                      ? text.launchFull
                      : text.launchRpm(value.round())),
                  FilterChip(
                    label: Text(text.launchFull),
                    selected: value == null,
                    onSelected: (on) => onChanged(on
                        ? null
                        : 12000.0.clamp(config.minRpm, config.maxRpm)),
                  ),
                  TextButton.icon(
                    onPressed: () => _swipe(context),
                    icon: const Icon(Icons.swipe_rounded, size: 18),
                    label: Text(text.launchSwipeToSet),
                  ),
                ]),
            Slider(
              min: config.minRpm,
              max: config.maxRpm,
              divisions: ((config.maxRpm - config.minRpm) / 250)
                  .round()
                  .clamp(1, 1000),
              value:
                  (value ?? config.maxRpm).clamp(config.minRpm, config.maxRpm),
              label: text.launchRpm((value ?? config.maxRpm).round()),
              onChanged: (v) => onChanged(v),
            ),
          ]),
    );
  }
}
