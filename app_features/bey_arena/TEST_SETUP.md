# Bey Arena: test project setup

As of 2026-12-09 (arena v4.2 and the test kit).

## 1. What the test project is
The test project runs only the Bey Arena, with progress saved on the device. It has no sign-in, no Supabase, no catalog sync and no network. It uses the same `lib/features/bey_arena/` folder as the main app, unchanged.

The extras come from `bey_arena_test_kit.zip`:
- a simulated parts list;
- a reader for the real bundled catalog;
- a test `main.dart`;
- a VS Code `launch.json` and env files.

**What it's good for:** matches, mechanics, balance, progression, saving, and the screens on phones, tablets and desktop.

**What it doesn't cover:** catalog sync, downloaded part images, and the main app's sign-in, theme and translations.

## 2. `lib/`
```
lib/
  main.dart                                  ← test kit
  core/
    utils/sheet_row_parsing.dart             ← copy from the main app
  features/
    bey_arena/                               ← the whole v3.4 folder, as is
      test_env/
        fixture_parts_source.dart            ← test kit (simulated parts)
        bundled_catalog_parts_source.dart    ← test kit (real parts, no Supabase)
        bundled_catalog_images.dart          ← test kit (real part pictures from assets)
        hive_arena_key_value.dart            (already in the folder)
        local_arena_store.dart               (already in the folder)
    beyblade/
      domain/
        entities/entities.dart               ← copy from the main app
        repositories/beyblade_data_repo.dart ← copy from the main app
      data/
        models/models.dart                   ← copy from the main app
```
**Why these four main-app files:**
- The arena imports the catalog types.
- `models.dart` and `sheet_row_parsing.dart` read the real catalog sheets exactly as the main app does.
- Together they only need `equatable`. The rest of `features/beyblade` stays out.

**Name the package `clasher_st`** so the copied files work without edits:
```yaml
name: clasher_st
```
The Android and iOS app ids are set elsewhere, so both apps can be installed side by side. To keep another name, change the `package:clasher_st/...` imports at the top of `beyblade_data_repo.dart` and `models.dart` to relative ones. Copy the four files again whenever the main app changes them.

**`pubspec.yaml`:**
```yaml
environment:
  sdk: ^3.5.0

dependencies:
  flutter:
    sdk: flutter
  material_ui: <same version as the main app>
  go_router: <same as the main app>
  get_it: <same as the main app>
  equatable: <same as the main app>
  hive_ce: <same as the main app, or latest>
  hive_ce_flutter: <same as the main app, or latest>
```

**What the test `main.dart` does:**
1. Reads `ARENA_PARTS` and `ARENA_STORE` from the env file passed by the launch configuration.
2. Starts Hive, unless the store is `memory`.
3. Calls `BeyArenaDependencies.init` with `ArenaEnvironment.test`, the chosen parts source and the chosen store.
4. Opens straight into the arena hub, using only `BeyArenaRoutes.routes`.

## 3. Launching from VS Code
These go in the project root:
```
.vscode/launch.json
env/arena_fixtures.json
env/arena_catalog.json
env/arena_fresh.json
```
| Configuration | Env file | `ARENA_PARTS` | `ARENA_STORE` | Use it for |
| --- | --- | --- | --- | --- |
| Arena Test (simulated parts) | `arena_fixtures.json` | `fixtures` | `hive` | Day-to-day testing; progress is kept |
| Arena Test (real catalog) | `arena_catalog.json` | `catalog` | `hive` | Real parts and stats from `assets/beyblade_data/` |
| Arena Test (fresh every launch) | `arena_fresh.json` | `fixtures` | `memory` | A new profile each run, nothing saved |
| Arena Test (real catalog, profile mode) | `arena_catalog.json` | `catalog` | `hive` | Checking frame rate on a real phone |

Each configuration looks like this:
```json
{
  "name": "Arena Test (simulated parts)",
  "type": "dart",
  "request": "launch",
  "program": "lib/main.dart",
  "flutterMode": "debug",
  "toolArgs": ["--dart-define-from-file", "env/arena_fixtures.json"]
}
```
An env file:
```json
{
  "ARENA_PARTS": "fixtures",
  "ARENA_STORE": "hive"
}
```
**Setting it up:**
1. Open the test project's root folder (the one with `pubspec.yaml`) in VS Code, not a parent folder.
2. Copy `.vscode/` and `env/` from the kit into it. If you already have a `launch.json`, add the four entries to its `configurations` list.
3. Pick the phone or emulator in the status bar, choose a configuration in Run and Debug, and press F5.
4. When switching configurations, stop the app and launch again. Hot reload and hot restart don't reread the env file.

