import 'dart:async';
import 'dart:convert';

import 'package:clasher_st/core/constants/app_constants.dart';
import 'package:clasher_st/features/user_dt/routes/profile_routes.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'tutorial_config.dart';
import 'tutorial_video.dart';

/// Opens a link outside the app (the channel, the video on YouTube /
/// Facebook). Says so when nothing can open it.
Future<void> openTutorialLink(BuildContext context, String? url) async {
  final uri = url == null ? null : Uri.tryParse(url);
  var ok = false;
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text(TutorialText.noApp)));
  }
}

enum _Stage { embed, file, failed }

/// Plays a tutorial: the YouTube / Facebook embed first; if it reports an
/// error, never gets ready, or the platform has no web view, the provided
/// video file; if that fails too, an error card with "Open on …" and Retry.
class TutorialPlayerPage extends StatefulWidget {
  const TutorialPlayerPage({super.key, required this.video});
  final TutorialVideo video;

  @override
  State<TutorialPlayerPage> createState() => _TutorialPlayerPageState();
}

class _TutorialPlayerPageState extends State<TutorialPlayerPage> {
  _Stage _stage = _Stage.embed;
  WebViewController? _web;
  VideoPlayerController? _file;
  Timer? _timeout;
  bool _ready = false;
  String? _reason;

  TutorialVideo get v => widget.video;

