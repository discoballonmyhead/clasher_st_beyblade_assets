import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Where a tutorial is hosted.
enum TutorialProvider {
  youtube,
  facebook,

  /// A plain video file (the fallback player plays it directly).
  file;

  static TutorialProvider parse(Object? v) =>
      values.where((p) => p.name == '$v').firstOrNull ??
      TutorialProvider.youtube;
}

/// Who shared a tutorial: a player or an organization.
class TutorialSharer {
  const TutorialSharer(
      {required this.type,
      required this.id,
      required this.name,
      this.username,
      this.avatarUrl});

  static TutorialSharer? fromJson(Object? v) {
    if (v is! Map) return null;
    final id = '${v['id'] ?? ''}';
    if (id.isEmpty) return null;
    return TutorialSharer(
      type: '${v['type'] ?? 'user'}',
      id: id,
      name: '${v['name'] ?? ''}',
      username: v['username'] as String?,
      avatarUrl: v['avatar_url'] as String?,
    );
  }

  /// 'user' or 'org'.
  final String type;
  final String id;
  final String name;
  final String? username;
  final String? avatarUrl;

  bool get isOrg => type == 'org';
}

/// Review state of a video you shared.
enum TutorialStatus {
  pending,
  approved,
  rejected;

  static TutorialStatus parse(Object? v) =>
      values.where((s) => s.name == '$v').firstOrNull ??
      TutorialStatus.approved;
}

/// One tutorial video (table `beyblade_tutorials`, sql/161 + 163): made by
/// a channel, shared by a player or an organization, reviewed by admins.
class TutorialVideo {
  const TutorialVideo({
    required this.id,
    required this.title,
    required this.provider,
    required this.videoUrl,
    this.description,
    this.channelName,
    this.channelUrl,
    this.fallbackUrl,
    this.thumbnailUrl,
    this.sharedBy,
    this.status = TutorialStatus.approved,
    this.reviewNote,
    this.orgId,
  });

  factory TutorialVideo.fromJson(Map<String, dynamic> j) {
    String? s(Object? v) =>
        v == null || '$v'.trim().isEmpty ? null : '$v'.trim();
    return TutorialVideo(
      id: '${j['id']}',
      title: '${j['title'] ?? ''}',
      description: s(j['description']),
      provider: TutorialProvider.parse(j['provider']),
      videoUrl: '${j['video_url'] ?? ''}',
      channelName: s(j['channel_name']),
      channelUrl: s(j['channel_url']),
      fallbackUrl: s(j['fallback_url']),
      thumbnailUrl: s(j['thumbnail_url']),
      sharedBy: TutorialSharer.fromJson(j['shared_by']),
      status: TutorialStatus.parse(j['status']),
      reviewNote: s(j['review_note']),
      orgId: s(j['org_id']),
    );
  }

  /// Only in "My videos": set when it was shared as an organization.
  final String? orgId;

  /// Who shared it (null for videos the app team added).
  final TutorialSharer? sharedBy;

  /// Only in "My videos": the review.
  final TutorialStatus status;
  final String? reviewNote;

  final String id;
  final String title;
  final String? description;
  final TutorialProvider provider;

  /// The normal watch link (youtube.com/watch?v=…, youtu.be/…, a Facebook
  /// video link, or the file for [TutorialProvider.file]).
  final String videoUrl;

  /// The channel or page that made it (the "Channel" button opens it).
  final String? channelName;
  final String? channelUrl;

  /// A video file played when the embed can't play (blocked, offline,
  /// unsupported platform).
  final String? fallbackUrl;
  final String? thumbnailUrl;

  /// The YouTube video id, or null.
  String? get youtubeId =>
      provider == TutorialProvider.youtube ? youtubeIdOf(videoUrl) : null;

  String? get thumbnail {
    final id = youtubeId;
    return thumbnailUrl ??
        (id == null ? null : 'https://img.youtube.com/vi/$id/hqdefault.jpg');
  }

  /// Can be played in the app at all (an embed or a file).
  bool get hasFile => provider == TutorialProvider.file
      ? videoUrl.isNotEmpty
      : fallbackUrl != null;

  /// The file the fallback player uses.
  String? get fileUrl =>
      provider == TutorialProvider.file ? videoUrl : fallbackUrl;

  static final _ytId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// youtube.com/watch?v=ID, youtu.be/ID, /shorts/ID, /embed/ID, /live/ID.
  static String? youtubeIdOf(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null) return null;
    final host = u.host.toLowerCase();
    String? id;
    if (host.endsWith('youtu.be')) {
      id = u.pathSegments.isEmpty ? null : u.pathSegments.first;
    } else if (host.contains('youtube.com') ||
        host.contains('youtube-nocookie.com')) {
      id = u.queryParameters['v'];
      final seg = u.pathSegments;
      if (id == null &&
          seg.length >= 2 &&
          const {'shorts', 'embed', 'live', 'v'}.contains(seg.first)) {
        id = seg[1];
      }
    }
    return id != null && _ytId.hasMatch(id) ? id : null;
  }
}

/// An organization you can share a video for.
class TutorialOrg {
  const TutorialOrg(
      {required this.id,
      required this.name,
      this.avatarUrl,
      this.isVerified = false});
  final String id;
  final String name;
  final String? avatarUrl;

