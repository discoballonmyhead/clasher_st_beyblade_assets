import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:clasher_st/features/bey_arena/engine/config/arena_config.dart';
import 'package:clasher_st/features/bey_arena/engine/core/geometry.dart';
import 'package:clasher_st/features/bey_arena/engine/core/vec2.dart';
import 'package:clasher_st/features/bey_arena/engine/model/bey_build.dart';
import 'package:clasher_st/features/bey_arena/engine/model/part_spec.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/battle.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/events.dart';
import 'package:clasher_st/features/bey_arena/engine/stadium/stadium.dart';
import 'package:clasher_st/features/bey_arena/engine/stadium/svg_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

const _all = ['standard', 'twin_oval', 'tri_breaker', 'hex_citadel', 'tilt_deck', 'obstacles'];
const _dir = 'assets/bey_arena/stadiums';

StadiumSpec stadium(String id) {
  String? read(String n) {
    final f = File('$_dir/$id/$n');
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  final j = jsonDecode(read('stadium.json')!) as Map;
  return StadiumSpec.fromLayers(
    StadiumLayers(
      platform: read('platform.svg')!,
      rail: read('rail.svg'),
      pockets: read('pockets.svg'),
      xtreme: read('xtreme.svg'),
      decorations: read('decorations.svg'),
      barriers: read('barriers.svg'),
      obstructions: read('obstructions.svg'),
    ),
    id: id,
    diameterMm: (j['diameterMm'] as num).toDouble(),
    concavity: (j['concavity'] as num).toDouble(),
    floor: j['floor'] is Map ? FloorShape.fromJson(j['floor'] as Map) : const FloorShape(),
    obstructionConfig: {
      for (final e in ((j['obstructions'] as Map?) ?? const {}).entries) '${e.key}': e.value as Map
    },
  );
}

PartSpec part(PartKind k, Archetype a) =>
    PartSpec(id: '${k.name}:${a.name}', kind: k, name: a.name, archetype: a);
BeyBuild bey(String id, Archetype a) => BeyBuild(
    id: id,
    blade: part(PartKind.blade, a),
    ratchet: part(PartKind.ratchet, Archetype.unknown),
    bit: part(PartKind.bit, a));

ArenaBattle battle(StadiumSpec s, int seed,
        {Archetype a = Archetype.attack, Archetype b = Archetype.stamina, ArenaConfig? config}) =>
    ArenaBattle(
      config: config ?? const ArenaConfig(),
      stadium: s,
      sideA: [RoundEntry(build: bey('a', a), slot: 0)],
      sideB: [RoundEntry(build: bey('b', b), slot: 0)],
      seed: seed,
      aiSides: const {0, 1},
    );

String box(String body, {String root = ''}) =>
    '<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg" $root>$body</svg>';

void main() {
  group('SVG', () {
    test('a compound path keeps its hole, for both fill rules', () {
      const frame = 'M0 0H100V100H0Z';
      final evenOdd = SvgGeometry.parse(
              box('<path d="$frame M20 20H80V80H20Z" fill-rule="evenodd" fill="#000"/>'))
          .regions
          .single;
      final reversed =
          SvgGeometry.parse(box('<path d="$frame M20 20V80H80V20Z" fill="#000"/>')).regions.single;
      final solid =
          SvgGeometry.parse(box('<path d="$frame M20 20H80V80H20Z" fill="#000"/>')).regions.single;
      for (final r in [evenOdd, reversed]) {
        expect(r.contains(const Vec2(10, 50)), isTrue);
        expect(r.contains(const Vec2(50, 50)), isFalse);
        expect(r.surrounds(const Vec2(50, 50)), isTrue);
      }
      expect(solid.contains(const Vec2(50, 50)), isTrue);
    });

    test('defs, clip paths, masks and comments are not shapes', () {
      final g = SvgGeometry.parse(box('<!-- <rect width="9" height="9"/> -->'
          '<g clip-path="url(#c)"><circle cx="50" cy="50" r="10" fill="#fff"/></g>'
          '<defs><clipPath id="c"><rect width="100" height="100"/></clipPath></defs>'
          '<mask id="m"><rect width="100" height="100"/></mask>'));
      expect(g.shapes, hasLength(1));
    });

    test('transforms, minified arcs and stroke lines', () {
      final g = SvgGeometry.parse(box('<g transform="translate(10 0) scale(2)">'
          '<rect x="5" y="5" width="10" height="10" fill="#fff"/></g>'));
      final b = g.polygons.single.bounds;
      expect([b.left, b.top, b.right, b.bottom], [20, 10, 40, 30]);
      final arc = SvgGeometry.parse(box('<path d="M40 50a10 10 0 0120 0" stroke="#fff"/>',
              root: 'fill="none"'))
          .shapes
          .single;
      expect(arc.isLine, isTrue);
      expect(arc.closed.single, isFalse);
      expect(arc.lines.single.last.x, closeTo(60, 1e-6));
    });
  });

  group('every stadium', () {
    for (final id in _all) {
      test('$id: pockets are attached and the boundary is closed', () {
        final s = stadium(id);
        expect(s.pockets.map((p) => p.kind), containsAll([PocketKind.over, PocketKind.xtreme]));
        expect(s.barriers.any((b) => b.surrounds(Vec2.zero)), isTrue, reason: 'a boundary');
        for (final p in s.pockets) {
          // Walk from the middle to the pocket: nothing in the way at its mouth.
          final mouth = s.platform.closestOnOutline(p.shape.centroid);
          final blocked = s.walls.any((w) => (w.closest(mouth) - mouth).length < 10);
          expect(blocked, isFalse, reason: 'a wall in front of ${p.kind}');
        }
      });

      test('$id: the floor slants down to a concave middle from every side', () {
        final s = stadium(id);
        const p = PhysicsConfig();
        for (var deg = 0; deg < 360; deg += 5) {
          final dir = Vec2.polar(1, deg * math.pi / 180);
          final rim = s.rimAt(dir);
          expect(s.heightAt(dir * (rim * 0.9)), greaterThan(s.heightAt(dir * (rim * 0.45))));
          final pull = s.slopeAccel(dir * (rim * 0.8), p.bowlPull,
              centerShare: p.centerShare, centerBoost: p.centerBoost, slant: p.slant);
          expect(pull.dot(dir), lessThan(-200), reason: '$deg degrees');
        }
      });

      test('$id: the rail lies on the platform and a riding bey stays on it', () {
        final s = stadium(id);
        final rail = s.rail!;
        for (final p in rail.points) {
          expect(s.onPlatform(p), isTrue);
        }
        var rides = 0, steps = 0;
        for (var seed = 1; seed <= 25; seed++) {
          final b = battle(s, seed, a: Archetype.attack, b: Archetype.attack);
          while (b.step()) {
            for (final u in b.alive) {
              if (u.xtremeTime <= 0) continue;
              steps++;
              expect(rail.closest(u.pos).distance, lessThan(u.radius * 2 + 1));
            }
            rides += b.takeEvents().whereType<XtremeGrab>().length;
          }
        }
        expect(rides, greaterThan(20));
        expect(steps, greaterThan(100));
      });

      test('$id: nobody leaves except through a pocket', () {
        final s = stadium(id);
        final reasons = <KoReason>{};
        for (var seed = 1; seed <= 60; seed++) {
          final b = battle(s, seed * 17,
              a: Archetype.values[seed % 4], b: Archetype.values[(seed ~/ 4) % 4]);
          var going = true;
          while (going) {
            going = b.step();
            for (final u in b.alive) {
              expect(s.onPlatform(u.pos) || s.pocketAt(u.pos) != null, isTrue);
              expect(s.barriers.any((w) => w.contains(u.pos)), isFalse, reason: 'inside a wall');
            }
            for (final e in b.takeEvents()) {
              if (e is! KnockedOut) continue;
              reasons.add(e.reason);
              if (e.reason == KoReason.over || e.reason == KoReason.xtreme) {
                expect(s.pocketAt(e.unit.pos)?.kind,
                    e.reason == KoReason.xtreme ? PocketKind.xtreme : PocketKind.over);
              }
            }
          }
          expect(b.time, lessThan(120), reason: 'no stalemates');
        }
        expect(reasons, containsAll([KoReason.over, KoReason.burst, KoReason.spin]));
      });
    }

    test('Xtreme finishes happen', () {
      for (final id in _all) {
        final s = stadium(id);
        var n = 0;
        for (var seed = 1; seed <= 120 && n == 0; seed++) {
          final b = battle(s, seed * 7, b: Archetype.attack);
          while (b.step()) {}
          n += b.takeEvents().whereType<KnockedOut>().where((e) => e.reason == KoReason.xtreme).length;
        }
        expect(n, greaterThan(0), reason: id);
      }
    });
  });

  test('a notch in the rail throws the bey toward the middle', () {
    final s = stadium('standard');
    final rail = s.rail!;
    final notch = [
      for (var i = 0; i < rail.points.length; i++)
        if (rail.exitsAt(i * rail.step, 1, 70)) rail.points[i]
    ];
    expect(notch, isNotEmpty);
    for (final p in notch) {
      expect(p.y, lessThan(-100)); // the one at the top
      expect(p.x.abs(), lessThan(35));
    }
  });

  test('a tilted floor pulls downhill in the middle', () {
    final s = stadium('tilt_deck');
    expect(s.slopeAccel(Vec2.zero, 1000).y, greaterThan(100));
    expect(stadium('standard').slopeAccel(Vec2.zero, 1000), Vec2.zero);
  });

  test('the same seed gives the same battle', () {
    final s = stadium('tri_breaker');
    String run() {
      final b = battle(s, 99);
      final out = StringBuffer();
      while (b.step()) {}
      for (final e in b.takeEvents()) {
        out.write('${e.runtimeType}${e.time.toStringAsFixed(4)};');
      }
      return '$out${b.units.map((u) => u.pos)}';
    }

    expect(run(), run());
  });

  test('a platform alone still works: walls all round and a rail along its edge', () {
    final s = StadiumSpec.fromLayers(StadiumLayers(
        platform: box('<circle cx="50" cy="50" r="40" fill="#fff"/>')));
    expect(s.rail, isNull);
    expect(s.railOr(const (0.88, 0.93))!.closed, isTrue);
    final b = battle(s, 5);
    while (b.step()) {
      for (final u in b.alive) {
        expect(s.onPlatform(u.pos), isTrue);
      }
    }
    expect(b.takeEvents().whereType<XtremeGrab>(), isNotEmpty);
  });

  test('layers with another viewBox are fitted to the platform', () {
    final s = StadiumSpec.fromLayers(const StadiumLayers(
      platform: '<svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="50" fill="#fff"/></svg>',
      decorations: '<svg viewBox="0 0 1000 1000"><circle cx="500" cy="500" r="100" fill="#fff"/></svg>',
    ));
    final d = s.decorations.single;
    expect(d.centroid.length, closeTo(0, 0.5));
    expect(d.bounds.width, closeTo(s.diameterMm * 0.2, 1));
  });

  test('regions: a segment grid finds the same walls as a full scan', () {
    final s = stadium('standard');
    for (var i = 0; i < 200; i++) {
      final p = Vec2.polar(i.toDouble(), i * 0.7);
      final near = s.grid.near(p, 22).toSet();
      for (var k = 0; k < s.colliders.length; k++) {
        final Segment w = s.colliders[k];
        if ((w.closest(p) - p).length < 22) expect(near, contains(k));
      }
    }
  });
}
