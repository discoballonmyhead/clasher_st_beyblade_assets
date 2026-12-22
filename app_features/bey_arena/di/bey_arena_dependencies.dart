import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';

import '../../beyblade/domain/repositories/beyblade_data_repo.dart';
import '../data/arena_effects.dart';
import '../data/arena_images.dart';
import '../data/arena_parts_source.dart';
import '../data/arena_profile_store.dart';
import '../data/mechanics_loader.dart';
import '../data/progression_loader.dart';
import '../data/stadium_repository.dart';
import '../engine/config/arena_config.dart';
import '../engine/config/env/arena_env.dart';
import '../engine/mechanics/builtin_keywords.dart';
import '../presentation/controller/arena_progress.dart';
import '../progression/stage_catalog.dart';

/// What a host app tells the arena. Everything has a default, so
/// `BeyArenaDependencies.init()` alone works in the main app.
class BeyArenaSetup {
  const BeyArenaSetup({
    this.environment = ArenaEnvironment.current,
    this.config,
    this.stadiumIds = defaultStadiums,
    this.partsSource,
    this.profileStore,
    this.spRewards,
    this.imageResolver = defaultArenaImageResolver,
    this.bundle,
    this.playerId,
    this.effectsPath = 'assets/bey_arena/effects/effects.json',
  });

  /// test (local data, no uploads) or current (the real app).
  final ArenaEnvironment environment;

  /// Overrides the environment's config (for example from app constants).
  final ArenaConfig? config;

  /// The stadiums that come with the arena.
  static const defaultStadiums = [
    'standard',
    'twin_oval',
    'tri_breaker',
    'hex_citadel',
    'tilt_deck',
    'obstacles',
  ];

  /// Folders under assets/bey_arena/stadiums/. One without a platform.svg
  /// (not added to the pubspec) is left out.
  final List<String> stadiumIds;

  /// Defaults to the beyblade catalog (BeybladeDataRepo) when registered.
  final ArenaPartsSource Function(GetIt sl)? partsSource;

  /// Defaults to an in-memory store. The test app passes its local store,
  /// the main app its Supabase store.
  final ArenaProfileStore Function(GetIt sl)? profileStore;

  /// v5: skill point amounts per result from the server, e.g. the host
  /// calls the `arena_sp_rewards` RPC (sql/160). Null = progression.json.
  final Future<Map<String, int>> Function(GetIt sl)? spRewards;

  final ArenaImageResolver imageResolver;

  /// Defaults to rootBundle.
  final AssetBundle? bundle;

  /// Who owns the game progress (defaults to 'local'). The main app passes
  /// the signed-in user id.
  final String Function(GetIt sl)? playerId;

  /// Your sprite-sheet effects (spawn, hits, burst). A missing file means
  /// built-in effects only.
  final String effectsPath;
}

/// Settings every arena screen reads.
class ArenaSettings {
  const ArenaSettings({
    required this.environment,
    required this.config,
    required this.imageResolver,
  });

  final ArenaEnvironment environment;
  final ArenaConfig config;
  final ArenaImageResolver imageResolver;

  bool get isTest => environment == ArenaEnvironment.test;
}

/// Registers the arena in GetIt, like the app's other features:
///
/// ```dart
/// BeybladeDependencies.init();
/// BeyArenaDependencies.init(); // after the catalog
/// ```
/// Safe to call twice (the second call does nothing).
class BeyArenaDependencies {
  const BeyArenaDependencies._();

  static void init([BeyArenaSetup setup = const BeyArenaSetup()]) {
    final sl = GetIt.instance;
    if (sl.isRegistered<ArenaSettings>()) return;
    registerBuiltinKeywords();
    final bundle = setup.bundle ?? rootBundle;

    sl.registerSingleton<ArenaSettings>(ArenaSettings(
      environment: setup.environment,
      config: setup.config ?? setup.environment.config,
      imageResolver: setup.imageResolver,
    ));
    sl.registerLazySingleton<MechanicsLoader>(() => MechanicsLoader(bundle));
    sl.registerLazySingleton<EffectsRepository>(
        () => EffectsRepository(bundle, path: setup.effectsPath));
    sl.registerLazySingleton<StadiumRepository>(
        () => StadiumRepository(bundle, ids: setup.stadiumIds));
    sl.registerLazySingleton<ArenaPartsSource>(() {
      final custom = setup.partsSource;
      if (custom != null) return custom(sl);
      if (sl.isRegistered<BeybladeDataRepo>()) {
        return CatalogPartsSource(
            sl<BeybladeDataRepo>(), sl<MechanicsLoader>());
      }
      return StaticPartsSource(const [], const [], const []);
    });
    sl.registerLazySingleton<ArenaProfileStore>(
        () => setup.profileStore?.call(sl) ?? MemoryProfileStore());
    sl.registerLazySingleton<ProgressionLoader>(
        () => ProgressionLoader(bundle));
    sl.registerLazySingleton<ArenaProgress>(() => ArenaProgress(
          store: sl<ArenaProfileStore>(),
          parts: sl<ArenaPartsSource>(),
          loader: sl<ProgressionLoader>(),
          playerId: setup.playerId?.call(sl) ?? 'local',
          spRewards: setup.spRewards == null ? null : () => setup.spRewards!(sl),
        ));
  }

  /// Removes the arena's registrations (tests, hot restarts in the test app).
  static Future<void> reset() async {
    final sl = GetIt.instance;
    for (final remove in <Future<void> Function()>[
      () async {
        if (sl.isRegistered<ArenaProgress>())
          await sl.unregister<ArenaProgress>();
      },
      () async {
        if (sl.isRegistered<ProgressionLoader>())
          await sl.unregister<ProgressionLoader>();
      },
      () async {
        if (sl.isRegistered<ArenaProfileStore>())
          await sl.unregister<ArenaProfileStore>();
      },
      () async {
        if (sl.isRegistered<ArenaPartsSource>())
          await sl.unregister<ArenaPartsSource>();
      },
      () async {
        if (sl.isRegistered<StadiumRepository>())
          await sl.unregister<StadiumRepository>();
      },
      () async {
        if (sl.isRegistered<MechanicsLoader>())
          await sl.unregister<MechanicsLoader>();
      },
      () async {
        if (sl.isRegistered<EffectsRepository>())
          await sl.unregister<EffectsRepository>();
      },
      () async {
        if (sl.isRegistered<ArenaSettings>())
          await sl.unregister<ArenaSettings>();
      },
    ]) {
      await remove();
    }
  }
}

/// Short access for arena widgets.
abstract final class Arena {
  static GetIt get _sl => GetIt.instance;
  static ArenaSettings get settings => _sl<ArenaSettings>();
  static ArenaConfig get config => settings.config;
  static ArenaPartsSource get parts => _sl<ArenaPartsSource>();
  static StadiumRepository get stadiums => _sl<StadiumRepository>();
  static ArenaProfileStore get profile => _sl<ArenaProfileStore>();
  static ArenaProgress get progress => _sl<ArenaProgress>();

  /// stages.json (no stages when the file is missing).
  static Future<StageCatalog> stages() => _sl<ProgressionLoader>().loadStages();

  /// Sprite-sheet effects; empty when none are set up.
  static Future<ArenaEffects> effects() => _sl.isRegistered<EffectsRepository>()
      ? _sl<EffectsRepository>().load()
      : Future.value(ArenaEffects.empty);
  static bool get isReady => _sl.isRegistered<ArenaSettings>();
}
