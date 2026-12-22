import 'dart:io';

import 'package:flutter/widgets.dart';

/// A catalog image the host app downloaded to disk. A missing file shows
/// the archetype fallback through the Image widget's errorBuilder.
ImageProvider? arenaLocalImage(String path) => FileImage(File(path));
