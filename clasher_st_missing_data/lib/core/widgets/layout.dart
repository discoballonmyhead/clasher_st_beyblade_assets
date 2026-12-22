import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// How wide [text] is drawn, with the user's text size.
double textWidth(BuildContext context, String text, [TextStyle? style]) {
  final p = TextPainter(
    text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// How much bigger than normal the user's text is (1 = normal).
double textScaleOf(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) / 14;

/// Gives [child] at least [minWidth] x [minHeight] and scrolls when there is less room, so a layout made for a
/// window never overflows in a smaller one.
class FitOrScroll extends StatefulWidget {
  const FitOrScroll({super.key, this.minWidth = 0, this.minHeight = 0, required this.child});

  final double minWidth;
  final double minHeight;
  final Widget child;

  @override
  State<FitOrScroll> createState() => _FitOrScrollState();
}

class _FitOrScrollState extends State<FitOrScroll> {
  final _h = ScrollController();
  final _v = ScrollController();

  @override
  void dispose() {
    _h.dispose();
    _v.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final scale = math.max(1.0, textScaleOf(context));
      final w = math.max(c.maxWidth, widget.minWidth * scale);
      final h = math.max(c.maxHeight, widget.minHeight * scale);
      // always the same tree, so resizing the window never resets what is inside
      return Scrollbar(
        controller: _v,
        child: SingleChildScrollView(
          controller: _v,
          primary: false,
          physics: h > c.maxHeight ? null : const NeverScrollableScrollPhysics(),
          child: Scrollbar(
            controller: _h,
            thumbVisibility: w > c.maxWidth,
            child: SingleChildScrollView(
              controller: _h,
              scrollDirection: Axis.horizontal,
              primary: false,
              physics: w > c.maxWidth ? null : const NeverScrollableScrollPhysics(),
              child: SizedBox(width: w, height: h, child: widget.child),
            ),
          ),
        ),
      );
    },
  );
}

/// A row that scrolls sideways when it doesn't fit; the mouse wheel moves it too.
class HScroll extends StatefulWidget {
  const HScroll({super.key, required this.child});

  final Widget child;

  @override
  State<HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<HScroll> {
  final _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_c.hasClients || _c.position.maxScrollExtent <= 0) return;
    final d = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : e.scrollDelta.dx;
    GestureBinding.instance.pointerSignalResolver.register(
      e,
      (_) => _c.jumpTo((_c.offset + d).clamp(0.0, _c.position.maxScrollExtent)),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _wheel,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      child: SingleChildScrollView(controller: _c, scrollDirection: Axis.horizontal, primary: false, child: widget.child),
    ),
  );
}

/// One thing an action bar can do.
class BarAction {
  const BarAction(this.icon, this.label, this.onPressed, {this.wide = false, this.tooltip});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Shown with its label while there is room.
  final bool wide;
  final String? tooltip;
}

/// Actions side by side in [width]: labels go when it gets tight, then the last ones move into a menu.
class FoldingActions extends StatelessWidget {
  const FoldingActions({super.key, required this.actions, required this.width});

  final List<BarAction> actions;
  final double width;

  static const _icon = 44.0;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    var shown = actions.length;
    if (shown * _icon > width) shown = math.max(0, ((width - _icon) / _icon).floor());
    // room left over goes to labels, the first actions first
    var spare = shown == actions.length ? width - shown * _icon : 0.0;
    final labelled = <BarAction>{};
    for (final a in actions.take(shown)) {
      final extra = a.wide ? textWidth(context, a.label, style) + 48 - _icon : 0.0;
      if (!a.wide || extra > spare) continue;
      spare -= extra;
      labelled.add(a);
    }
    final folded = actions.sublist(shown);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in actions.take(shown))
          if (labelled.contains(a))
            Tooltip(
              message: a.tooltip ?? '',
              child: TextButton.icon(onPressed: a.onPressed, icon: Icon(a.icon), label: Text(a.label, maxLines: 1)),
            )
          else
            SizedBox(
              width: _icon,
              child: IconButton(tooltip: a.tooltip ?? a.label, onPressed: a.onPressed, icon: Icon(a.icon)),
            ),
        if (folded.isNotEmpty)
          SizedBox(
            width: _icon,
            child: PopupMenuButton<BarAction>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onSelected: (a) => a.onPressed?.call(),
              itemBuilder: (_) => [
                for (final a in folded)
                  PopupMenuItem(
                    value: a,
                    enabled: a.onPressed != null,
                    child: Row(
                      children: [
                        Icon(a.icon, size: 20),
                        const SizedBox(width: 12),
                        Expanded(child: Text(a.label)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The content of a dialog: [width] x [height] when the window has room for it, smaller when not, and scrolling
/// below what its controls need.
class DialogBody extends StatelessWidget {
  const DialogBody({super.key, required this.width, required this.height, required this.child, this.minHeight = 260});

  final double width;
  final double height;
  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: FitOrScroll(minWidth: 260, minHeight: minHeight, child: child),
  );
}
