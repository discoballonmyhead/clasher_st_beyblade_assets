import 'package:clasher_st/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'tutorial_config.dart';
import 'tutorial_player_page.dart';
import 'tutorial_submit_page.dart';
import 'tutorial_video.dart';
import 'tutorial_videos_section.dart';

/// Every tutorial, newest order from the admin app.
class TutorialVideosPage extends StatefulWidget {
  const TutorialVideosPage({super.key, this.embedded = false});

  /// A tab inside Socials: a slim bar with "My videos" only; sharing is the
  /// Socials add button.
  final bool embedded;

  @override
  State<TutorialVideosPage> createState() => _TutorialVideosPageState();
}

class _TutorialVideosPageState extends State<TutorialVideosPage> {
  late Future<List<TutorialVideo>> _future = TutorialsRemote.instance.load();

  @override
  void initState() {
    super.initState();
    // The share button only for people who may share (sql/170).
    TutorialsRemote.instance.canShare.addListener(_onCanShare);
    TutorialsRemote.instance.refreshCanShare();
  }

  @override
  void dispose() {
    TutorialsRemote.instance.canShare.removeListener(_onCanShare);
    super.dispose();
  }

  void _onCanShare() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final f = TutorialsRemote.instance.load(refresh: true);
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = Supabase.instance.client.auth.currentUser != null;
    return Scaffold(
      appBar: AppBar(
        primary: !widget.embedded,
        automaticallyImplyLeading: !widget.embedded,
        toolbarHeight: widget.embedded ? 44 : null,
        title: widget.embedded ? null : const Text(TutorialText.section),
        actions: [
          if (signedIn)
            IconButton(
              tooltip: TutorialText.myVideos,
              icon: const Icon(Icons.video_library_outlined),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(
                      builder: (_) => const MyTutorialsPage()))
                  .then((_) => _refresh()),
            ),
        ],
      ),
      floatingActionButton: signedIn &&
              !widget.embedded &&
              TutorialsRemote.instance.canShare.value == true
          ? FloatingActionButton.extended(
              onPressed: () async {
                final sent = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                        builder: (_) => const TutorialSubmitPage()));
                if (sent == true && context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(content: Text(TutorialText.sent)));
                }
              },
              icon: const Icon(Icons.add_link),
              label: const Text(TutorialText.share),
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: FutureBuilder<List<TutorialVideo>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              // UI kit: one panel of video tiles (or a panel with the
              // empty / error state), centred, on the page background.
              final t = UiTokens.of(context);
              Widget page(Widget panel) => ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(t.gap, t.tightGap, t.gap, 96),
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1000),
                            child: panel),
                      ),
                    ],
                  );
              if (snap.hasError) {
                return page(UiPanel(
                  child: UiEmptyState(
                    icon: Icons.cloud_off_outlined,
                    message: TutorialText.loadFailed,
                    action: TextButton(
                        onPressed: _refresh,
                        child: const Text(TutorialText.retry)),
                  ),
                ));
              }
              final list = snap.data ?? const [];
              if (list.isEmpty) {
                return page(const UiPanel(
                  child: UiEmptyState(
                      icon: Icons.ondemand_video_outlined,
                      message: TutorialText.none),
                ));
              }
              return page(UiPanel(
                title: '${TutorialText.section} - ${list.length}',
                icon: Icons.ondemand_video_outlined,
                child: UiTileGrid(
                  minTileWidth: 240,
                  maxColumns: 4,
                  children: [for (final v in list) TutorialTile(video: v)],
                ),
              ));
            },
          ),
        ),
      ),
    );
  }
}

/// A video tile for the panel: thumbnail with a play mark, title (two
/// lines), and "channel - shared by". A tinted block, not a card.
class TutorialTile extends StatelessWidget {
  const TutorialTile({super.key, required this.video});
  final TutorialVideo video;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = UiTokens.of(context);
    final thumb = video.thumbnail;
    final line = tutorialByline(video);
    return Material(
      color: cs.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.controlRadius)),
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TutorialPlayerPage(video: video))),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: cs.surfaceContainerHighest),
              if (thumb != null)
                Image.network(thumb,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.35)
                    ],
                  ),
                ),
              ),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle),
                  child: const Icon(Icons.play_arrow_rounded,
                      color: Colors.white, size: 30),
                ),
              ),
              Positioned(
                left: 8,
                bottom: 8,
                child: Icon(
                  switch (video.provider) {
                    TutorialProvider.youtube => Icons.smart_display_outlined,
                    TutorialProvider.facebook => Icons.facebook,
                    TutorialProvider.file => Icons.movie_outlined,
                  },
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                t.tightGap + 2, t.tightGap, t.tightGap + 2, t.tightGap + 2),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FitText(video.title,
                      maxLines: 2,
                      style: TextStyle(
                          fontSize: t.labelSize, fontWeight: FontWeight.w700)),
                  if (line != null) ...[
                    const SizedBox(height: 2),
                    Text(line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: t.captionSize,
                            color: cs.onSurfaceVariant)),
                  ],
                ]),
          ),
        ]),
      ),
    );
  }
}
