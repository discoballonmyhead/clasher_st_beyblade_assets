import 'dart:math' as math;

import '../../engine/mechanics/keyword.dart';
import '../../engine/sim/match.dart';
import '../../engine/sim/unit.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import 'arena_view.dart';

/// One side's panel: team slots, then HP / spin / statuses / ability
/// readiness for each of its beys on the floor.
class SideHud extends StatelessWidget {
  const SideHud({
    super.key,
    required this.controller,
    required this.side,
    this.title,
    this.compact = false,
    this.palette = const ArenaPalette(),
  });

  final ArenaController controller;
  final int side;
  final String? title;
  final bool compact;
  final ArenaPalette palette;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final color = palette.side(side);
        final st = controller.stage;
        final List<TeamSlot> team = st == null
            ? controller.match.teams[side]
            : (side == 0 ? st.team : const []);
        final int? active = st == null
            ? controller.match.activeSlot(side)
            : (side == 0 ? st.team.indexWhere((t) => !t.out) : null);
        var units = controller.units
            .where((u) => u.side == side && !u.replaced)
            .toList();
        // A stage's enemy side can hold a whole horde: panels for the
        // boss, rival or mega boss only (at most 3); minions are counted.
        if (st != null && side == 1) {
          units = units.where((u) => u.build.role != 'minion').take(3).toList();
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Container(
                  width: 10,
                  height: 10,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title ?? (side == 0 ? text.sideA : text.sideB),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, letterSpacing: 0.6)),
              ),
              for (var i = 0; i < team.length; i++)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Tooltip(
                    message: team[i].build.displayName,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: team[i].out
                            ? cs.outlineVariant
                            : color.withValues(alpha: 0.85),
                        border: i == active
                            ? Border.all(color: cs.onSurface, width: 2)
                            : null,
                      ),
                    ),
                  ),
                ),
            ]),
            if (st != null && side == 1)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${text.stageWave(st.waveIndex + 1, st.waves.length)} - ${text.enemiesLeft(st.enemiesLeft)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            const SizedBox(height: 6),
            for (final u in units)
              _UnitPanel(
                  unit: u,
                  controller: controller,
                  color: color,
                  compact: compact),
          ],
        );
      },
    );
  }
}

class _UnitPanel extends StatelessWidget {
  const _UnitPanel(
      {required this.unit,
      required this.controller,
      required this.color,
      required this.compact});

  final BeyUnit unit;
  final ArenaController controller;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = ArenaText.current;
    final threshold = controller.battle?.burstThreshold(unit) ?? 0.3;
    final actives = [
      for (final k in unit.keywords)
        if (k is ActiveKeyword || KeywordRegistry.instance.isAbility(k.id)) k,
    ];
    return Opacity(
      opacity: unit.alive ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(unit.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: compact ? 11 : 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            ArenaBar(
              value: unit.hpShare,
              color: unit.hpShare < threshold
                  ? const Color(0xFFFFB020)
                  : const Color(0xFF3DDC84),
              marker: threshold,
              label:
                  compact ? null : '${text.hp} ${math.max(0, unit.hp).round()}',
              height: compact ? 6 : 9,
            ),
            const SizedBox(height: 3),
            ArenaBar(
              value: unit.spinShare,
              color: color,
              label: compact ? null : text.spin,
              height: compact ? 4 : 6,
            ),
            if (!compact &&
                (unit.statuses.isNotEmpty || actives.isNotEmpty)) ...[
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final a in actives)
                  _Chip(
                    label: text.keywordLabel(a.id),
                    fill: a is ActiveKeyword ? a.readiness : 1,
                    color: color,
                  ),
                for (final s in unit.statuses)
                  _Chip(
                    label: s.stacks > 1
                        ? '${s.def.name} ×${s.stacks}'
                        : s.def.name,
                    color: s.def.isBuff ? const Color(0xFF3DDC84) : cs.error,
                  ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

/// A thin bar with an optional marker line (the burst threshold).
class ArenaBar extends StatelessWidget {
  const ArenaBar(
      {super.key,
      required this.value,
      required this.color,
      this.marker,
      this.label,
      this.height = 8});

  final double value;
  final Color color;
  final double? marker;
  final String? label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bar = SizedBox(
      height: height,
      child: CustomPaint(
        painter: _BarPainter(value.clamp(0.0, 1.0), color,
            cs.surfaceContainerHighest, marker, cs.onSurface),
      ),
    );
    if (label == null) return bar;
    return Row(children: [
      SizedBox(
        width: 64,
        child: Text(label!,
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
      ),
      Expanded(child: bar),
    ]);
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.v, this.color, this.track, this.marker, this.markerColor);
  final double v;
  final Color color, track, markerColor;
  final double? marker;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = track);
    if (v > 0) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 0, size.width * v, size.height), r),
          Paint()..color = color);
    }
    if (marker != null) {
      final x = size.width * marker!;
      canvas.drawLine(
          Offset(x, -1),
          Offset(x, size.height + 1),
          Paint()
            ..color = markerColor.withValues(alpha: 0.7)
            ..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(_BarPainter o) =>
      o.v != v || o.color != color || o.marker != marker;
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, this.fill});
  final String label;
  final Color color;

  /// Cooldown readiness 0..1 (null for statuses).
  final double? fill;

  @override
  Widget build(BuildContext context) {
    final ready = fill == null || fill! >= 1;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: ready ? 0.9 : 0.4)),
        gradient: fill == null
            ? null
            : LinearGradient(
                colors: [color.withValues(alpha: 0.35), Colors.transparent],
                stops: [fill!.clamp(0.0, 1.0), fill!.clamp(0.0, 1.0)],
              ),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 10,
              fontWeight: ready ? FontWeight.w700 : FontWeight.w400)),
    );
  }
}

/// The player's only control. Charges over time and when hit; disabled
/// when Silenced or Stunned. Space bar works on keyboards.
class XDashButton extends StatelessWidget {
  const XDashButton(
      {super.key,
      required this.controller,
      this.side = 0,
      this.size = 76,
      this.palette = const ArenaPalette()});

  final ArenaController controller;
  final int side;
  final double size;
  final ArenaPalette palette;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final b = controller.battle;
        final charge = b?.dashChargeOf(side) ?? 0;
        final unit = controller.alive.where((u) => u.side == side).firstOrNull;
        // Game mode: one time slow at a time (the first press wins).
        final ready = charge >= 1 &&
            (unit?.canDash ?? false) &&
            controller.playing &&
            !controller.slowing;
        final color = palette.side(side);
        return Semantics(
          button: true,
          enabled: ready,
          label: ArenaText.current.xDash,
          child: GestureDetector(
            onTap: ready ? () => controller.requestDash(side) : null,
            child: SizedBox(
              width: size,
              height: size,
              child: CustomPaint(
                painter: _RingPainter(charge.clamp(0.0, 1.0), color, ready),
                child: Center(
                  child: Text(
                    controller.isGame
                        ? ArenaText.current.timeSlow
                        : ArenaText.current.xDash,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: size * 0.15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      color: ready ? Colors.white : Colors.white54,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color, this.ready);
  final double v;
  final Color color;
  final bool ready;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = (ready ? color : const Color(0xFF1C2230))
              .withValues(alpha: 0.92));
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.14
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, r * 0.86, ring..color = Colors.white12);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.86), -math.pi / 2,
        2 * math.pi * v, false, ring..color = ready ? Colors.white : color);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.v != v || o.ready != ready || o.color != color;
}
