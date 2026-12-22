import '../../data/stadium_repository.dart';
import '../../di/bey_arena_dependencies.dart';
import '../../engine/stadium/stadium.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import 'arena_view.dart';

/// A row of stadium pictures to pick from. [value] null = a random one each
/// battle (only offered with [allowRandom]).
class StadiumPicker extends StatelessWidget {
  const StadiumPicker({
    super.key,
    required this.stadiums,
    required this.value,
    required this.onChanged,
    this.allowRandom = false,
  });

  final List<StadiumInfo> stadiums;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowRandom;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final picked = stadiums.where((s) => s.id == value).firstOrNull;
    final help = picked == null ? text.stadiumRandomHint : picked.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text.stadium, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            if (allowRandom)
              _Tile(
                label: text.stadiumRandom,
                selected: value == null,
                onTap: () => onChanged(null),
                child: const Icon(Icons.casino_outlined, size: 34),
              ),
            for (final s in stadiums)
              _Tile(
                label: s.name,
                selected: s.id == value,
                onTap: () => onChanged(s.id),
                child: StadiumThumb(id: s.id),
              ),
          ]),
        ),
        if (help != null) ...[
          const SizedBox(height: 4),
          Text(help, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(
      {required this.label,
      required this.selected,
      required this.onTap,
      required this.child});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? cs.primaryContainer : cs.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
                color: selected ? cs.primary : cs.outlineVariant,
                width: selected ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 104,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox.square(dimension: 80, child: Center(child: child)),
                  const SizedBox(height: 6),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small picture of a stadium, drawn from its own files.
class StadiumThumb extends StatefulWidget {
  const StadiumThumb({super.key, required this.id});
  final String id;

  @override
  State<StadiumThumb> createState() => _StadiumThumbState();
}

class _StadiumThumbState extends State<StadiumThumb> {
  late Future<StadiumSpec> _spec = Arena.stadiums.load(widget.id);

  @override
  void didUpdateWidget(StadiumThumb old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _spec = Arena.stadiums.load(widget.id);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StadiumSpec>(
        future: _spec,
        builder: (context, snap) {
          final s = snap.data;
          if (s == null) return const Icon(Icons.stadium_outlined);
          return RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, box) => CustomPaint(
                size: box.biggest,
                painter: StadiumPainter(
                    s, ArenaTransform(box.biggest, s), const ArenaPalette()),
              ),
            ),
          );
        },
      );
}
