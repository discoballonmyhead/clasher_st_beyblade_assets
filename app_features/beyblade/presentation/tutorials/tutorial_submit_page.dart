import 'package:material_ui/material_ui.dart';

import 'tutorial_config.dart';
import 'tutorial_player_page.dart';
import 'tutorial_video.dart';
import 'package:clasher_st/features/community/widgets/post_as_picker.dart';

/// Share a tutorial (YouTube, Facebook or a video file) for review, as
/// yourself or for an organization you manage. Returns true when sent.
class TutorialSubmitPage extends StatefulWidget {
  const TutorialSubmitPage(
      {super.key,
      this.embedded = false,
      this.onSent,
      this.editing,
      this.presetOrgId});

  /// Start "share as" this organization (from its page), when allowed.
  final String? presetOrgId;

  /// Editing a video you shared (or your organization's); it goes back to
  /// review. Who it's shared as can't change.
  final TutorialVideo? editing;

  /// Inside another page (the Socials composer): no app bar of its own, and
  /// [onSent] runs instead of closing the page.
  final bool embedded;
  final VoidCallback? onSent;

  @override
  State<TutorialSubmitPage> createState() => _TutorialSubmitPageState();
}

class _TutorialSubmitPageState extends State<TutorialSubmitPage> {
  final _form = GlobalKey<FormState>();
  final _link = TextEditingController();
  final _title = TextEditingController();
  final _channel = TextEditingController();
  final _channelLink = TextEditingController();
  final _desc = TextEditingController();
  final _fallback = TextEditingController();

  /// Who you can share as (sql/170); null while loading.
  TutorialShareOptions? _opts;
  String? _orgId;
  bool _sending = false;
  String? _error;

  bool get _editing => widget.editing != null;

  /// Verified players share as themselves; owners/admins of verified
  /// organizations as those.
  List<TutorialOrg> get _orgs => _opts?.verifiedOrgs ?? const [];
  bool get _blocked => !_editing && _opts != null && !_opts!.canShare;

  /// Everyone you could share as; the ones that aren't verified are listed
  /// but can't be picked.
  List<PostAsChoice> get _shareChoices {
    final o = _opts;
    if (o == null) return const [];
    return [
      PostAsChoice(
        kind: PostAsKind.me,
        name: TutorialText.me,
        verified: o.meVerified,
        disabledReason: o.meVerified
            ? null
            : 'You aren\'t verified. Get verified to share as yourself.',
      ),
      for (final g in o.orgs)
        PostAsChoice(
          kind: PostAsKind.org,
          id: g.id,
          name: g.name,
          avatarUrl: g.avatarUrl,
          verified: g.isVerified,
          disabledReason:
              g.isVerified ? null : 'This organization isn\'t verified.',
        ),
    ];
  }

