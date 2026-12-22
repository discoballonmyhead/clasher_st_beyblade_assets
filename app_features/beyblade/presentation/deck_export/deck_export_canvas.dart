import 'dart:typed_data';

import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/part_image_thumb.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/stats/holo_stat_radar.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_export_config.dart';
import 'deck_export_layout.dart';

/// One row of the image: its name (above it) and the resolved bey (null
/// when its parts aren't on this device).
class DeckExportRow {
  const DeckExportRow({required this.name, required this.beyblade});
  final String name;
  final Beyblade? beyblade;
}

/// The deck image, drawn at [DeckExportFormat.width] × format height
/// (logical px). Wrap it in a RepaintBoundary to export.
class DeckExportCanvas extends StatelessWidget {
  const DeckExportCanvas({
    super.key,
    required this.format,
    required this.title,
    required this.rows,
    this.background,
    this.dim = 0.35,
    this.showTitle = true,
  });

  final DeckExportFormat format;
  final String title;
  final List<DeckExportRow> rows;

  /// Picked picture; null = the standard background.
  final Uint8List? background;
  final double dim;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final f = format;
    final bg = background;
    return SizedBox(
      width: DeckExportFormat.width,
      height: f.height,
      child: Stack(fit: StackFit.expand, children: [
        // Background: picked picture, else the standard one, else a gradient.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0B1020), Color(0xFF1B1036), Color(0xFF071A2A)],
            ),
          ),
        ),
        if (bg != null)
          Image.memory(bg,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => const SizedBox())
        else
          Image.asset(DeckExportBrand.defaultBackgroundAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox()),
        ColoredBox(color: Colors.black.withValues(alpha: dim.clamp(0.0, 0.9))),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(children: [
            SizedBox(
                height: f.headerHeight,
                child: _Header(title: showTitle ? title : null)),
            for (var i = 0; i < f.total; i++) ...[
              if (i > 0) SizedBox(height: f.gap),
              SizedBox(
                height: i < f.rows ? f.mainRowHeight : f.reserveRowHeight,
                child: _Row(
                  index: i,
                  row: i < rows.length ? rows[i] : null,
                  reserve: i >= f.rows,
                  labelHeight: f.rowLabelHeight,
                ),
              ),
            ],
            const Spacer(),
            SizedBox(
              height: f.footerHeight,
              child: const Align(
                  alignment: Alignment.bottomRight, child: _PlayBadge()),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({this.title});
  final String? title;

  @override
  Widget build(BuildContext context) {
    final t = title;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox.square(
            dimension: 26,
            child: Image.asset(
              DeckExportBrand.appIconAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: const Color(0xFF0C0C0C),
                alignment: Alignment.center,
                child: Text(
                  DeckExportBrand.appName.isEmpty
                      ? '?'
                      : DeckExportBrand.appName.characters.first,
                  style: const TextStyle(
                      color: Color(0xFFD4AF5A),
                      fontWeight: FontWeight.w900,
                      fontSize: 14),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(DeckExportBrand.appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5)),
        ),
      ]),
      if (t != null && t.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(t,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w700)),
      ],
    ]);
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.index,
      required this.row,
      required this.reserve,
      required this.labelHeight});
  final int index;
  final DeckExportRow? row;
  final bool reserve;
  final double labelHeight;

  /// The three parts shown: the main blade (or the separated build's main
  /// / metal blade), the ratchet, the bit.
  static List<BeybladePart?> _parts(Beyblade b) {
    BeybladePart main = b.stackedParts.first;
    final a = b.assembly;
    if (a is UnibodyAssembly) {
      main = a.blade;
    } else if (a is SeparatedAssembly) {
      final c = a.core;
      if (c is MainCore) {
        main = c.mainBlade;
      } else if (c is OverMetalCore) {
        main = c.metalBlade;
      }
    }
    return [main, b.ratchet, b.bit];
  }

  @override
  Widget build(BuildContext context) {
    final r = row;
    final b = r?.beyblade;
    final label = reserve
        ? '${DeckExportText.reserve} - ${r?.name ?? ''}'
        : '${index + 1}. ${r?.name ?? ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: labelHeight,
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: reserve ? Colors.amberAccent : Colors.white,
                fontSize: labelHeight * 0.72,
                fontWeight: FontWeight.w800)),
      ),
      Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: Colors.white.withValues(alpha: reserve ? 0.25 : 0.14)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: b == null
                ? const Center(
                    child: Text(DeckExportText.unavailable,
                        style: TextStyle(color: Colors.white54, fontSize: 11)))
                : LayoutBuilder(builder: (context, box) {
                    final chart = box.maxHeight;
                    final room = box.maxWidth - chart - 6;
                    // The blade is the hero; ratchet and bit sit smaller
                    // beside it (blade 1 : ratchet 0.7 : bit 0.6).
                    const sizes = [1.0, 0.7, 0.6];
                    final sum = sizes.reduce((a, c) => a + c);
                    final blade =
                        ((room - 8 - 4) / sum).clamp(16.0, box.maxHeight);
                    final parts = _parts(b);
                    return Row(children: [
                      for (var i = 0; i < parts.length; i++) ...[
                        _PartTile(
                          part: parts[i],
                          size: blade * sizes[i],
                        ),
                        const SizedBox(width: 4),
                      ],
                      const Spacer(),
                      SizedBox.square(
                        dimension: chart,
                        child: HoloStatRadar(
                          stats: b.combinedStats,
                          compact: true,
                          animate: false,
                          maxSize: chart,
                        ),
                      ),
                    ]);
                  }),
          ),
        ),
      ),
    ]);
  }
}

/// One part on the deck image, on its own soft tile (the thumb has no fill
/// of its own). Built-in ratchets (null) show a link icon.
class _PartTile extends StatelessWidget {
  const _PartTile({required this.part, required this.size});
  final BeybladePart? part;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = part;
    final radius = BorderRadius.circular(size * 0.16);
    if (p == null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: radius,
        ),
        child: Icon(Icons.link, color: Colors.white38, size: size * 0.4),
      );
    }
    return PartImageThumb(
      imageUrl: p.minifiedImageUrl ?? p.imageUrl,
      size: size,
      // Whole part visible, a little margin inside its tile.
      scale: 0.9,
      borderRadius: radius,
      background: Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 30,
        child: Image.asset(
          DeckExportBrand.playBadgeAsset,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white38),
            ),
            child: const Text(DeckExportText.availableOn,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700)),
          ),
        ),
      );
}
