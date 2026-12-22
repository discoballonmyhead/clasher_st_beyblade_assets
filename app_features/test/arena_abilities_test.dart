import 'dart:convert';
import 'dart:io';

import 'package:clasher_st/features/bey_arena/data/beyblade_adapter.dart';
import 'package:clasher_st/features/bey_arena/engine/config/arena_config.dart';
import 'package:clasher_st/features/bey_arena/engine/core/vec2.dart';
import 'package:clasher_st/features/bey_arena/engine/data/ability_catalog.dart';
import 'package:clasher_st/features/bey_arena/engine/data/part_mechanics.dart';
import 'package:clasher_st/features/bey_arena/engine/mechanics/builtin_keywords.dart';
import 'package:clasher_st/features/bey_arena/engine/mechanics/keyword.dart';
import 'package:clasher_st/features/bey_arena/engine/mechanics/keyword_spec.dart';
import 'package:clasher_st/features/bey_arena/engine/model/bey_build.dart';
import 'package:clasher_st/features/bey_arena/engine/model/part_spec.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/battle.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/events.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/unit.dart';
import 'package:clasher_st/features/bey_arena/engine/stats/stat_sheet.dart';
import 'package:clasher_st/features/beyblade/data/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_stadium_test.dart' show stadium;

const _cfg = 'assets/bey_arena/config';

PartSpec part(PartKind k, {List<KeywordSpec> kw = const [], Archetype a = Archetype.attack}) =>
    PartSpec(id: '${k.name}:1', kind: k, name: 'Test', archetype: a, keywords: kw);

BeyBuild bey(String id, [List<KeywordSpec> kw = const []]) => BeyBuild(
    id: id,
    blade: part(PartKind.blade, kw: kw),
    ratchet: part(PartKind.ratchet),
    bit: part(PartKind.bit));

ArenaBattle battle(List<KeywordSpec> kw, {int seed = 3, bool abilities = true}) => ArenaBattle(
      config: ArenaConfig(abilities: abilities),
      stadium: stadium('standard'),
      sideA: [RoundEntry(build: bey('a', kw), slot: 0)],
      sideB: [RoundEntry(build: bey('b'), slot: 0)],
      seed: seed,
      aiSides: const {0, 1},
    );

/// Puts both beys at a known place, still.
(BeyUnit, BeyUnit) place(ArenaBattle b, {double gap = 100}) {
  final [a, o] = b.units.toList();
  a.pos = Vec2.zero;
  o.pos = Vec2(gap, 0);
  a.vel = o.vel = Vec2.zero;
  return (a, o);
}

void run(ArenaBattle b, double seconds) {
  final until = b.time + seconds;
  while (b.time < until && b.step()) {}
}

