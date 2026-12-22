import 'package:clasher_st/features/bey_arena/bey_arena.dart';
import 'package:clasher_st/features/bey_arena/engine/model/bey_build.dart';
import 'package:clasher_st/features/bey_arena/engine/sim/battle.dart';
import 'package:clasher_st/features/bey_arena/presentation/arena_text.dart';
import 'package:clasher_st/features/bey_arena/presentation/controller/arena_controller.dart';
import 'package:clasher_st/features/bey_arena/presentation/widgets/arena_view.dart';
import 'package:clasher_st/features/bey_arena/presentation/widgets/how_to_play.dart';
import 'package:clasher_st/features/bey_arena/presentation/widgets/stadium_picker.dart';
import 'package:clasher_st/features/bey_arena/test_env/fixture_parts_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const _sizes = [
  Size(320, 568),
  Size(390, 844),
  Size(667, 340),
  Size(844, 390),
  Size(820, 1180),
  Size(1000, 640),
  Size(1600, 900),
];

late GoRouter _router;

Future<void> open(WidgetTester t, String route, Size size, {double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  _router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('home'))),
      ...BeyArenaRoutes.routes,
    ],
  );
  await t.pumpWidget(MaterialApp.router(
    routerConfig: _router,
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!),
  ));
  _router.push(route);
  await settle(t);
}

/// Real time for the assets, then frames (the arena's ticker never settles).
Future<void> settle(WidgetTester t, [int frames = 12]) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 50));
  }
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Scrolls every list to its end, so nothing off screen is missed.
Future<void> scrollThrough(WidgetTester t) async {
  final lists = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  for (var i = 0; i < lists.evaluate().length && i < 4; i++) {
    for (var n = 0; n < 8; n++) {
      final all = lists.evaluate().toList();
      if (i >= all.length) break;
      final p = (all[i] as StatefulElement).state as ScrollableState;
      if (!p.position.hasContentDimensions || p.position.pixels >= p.position.maxScrollExtent) break;
      p.position.jumpTo((p.position.pixels + 300).clamp(0.0, p.position.maxScrollExtent));
      await t.pump(const Duration(milliseconds: 30));
    }
  }
}

ArenaController controllerOf(WidgetTester t) =>
    t.widget<ArenaView>(find.byType(ArenaView)).controller;

void main() {
  setUp(() async {
    // Files cached by one test belong to its clock: start fresh.
    rootBundle.clear();
    await BeyArenaDependencies.reset();
    BeyArenaDependencies.init(const BeyArenaSetup(
        environment: ArenaEnvironment.test, partsSource: fixturePartsSource));
  });

  for (final size in _sizes) {
    final name = '${size.width.round()}x${size.height.round()}';
    for (final (label, route) in const [
      ('game', BeyArenaRoutes.hub),
      ('simulator', BeyArenaRoutes.simulator),
      ('roster', BeyArenaRoutes.roster),
      ('shop', BeyArenaRoutes.shop),
      ('summon', BeyArenaRoutes.summon),
      ('stages', BeyArenaRoutes.stages),
      ('auras', BeyArenaRoutes.auras),
    ]) {
      testWidgets('$label at $name draws without errors', (t) async {
        await open(t, route, size);
        expect(t.takeException(), isNull);
        expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'still loading');
        await scrollThrough(t);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('big text on a small phone', (t) async {
    for (final r in const [BeyArenaRoutes.hub, BeyArenaRoutes.simulator]) {
      await open(t, r, const Size(360, 640), textScale: 1.6);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await scrollThrough(t);
      expect(t.takeException(), isNull, reason: r);
    }
  });

  testWidgets('the game is not the simulator: each has its own page', (t) async {
    await open(t, BeyArenaRoutes.hub, const Size(390, 844));
    expect(find.text(ArenaText.current.title), findsOneWidget);
    await scrollThrough(t);
    expect(find.text(ArenaText.current.simulator), findsNothing);
    await t.tap(find.byTooltip(ArenaText.current.howToPlay));
    await settle(t);
    expect(find.byType(HowToPlay), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('simulator: stadium, abilities switch, tabs and odds', (t) async {
    await open(t, BeyArenaRoutes.simulator, const Size(1300, 900));
    final text = ArenaText.current;
    expect(controllerOf(t).stadium.id, 'standard');
    expect(find.byType(StadiumThumb), findsNWidgets(6));
    await t.ensureVisible(find.text('Tri Breaker'));
    await t.tap(find.text('Tri Breaker'));
    await settle(t);
    expect(controllerOf(t).stadium.id, 'tri_breaker');

    await t.ensureVisible(find.text(text.abilitiesOn));
    await t.tap(find.text(text.abilitiesOn));
    await t.pump();
    await t.ensureVisible(find.text(text.start));
    await t.tap(find.text(text.start));
    await settle(t);
    expect(controllerOf(t).config.abilities, isFalse);
    expect(controllerOf(t).playing, isTrue);
    controllerOf(t).skipToEnd();
    await t.pump();
    expect(controllerOf(t).isOver, isTrue);

    for (final tab in [text.log, text.stats, text.odds]) {
      await t.tap(find.text(tab));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull, reason: tab);
    }
    await t.tap(find.text(text.oddsRun(20)));
    for (var i = 0; i < 2000 && find.text(text.oddsDone(20, 20)).evaluate().isEmpty; i++) {
      if (i < 3) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 2));
    }
    expect(find.text(text.oddsDone(20, 20)), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in const [Size(667, 340), Size(390, 844), Size(1280, 720)]) {
    testWidgets('a whole battle at ${size.width.round()}x${size.height.round()}', (t) async {
      await open(t, BeyArenaRoutes.hub, size);
      List<BeyBuild>? presets;
      Arena.parts.presets().then((p) => presets = p);
      await settle(t);
      _router.push(BeyArenaRoutes.battle,
          extra: BattleSetup(
              teamA: presets!.take(3).toList(),
              teamB: presets!.reversed.take(3).toList(),
              stadiumId: 'tri_breaker',
              seed: 5,
              onFinished: (_) async => ['+90 XP']));
      await settle(t);
      expect(t.takeException(), isNull);
      final c = controllerOf(t);
      var launches = 0;
      for (var i = 0; i < 4000 && !c.showResult; i++) {
        if (c.pendingLaunchSide == 0) {
          c.submitLaunch(0, LaunchInput(rpm: 12000 + 500.0 * launches++));
        }
        await t.pump(const Duration(milliseconds: 100));
        final e = t.takeException();
        if (e != null) fail('$e');
      }
      await settle(t);
      expect(launches, greaterThan(0));
      expect(find.text('+90 XP'), findsOneWidget);
      expect(find.textContaining('Round 1:'), findsOneWidget);
      await t.tap(find.text(ArenaText.current.again));
      await settle(t);
      expect(c.isOver, isFalse);
      expect(t.takeException(), isNull);
    });
  }
}