  static bool get _webViewSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();
    // After the first frame: _start may call setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timeout?.cancel();
    _ready = false;
    _reason = null;
    final html = _embedHtml();
    if (html == null || !_webViewSupported) {
      _toFile();
      return;
    }
    _stage = _Stage.embed;
    try {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..addJavaScriptChannel('Embed', onMessageReceived: (m) {
          if (m.message == 'ready') {
            _ready = true;
            _timeout?.cancel();
            if (mounted) setState(() {});
          } else if (m.message.startsWith('error')) {
            _embedFailed(m.message);
          }
        })
        ..setNavigationDelegate(NavigationDelegate(
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) _embedFailed('web ${e.errorCode}');
          },
          onNavigationRequest: (r) {
            // The player's own frames load freely; a link that would replace
            // the page (the logo, "Watch on YouTube") opens outside the app.
            if (!r.isMainFrame || r.url.startsWith('about:') || r.url.startsWith(TutorialConfig.embedOrigin)) {
              return NavigationDecision.navigate;
            }
            unawaited(openTutorialLink(context, r.url));
            return NavigationDecision.prevent;
          },
        ))
        ..loadHtmlString(html, baseUrl: TutorialConfig.embedOrigin);
    } catch (e) {
      _embedFailed('$e');
      return;
    }
    _timeout = Timer(TutorialConfig.embedTimeout, () {
      if (!_ready) _embedFailed('timeout');
    });
    if (mounted) setState(() {});
  }

  void _embedFailed(String why) {
    if (_stage != _Stage.embed) return;
    _timeout?.cancel();
    debugPrint('[tutorials] embed failed for ${v.id}: $why');
    _toFile();
  }

  Future<void> _toFile() async {
    final url = v.fileUrl;
    _web = null;
    if (url == null) {
      if (mounted) setState(() => _stage = _Stage.failed);
      return;
    }
    if (mounted) setState(() => _stage = _Stage.file);
    final old = _file;
    _file = null;
    await old?.dispose();
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _file = c;
    try {
      await c.initialize();
      if (!mounted) return;
      c.addListener(_onFile);
      await c.play();
      setState(() {});
    } catch (e) {
      debugPrint('[tutorials] file failed for ${v.id}: $e');
      if (mounted) setState(() {
        _stage = _Stage.failed;
        _reason = TutorialText.offline;
      });
    }
  }

  void _onFile() {
    final c = _file;
    if (c == null || !mounted) return;
    if (c.value.hasError && _stage == _Stage.file) {
      setState(() {
        _stage = _Stage.failed;
        _reason = TutorialText.offline;
      });
    } else {
      setState(() {});
    }
  }

  String? _embedHtml() {
    final origin = TutorialConfig.embedOrigin;
    const head = '<!DOCTYPE html><html><head>'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<meta name="referrer" content="strict-origin-when-cross-origin">'
        '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}'
        '#p,iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style></head><body>';
    switch (v.provider) {
      case TutorialProvider.youtube:
        final id = v.youtubeId;
        if (id == null) return null;
        return '$head<div id="p"></div>'
            '<script src="https://www.youtube.com/iframe_api"></script><script>'
            'function onYouTubeIframeAPIReady(){new YT.Player("p",{videoId:${jsonEncode(id)},'
            'host:"https://www.youtube-nocookie.com",'
            'playerVars:{playsinline:1,rel:0,origin:${jsonEncode(origin)}},'
            'events:{onReady:function(){Embed.postMessage("ready")},'
            'onError:function(e){Embed.postMessage("error:"+e.data)}}});}'
            '</script></body></html>';
      case TutorialProvider.facebook:
        final src = 'https://www.facebook.com/plugins/video.php?show_text=false&href=${Uri.encodeComponent(v.videoUrl)}';
        return '$head<iframe src="${const HtmlEscape(HtmlEscapeMode.attribute).convert(src)}" '
            'referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media; picture-in-picture" '
            'allowfullscreen onload="Embed.postMessage(\'ready\')"></iframe></body></html>';
      case TutorialProvider.file:
        return null;
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _file?.removeListener(_onFile);
    _file?.dispose();
    super.dispose();
  }

  String get _providerName => switch (v.provider) {
        TutorialProvider.youtube => 'YouTube',
        TutorialProvider.facebook => 'Facebook',
        TutorialProvider.file => '',
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final web = _web;
    final file = _file;
    Widget player;
    switch (_stage) {
      case _Stage.embed:
        player = web == null
            ? const Center(child: CircularProgressIndicator())
            : Stack(children: [
                WebViewWidget(controller: web),
                if (!_ready) const Center(child: CircularProgressIndicator()),
              ]);
      case _Stage.file:
        player = file == null || !file.value.isInitialized
            ? const Center(child: CircularProgressIndicator())
            : _FilePlayer(controller: file);
      case _Stage.failed:
        player = Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline, color: Colors.white70, size: 36),
              const SizedBox(height: 8),
              Text(_reason ?? TutorialText.failed,
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: _start,
                  child: const Text(TutorialText.retry),
                ),
                if (v.provider != TutorialProvider.file)
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => openTutorialLink(context, v.videoUrl),
                    child: Text('${TutorialText.openOn} $_providerName'),
                  ),
              ]),
            ]),
          ),
        );
    }
    return Scaffold(
      appBar: AppBar(title: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: ListView(children: [
          AspectRatio(aspectRatio: 16 / 9, child: ColoredBox(color: Colors.black, child: player)),
          if (_stage == _Stage.file)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(TutorialText.playingFallback, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.title, style: Theme.of(context).textTheme.titleMedium),
              if (v.channelName != null || v.channelUrl != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Text(v.channelName ?? '',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant)),
                  ),
                  if (v.channelUrl != null)
                    FilledButton.tonalIcon(
                      // The app theme makes filled buttons full width; in a
                      // Row that is an infinite width, so size it to fit.
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                      onPressed: () => openTutorialLink(context, v.channelUrl),
                      icon: const Icon(Icons.subscriptions_outlined, size: 18),
                      label: const Text(TutorialText.channel),
                    ),
                ]),
              ],
              if (v.sharedBy case final s?) ...[
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => s.isOrg
                      ? context.push(AppConstants.orgDetailRoute.replaceFirst(':id', s.id))
                      : context.push(ProfileRoutes.publicPath
                          .replaceFirst(':userId', (s.username?.isNotEmpty ?? false) ? s.username! : s.id)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundImage: s.avatarUrl == null ? null : NetworkImage(s.avatarUrl!),
                        child: s.avatarUrl == null
                            ? Icon(s.isOrg ? Icons.groups_outlined : Icons.person_outline, size: 14)
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${TutorialText.sharedBy} ${s.name}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant)),
                      ),
                    ]),
                  ),
                ),
              ],
              if (v.description != null) ...[
                const SizedBox(height: 12),
                Text(v.description!),
              ],
              if (v.provider != TutorialProvider.file) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () => openTutorialLink(context, v.videoUrl),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text('${TutorialText.openOn} $_providerName'),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _FilePlayer extends StatelessWidget {
  const _FilePlayer({required this.controller});
  final VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Stack(alignment: Alignment.bottomCenter, children: [
      Center(child: AspectRatio(aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio, child: VideoPlayer(c))),
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => c.value.isPlaying ? c.pause() : c.play(),
          child: c.value.isPlaying
              ? const SizedBox.shrink()
              : const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
        ),
      ),
      VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.all(6)),
    ]);
  }
}
