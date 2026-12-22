import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/arena_images.dart';
import '../engine/config/arena_config.dart';
import '../engine/model/part_spec.dart';

/// Part pictures for the test app, from the main app's image pack copied
/// into the project's assets (no download).
///
/// The pack (`beyblade_images_<generation>.zip` on the GitHub release)
/// names its files `<sheet>-<dataId>.<ext>` and `<sheet>-<dataId>-min.<ext>`,
/// e.g. `blades-12-min.webp`. Unzip them flat into [folder] and list that
/// folder in pubspec.yaml. Any extension works.
class BundledCatalogImages {
  BundledCatalogImages._();

  static const folder = 'assets/beyblade_images/';
  static Map<String, String> _byKey = const {};

  /// How many pictures were found (0 when the folder is missing).
  static int get count => _byKey.length;

  /// Reads the asset list once, before the arena starts.
  static Future<void> load({AssetBundle? bundle}) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle ?? rootBundle);
      final byKey = <String, String>{};
      for (final path in manifest.listAssets()) {
        if (!path.startsWith(folder)) continue;
        final name = path.split('/').last;
        final dot = name.lastIndexOf('.');
        byKey[dot > 0 ? name.substring(0, dot) : name] = path;
      }
      _byKey = byKey;
    } catch (_) {
      _byKey = const {};
    }
  }

  /// For `BeyArenaSetup.imageResolver`. Falls back to the catalog's own
  /// image fields, then to the archetype picture.
  static ImageProvider? resolve(PartSpec part, ImageConfig config) {
    final sheet = switch (part.kind) {
      PartKind.blade => 'blades',
      PartKind.ratchet => 'ratchets',
      PartKind.bit => 'bits',
    };
    final colon = part.id.indexOf(':');
    final base = '$sheet-${colon < 0 ? part.id : part.id.substring(colon + 1)}';
    final path = config.useMinified
        ? (_byKey['$base-min'] ?? _byKey[base])
        : (_byKey[base] ?? _byKey['$base-min']);
    return path != null ? AssetImage(path) : defaultArenaImageResolver(part, config);
  }
}
