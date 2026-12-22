# app_features

App features kept here so the data tools and the clasher_st app stay in step. This folder replaces the old
`flutter_integration/` folder. Each feature folder is a drop-in for `lib/features/`:

* `beyblade/`: the app's beyblade feature (your updated version: deck / combo editing, part lists, inspect sheets).
  It reads 3D models, stock combos, bladers, credits, descriptions and the six stats, and shows stats as an
  animated radar; see *Stats* below.
* `bey_arena/`: the Bey Arena, opened from the Beyblade menu as **Game** and **Simulator**. Its data: `assets/bey_arena/`.
  Set-up: `bey_arena/HOST_SETUP.md`; stadiums: `STADIUMS.md`; abilities: `ABILITIES.md`.
* `bey_testing/`: the testing feature, as you sent it (unchanged).
* `beyblade_tcg/`: the card game catalog, as you sent it (unchanged).
* `contributions/`: new. **Settings → Help complete the catalog**: people see what the catalog is missing, fill in
  what they know or send pictures, with their username and an optional credit. See *Contributions* below.

```bash
cp -r app_features/beyblade app_features/beyblade_tcg app_features/contributions app_features/bey_arena app_features/bey_testing <app>/lib/features/
cp -r app_features/assets/. <app>/assets/      # the arena's stadiums, settings and pictures
cp -r app_features/test/. <app>/test/        # optional: the tests and their fixtures
```

The beyblade feature needs nothing new outside `lib/features/beyblade` (the stat widgets use the app's existing
Holo widgets and theme), except that its menu now opens `bey_arena`. `AppConstants.trackedBeyBladeData`, the app's
Hive setup and the pubspec stay as they are. Contributions needs three small additions (below).

## What this version adds (all optional data)

| Data | Workbook | Packaged JSON | In the feature |
|---|---|---|---|
| 3D model of a part | `model3d` on every part tab | `model3dUrl`, `model3dHash` on every part row | `BeybladePart.model3dUrl`, `.model3dHash`, `.has3dModel` |
| Stock combos | `StockCombos` tab (products workbook) | `stockCombos.json` | `StockCombo` (with a `BeybladeLoadout`) |
| 3D model of a stock combo | `model3d` on `StockCombos` | `model3dUrl`, `model3dHash` | `StockCombo.model3dUrl` |
| Credits | `credits` on every data tab (parts, products, accessories, stock combos, bladers, TCG) | `credits` on every row | `credits` on parts, `Product`, `Accessory`, `StockCombo`, `Blader`; shown on detail pages |
| Bladers (who uses a part in the show) | `Bladers` tab (parts workbook) + `bladerIDs` on blades / lock chips | `bladers.json`; `bladerIDs: ["BL1", ...]` on part rows | `Blader`; `BeybladePart.bladerIds` |

### 3D models
Each model is a `.glb` file (glTF binary: one self-contained file) of up to 20 MB, served from the same CDN as the
pictures (`.../data/models/<sheet>-<id>.glb`), or any https link the data team enters. `model3dHash` changes when the
file does, so it can be used as a cache key.

"View in 3D" (`presentation/widgets/catalog_extras.dart`) opens the model in Google's Scene Viewer on Android, and the
file link elsewhere. That needs no new package; iOS Quick Look needs USDZ files, so on iOS the link just opens the
file. To show models inside the app instead, replace `open3dModel` with a viewer widget (e.g. `model_viewer_plus`)
fed with the same URL.

### Stock combos
Until now the detail page guessed a part's "stock combo" as *everything else in each box it came in*, which is wrong
for sets with more than one bey. Now:
* `stockCombos.json` has one row per bey in a product. Its part ids are a `BeybladeLoadout`, so a stock combo
  resolves (`ResolveBeybladeUseCase`), saves and shares (`toShareCode()`) like any build.
