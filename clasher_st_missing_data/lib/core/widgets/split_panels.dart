import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../di/service_locator.dart';
import '../settings/app_settings.dart';

/// One panel of a [SplitPanels] row. Exactly one panel has no [size]: it takes the room that is left.
class SplitPanel {
  const SplitPanel({required this.id, required this.child, this.size, this.min = 160, this.max = double.infinity});

  /// Remembered under this name.
  final String id;
  final Widget child;

  /// Width until the user drags it; null = the rest.
  final double? size;
  final double min;
  final double max;
}

const splitHandle = 9.0;

/// Panel widths for [available] pixels: what the user chose, kept inside min..max, giving way (down to its
/// minimum, then evenly) when the window is too small for all of them. The widths always add up to [available].
List<double> splitWidths(double available, List<SplitPanel> panels, Map<String, double> chosen) {
  if (available <= 0) return List.filled(panels.length, 0);
  final rest = panels.indexWhere((p) => p.size == null);
  final w = [
    for (final p in panels) p.size == null ? 0.0 : (chosen[p.id] ?? p.size!).clamp(p.min, math.max(p.min, p.max)).toDouble(),
  ];
  double sum() => w.fold(0.0, (a, b) => a + b);
  if (rest < 0) {
    final k = available / math.max(1.0, sum());
    return [for (final x in w) x * k];
  }
  var over = sum() + panels[rest].min - available;
  if (over > 0) {
    // take it from the panels in proportion to what each can give
    final give = [for (var i = 0; i < w.length; i++) i == rest ? 0.0 : w[i] - panels[i].min];
    final total = give.fold(0.0, (a, b) => a + b);
    final share = total <= 0 ? 0.0 : math.min(1.0, over / total);
    for (var i = 0; i < w.length; i++) {
      w[i] -= give[i] * share;
    }
    over = sum() + panels[rest].min - available;
  }
  if (over > 0) {
    final mins = panels.fold(0.0, (a, p) => a + p.min);
    return [for (final p in panels) p.min / mins * available];
  }
  w[rest] = available - sum();
  return w;
}

/// Panels side by side with a line between them to drag. Double-click a line to get the usual width back.
class SplitPanels extends StatefulWidget {
  const SplitPanels({super.key, required this.id, required this.panels});

  /// The layout's name: each layout remembers its own widths.
  final String id;
  final List<SplitPanel> panels;

  @override
  State<SplitPanels> createState() => _SplitPanelsState();
}

class _SplitPanelsState extends State<SplitPanels> {
  AppSettings get _settings => sl<AppSettings>();
  late final Map<String, double> _chosen = {..._settings.panelSizes(widget.id)};
  List<double> _now = const [];
  List<double> _atStart = const [];
  double _dragged = 0;

  void _start(int line) {
    _atStart = [..._now];
    _dragged = 0;
  }

  /// Dragging line [i] moves width between the panels left and right of it.
  void _drag(int i, double dx) {
    final a = widget.panels[i], b = widget.panels[i + 1];
    if (_atStart.length != widget.panels.length) _start(i);
    _dragged += dx;
    // how far it may go before a panel hits its limits
    final lo = math.max(a.min - _atStart[i], _atStart[i + 1] - b.max);
    final hi = math.min(a.max - _atStart[i], _atStart[i + 1] - b.min);
    if (lo > hi) return;
    final d = _dragged.clamp(lo, hi);
    setState(() {
      if (a.size != null) _chosen[a.id] = _atStart[i] + d;
      if (b.size != null) _chosen[b.id] = _atStart[i + 1] - d;
    });
  }

  void _save() {
    _atStart = const [];
    _settings.setPanelSizes(widget.id, _chosen);
  }