The env files hold only these switches and no secrets, so they can be committed. Any other value falls back to `fixtures` and `hive`.

## 4. `assets/`
Copy the whole `assets/bey_arena/` folder (the v3.1 zip has the latest complete copy):

| Folder | Files | Used for |
| --- | --- | --- |
| `config/` | `progression.json`, `skill_trees.json`, `part_mechanics.json`, `stages.json` (v4.3) | rewards, prices, curves, skill trees, part keywords, stages |
| `stadiums/standard/` | `platform.svg`, `rail.svg`, `pockets.svg`, `xtreme.svg`, `decorations.svg`, `stadium.json` | the classic stadium; `twin_oval`, `tri_breaker`, `hex_citadel` and `tilt_deck` have the same files (`STADIUMS.md`) |
| `fallback/` | `attack.webp`, `defense.webp`, `stamina.webp`, `balance.webp`, `unknown.webp` | bey pictures when a part has none |
| `effects/` (v4.2) | `effects.json` and the sample sheets `spark.png`, `dust.png`, `burst_flash.png` | spawn, hit and burst effects (replace with your own art) |
| `stadiums/obstacles/` (v4.1) | the standard layers plus `barriers.svg`, `obstructions.svg`, `stadium.json` | the demo stadium with 2 barriers and a rotating sweeper; the test `main.dart` lists it |

**For real parts,** also copy these from the main app's `assets/beyblade_data/`:
- `blades.json`, `ratchets.json` and `bits.json`;
- optionally `stockCombos.json`, for preset combos.

**For real part pictures,** copy the main app's image pack into `assets/beyblade_images/`:
- The pack is `beyblade_images_<generation>.zip` on the GitHub release the main app downloads from (its `githubReleaseTag`).
- Its files are named `<sheet>-<dataId>.<ext>` (full size) and `<sheet>-<dataId>-min.<ext>` (small), e.g. `blades-12-min.webp`.
- Unzip them **flat** into `assets/beyblade_images/`, with no subfolders, because Flutter only bundles the files directly inside a listed folder.
- The `*-min` files are enough and keep the test app small. Several generations can share the folder.
- `test_env/bundled_catalog_images.dart` finds them by name, whatever the file extension.

The pubspec asset list:
```yaml
flutter:
  uses-material-design: true
  assets:
    - assets/bey_arena/stadiums/standard/
    - assets/bey_arena/stadiums/twin_oval/
    - assets/bey_arena/stadiums/tri_breaker/
    - assets/bey_arena/stadiums/hex_citadel/
    - assets/bey_arena/stadiums/tilt_deck/
    - assets/bey_arena/config/
    - assets/bey_arena/fallback/
    - assets/bey_arena/stadiums/obstacles/
    - assets/bey_arena/effects/
    - assets/beyblade_data/
    - assets/beyblade_images/
```
- Don't use a `part_mechanics.json` that still has Hells or Nether entries.
- A missing or broken `part_mechanics.json` just means no extra keywords.
- A missing `fallback/` shows a plain icon in place of the bey pictures.

## 5. Simulated or real parts
| | Simulated (`fixturePartsSource`) | Real, bundled (`bundledCatalogPartsSource`) |
| --- | --- | --- |
| Launch | Arena Test (simulated parts) | Arena Test (real catalog) |
| Parts | 13 blades (incl. Bullet Griffon, whose halves stay hidden), 8 ratchets, 9 bits, 7 stock combos | every unibody blade, ratchet and bit in the sheets; stock combos when `stockCombos.json` is there |
| Reads | the lists in `fixture_parts_source.dart` | `assets/beyblade_data/*.json`, through the main app's `models.dart` |
| Same on every device | yes | yes (the same files are in every build) |
| Images | archetype fallbacks | the image pack in `assets/beyblade_images/`, else archetype fallbacks |
| Numbers | test values, not real stats | real catalog stats |
| Ids | `blade:1`…`blade:12`, `ratchet:1`…, `bit:1`… | `blade:<dataId>`, `ratchet:<dataId>`, `bit:<dataId>` |

**The simulated set covers on purpose:**
- all four archetypes and both spin directions;
- a dual-mode bit (Operate);
- a bit with a built-in ratchet and a dynamic stat (Turbo);
- parts with and without a mass;
- stock combos, so the free team and the simulator have presets from the first launch;
- Bullet Griffon with its two halves, so the split can be tested;
- feel ratings on some parts (Dran Sword, Leon Crest, 3-60, 9-60, Rush) and tip shapes on every bit, so orbits, breakouts and unbalance differ between beys.