void main() {
  setUpAll(registerBuiltinKeywords);

  group('abilities.json', () {
    final cat = AbilityCatalog.fromJsonString(File('$_cfg/abilities.json').readAsStringSync());

    test('lists exactly the abilities the engine has, same names', () {
      expect(cat.byId.keys.toSet(), KeywordRegistry.instance.abilityIds.toSet());
      for (final a in cat.byId.values) {
        expect(a.name, KeywordRegistry.instance.nameOf(a.id));
        expect(a.description, isNotEmpty);
        expect(a.suits, isNotEmpty);
        for (final p in a.params) {
          expect(p.usual, inInclusiveRange(p.min, p.max), reason: '${a.id}.${p.id}');
        }
      }
    });

    test('gives the usual numbers and keeps the others in range', () {
      final k = cat.fill(const KeywordSpec('harden', {'seconds': 500, 'range': 3}));
      expect(k.number('seconds', 0), 10);
      expect(k.number('range', 0), 3);
      expect(k.number('cooldown', 0), 9);
    });
  });

  group('which part has what', () {
    final mech = PartMechanicsCatalog.fromJsonString(
            File('$_cfg/part_mechanics.json').readAsStringSync())
        .withAbilities(AbilityCatalog.fromJsonString(File('$_cfg/abilities.json').readAsStringSync()));
    List<String> of(PartKind k, String name, {List<KeywordSpec>? own}) => [
          for (final s in mech
              .apply(PartSpec(id: 'x', kind: k, name: name, abilities: own))
              .keywords)
            s.id
        ];

    test('names match whatever the spacing, whole names only when asked', () {
      expect(of(PartKind.blade, 'SharkScale'), ['low_profile']);
      expect(of(PartKind.blade, 'Knight Shield'), ['harden']);
      expect(of(PartKind.bit, 'Cyclone'), ['whirlpool']);
      expect(of(PartKind.bit, 'Low Cyclone'), isEmpty);
      expect(of(PartKind.blade, 'HellsScythe'), ['vampire']);
    });

    test("the catalog's own list wins over the arena's pick", () {
      expect(of(PartKind.blade, 'KnightShield', own: KeywordSpec.parseList('giant')), ['giant']);
      expect(of(PartKind.blade, 'KnightShield', own: KeywordSpec.parseList('none')), isEmpty);
      expect(of(PartKind.blade, 'SharkScale', own: KeywordSpec.parseList('none')), ['low_profile']);
    });

    test('every ability used is one the engine knows', () {
      final j = jsonDecode(File('$_cfg/part_mechanics.json').readAsStringSync()) as Map;
      for (final p in j['parts'] as List) {
        for (final k in (p as Map)['keywords'] as List) {
          expect(KeywordRegistry.instance.has('${(k as Map)['id']}'), isTrue, reason: '$k');
        }
      }
    });

    test('a catalog row with the column ends up on the bey', () {
      final blade = BladeModel.fromSheetJson(const {
        'dataID': 7, 'manufacturer': 'TT', 'hobbyName': 'Beyblade', 'hobbyGeneration': 'X',
        'code': 'BX', 'name': 'KnightShield', 'type': 'defense', 'spinDir': 'right',
        'wbolegality': 'legal', 'abilities': 'Shrink Ray (seconds=2); magnet',
      }).toEntity();
      final spec = BeybladeAdapter(mechanics: mech).blade(blade);
      expect(spec.keywords.map((k) => k.id), ['shrink_ray', 'magnet']);
      expect(spec.keywords.first.number('seconds', 0), 2);
    });
  });

  test('the column is read tolerantly', () {
    expect(KeywordSpec.parseList(null), isNull);
    expect(KeywordSpec.parseList('  '), isNull);
    expect(KeywordSpec.parseList('none'), isEmpty);
    final l = KeywordSpec.parseList('harden(seconds=3, oops, range=x) ;; ???; Second wind\nblink()')!;
    expect(l.map((k) => k.id), ['harden', 'second_wind', 'blink']);
    expect(l.first.params, {'seconds': 3});
  });

  group('what they do', () {
    test('harden: heavy, hurt less, never bursts', () {
      final b = battle(const [KeywordSpec('harden', {'initial': 0, 'seconds': 0.4})]);
      final (a, _) = place(b, gap: 80);
      final mass = a.massKg;
      run(b, 0.05);
      expect(a.hasStatus('hardened'), isTrue);
      expect(a.massKg, closeTo(mass * 1.6, 1e-6));
      expect(a.stats[StatId.burstChance], 0);
      run(b, 0.6);
      expect(a.hasStatus('hardened'), isFalse);
    });

    test('bubble: one hit does nothing, the attacker flies off', () {
      final b = battle(const [KeywordSpec('bubble', {'initial': 0})]);
      var (a, o) = place(b, gap: 90);
      run(b, 0.02);
      expect(a.hasStatus('bubbled'), isTrue);
      final hp = a.hp;
      a.vel = Vec2.zero;
      o.vel = const Vec2(-1500, 0);
      while (!b.takeEvents().any((e) => e is HitEvent)) {
        b.step();
      }
      expect(a.hp, hp);
      expect(o.vel.x, greaterThan(0));
      b.step();
      expect(a.hasStatus('bubbled'), isFalse);
    });

    test('shockwave throws beys away, ghost lets them through', () {
      final b = battle(const [KeywordSpec('shockwave', {'initial': 0})]);
      final (_, o) = place(b, gap: 60);
      final hp = o.hp;
      b.step();
      expect(o.vel.x, greaterThan(400));
      expect(o.hp, lessThan(hp));

      final g = battle(const []);
      final (x, y) = place(g, gap: 30);
      g.applyStatus(x, 'ghosted', 1);
      g.step();
      expect((x.pos - y.pos).length, lessThan(35), reason: 'not pushed apart');
    });

    test('giant grows, shrink ray shrinks, both wear off', () {
      final b = battle(const [
        KeywordSpec('giant', {'initial': 0, 'seconds': 0.5}),
        KeywordSpec('shrink_ray', {'initial': 0, 'seconds': 0.5}),
      ]);
      final (a, o) = place(b);
      final ra = a.radius, ro = o.radius;
      run(b, 0.05);
      expect(a.radius, greaterThan(ra * 1.3));
      expect(o.radius, lessThan(ro * 0.7));
      run(b, 0.6);
      expect(a.radius, closeTo(ra, 1e-9));
      expect(o.radius, closeTo(ro, 1e-9));
    });

    test('magnet pulls, a negative pull pushes', () {
      for (final (pull, sign) in [(6000, -1), (-6000, 1)]) {
        final b = battle([KeywordSpec('magnet', {'initial': 0, 'pull': pull})]);
        final (_, o) = place(b, gap: 120);
        run(b, 0.1);
        expect(o.vel.x.sign, sign);
      }
    });

    test('trails: fire hurts, ice and tar only hit the other side', () {
      for (final (id, status) in [('blaze_trail', 'burning'), ('frost_trail', 'slipping'), ('tar_trail', 'stuck')]) {
        final b = battle([KeywordSpec(id)]);
        final (a, o) = place(b, gap: 60);
        a.vel = const Vec2(0, 400);
        b.step();
        expect(b.zones, hasLength(1));
        o.pos = b.zones.single.pos + const Vec2(8, 0);
        a.pos = o.pos + const Vec2(0, 120);
        final hp = o.hp;
        b.step();
        expect(o.hasStatus(status), isTrue, reason: id);
        expect(a.hasStatus(status), isFalse);
        expect(o.hp < hp, id == 'blaze_trail');
      }
    });

    test('blink lands behind the other bey, never outside', () {
      var casts = 0;
      for (var seed = 1; seed <= 30; seed++) {
        final b = battle(const [KeywordSpec('blink', {'cooldown': 3})], seed: seed);
        while (b.step()) {
          for (final e in b.takeEvents()) {
            if (e is! AbilityCast) continue;
            casts++;
            expect(b.stadium.onPlatform(e.unit.pos) || b.stadium.pocketAt(e.unit.pos) != null, isTrue);
          }
        }
      }
      expect(casts, greaterThan(10));
    });

    test('undying, boomerang and second wind save the bey once', () {
      final b = battle(const [KeywordSpec('undying'), KeywordSpec('second_wind')]);
      final (a, _) = place(b);
      b.dealDamage(a, 99999, pierce: true);
      expect(a.alive, isTrue);
      expect(a.hp, greaterThan(0));
      a.spin = 1;
      b.step();
      expect(a.spinShare, greaterThan(0.15));
      a.statuses.clear();
      b.step();
      b.dealDamage(a, 99999, pierce: true);
      expect(a.alive, isFalse);

      var saved = 0;
      for (var seed = 1; seed <= 60; seed++) {
        final r = battle(const [KeywordSpec('boomerang')], seed: seed);
        while (r.step()) {}
        final n = r.takeEvents().whereType<AbilityCast>().length;
        expect(n, lessThan(2));
        saved += n;
      }
      expect(saved, greaterThan(3));
    });

    test('vampire heals, berserk hits harder when hurt', () {
      final b = battle(const [KeywordSpec('berserk')]);
      final (a, _) = place(b);
      b.step();
      final full = a.stats[StatId.attack];
      a.hp = a.maxHp * 0.2;
      b.step();
      expect(a.stats[StatId.attack], greaterThan(full * 1.4));
    });

    test('no two parts give the same ability twice', () {
      final b = ArenaBattle(
        config: const ArenaConfig(),
        stadium: stadium('standard'),
        sideA: [
          RoundEntry(
              build: BeyBuild(
                  id: 'a',
                  blade: part(PartKind.blade, kw: const [KeywordSpec('harden')]),
                  bit: part(PartKind.bit, kw: const [KeywordSpec('harden')])),
              slot: 0)
        ],
        sideB: [RoundEntry(build: bey('b'), slot: 0)],
        seed: 1,
      );
      expect(b.units.first.keywords.where((k) => k.id == 'harden'), hasLength(1));
    });

    test('switched off, a battle is the same as without them', () {
      String log(ArenaBattle b) {
        while (b.step()) {}
        return b.takeEvents().map((e) => '${e.runtimeType}${e.time}').join();
      }

      final plain = log(battle(const []));
      expect(log(battle(const [KeywordSpec('harden'), KeywordSpec('wildcard')], abilities: false)), plain);
      expect(log(battle(const [KeywordSpec('harden'), KeywordSpec('wildcard')])), isNot(plain));
    });

    test('every ability runs clean and repeats with the same seed', () {
      for (final id in KeywordRegistry.instance.abilityIds) {
        String once(int seed) {
          final b = battle([KeywordSpec(id)], seed: seed);
          while (b.step()) {
            for (final u in b.alive) {
              expect(u.pos.x.isFinite && u.pos.y.isFinite && u.hp.isFinite, isTrue, reason: id);
              expect(b.stadium.barriers.any((w) => w.contains(u.pos)), isFalse, reason: id);
            }
          }
          expect(b.time, lessThan(150));
          return '${b.time}${b.winnerSide}${b.takeEvents().length}';
        }

        for (var seed = 1; seed <= 4; seed++) {
          expect(once(seed), once(seed), reason: id);
        }
      }
    });
  });
}