* On a **part** page, each box the part shipped in shows the declared combo it belongs to ("Assembled with" + the
  combo's other parts). Boxes without a declared combo still use the old guess ("Packed with").
* A **product** page lists its stock combos.
* Each combo has **Open in builder** (the builder route now accepts a `BeybladeLoadout` as `extra`) and **View in 3D**
  when it has a model.

Repository: `getAllStockCombos()`, `getStockCombosForProduct(productId)` and
`getStockCombosForPart(partTypeKey, dataId)`. Use cases: `GetProductDetailsUseCase.getStockCombos`,
`GetPartDetailsUseCase.getStockCombos`.

### Bladers
`Blader` has a name, an optional description and two optional pictures, each with a small copy for lists:
* the portrait: `imageUrl`, plus `minifiedImageUrl`;
* the full-body picture: `fullBodyImageUrl`, plus `minifiedFullBodyImageUrl`.

Use `avatarUrl` for a small avatar. Parts point at bladers with `bladerIds`; the data fills them on blades and lock
chips, but the field is on every part.
* Repository: `getBladersForPart(part)`, `getPartsForBlader(bladerId)` (as `(sheetKey, part)`), `getAllBladers()`,
  `getBladerById(id)`. Use cases: `GetBladersUseCase`, `GetPartDetailsUseCase.getBladers`.
* A part page shows "Used in the show by" (`BladersSection`); tapping a blader opens its full-body picture.
* Blader pictures aren't in the image packs: they load from their CDN URLs, like any network image.

### Credits
`credits` is free text (e.g. `@kai_photos; Wiki`) saying who contributed a row's data or pictures. A part, product
or accessory page shows it as a "Credits" row in the specs, and a blader's sheet shows it under the picture. Clasher
Studio adds a contributor's credit to the row when it applies a picture they sent. You can also type credits by hand
in any workbook.

## Stats: six stats, a radar everywhere

**Model** (`domain/entities/entities.dart`):
* `StatKey`: attack, defense, stamina, height, dash, burstResistance. A blank stat counts as 0; weight is `mass`.
* `StatValue`: one number, a **dynamic** pair (`25/55`, changes during the battle) or a **dual-mode** pair (`25-55`,
  two modes). `StatValue.parse` reads the packaged value; when exactly one of the row's `dynamicStat` / `twoStat`
  flags is set it decides, otherwise the delimiter does. Older spellings (`25 > 55`) still read. Shown as
  `25 › 55` (dynamic) and `25 | 55` (dual mode).
* `StatBlock`: the six values. `sum` adds parts up for a combo (pairs stay pairs: start + start, end + end);
  `firstOnly` / `secondOnly` give either number; `hasDynamic` / `hasDualMode`; `peak`.
* Parts: `stats`, `isDynamicStat`, `isDualMode` and `description`. `parseStats(row)` in models.dart is the one
  parser every part model uses. `BeybladeStatsCalculator.combine` sums parts; `contributions` gives each part's share.
  `StatSpread` is a deprecated alias of `StatValue`.

**Widgets** (`presentation/widgets/stats/`), in the Holo style (chamfer shapes, 800-weight labels, the brand
gradient as the shape's fill):
* `HoloStatRadar`: the spider graph. It grows outward from the centre axis by axis and eases to a new shape when the
  stats change (e.g. swapping a part in the builder); reduced-motion settings skip the animation. Two-number
  stats draw a second, dashed shape. It sizes itself from its constraints (96 px thumbnail to a 520 px web hero).
  Tapping an axis highlights that stat, and screen readers get every value.
* `HoloStatRows`: one bar per stat; a pair fills to its first number and outlines to its second.
  `HoloStatModeBadges`: the "Changes mid-battle" / "Two modes" pills, each explained on tap.
* `HoloStatPanel`: radar + rows in a HoloCard, side by side when it is 560 px or wider (web), stacked otherwise;
  a Both / Start / End (or Mode 1 / Mode 2) toggle for pairs; "Detailed graph" action.
* `StatGraphPage`: the graph alone, full screen (`.part` / `.combo`). For a combo it adds "What each part adds",
  with each part's small radar and its share of every stat; two columns on wide screens.
  `showComboStats` / `showPartStats`: the mini dialog (minified combo or part, compact panel, "Detailed graph").
  `ComboStatsStrip`: one line for lists.
* `StatStyle` / `StatScale`: one colour and icon per stat; the graph scales to a round number above the highest
  stat (`StatScale.fixed(100)` to compare on one footing).

**Where they are used:**
* Part page: an "About" card (the description, opens in full) and the Performance panel, replacing the bars.
* Part sheet: the description and the compact panel.
* Builder and display page: `CombinedStatsPanel`, a collapsible card with a thumbnail radar.
* Combo sheet (`showComboSheet`): the minified combo, the compact panel and "Detailed graph"; deck sheets show
  `ComboStatsStrip` for each combo.
* Stock combos (part and product pages): a "Stats" button that resolves the combo and opens the mini dialog.
* Product page: an "About this product" card; declared stock combos show their description.
* `stat_bar_row.dart` is gone. Nothing outside the feature used it or the old stat classes.

## Contributions (Settings → Help complete the catalog)

An isolated feature: its own routes, its own cubits, nothing in the catalog or the beyblade feature changes. What
people send goes to the Google Sheet in `submissions/`; you decide in Clasher Studio what gets used.

**Help complete the catalog** (`/settings/contribute`, `MissingListPage`): the list of what's missing, downloaded
from `data/_wanted.json` on the CDN (the packager writes it; kept in memory for 10 minutes). Chips filter by sheet
(Boxes and sets, Cards, Bladers ...), a switch by pictures / details, and a search box by name or code. Each entry
shows what it's missing.

**One entry** (`/settings/contribute/item`, `FillMissingPage`, `extra` = `(WantedItem, WantedSheet?)`): an input
per missing field by its type (number with its unit, date `YYYY-MM-DD`, a dropdown for choices, text), each
checked as it's typed; a picture slot for a missing picture (a blader can get a portrait or a full-body picture);
credit, note and consent. Values and the picture are sent together (one batch); only values that pass their check
are sent.

**Send something else** (`/settings/contribute/send`, `ContributePage`): the free-form page. Its search lists only
entries that are missing something, with what each one lacks (`WantedTargetSearch` over the wanted list). It falls
back to the whole catalog on the phone only when the list isn't set up or can't be loaded. People pick what the
picture is of: a part (searched by name or code), a blader (portrait or full body), a box, an
accessory, or "Other" with a note. Then they choose a picture from the gallery or camera (scaled to 1600 px and
compressed on the phone), add an optional credit and note, confirm they may share it, and send. The picture goes to
the Google Sheet / Drive web app in `submissions/` together with their **username** and user id. You review it in
Clasher Studio (Data → Submissions), and **Apply** puts it on the row with the credit. Setup: `submissions/README.md`.

**Add to the app:**
1. pubspec: `image_picker: ^1.1.2`. On iOS also add `NSPhotoLibraryUsageDescription` and `NSCameraUsageDescription`
   to Info.plist.
2. DI, after `BeybladeDependencies.init()`: `ContributionsDependencies.init(appVersion: '<version>');`
3. Router: add `...ContributionsRoutes.routes`. Settings page: add `const ContributeSettingsTile()` where it fits.

Build with `--dart-define=CONTRIBUTIONS_URL=<web app /exec URL> --dart-define=CONTRIBUTIONS_KEY=<SUBMIT_KEY>
--dart-define=CONTRIBUTIONS_WANTED_URL=https://cdn.jsdelivr.net/gh/<owner>/<repo>@main/data/_wanted.json`.
Without the first two the pages say sending isn't set up; without the last the list says it isn't set up and
offers only "Send something else".

**Username:** `SupabaseContributorIdentity` sends the first of these set in the signed-in user's metadata:
`username`, `user_name`, `preferred_username`, `display_name`, `full_name`, `name`. If none is set, it sends the part
of the email before the @. Signed out, the page asks the person to sign in. If usernames live in a profiles table,
register your own `ContributorIdentity` before `ContributionsDependencies.init()`, or pass `lookup:`. Registered
`ContributionsConfig` / `ContributorIdentity` instances are kept.

**Credit:** optional and up to 120 characters. Empty means the username is the credit.

**How it's built:**
* `domain/`: entities, interfaces and `SubmitContributionUseCase`. The use case checks what the server checks, so
  problems show before uploading.
* `data/`:
  * `AppsScriptContributionsRepository` sends JSON as text/plain (no CORS preflight on web) and reads Apps Script's
    302 answer with a GET;
  * `HttpWantedSource` downloads and parses `_wanted.json` (`parseWanted` skips broken entries);
  * also the Supabase identity, the catalog search and the image_picker picker.
* `presentation/`: `MissingListCubit` / `MissingListPage`, `FillMissingCubit` / `FillMissingPage`, `ContributeCubit`
  / `ContributePage` and `ContributeSettingsTile`, built from plain Material widgets. Restyle them with the Holo
  components and TrTokens texts as you like.
* `ContributePictureButton` ("Add a picture", or "Send a better picture") is on the part, box and accessory pages. It
  opens the `/send` route with a `ContributionTarget` as `extra`, so the page starts on that entry. The blader pop-up
  passes `(ContributionTarget, ContributionKind)`, to start on the portrait or the full-body picture. It uses the
  app's `HoloActionButton` (`core/widgets/holow_components.dart`).

## How the data gets in
* `catalog.zip` (download) and the bundled assets carry `stockCombos.json` and `bladers.json` when the catalog has
  them. They're listed in `kBeybladeExtraSheets` (`data/isolates/parsed_results.dart`) and are never required, so an
  older release or bundle still applies (with no combos or bladers).
* `parseMetadataSheets` puts them in `ParsedFullBundle.stockCombos` / `.bladers`.
* `applyCatalogSheets` stores them with each catalog apply, replacing the previous ones.
* They're stored in the feature's own Hive box, `beyblade_catalog_extras` (`HiveBeybladeExtrasLocalDataSource`, opened
  on first use), so no new box has to be registered in the app.
* A row the model can't read is skipped and logged; it never blocks a catalog.
* Bundled catalog: `build_release.py --app-assets <dir>` writes `stockCombos.json` and `bladers.json` next to the other
  sheets. Make sure the app's pubspec asset entry covers them: a folder entry does, an entry per file needs two more
  lines.

## Changed files
* `domain/entities/entities.dart`: the 3D model and `bladerIds` on `BeybladePart`; new `StockCombo` and `Blader`.
* `data/models/models.dart`: parse them (`parseIdList` takes a JSON list or a comma-separated string);
  `StockComboModel`, `BladerModel`.
* `data/isolates/parsed_results.dart`, `beyblade_bundle_parser.dart`: the optional sheets.
* `data/dsrces/beyblade_cat_remdsrc.dart`: keeps the optional sheets when it downloads `catalog.zip`.
* `data/dsrces/beyblade_ldsrc.dart`: loads them from the bundle when present.
* `data/dsrces/beyblade_extras_ldsrc.dart` (new): their store.
* `data/repositories/bey_data_repo_impl.dart`, `domain/repositories/beyblade_data_repo.dart`: store and look them up.
  Any other `BeybladeDataRepo` implementation (e.g. a test fake) needs the 7 new methods.
* `domain/usecases/usecases.dart`, `di/beyblade_dependencies.dart`: use cases and registrations.
* `presentation/widgets/catalog_extras.dart` (new): View in 3D, stock combo actions, bladers.
* `presentation/pages/detail_page.dart`: the sections above. The page's own `StockCombo` class became `ShippedIn`,
  since `StockCombo` is now the domain entity.
* `b_routes/beyblade_routes.dart`: the builder accepts a starting loadout.

## Checked
* `test/stats_test.dart` (13 tests) covers:
  * every stat spelling and the flags, on real catalog rows (ScorpioSpear `25 > 55`, HellsNether `50 - 70`,
    Turbo's dual-mode bit) in `test/fixtures/stats/`;
  * combo sums and the scale;
  * the radar (animation, semantics, axis taps), the panel (toggle, wide layout), the mini dialog and the graph
    page.

  It ran with the real Holo widget files from the app, plus stand-ins for `app_theme.dart` and the translation
  helpers. The feature's domain and data layers compile there without errors. The presentation files add no
  analyzer errors compared with the uploaded version; their only errors are imports of app features that aren't
  in this repo.
* `test/contributions_test.dart` (10 tests) covers:
  * the client: the request body, the redirect, the username as the default credit, errors;
  * the checks before sending;
  * the page end to end with fakes: part, blader full body, signed out, a server refusal.
* `test/missing_data_test.dart` (16 tests) covers:
  * the packager's real `_wanted.json` for `samples/` (in `test/fixtures/`), broken entries, field checks by type;
  * the HTTP source (cached until a refresh, readable errors);
  * the free-form search showing only entries with gaps, and its fallback;
  * the list filters, the per-entry form (values alone, values with a picture, full-body pictures, what blocks
    sending) and what the client sends;
  * both pages with fakes.
* `test/contributions_e2e_test.dart` sends pictures and a batch of values over real HTTP to the web app; it ran
  against the local server, and Studio's e2e test read them back.
* `test/catalog_extras_test.dart` runs the packager's real output for `samples/` (in `test/fixtures/`) through the
  parser, the models, the store and the repository. It ran against a stand-in package with stubs for the app parts
  that aren't in this folder.
* `domain/` and `data/` compile there without errors.
* The presentation files can't compile outside the app (other features, translations, Holo widgets). The analyzer
  reports no errors in them beyond the ones the original files already had there, and the new widget file compiles
  against stand-ins with the Holo widget signatures the feature already uses.