To change the set, edit `_blades`, `_ratchets`, `_bits` and `_stock` at the bottom of `fixture_parts_source.dart`. Keep ids unique within each kind.

**About the real parts:**
- A row that can't be read is skipped.
- A missing `blades.json`, `ratchets.json` or `bits.json` shows an error on the hub.
- To update, copy newer sheets in and launch again. Use Start over if starter beys point at parts that are gone.
- The sheets hold no pictures. Those come from the image pack (section 4); without it every bey shows its archetype picture.

## 6. Repeatable testing
The engine is deterministic: the same teams, stadium, seed and X-Dash taps always give the same match.

1. **Simulator with a fixed seed.**
   - Pick the teams, the stadium and a seed.
   - Step through tick by tick, read the log, and check each bey's numbers in the stats tab.
   - Leave the AI on for exact repeats, because your own taps change the match.
   - Put the seed in every bug report.
2. **Offline checks** (plain `dart`, no device). Copy `tool/` into the project root: `arena_*.dart` from the v3.1 zip and `progression_selftest.dart` from the v3.2 zip. Then run:
   ```
   dart run tool/arena_selftest.dart          # 44 engine checks
   dart run tool/progression_selftest.dart    # 71 progression checks
   dart run tool/arena_cli.dart 42            # one seeded match, printed as a log
   dart run tool/arena_balance.dart 20        # finish types and win rates
   ```
   These are optional. The test app runs without them, and they're never built into an app.
3. **A clean start:** use Start over in the hub, or launch **Arena Test (fresh every launch)**.
4. **A rich wallet for testers:** raise `startingWallet` in the test project's own `progression.json`, then press Start over. Never copy that file back to the main app.

**Not repeatable yet:**
- starter beys on a new profile (the seed comes from the clock);
- the CPU team and seed in the hub's Battle;
- the "Again" rematch.

A fixed-seed test option and an "unlock everything" switch would fix these. Neither exists yet.

## 7. First run and troubleshooting
**Checklist:**
- [ ] `lib/features/bey_arena/` is the v3.4 folder
- [ ] The kit's `main.dart` and both `test_env/` parts sources are in place
- [ ] The four main-app files are copied, and the package is named `clasher_st`
- [ ] `assets/bey_arena/` is copied, and its three folders are listed in `pubspec.yaml`
- [ ] For real parts: `assets/beyblade_data/` has the sheets and is listed
- [ ] `.vscode/launch.json` and `env/` are in the project root
- [ ] `flutter pub get` and `flutter analyze` report no errors
- [ ] The self-tests pass (if you copied `tool/`)
- [ ] First launch: the hub shows 3 starter beys, each with a ratchet and a bit
- [ ] Shop (with the MC exchange), Summon, a hub Battle and a stage work; XP and MC arrive on the result card
- [ ] Progress is still there after reopening the app (except in "fresh every launch")

| You see | Cause | Fix |
| --- | --- | --- |
| `Target of URI doesn't exist: package:clasher_st/...` | The package isn't named `clasher_st` | Set `name: clasher_st`, or make the imports in the copied files relative |
| `Target of URI doesn't exist: ../../beyblade/...` | Main-app files missing or in the wrong folder | Put them exactly where section 2 shows |
| "Unable to load asset" | An asset folder is missing or not listed | Copy it, list it, then stop and relaunch (hot reload doesn't load new assets) |
| Plain icons in place of bey pictures | `fallback/` isn't listed | Add `assets/bey_arena/fallback/` |
| Real parts show archetype pictures, not the real ones | No image pack in `assets/beyblade_images/`, files are in a subfolder, or the folder isn't listed | Unzip the pack flat into the folder, list it, then stop and relaunch |
| The hub shows an error with real parts | A required sheet is missing | Copy `blades.json`, `ratchets.json`, `bits.json` |
| The mode didn't change | The env file is only read at launch | Stop the app and launch the configuration again |
| `HiveError` on start | Hive wasn't started | Keep `Hive.initFlutter()` first in `main()` (the kit does this) |
| Old test progress looks wrong | A save from an older build | Start over. Pre-v3.4 saves migrate automatically, but a clean start is quickest |
| `material_ui` errors | The version differs from the main app | Use the main app's exact version |
| A seeded match plays out differently | Different teams, stadium, taps or `ArenaConfig` | Use the same build and leave the AI on |
