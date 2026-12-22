import '../../engine/sim/events.dart';
import '../../engine/sim/odds.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import 'arena_view.dart';

/// Plays a match many times and shows who wins and how. The work is done in
/// short slices between frames, so the screen stays usable and it can stop.
class OddsPanel extends StatefulWidget {
  const OddsPanel({super.key, required this.start});

  /// Sets up a run of this many matches with what is picked now.
  final Future<MatchOdds?> Function(int matches) start;

  @override
  State<OddsPanel> createState() => _OddsPanelState();
}

class _OddsPanelState extends State<OddsPanel> {
  MatchOdds? _odds;
  bool _running = false;

  Future<void> _run(int n) async {
    if (_running) return;
    setState(() => _running = true);
    final o = await widget.start(n);
    if (!mounted) return;
    setState(() {
      _odds = o;
      _running = o != null;
    });
    while (_running && o != null) {
      final more = o.run(const Duration(milliseconds: 12));
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (!mounted) return;
      setState(() => _running = _running && more);
    }
  }

  @override
  void dispose() {
    _running = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    const palette = ArenaPalette();
    final o = _odds;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text.oddsHint, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_running)
            OutlinedButton.icon(
              onPressed: () => setState(() => _running = false),
              icon: const Icon(Icons.stop),
              label: Text(text.oddsStop),
            )
          else
            for (final n in const [20, 100, 500])
              FilledButton.tonal(
                  onPressed: () => _run(n), child: Text(text.oddsRun(n))),
        ]),
        if (_running) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: o?.progress),
        ],
        if (o != null && o.done > 0) ...[
          const SizedBox(height: 12),
          Text(text.oddsDone(o.done, o.matches)),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 18,
              child: Row(children: [
                for (final (n, color) in [
                  (o.winsA, palette.side(0)),
                  (o.draws, cs.outlineVariant),
                  (o.winsB, palette.side(1)),
                ])
                  if (n > 0) Expanded(flex: n, child: ColoredBox(color: color, child: const SizedBox.expand())),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          for (final side in const [0, 1]) ...[
            Row(children: [
              Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                      color: palette.side(side), shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${side == 0 ? text.sideA : text.sideB}: '
                  '${text.wins((o.share(side == 0 ? o.winsA : o.winsB) * 100).round())}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 0, 8),
              child: Text([
                for (final r in KoReason.values)
                  if ((o.finishes[side][r] ?? 0) > 0)
                    '${text.finish(r)} ${o.finishes[side][r]}',
              ].join(', ')),
            ),
          ],
          Text(text.oddsRound(o.secondsPerRound),
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}
