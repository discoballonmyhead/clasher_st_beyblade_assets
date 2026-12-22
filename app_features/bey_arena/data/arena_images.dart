import 'dart:convert' show base64Decode;

import 'package:flutter/widgets.dart';

import '../engine/config/arena_config.dart';
import '../engine/model/part_spec.dart';
import 'arena_local_image_stub.dart' if (dart.library.io) 'arena_local_image_io.dart';

/// Turns a blade into an image. Hosts can pass their own (for example one
/// that reads locally downloaded catalog images).
typedef ArenaImageResolver = ImageProvider? Function(PartSpec blade, ImageConfig config);

/// Network URLs, bundled assets, data URIs and images the catalog
/// downloaded to disk (not on web). Null shows the archetype fallback.
ImageProvider? defaultArenaImageResolver(PartSpec blade, ImageConfig config) {
  final url = config.pick(blade.imageUrl, blade.minifiedImageUrl)?.trim();
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) return NetworkImage(url);
  if (url.startsWith('assets/')) return AssetImage(url);
  if (url.startsWith('data:')) {
    final comma = url.indexOf(',');
    if (comma == -1) return null;
    try {
      return MemoryImage(base64Decode(url.substring(comma + 1)));
    } catch (_) {
      return null;
    }
  }
  return arenaLocalImage(url);
}
