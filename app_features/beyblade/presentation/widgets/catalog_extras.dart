import 'package:clasher_st/core/responsive/responsive.dart';
import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/domain/usecases/usecases.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/stats/stat_graph_page.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/part_image_thumb.dart';
import 'package:clasher_st/features/contributions/contributions_routes.dart';
import 'package:clasher_st/features/contributions/domain/entities.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

// The optional catalog extras on screen: 3D models (parts and stock combos) and the bladers who use a part.

// ── 3D MODELS ────────────────────────────────────────────────────────────────

/// Where "View in 3D" goes. On Android, Google's Scene Viewer shows a .glb straight from its https URL (no
/// package needed); elsewhere the file itself opens. To show models inside the app instead, swap this for a
/// viewer widget (e.g. model_viewer_plus) fed with the same [url].
Uri model3dViewerUri(String url, {String? title, TargetPlatform? platform}) {
  final p = platform ?? defaultTargetPlatform;
  if (!kIsWeb && p == TargetPlatform.android) {
    return Uri.https('arvr.google.com', '/scene-viewer/1.0', {
      'file': url,
      'mode': '3d_preferred',
      if (title != null) 'title': title,
    });
  }
  return Uri.parse(url);
}

Future<void> open3dModel(BuildContext context, String url,
    {String? title}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final ok = await launchUrl(model3dViewerUri(url, title: title),
        mode: LaunchMode.externalApplication);
    if (!ok) throw StateError('no app');
  } catch (_) {
    messenger?.showSnackBar(
        const SnackBar(content: Text('Could not open the 3D model.')));
  }
}

/// Shown only when there is a model.
class Model3dButton extends StatelessWidget {
  const Model3dButton({super.key, required this.url, this.title});

  final String? url;
  final String? title;

  @override
  Widget build(BuildContext context) {
    if (url == null) return const SizedBox.shrink();
    return HoloActionButton(
      label: 'View in 3D',
      icon: Icons.view_in_ar_outlined,
      variant: HoloButtonVariant.outline,
      dense: true,
      onPressed: () => open3dModel(context, url!, title: title),
    );
  }
}

// ── STOCK COMBO ACTIONS ──────────────────────────────────────────────────────

/// "Stats" (the combo's radar in a mini dialog), "Open in builder" (the combo's parts, ready to save or tweak)
/// and "View in 3D" when it has a model.
class StockComboActions extends StatelessWidget {
  const StockComboActions({super.key, required this.combo, this.builderRoute});

  final StockCombo combo;

  /// The builder's route (BeybladeRoutes.builder); it takes the loadout as `extra`.
  final String? builderRoute;

  @override
  Widget build(BuildContext context) {
    final rc = ResponsiveProvider.config(context);
    return Wrap(
      spacing: rc.sm,
      runSpacing: rc.sm,
      children: [
        _ComboStatsButton(combo: combo),
        if (builderRoute != null)
          HoloActionButton(
            label: 'Open in builder',
            icon: Icons.build_outlined,
            variant: HoloButtonVariant.outline,
            dense: true,
            onPressed: () =>
                GoRouter.of(context).push(builderRoute!, extra: combo.loadout),
          ),
        Model3dButton(url: combo.model3dUrl, title: combo.name),
      ],
    );
  }
}

/// Resolves the combo's parts (ResolveBeybladeUseCase) and shows its stats.
class _ComboStatsButton extends StatefulWidget {
  const _ComboStatsButton({required this.combo});
  final StockCombo combo;

  @override
  State<_ComboStatsButton> createState() => _ComboStatsButtonState();
}

class _ComboStatsButtonState extends State<_ComboStatsButton> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    final bey = await sl<ResolveBeybladeUseCase>()(widget.combo.loadout);
    if (!mounted) return;
    setState(() => _busy = false);
    if (bey == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Some of this combo\'s parts aren\'t in the catalog on this device yet.')));
      return;
    }
    await showComboStats(context, bey, title: widget.combo.name);
  }

  @override
  Widget build(BuildContext context) => HoloActionButton(
        label: 'Stats',
        icon: Icons.radar,
        variant: HoloButtonVariant.tonal,
        dense: true,
        isLoading: _busy,
        onPressed: _busy ? null : _open,
      );
}

// ── BLADERS ──────────────────────────────────────────────────────────────────

/// "Used in the show by": the bladers linked to a part (BeybladePart.bladerIds). Nothing when there are none.
class BladersSection extends StatelessWidget {
  const BladersSection({super.key, required this.bladers, this.index});

  final List<Blader> bladers;
  final String? index;

  @override
  Widget build(BuildContext context) {
    if (bladers.isEmpty) return const SizedBox.shrink();
    final rc = ResponsiveProvider.config(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoloSectionLabel(
          title: 'Used in the show by',
          subtitle:
              bladers.length == 1 ? '1 blader' : '${bladers.length} bladers',
          index: index,
        ),
        SizedBox(height: rc.sm),
        Wrap(
          spacing: rc.sm,
          runSpacing: rc.sm,
          children: [for (final b in bladers) BladerChip(blader: b)],
        ),
      ],
    );
  }
}

/// A blader's small portrait and name; tap for the full-body picture.
class BladerChip extends StatelessWidget {
  const BladerChip({super.key, required this.blader, this.size = 64});

  final Blader blader;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showBladerSheet(context, blader),
      child: SizedBox(
        width: size + 8,
        child: Column(
          children: [
            ClipOval(
              child: PartImageThumb(
                imageUrl: preferredImageSource(
                        blader.minifiedImageUrl, blader.imageUrl) ??
                    preferredImageSource(blader.minifiedFullBodyImageUrl,
                        blader.fullBodyImageUrl),
                size: size,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              blader.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showBladerSheet(BuildContext context, Blader blader) =>
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final tt = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        final full = preferredImageSource(
                blader.minifiedFullBodyImageUrl, blader.fullBodyImageUrl,
                compact: false) ??
            preferredImageSource(blader.minifiedImageUrl, blader.imageUrl,
                compact: false);
        final target = ContributionTarget(
            type: 'bladers', id: blader.bladerId, name: blader.name);
        // Captured now: the sheet's own context goes away once it closes.
        final router = GoRouter.of(context);
        void contribute(ContributionKind kind) {
          Navigator.of(context).pop();
          router.push(ContributionsRoutes.send, extra: (target, kind));
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (full != null)
                  PartImageThumb(
                    imageUrl: full,
                    size: MediaQuery.sizeOf(context).height * 0.4,
                    scale: 0.95,
                  ),
                const SizedBox(height: 12),
                Text(blader.name, style: tt.titleLarge),
                if (blader.description != null) ...[
                  const SizedBox(height: 6),
                  Text(blader.description!,
                      textAlign: TextAlign.center,
                      style:
                          tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                ],
                if (blader.credits != null) ...[
                  const SizedBox(height: 8),
                  Text('Credits: ${blader.credits}',
                      textAlign: TextAlign.center,
                      style:
                          tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
                const SizedBox(height: 14),
                // The two kinds of blader picture: the portrait (avatar)
                // and the full-body one.
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.face_outlined, size: 18),
                      label: Text(blader.imageUrl == null
                          ? 'Add a portrait'
                          : 'Better portrait'),
                      onPressed: () => contribute(ContributionKind.image),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.accessibility_new, size: 18),
                      label: Text(blader.fullBodyImageUrl == null
                          ? 'Add a full-body picture'
                          : 'Better full-body picture'),
                      onPressed: () =>
                          contribute(ContributionKind.fullBodyImage),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
