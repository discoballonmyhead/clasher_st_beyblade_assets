import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One sprite-sheet effect: a grid of equal frames, read left to right,
/// top to bottom.
class EffectDef {
  EffectDef({
    required this.id,
    required this.image,
    required this.frames,
    required this.columns,
    required this.fps,
    required this.sizeMm,
    this.loop = false,
    this.rotate = true,
    this.blend = BlendMode.srcOver,
  }) : rows = (frames / columns).ceil();

  final String id;
  final ui.Image image;
  final int frames;
  final int columns;
  final int rows;
  final double fps;

  /// Drawn width in stadium mm at size 1 (hits scale with damage).
  final double sizeMm;
  final bool loop;

  /// Turn each play to a random angle, so repeats don't look the same.
  final bool rotate;
  final BlendMode blend;

  /// Seconds one play lasts.
  double get life => frames / fps;

  double get frameWidth => image.width / columns;
  double get frameHeight => image.height / rows;

  /// Source rectangle of the frame shown [age] seconds in.
  Rect frameAt(double age) {
    var i = (age * fps).floor();
    i = loop ? i % frames : i.clamp(0, frames - 1);
    final col = i % columns, row = i ~/ columns;
    return Rect.fromLTWH(
        col * frameWidth, row * frameHeight, frameWidth, frameHeight);
  }
}

/// Your own spawn, hit and burst effects, from
/// `assets/bey_arena/effects/effects.json` and its sprite sheets.
///
/// ```json
/// {
///   "effects": {
///     "spark": {"sheet": "spark.png", "frames": 8, "columns": 8, "fps": 30,
///               "sizeMm": 36, "blend": "plus"}
///   },
///   "events": {"hit": "spark", "spawn": "dust", "burst": "burst_flash"}
/// }
/// ```
/// Event keys: `spawn`, `hit`, `hitStrong`, `pierce`, `xtreme`, `burst`,
/// `out`. An event with no effect keeps the built-in drawing. A missing or
/// broken file just means no custom effects.
class ArenaEffects {
  ArenaEffects._(this._byEvent);

  static final empty = ArenaEffects._(const {});

  final Map<String, EffectDef> _byEvent;

  bool get isEmpty => _byEvent.isEmpty;

  /// The effect for an event key, if one is set.
  EffectDef? forEvent(String key) => _byEvent[key];

  /// Life of an event's effect, for ArenaController.effectLife.
  double? lifeOf(String key) => _byEvent[key]?.life;

  /// Adds effects from [overrides] (event → effect) over these, e.g. a
  /// boss's own spawn effect. Unknown effect ids are ignored.
  ArenaEffects withEvents(
      Map<String, String> overrides, Map<String, EffectDef> library) {
    final m = Map<String, EffectDef>.of(_byEvent);
    overrides.forEach((event, id) {
      final def = library[id];
      if (def != null) m[event] = def;
    });
    return ArenaEffects._(m);
  }

  static Future<ArenaEffects> load(AssetBundle bundle,
      {String path = 'assets/bey_arena/effects/effects.json'}) async {
    final lib = await loadLibrary(bundle, path: path);
    if (lib.effects.isEmpty) return empty;
    final byEvent = <String, EffectDef>{};
    lib.events.forEach((event, id) {
      final def = lib.effects[id];
      if (def != null) byEvent[event] = def;
    });
    return ArenaEffects._(byEvent);
  }

  /// Every effect in the file by id, and the event map.
  static Future<({Map<String, EffectDef> effects, Map<String, String> events})>
      loadLibrary(AssetBundle bundle,
          {String path = 'assets/bey_arena/effects/effects.json'}) async {
    final effects = <String, EffectDef>{};
    final events = <String, String>{};
    Map<Object?, Object?> j;
    try {
      j = jsonDecode(await bundle.loadString(path)) as Map<Object?, Object?>;
    } catch (_) {
      return (effects: effects, events: events);
    }
    final dir =
        path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';
    final ev = j['events'];
    if (ev is Map) {
      ev.forEach((k, v) {
        if (v is String) events['$k'] = v;
      });
    }
    final fx = j['effects'];
    if (fx is Map) {
      for (final e in fx.entries) {
        final v = e.value;
        if (v is! Map) continue;
        try {
          final sheet = v['sheet'];
          if (sheet is! String) continue;
          final data = await bundle.load('$dir$sheet');
          final codec = await ui.instantiateImageCodec(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
          final frame = await codec.getNextFrame();
          int i(Object? x, int d) => x is num && x > 0 ? x.toInt() : d;
          double n(Object? x, double d) => x is num && x > 0 ? x.toDouble() : d;
          final frames = i(v['frames'], 1);
          effects['${e.key}'] = EffectDef(
            id: '${e.key}',
            image: frame.image,
            frames: frames,
            columns: i(v['columns'], frames),
            fps: n(v['fps'], 24),
            sizeMm: n(v['sizeMm'], 40),
            loop: v['loop'] == true,
            rotate: v['rotate'] != false,
            blend: switch (v['blend']) {
              'plus' || 'add' => BlendMode.plus,
              'screen' => BlendMode.screen,
              'multiply' => BlendMode.multiply,
              _ => BlendMode.srcOver,
            },
          );
        } catch (_) {
          // A missing or broken sheet: that effect falls back to the built-in one.
        }
      }
    }
    return (effects: effects, events: events);
  }
}

/// Loads [ArenaEffects] once and keeps them (registered in GetIt).
class EffectsRepository {
  EffectsRepository(this._bundle,
      {this.path = 'assets/bey_arena/effects/effects.json'});

  final AssetBundle _bundle;
  final String path;
  Future<ArenaEffects>? _effects;

  Future<ArenaEffects> load() =>
      _effects ??= ArenaEffects.load(_bundle, path: path);
}