  PostAsChoice get _selectedChoice {
    final list = _shareChoices;
    for (final c in list) {
      if (c.kind == PostAsKind.org && c.id == _orgId) return c;
    }
    return list.isEmpty
        ? const PostAsChoice(kind: PostAsKind.me, name: TutorialText.me)
        : list.first;
  }

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _link.text = e.videoUrl;
      _title.text = e.title;
      _channel.text = e.channelName ?? '';
      _channelLink.text = e.channelUrl ?? '';
      _desc.text = e.description ?? '';
      _fallback.text = e.fallbackUrl ?? '';
      _orgId = e.orgId;
    }
    _loadOptions();
  }

  bool _optsFailed = false;

  void _loadOptions() {
    if (_optsFailed) setState(() => _optsFailed = false);
    TutorialsRemote.instance.shareOptions().then((o) {
      if (!mounted) return;
      setState(() {
        _opts = o;
        final want = widget.presetOrgId;
        if (!_editing &&
            want != null &&
            o.verifiedOrgs.any((x) => x.id == want)) {
          _orgId = want;
        } else if (!_editing && !o.meVerified && o.verifiedOrgs.isNotEmpty) {
          _orgId = o.verifiedOrgs.first.id;
        }
      });
    }, onError: (Object _) {
      if (mounted) setState(() => _optsFailed = true);
    });
  }

  @override
  void dispose() {
    for (final c in [_link, _title, _channel, _channelLink, _desc, _fallback]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _https(String s) {
    final t = s.trim();
    if (t.isEmpty || t.toLowerCase().startsWith('https://')) return t;
    if (t.toLowerCase().startsWith('http://'))
      return 'https://${t.substring(7)}';
    return 'https://$t';
  }

  /// The provider a link belongs to, or null when it's none of them.
  static TutorialProvider? providerOf(String url) {
    final u = Uri.tryParse(_https(url));
    if (u == null || u.host.isEmpty) return null;
    if (TutorialVideo.youtubeIdOf(u.toString()) != null)
      return TutorialProvider.youtube;
    final host = u.host.toLowerCase();
    if (host.endsWith('facebook.com') ||
        host.endsWith('fb.watch') ||
        host.endsWith('fb.com')) {
      return TutorialProvider.facebook;
    }
    final path = u.path.toLowerCase();
    if (path.endsWith('.mp4') ||
        path.endsWith('.webm') ||
        path.endsWith('.mov') ||
        path.endsWith('.m3u8')) {
      return TutorialProvider.file;
    }
    return null;
  }

  String? _optionalHttps(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return null;
    final u = Uri.tryParse(_https(s));
    return u == null || u.host.isEmpty || !u.host.contains('.')
        ? TutorialText.https
        : null;
  }

  Future<void> _send() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final url = _https(_link.text);
    final provider = providerOf(url);
    if (provider == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    String? opt(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    try {
      final e = widget.editing;
      if (e != null) {
        await TutorialsRemote.instance.update(
          id: e.id,
          title: _title.text.trim(),
          provider: provider,
          videoUrl: url,
          description: opt(_desc),
          channelName: opt(_channel),
          channelUrl:
              opt(_channelLink) == null ? null : _https(_channelLink.text),
          fallbackUrl: opt(_fallback) == null ? null : _https(_fallback.text),
        );
      } else {
        await TutorialsRemote.instance.submit(
          title: _title.text.trim(),
          provider: provider,
          videoUrl: url,
          description: opt(_desc),
          channelName: opt(_channel),
          channelUrl:
              opt(_channelLink) == null ? null : _https(_channelLink.text),
          fallbackUrl: opt(_fallback) == null ? null : _https(_fallback.text),
          orgId: _orgId,
        );
      }
      if (!mounted) return;
      if (widget.embedded) {
        widget.onSent?.call();
      } else {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Sharing is for verified bladers and managers of verified organizations
    // (sql/170): until that's known nothing shows, and anyone else sees only
    // why, never the form.
    if (!_editing && _opts == null) {
      final wait = SafeArea(
        child: Center(
          child: _optsFailed
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Couldn\'t check whether you can share videos.'),
                  const SizedBox(height: 8),
                  TextButton(
                      onPressed: _loadOptions, child: const Text('Try again')),
                ])
              : const CircularProgressIndicator(),
        ),
      );
      if (widget.embedded) return wait;
      return Scaffold(
          appBar: AppBar(title: const Text(TutorialText.share)), body: wait);
    }
    if (_blocked) {
      final refused = SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.verified_outlined,
                    size: 48, color: cs.onSurfaceVariant),
                const SizedBox(height: 12),
                Text(TutorialText.notAllowed,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
      );
      if (widget.embedded) return refused;
      return Scaffold(
          appBar: AppBar(title: const Text(TutorialText.share)), body: refused);
    }
    final body = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Text(TutorialText.shareHint,
                  style: TextStyle(color: cs.onSurfaceVariant)),
              // Who the video goes out as: a verified you, or a verified
              // organization you own or run (sql/170). Always shown.
              if (!_editing && _opts != null) ...[
                const SizedBox(height: 12),
                PostAsCard(
                  caption: TutorialText.shareAs,
                  choices: _shareChoices,
                  selected: _selectedChoice,
                  enabled: !_sending,
                  note: !_opts!.meVerified
                      ? 'You aren\'t verified yourself, so videos go out as your verified organization.'
                      : null,
                  onChanged: (c) => setState(
                      () => _orgId = c.kind == PostAsKind.me ? null : c.id),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: TutorialText.link,
                  helperText: TutorialText.linkHint,
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  if ((v ?? '').trim().isEmpty) return TutorialText.needed;
                  return providerOf(v!) == null ? TutorialText.notVideo : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _title,
                maxLength: 120,
                decoration: const InputDecoration(
                    labelText: TutorialText.title,
                    border: OutlineInputBorder()),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? TutorialText.needed : null,
              ),
              TextFormField(
                controller: _channel,
                maxLength: 80,
                decoration: const InputDecoration(
                    labelText: TutorialText.channelName,
                    border: OutlineInputBorder()),
              ),
              TextFormField(
                controller: _channelLink,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                    labelText: TutorialText.channelLink,
                    border: OutlineInputBorder()),
                validator: _optionalHttps,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _desc,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(
                    labelText: TutorialText.description,
                    border: OutlineInputBorder()),
              ),
              TextFormField(
                controller: _fallback,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                    labelText: TutorialText.fallback,
                    helperMaxLines: 2,
                    border: OutlineInputBorder()),
                validator: _optionalHttps,
              ),
              if (_editing && _orgId != null) ...[
                const SizedBox(height: 12),
                Row(children: [
                  Icon(Icons.groups_outlined,
                      size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Text(TutorialText.sharedAsOrg,
                      style: TextStyle(color: cs.onSurfaceVariant)),
                ]),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(color: cs.error)),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _sending || _blocked ? null : _send,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(_editing ? Icons.save_outlined : Icons.send),
                label:
                    Text(_editing ? TutorialText.saveEdit : TutorialText.send),
              ),
            ]),
          ),
        ),
      ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
          title: Text(_editing ? TutorialText.editTitle : TutorialText.share)),
      body: body,
    );
  }
}

