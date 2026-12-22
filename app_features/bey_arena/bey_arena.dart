/// Bey Arena feature: what a host app imports.
///
/// ```dart
/// // DI, after the beyblade catalog:
/// BeyArenaDependencies.init();                       // main app
/// BeyArenaDependencies.init(BeyArenaSetup(           // test app
///   environment: ArenaEnvironment.test,
///   profileStore: (_) => LocalArenaStore(HiveArenaKeyValue()),
/// ));                                                 // (test_env/ files)
///
/// // Router:
/// ...BeyArenaRoutes.routes,
///
/// // Open it:
/// context.push(BeyArenaRoutes.hub);
/// ```
library;

export 'data/arena_effects.dart';
export 'data/arena_images.dart';
export 'data/arena_parts_source.dart';
export 'data/arena_profile_store.dart';
export 'data/stadium_repository.dart';
export 'di/bey_arena_dependencies.dart';
export 'engine/config/arena_config.dart';
export 'engine/config/env/arena_env.dart';
export 'data/progression_loader.dart';
export 'presentation/arena_text.dart';
export 'presentation/controller/arena_progress.dart';
export 'presentation/pages/arena_battle_page.dart' show BattleSetup;
export 'progression/bey_arena_progression.dart';
export 'routes/bey_arena_routes.dart';
