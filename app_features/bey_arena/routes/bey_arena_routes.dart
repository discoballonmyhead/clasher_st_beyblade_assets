import 'package:go_router/go_router.dart';

import '../presentation/pages/arena_auras_page.dart';
import '../presentation/pages/arena_battle_page.dart';
import '../presentation/pages/arena_bey_page.dart';
import '../presentation/pages/arena_hub_page.dart';
import '../presentation/pages/arena_roster_page.dart';
import '../presentation/pages/arena_shop_page.dart';
import '../presentation/pages/arena_simulator_page.dart';
import '../presentation/pages/arena_stages_page.dart';
import '../presentation/pages/arena_summon_page.dart';

/// Arena routes. Add them to the host app's router like the other
/// features: `...BeyArenaRoutes.routes`.
class BeyArenaRoutes {
  BeyArenaRoutes._();

  static const String hub = '/arena';
  static const String simulator = '/arena/simulator';

  /// Needs a [BattleSetup] as `extra` (otherwise it shows a way back).
  static const String battle = '/arena/battle';
  static const String roster = '/arena/roster';
  static const String bey = '/arena/bey/:bladeId';
  static const String shop = '/arena/shop';
  static const String summon = '/arena/summon';
  static const String stages = '/arena/stages';
  static const String auras = '/arena/auras';

  static String beyPath(String bladeId) => '/arena/bey/${Uri.encodeComponent(bladeId)}';

  static List<RouteBase> get routes => [
        GoRoute(path: hub, builder: (context, state) => const ArenaHubPage()),
        GoRoute(path: simulator, builder: (context, state) => const ArenaSimulatorPage()),
        GoRoute(path: roster, builder: (context, state) => const ArenaRosterPage()),
        GoRoute(
          path: bey,
          builder: (context, state) => ArenaBeyPage(bladeId: state.pathParameters['bladeId'] ?? ''),
        ),
        GoRoute(path: shop, builder: (context, state) => const ArenaShopPage()),
        GoRoute(path: summon, builder: (context, state) => const ArenaSummonPage()),
        GoRoute(path: stages, builder: (context, state) => const ArenaStagesPage()),
        GoRoute(path: auras, builder: (context, state) => const ArenaAurasPage()),
        GoRoute(
          path: battle,
          builder: (context, state) =>
              ArenaBattlePage(setup: state.extra is BattleSetup ? state.extra as BattleSetup : null),
        ),
      ];
}