  void _reset(int i) {
    setState(() {
      _chosen
        ..remove(widget.panels[i].id)
        ..remove(widget.panels[i + 1].id);
    });
    _save();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final n = widget.panels.length;
      _now = splitWidths(math.max(0, c.maxWidth - splitHandle * (n - 1)), widget.panels, _chosen);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < n; i++) ...[
            SizedBox(
              key: ValueKey('panel-${widget.panels[i].id}'),
              width: _now[i],
              child: ClipRect(child: widget.panels[i].child),
            ),
            if (i < n - 1)
              SplitHandle(
                key: ValueKey('split-${widget.panels[i].id}'),
                axis: Axis.horizontal,
                onStart: () => _start(i),
                onDrag: (d) => _drag(i, d),
                onEnd: _save,
                onReset: () => _reset(i),
              ),
          ],
        ],
      );
    },
  );
}

/// Two panels above each other with a line between them to drag. Double-click the line for the usual height.
class StackedPanels extends StatefulWidget {
  const StackedPanels({
    super.key,
    required this.id,
    required this.top,
    required this.bottom,
    required this.topSize,
    this.minTop = 60,
    this.minBottom = 120,
  });

  /// Its height is remembered under this name.
  final String id;
  final Widget top;
  final Widget bottom;

  /// The top panel's height until the user drags the line.
  final double topSize;
  final double minTop;
  final double minBottom;

  @override
  State<StackedPanels> createState() => _StackedPanelsState();
}

class _StackedPanelsState extends State<StackedPanels> {
  AppSettings get _settings => sl<AppSettings>();
  late double? _chosen = _settings.panelSizes(widget.id)['top'];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final room = math.max(0.0, c.maxHeight - splitHandle);
      final most = math.max(0.0, room - widget.minBottom);
      final least = math.min(widget.minTop, most);
      final top = (_chosen ?? widget.topSize).clamp(least, most).toDouble();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top, child: widget.top),
          SplitHandle(
            key: ValueKey('split-${widget.id}'),
            axis: Axis.vertical,
            onDrag: (d) => setState(() => _chosen = (top + d).clamp(least, most).toDouble()),
            onEnd: () => _settings.setPanelSizes(widget.id, {if (_chosen != null) 'top': _chosen!}),
            onReset: () {
              setState(() => _chosen = null);
              _settings.setPanelSizes(widget.id, const {});
            },
          ),
          Expanded(child: widget.bottom),
        ],
      );
    },
  );
}

/// The line between two panels: drag it, double-click it to reset.
class SplitHandle extends StatefulWidget {
  const SplitHandle({
    super.key,
    required this.axis,
    required this.onDrag,
    required this.onEnd,
    required this.onReset,
    this.onStart,
  });

  /// The direction it moves in.
  final Axis axis;
  final VoidCallback? onStart;
  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;
  final VoidCallback onReset;

  @override
  State<SplitHandle> createState() => _SplitHandleState();
}

class _SplitHandleState extends State<SplitHandle> {
  bool _hot = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final side = widget.axis == Axis.horizontal;
    final on = _hot || _dragging;
    void start(DragStartDetails _) {
      widget.onStart?.call();
      setState(() => _dragging = true);
    }

    void end() {
      if (!_dragging) return;
      setState(() => _dragging = false);
      widget.onEnd();
    }

    return Semantics(
      label: 'Resize',
      child: MouseRegion(
        cursor: side ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
        onEnter: (_) => setState(() => _hot = true),
        onExit: (_) => setState(() => _hot = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: side ? start : null,
          onHorizontalDragUpdate: side ? (d) => widget.onDrag(d.delta.dx) : null,
          onHorizontalDragEnd: side ? (_) => end() : null,
          onHorizontalDragCancel: side ? end : null,
          onVerticalDragStart: side ? null : start,
          onVerticalDragUpdate: side ? null : (d) => widget.onDrag(d.delta.dy),
          onVerticalDragEnd: side ? null : (_) => end(),
          onVerticalDragCancel: side ? null : end,
          onDoubleTap: widget.onReset,
          child: SizedBox(
            width: side ? splitHandle : null,
            height: side ? null : splitHandle,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: side ? (on ? 3 : 1) : null,
                height: side ? null : (on ? 3 : 1),
                color: on ? cs.primary : cs.outlineVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
