import '../arena_config.dart';

/// Which environment the arena runs in. The host app picks one (for example
/// from its own app constants) and passes [config] to the engine.
enum ArenaEnvironment {
  /// Invite-only test build: local data, no sign-in, no uploads.
  test,

  /// The real app with Supabase player data.
  current;

  ArenaConfig get config => switch (this) {
        ArenaEnvironment.test => testArenaConfig,
        ArenaEnvironment.current => currentArenaConfig,
      };
}

/// Test: faster X-Dash charge and shorter rounds so testers see more.
const testArenaConfig = ArenaConfig(
  xtreme: XtremeConfig(dashChargePerSec: 0.12),
  match: MatchConfig(suddenDeathAfter: 45),
);

/// Current (production) values.
const currentArenaConfig = ArenaConfig();
