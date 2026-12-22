/// Settings for the tutorial player (no secrets).
abstract final class TutorialConfig {
  /// The origin the embedded players see. YouTube needs a referrer from
  /// apps (else "Error 153"): use `https://` + your Android applicationId /
  /// iOS bundle id, e.g. `https://com.example.app`.
  static const String embedOrigin = 'https://com.clasherst.app';

  /// No "ready" from the embed within this time → the fallback video (or
  /// the error card).
  static const Duration embedTimeout = Duration(seconds: 15);

  /// Videos on the Beyblade home (the rest are under "See all").
  static const int homeCount = 6;
}

/// Words for the tutorials. Move them to TrTokens when translating.
abstract final class TutorialText {
  static const String section = 'Tutorials';
  static const String seeAll = 'See all';
  static const String channel = 'Channel';
  static const String openOn = 'Open on';
  static const String retry = 'Retry';
  static const String playingFallback = 'Playing the app copy of this video';
  static const String failed = "This video can't play here right now.";
  static const String offline = 'Check your connection and try again.';
  static const String none = 'No tutorials yet.';
  static const String loadFailed = "Couldn't load the tutorials.";
  static const String noApp = 'No app can open this link.';

  // Shared videos (sql/163)
  static const String sharedBy = 'Shared by';
  static const String share = 'Share a video';
  static const String shareHint =
      'Share a tutorial from YouTube, Facebook or a video file. The app team checks it before it shows.';
  static const String myVideos = 'My videos';
  static const String link = 'Video link';
  static const String linkHint = 'youtube.com/watch?v=…, youtu.be/…, a Facebook video or an .mp4 link';
  static const String title = 'Title';
  static const String channelName = 'Channel or page name';
  static const String channelLink = 'Channel or page link';
  static const String description = 'What it teaches';
  static const String fallback = 'Video file to play if the embed can\'t (optional)';
  static const String shareAs = 'Share as';
  static const String me = 'Me';
  static const String send = 'Send for review';
  static const String sent = 'Sent. You\'ll get a notification when it\'s reviewed.';
  static const String needed = 'Needed';
  static const String https = 'Must be a full https:// link';
  static const String notVideo = 'Not a YouTube, Facebook or video file link';
  static const String pending = 'Waiting for review';
  static const String approved = 'Live';
  static const String rejected = 'Not approved';
  static const String withdraw = 'Remove';
  static const String withdrawAsk = 'Remove this video? It disappears from the app too.';
  static const String noneMine = 'You haven\'t shared a video yet.';
  static const String cancel = 'Cancel';
  static const String signIn = 'Sign in to share videos.';

  // sql/170: who can share, and editing.
  static const String notAllowed =
      'Only verified players, and owners or admins of verified organizations, can share tutorials.';
  static const String edit = 'Edit';
  static const String editTitle = 'Edit video';
  static const String saveEdit = 'Save changes';
  static const String editedSent = 'Saved. It goes back to review.';
  static const String sharedAsOrg = 'Shared as your organization';
}