  /// Only verified organizations can share tutorials (sql/170).
  final bool isVerified;
}

/// Who you can share tutorials as (sql/170): yourself if you're verified,
/// and the verified organizations you own or run.
class TutorialShareOptions {
  const TutorialShareOptions({required this.meVerified, required this.orgs});
  final bool meVerified;
  final List<TutorialOrg> orgs;

  List<TutorialOrg> get verifiedOrgs =>
      orgs.where((o) => o.isVerified).toList();
  bool get canShare => meVerified || verifiedOrgs.isNotEmpty;
}

/// Thrown with the server's message (shown as is).
class TutorialException implements Exception {
  const TutorialException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads the approved tutorials (kept in memory after the first load),
/// shares new ones and lists your own.
class TutorialsRemote {
  TutorialsRemote._();
  static final TutorialsRemote instance = TutorialsRemote._();

  List<TutorialVideo>? _cache;

  Future<List<TutorialVideo>> load({bool refresh = false}) async {
    if (!refresh && _cache != null) return _cache!;
    final res = await Supabase.instance.client.rpc('beyblade_tutorials_list');
    final list = res is List ? res : const [];
    final out = [
      for (final r in list)
        if (r is Map) TutorialVideo.fromJson(Map<String, dynamic>.from(r)),
    ].where((v) => v.title.isNotEmpty && v.videoUrl.isNotEmpty).toList();
    _cache = out;
    return out;
  }

  SupabaseClient get _client => Supabase.instance.client;

  /// Runs an RPC that answers {status, error?, data?}; throws its error.
  Future<Map<String, dynamic>> _call(String fn,
      [Map<String, dynamic>? params]) async {
    final res = await _client.rpc(fn, params: params);
    final m =
        res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{};
    final status = (m['status'] as num?)?.toInt() ?? 200;
    if (status >= 400)
      throw TutorialException('${m['error'] ?? 'Something went wrong.'}');
    final data = m['data'];
    return data is Map ? Map<String, dynamic>.from(data) : m;
  }

  /// Shares a video for review. [orgId] shares it for an organization you
  /// manage.
  Future<void> submit({
    required String title,
    required TutorialProvider provider,
    required String videoUrl,
    String? description,
    String? channelName,
    String? channelUrl,
    String? fallbackUrl,
    String? orgId,
  }) async {
    await _call('beyblade_tutorial_submit', {
      'p': {
        'title': title,
        'provider': provider.name,
        'video_url': videoUrl,
        'description': description,
        'channel_name': channelName,
        'channel_url': channelUrl,
        'fallback_url': fallbackUrl,
        'org_id': orgId,
      },
    });
  }

  Future<List<TutorialVideo>> mine() async {
    final d = await _call('beyblade_my_tutorials');
    return [
      for (final r in (d['items'] as List? ?? const []))
        if (r is Map) TutorialVideo.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  Future<void> withdraw(String id) async {
    await _call('beyblade_tutorial_withdraw', {'p_id': id});
    _cache?.removeWhere((v) => v.id == id);
  }

  Future<List<TutorialOrg>> myOrgs() async => (await shareOptions()).orgs;

  /// Whether you may share tutorials: a verified blader, or an owner/admin
  /// of a verified organization (sql/170). Null until known. Screens use it
  /// to hide the add buttons; the server refuses anyone else anyway.
  final ValueNotifier<bool?> canShare = ValueNotifier<bool?>(null);
  DateTime? _canShareAt;

  /// Asks the server (kept for 2 minutes). Signed out: false.
  Future<bool> refreshCanShare({bool force = false}) async {
    if (Supabase.instance.client.auth.currentUser == null) {
      canShare.value = false;
      return false;
    }
    final at = _canShareAt;
    final known = canShare.value;
    if (!force &&
        known != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 2)) {
      return known;
    }
    try {
      return (await shareOptions()).canShare;
    } catch (_) {
      return canShare.value ?? false;
    }
  }

  /// Who you can share as (sql/170 community_my_orgs).
  Future<TutorialShareOptions> shareOptions() async {
    final o = await _shareOptions();
    _canShareAt = DateTime.now();
    if (canShare.value != o.canShare) canShare.value = o.canShare;
    return o;
  }

  Future<TutorialShareOptions> _shareOptions() async {
    final d = await _call('community_my_orgs');
    return TutorialShareOptions(
      meVerified: d['me_verified'] == true,
      orgs: [
        for (final o in (d['orgs'] as List? ?? const []))
          if (o is Map)
            TutorialOrg(
              id: '${o['id']}',
              name: '${o['name'] ?? ''}',
              avatarUrl: o['avatar_url'] as String?,
              isVerified: o['is_verified'] == true,
            ),
      ],
    );
  }

  /// Edit a video you shared (or your organization's); it goes back to
  /// review (sql/170).
  Future<void> update({
    required String id,
    required String title,
    required TutorialProvider provider,
    required String videoUrl,
    String? description,
    String? channelName,
    String? channelUrl,
    String? fallbackUrl,
  }) async {
    await _call('beyblade_tutorial_update', {
      'p': {
        'id': id,
        'title': title,
        'provider': provider.name,
        'video_url': videoUrl,
        'description': description,
        'channel_name': channelName,
        'channel_url': channelUrl,
        'fallback_url': fallbackUrl,
      },
    });
  }
}
