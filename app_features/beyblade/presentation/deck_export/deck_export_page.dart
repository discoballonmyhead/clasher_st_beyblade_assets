import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/core/media/save_image.dart';
import 'package:clasher_st/core/media/share_image.dart';
import 'package:clasher_st/core/widgets/app_snackbar.dart';
import 'package:clasher_st/features/beyblade/b_routes/beyblade_routes.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/domain/usecases/usecases.dart';
import 'package:clasher_st/features/promo/promotion_main/data/promo_image_import.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_export_canvas.dart';
import 'deck_export_config.dart';
import 'deck_export_layout.dart';

/// What the deck image page shows: the deck's name and its beys in order
/// (names optional; the bey's own name is used otherwise). 4 beys = 3 + a
/// reserve, 5 = a five deck.
class DeckExportArgs {
  const DeckExportArgs({required this.title, required this.beys, this.names = const []});
  final String title;
  final List<BeybladeLoadout> beys;

  /// Row names (e.g. the combos' names), by index.
  final List<String> names;
}

/// Opens the deck image page from anywhere a deck is shown.
Future<void> openDeckExport(BuildContext context,
        {required String title, required List<BeybladeLoadout> beys, List<String> names = const []}) =>
    context.push(BeybladeRoutes.deckExport, extra: DeckExportArgs(title: title, beys: beys, names: names));

/// Preview the deck image, pick a background (standard or from the
/// gallery), then save it to the photos or share it.
class DeckExportPage extends StatefulWidget {
  const DeckExportPage({super.key, required this.args});
  final DeckExportArgs? args;

  @override
  State<DeckExportPage> createState() => _DeckExportPageState();
}

class _DeckExportPageState extends State<DeckExportPage> {
  final _key = GlobalKey();
  List<DeckExportRow>? _rows;
  Uint8List? _background;
  double _dim = 0.35;
  bool _showTitle = true;
  bool _busy = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final a = widget.args;
    if (a == null) return;
    final resolve = sl<ResolveBeybladeUseCase>();
    final rows = <DeckExportRow>[];
    for (var i = 0; i < a.beys.length && i < 5; i++) {
      Beyblade? b;
      try {
        b = await resolve(a.beys[i]);
      } catch (_) {
        b = null;
      }
      final given = i < a.names.length ? a.names[i].trim() : '';
      rows.add(DeckExportRow(name: given.isNotEmpty ? given : (b?.nomenclatureName ?? '—'), beyblade: b));
    }
    if (mounted) setState(() => _rows = rows);
  }

  Future<Uint8List?> _render() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _key.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: DeckExportFormat.pixelRatio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  String get _fileName {
    final slug = (widget.args?.title ?? 'deck')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return '${slug.isEmpty ? 'deck' : slug}.png';
  }

  Future<void> _run(Future<void> Function(Uint8List png) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _render();
      if (png == null) throw StateError('render');
      await action(png);
    } catch (_) {
      if (mounted) AppSnackbar.showError(context, DeckExportText.failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run((png) async {
        final saved = await saveImage(png, fileName: _fileName);
        if (!mounted) return;
        switch (saved.kind) {
          case SavedImageKind.gallery:
            AppSnackbar.showSuccess(context, DeckExportText.saved);
          case SavedImageKind.download:
          case SavedImageKind.file:
            AppSnackbar.showSuccess(context, '${DeckExportText.savedTo}${saved.path ?? _fileName}');
          case SavedImageKind.denied:
            AppSnackbar.showError(context, DeckExportText.denied);
        }
      });

  Future<void> _share(Rect? origin) => _run((png) async {
        await shareImage(png, text: widget.args?.title ?? '', fileName: _fileName, origin: origin);
      });

  Future<void> _pickBackground() async {
    setState(() => _picking = true);
    try {
      final r = await PromoImageImport.pick();
      if (!mounted || r.cancelled) return;
      final bytes = r.bytes;
      if (bytes == null) {
        AppSnackbar.showError(context, DeckExportText.pickFailed);
        return;
      }
      var failed = false;
      await precacheImage(MemoryImage(bytes), context, onError: (_, __) => failed = true);
      if (!mounted) return;
      if (failed) {
        AppSnackbar.showError(context, DeckExportText.pickFailed);
        return;
      }
      setState(() => _background = bytes);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  static Rect? _rectOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.args;
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: const Text(DeckExportText.title)),
      body: SafeArea(
        child: a == null || a.beys.isEmpty
            ? const Center(child: Text(DeckExportText.unavailable))
            : rows == null
                ? const Center(child: Text(DeckExportText.loading))
                : LayoutBuilder(builder: (context, box) {
                    final wide = box.maxWidth > 760;
                    final format = DeckExportFormat.forCount(rows.length);
                    final preview = Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FittedBox(
                          child: RepaintBoundary(
                            key: _key,
                            child: DeckExportCanvas(
                              format: format,
                              title: a.title,
                              rows: rows,
                              background: _background,
                              dim: _dim,
                              showTitle: _showTitle,
                            ),
                          ),
                        ),
                      ),
                    );
                    final controls = _Controls(
                      hasCustom: _background != null,
                      picking: _picking,
                      busy: _busy,
                      dim: _dim,
                      showTitle: _showTitle,
                      onStandard: () => setState(() => _background = null),
                      onPick: _pickBackground,
                      onDim: (v) => setState(() => _dim = v),
                      onShowTitle: (v) => setState(() => _showTitle = v),
                      onSave: _save,
                      onShare: (ctx) => _share(_rectOf(ctx)),
                    );
                    return wide
                        ? Row(children: [
                            Expanded(child: preview),
                            SizedBox(width: 320, child: SingleChildScrollView(child: controls)),
                          ])
                        : Column(children: [
                            Expanded(child: preview),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: box.maxHeight * 0.45),
                              child: SingleChildScrollView(child: controls),
                            ),
                          ]);
                  }),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.hasCustom,
    required this.picking,
    required this.busy,
    required this.dim,
    required this.showTitle,
    required this.onStandard,
    required this.onPick,
    required this.onDim,
    required this.onShowTitle,
    required this.onSave,
    required this.onShare,
  });

  final bool hasCustom, picking, busy, showTitle;
  final double dim;
  final VoidCallback onStandard, onPick, onSave;
  final ValueChanged<double> onDim;
  final ValueChanged<bool> onShowTitle;
  final void Function(BuildContext buttonContext) onShare;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(DeckExportText.background, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          ChoiceChip(label: const Text(DeckExportText.standard), selected: !hasCustom, onSelected: (_) => onStandard()),
          ActionChip(
            avatar: picking
                ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.photo_library_outlined, size: 18),
            label: const Text(DeckExportText.pick),
            onPressed: picking ? null : onPick,
          ),
        ]),
        Row(children: [
          const Text(DeckExportText.dim),
          Expanded(child: Slider(value: dim, max: 0.9, onChanged: onDim)),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(DeckExportText.showTitle),
          value: showTitle,
          onChanged: onShowTitle,
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : onSave,
              icon: const Icon(Icons.download_outlined),
              label: const Text(DeckExportText.save),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Builder(
              builder: (ctx) => FilledButton.icon(
                onPressed: busy ? null : () => onShare(ctx),
                icon: busy
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.ios_share),
                label: const Text(DeckExportText.share),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}