/// The videos you shared and where each review stands.
class MyTutorialsPage extends StatefulWidget {
  const MyTutorialsPage({super.key});

  @override
  State<MyTutorialsPage> createState() => _MyTutorialsPageState();
}

class _MyTutorialsPageState extends State<MyTutorialsPage> {
  late Future<List<TutorialVideo>> _future = TutorialsRemote.instance.mine();

  Future<void> _reload() async {
    final f = TutorialsRemote.instance.mine();
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {}
  }

  Future<void> _withdraw(TutorialVideo v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: const Text(TutorialText.withdrawAsk),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text(TutorialText.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text(TutorialText.withdraw),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await TutorialsRemote.instance.withdraw(v.id);
      await _reload();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text(TutorialText.myVideos)),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _reload,
          child: FutureBuilder<List<TutorialVideo>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return ListView(children: [
                  const SizedBox(height: 120),
                  Center(
                      child:
                          Text('${snap.error}', textAlign: TextAlign.center)),
                  Center(
                      child: TextButton(
                          onPressed: _reload,
                          child: const Text(TutorialText.retry))),
                ]);
              }
              final list = snap.data ?? const [];
              if (list.isEmpty) {
                return ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Text(TutorialText.noneMine))
                ]);
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final v = list[i];
                  final (label, color) = switch (v.status) {
                    TutorialStatus.pending => (
                        TutorialText.pending,
                        cs.tertiary
                      ),
                    TutorialStatus.approved => (
                        TutorialText.approved,
                        cs.primary
                      ),
                    TutorialStatus.rejected => (
                        TutorialText.rejected,
                        cs.error
                      ),
                  };
                  return Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      title: Text(v.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label,
                                style: TextStyle(
                                    color: color, fontWeight: FontWeight.w700)),
                            if (v.reviewNote != null) Text(v.reviewNote!),
                            if (v.sharedBy?.isOrg ?? false)
                              Text(
                                  '${TutorialText.sharedBy} ${v.sharedBy!.name}'),
                          ]),
                      isThreeLine: v.reviewNote != null,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => TutorialPlayerPage(video: v))),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: TutorialText.edit,
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            final saved = await Navigator.of(context)
                                .push<bool>(MaterialPageRoute(
                                    builder: (_) =>
                                        TutorialSubmitPage(editing: v)));
                            if (saved == true) {
                              _reload();
                              if (context.mounted) {
                                ScaffoldMessenger.maybeOf(context)
                                    ?.showSnackBar(const SnackBar(
                                        content:
                                            Text(TutorialText.editedSent)));
                              }
                            }
                          },
                        ),
                        IconButton(
                          tooltip: TutorialText.withdraw,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _withdraw(v),
                        ),
                      ]),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
