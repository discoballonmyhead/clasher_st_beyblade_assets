import 'package:clasher_st/features/promo/promotion_main/config/promoto_templates.dart';

/// Branding and assets for the deck image (no secrets here).
///
/// Put the files in the project and list their folder under `assets:` in
/// pubspec.yaml (`- assets/images/deck_export/`). Until a file is there the
/// image still draws: the background falls back to a gradient, the badge to
/// a plain "Available on Google Play" pill.
abstract final class DeckExportBrand {
  /// Same name and icon as the promo posters.
  static const String appName = PromoBrand.name;
  static const String appIconAsset = PromoBrand.iconAsset;

  /// The official Google Play badge PNG (download it from Google's badge
  /// page, https://play.google.com/intl/en_us/badges/, and keep its
  /// guidelines: don't recolour or redraw it).
  static const String playBadgeAsset = 'assets/images/deck_export/google_play_badge.png';

  /// The standard background shipped with the app.
  static const String defaultBackgroundAsset = 'assets/images/deck_export/background_default.png';
}

/// Words on the deck image page. Move them to TrTokens when translating.
abstract final class DeckExportText {
  static const String title = 'Deck image';
  static const String export = 'Export image';
  static const String save = 'Save';
  static const String share = 'Share';
  static const String background = 'Background';
  static const String standard = 'Standard';
  static const String pick = 'From gallery';
  static const String dim = 'Dim';
  static const String showTitle = 'Deck name';
  static const String reserve = 'Reserve';
  static const String availableOn = 'Available on Google Play';
  static const String saved = 'Saved to your photos';
  static const String savedTo = 'Saved: ';
  static const String denied = 'No permission to save photos';
  static const String failed = "Couldn't make the image. Try again.";
  static const String unavailable = 'This build is unavailable';
  static const String pickFailed = "Couldn't read that picture";
  static const String loading = 'Loading builds…';
}
