import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/split_panels.dart';
import '../cubits/wiki/wiki_cubit.dart';
import '../cubits/wiki/wiki_state.dart';

/// Engine / scraper log at the bottom: collapsible, and its top edge can be dragged.
class LogPanel extends StatefulWidget {
  const LogPanel({super.key, required this.room});

  /// The most height it may take; the panels above keep the rest.
  final double room;

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel> {
  static const _layout = 'log';
  static const _usual = 140.0;
  AppSettings get _settings => sl<AppSettings>();
  late bool _open = _settings.isOpen('log');
  late double _height = _settings.panelSizes(_layout)['height'] ?? _usual;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    _settings.setOpen('log', _open);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // the body goes when the window is too low for it; the bar stays
    final fits = widget.room >= 50;
    final height = _height.clamp(40.0, math.max(40.0, widget.room - splitHandle)).toDouble();
    return BlocConsumer<WikiCubit, WikiState>(
      listenWhen: (a, b) => a.lines.length != b.lines.length,
      listener: (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }),
      builder: (context, s) {
        // an empty log is only its bar
        final shown = _open && fits && s.lines.isNotEmpty;
        return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (shown)
            SplitHandle(
              key: const ValueKey('split-log'),
              axis: Axis.vertical,
              onDrag: (d) => setState(() => _height = height - d),
              onEnd: () => _settings.setPanelSizes(_layout, {'height': height}),
              onReset: () {
                setState(() => _height = _usual);
                _settings.setPanelSizes(_layout, const {});
              },
            ),
          Material(
            color: cs.surfaceContainerHigh,
            child: InkWell(
              onTap: s.lines.isEmpty ? null : _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  children: [
                    Icon(shown ? Icons.expand_more : Icons.expand_less, size: 18),
                    const SizedBox(width: 6),
                    if (s.running)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    Expanded(
                      child: Text(
                        'Log (${s.lines.length})${s.running ? '  -  wiki fill running' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (s.running)
                      IconButton(
                        tooltip: 'Stop',
                        visualDensity: VisualDensity.compact,
                        onPressed: context.read<WikiCubit>().stop,
                        icon: const Icon(Icons.stop_circle_outlined, size: 20),
                      ),
                    IconButton(
                      tooltip: 'Clear the log',
                      visualDensity: VisualDensity.compact,
                      onPressed: s.lines.isEmpty ? null : context.read<WikiCubit>().clearLog,
                      icon: const Icon(Icons.clear_all, size: 20),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (shown)
            Container(
              height: height,
              color: const Color(0xFF151922),
              child: SelectionArea(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(8),
                  itemCount: s.lines.length,
                  itemBuilder: (_, i) => Text(
                    s.lines[i],
                    style: const TextStyle(
                      fontFamily: monoFamily,
                      fontFamilyFallback: monoFallback,
                      fontSize: 12,
                      color: Color(0xFFD7DCE5),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
      },
    );
  }
}
