import 'package:material_ui/material_ui.dart';

import 'tutorial_config.dart';
import 'tutorial_player_page.dart';
import 'tutorial_video.dart';

/// The tutorials strip on the Beyblade home: the first few videos, "See
/// all" for the rest. Hidden when there are none or they can't load (the
/// home must never break because of it).
class TutorialVideosSection extends StatefulWidget {
  const TutorialVideosSection({super.key, this.onSeeAll});

  final VoidCallback? onSeeAll;

  @override
  State<TutorialVideosSection> createState() => _TutorialVideosSectionState();
}

class _TutorialVideosSectionState extends State<TutorialVideosSection> {
  late Future<List<TutorialVideo>> _future = TutorialsRemote.instance.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TutorialVideo>>(
      future: _future,
      builder: (context, snap) {
        final list = snap.data;
        if (snap.hasError) {
          debugPrint('[tutorials] ${snap.error}');
          return const SizedBox.shrink();
        }
        if (list == null) return const SizedBox.shrink();
        if (list.isEmpty) {
          // Nothing approved yet: invite people to share one.
          if (widget.onSeeAll == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.ondemand_video_outlined),
                title: const Text(TutorialText.section),
                subtitle: const Text(TutorialText.shareHint,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onSeeAll,
              ),
            ),
          );
        }
        final shown = list.take(TutorialConfig.homeCount).toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(TutorialText.section,
                      style: Theme.of(context).textTheme.titleMedium)),
              if (list.length > shown.length || widget.onSeeAll != null)
                TextButton(
                    onPressed: widget.onSeeAll,
                    child: const Text(TutorialText.seeAll)),
            ]),
            const SizedBox(height: 6),
            SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shown.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) =>
                    SizedBox(width: 220, child: TutorialCard(video: shown[i])),
              ),
            ),
          ]),
        );
      },
    );
  }

  /// Pull-to-refresh on the home can call this through a GlobalKey.
  void refresh() =>
      setState(() => _future = TutorialsRemote.instance.load(refresh: true));
}

/// "Channel - shared by Org" (whichever are known).
String? tutorialByline(TutorialVideo v) => _byline(v);

String? _byline(TutorialVideo v) {
  final parts = [
    if (v.channelName != null) v.channelName!,
    if (v.sharedBy != null &&
        v.sharedBy!.name.isNotEmpty &&
        v.sharedBy!.name != v.channelName)
      '${TutorialText.sharedBy} ${v.sharedBy!.name}',
  ];
  return parts.isEmpty ? null : parts.join(' - ');
}

/// A tutorial's thumbnail, title, channel and who shared it; tap to play.
class TutorialCard extends StatelessWidget {
  const TutorialCard({super.key, required this.video});
  final TutorialVideo video;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final thumb = video.thumbnail;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TutorialPlayerPage(video: video))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: cs.surfaceContainerHighest),
              if (thumb != null)
                Image.network(thumb,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              const Center(
                  child: Icon(Icons.play_circle_fill,
                      color: Colors.white, size: 40)),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(video.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (_byline(video) case final line?)
                      Text(line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: cs.onSurfaceVariant)),
                  ]),
            ),
          ),
        ]),
      ),
    );
  }
}
