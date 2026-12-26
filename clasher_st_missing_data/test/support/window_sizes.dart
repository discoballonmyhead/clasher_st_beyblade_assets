import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/app.dart';
import 'package:missing_data_app/core/di/service_locator.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/combo_proposal.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/field_info.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/fill_proposal.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/open_point.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/row.dart';
import 'package:missing_data_app/features/translations/domain/entities/translation_project.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_repository.dart';
import 'fake_studio_repository.dart';
import 'fake_translation_repository.dart';

/// Windows from a big monitor down to a phone-sized corner of the screen.
const windowSizes = [
  Size(1920, 1080),
  Size(1366, 768),
  Size(1180, 700),
  Size(1024, 600),
  Size(900, 1400),
  Size(800, 560),
  Size(700, 900),
  Size(560, 420),
  Size(420, 800),
  Size(360, 480),
];

const _project = TranslationProject(
  id: 'p1',
  name: 'clasher_st',
  projectDir: '/app',
  sheetPath: '/a/folder/with/a/rather/long/name/that/goes/on/ClasherSTTr.xlsx',
  exportDir: '/out',
);

const longName = 'A name that is much longer than anyone expected it to be, Limited Metal Coat: Black Edition';

/// The columns the Bey Arena reads, as the engine describes them.
const arenaInfos = {
  'type': FieldInfo(name: 'type', kind: FieldKind.choice, choices: ['attack', 'defense', 'stamina', 'balance']),
  'wbolegality': FieldInfo(name: 'wbolegality', kind: FieldKind.flag, group: FieldGroup.flags),
  'parentPartId': FieldInfo(name: 'parentPartId', group: FieldGroup.links),
  'diameterMm': FieldInfo(
    name: 'diameterMm', label: 'Diameter', kind: FieldKind.number, group: FieldGroup.arena,
    hint: 'Widest point, measured', unit: 'mm', min: 20, max: 100, essential: true),
  'recoil': FieldInfo(
    name: 'recoil', label: 'Recoil', kind: FieldKind.rating, group: FieldGroup.arena,
    hint: '0 = keeps its place after a hit, 10 = bounces far off', min: 0, max: 10, step: 0.5, essential: true),
  'abilities': FieldInfo(
    name: 'abilities', label: 'Abilities', kind: FieldKind.abilities, group: FieldGroup.arena,
    hint: 'Whacky powers in the arena, or none', essential: true),
  'splitTopDataId': FieldInfo(
    name: 'splitTopDataId', label: 'Top half', kind: FieldKind.part, group: FieldGroup.arena,
    hint: 'dataID of the top half'),
  'arenaMedal': FieldInfo(
    name: 'arenaMedal', label: 'Medal', kind: FieldKind.integer, group: FieldGroup.arena,
    hint: 'The medal that unlocks this look, from 1. Empty = the next free one', min: 1, max: 100, only: 'variant'),
  'arenaAttunements': FieldInfo(
    name: 'arenaAttunements', label: 'Attunements', kind: FieldKind.choices, group: FieldGroup.arena,
    hint: 'What the part makes stronger, up to three', max: 3, only: 'original',
    choices: ['attack', 'defense', 'stamina', 'burst', 'hp', 'launch', 'dash', 'knockback', 'fire', 'ice', 'storm'],
    choiceLabels: {'fire': 'Fire power', 'ice': 'Ice power', 'storm': 'Storm power', 'attack': 'Attack'}),
  'fits': FieldInfo(
    name: 'fits', label: 'Fits', kind: FieldKind.choices, hint: 'The launcher types it attaches to', max: 3,
    choices: ['string', 'winder', 'other']),
  'releaseDate': FieldInfo(
    name: 'releaseDate', label: 'Release date', kind: FieldKind.date, hint: 'YYYY-MM-DD'),
  'bladerIDs': FieldInfo(
    name: 'bladerIDs', label: 'Bladers', kind: FieldKind.ref, sheet: 'Bladers', several: true),
  'sourceUrl': FieldInfo(
    name: 'sourceUrl', label: 'Checked against', kind: FieldKind.link, hint: 'The page this row was checked against'),
};

/// Combos of every shape: a certain one, one to check in a set, and one without a blade.
const comboProposals = [
  ComboProposal(
    productId: 'P1', product: 'Starter DranSword 3-60F', name: 'DranSword 3-60F', raw: {'productID': 'P1'},
    parts: ['DranSword #70', '3-60 #73', 'Flat #81']),
  ComboProposal(
    productId: 'P71', product: '$longName Deck Set', name: 'BrachioWhip OW5-70Nr', raw: {'productID': 'P71'}, sure: false,
    parts: ['Brachio #6 (gold)', 'Outer #10', 'Whip #18', 'Wheel #69 (BrachioWhip OW5-70Nr)', '5-70 #303', 'Narrow #283'],
    why: ['bit: #283, #284, #285 all fit', 'assist blade: taken from another release of this combo']),
  ComboProposal(
    productId: 'P210', product: 'Courage Dran S 6-60V', name: 'Courage Dran S 6-60V', raw: {'productID': 'P210'}, sure: false,
    parts: ['6-60 #334', 'Vortex #419'], missing: ['blade']),
];

/// Open points of every shape: one with a fix on many rows, a rare one, and one that is only nice to have.
const openPoints = [
  OpenPoint(code: 'parent', title: 'Variant points at the wrong part', error: true, rows: 1, fixes: 1),
  OpenPoint(code: 'label', title: 'Variant label missing, or on an original', error: true, rows: 165, fixes: 165),
  OpenPoint(code: 'feel', title: 'No spin, weight, size or picture', rows: 157),
];

const arenaAbilities = ArenaInfo(abilities: [
  AbilityInfo(
    id: 'harden', name: 'Harden', parts: ['blade', 'bit'],
    description: 'Turns to steel when a bey comes close: heavy, hard to hurt and impossible to burst.',
    params: [
      AbilityParam(name: 'cooldown', usual: 9, min: 3, max: 60),
      AbilityParam(name: 'seconds', usual: 2.5, min: 0.5, max: 10),
      AbilityParam(name: 'range', usual: 4, min: 1, max: 15),
    ]),
  AbilityInfo(id: 'magnet', name: 'Magnet', parts: ['bit'], description: 'Pulls the others in.'),
]);

/// The app on fakes: a row with a very long name and nothing filled in, and the arena's columns.
Future<FakeRepository> setUpStudio() async {
  await sl.reset();
  SharedPreferences.setMockInitialValues({
    'toolsDir': '/tmp/tools',
    'translationProjects': jsonEncode([_project.toJson()]),
    'activeTranslationProject': _project.id,
    'recentWorkbooks': ['/a/folder/with/a/rather/long/name/$longName/beyblade_parts.xlsx'],
  });
  final repo = FakeRepository()
    ..extraFields = ['description', 'model3d', 'incompleteData']
    ..extraImageFields = ['fullBodyImage']
    ..infos = arenaInfos
    ..arena = arenaAbilities
    ..arenaPick = 'blink'
    ..points = openPoints
    ..movable = 25
    ..combos = comboProposals
    ..otherRows = const {
      'Bladers': [
        RowSummary(row: 2, id: 'BL1', name: 'Ekusu Kurosu', code: '', edition: '', updatedAt: null, missing: [], hasImage: false),
        RowSummary(row: 3, id: 'BL2', name: longName, code: '', edition: '', updatedAt: null, missing: [], hasImage: false),
      ],
    }
    ..gamePicks = {
      '204': {'arenaAttunements': 'fire, ice, storm', 'arenaMedal': '7'},
    }
    ..rowPoints = {
      '204': const [
        RowPoint(
          code: 'parent',
          message: '#76 DranSword is a variant itself',
          error: true,
          fix: {'parentPartId': '65'},
          fixLabel: 'Point at #65 Dran Sword, Limited Metal Coat: Black Edition',
        ),
        RowPoint(code: 'feel', message: 'No weight'),
      ],
    }
    ..fixes = {
      'parent': const [
        FillProposal(
          row: 204, id: '204', name: longName, field: 'parentPartId', value: 65, old: 76, replace: true,
          source: '#76 DranSword is a variant itself'),
      ],
    };
  repo.rowsData['204'] = {'name': longName, 'code': 'BX-01 LIMITED 0123456789', 'abilities': 'harden(seconds=3); nope'};
  await initDependencies(
    prefs: await SharedPreferences.getInstance(),
    repository: repo,
    studioRepository: FakeStudioRepository(),
    translationRepository: FakeTranslationRepository(),
  );
  return repo;
}

Future<void> startStudio(WidgetTester t, {double text = 1, Size size = const Size(1700, 1100)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(const MissingDataApp());
  await t.pumpAndSettle();
}

Future<void> openSection(WidgetTester t, String name) async {
  await t.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text(name)));
  await t.pumpAndSettle();
}

Future<void> openWorkbook(WidgetTester t, {String? row = longName}) async {
  await t.enterText(find.byType(TextField).first, '/tmp/beyblade_parts.xlsx');
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
  if (row == null) return;
  await t.tap(find.text(row).first);
  await t.pumpAndSettle();
}

/// Drags the window through [windowSizes], scrolling what scrolls to its end: nothing may overflow or throw.
/// The test font is about twice as wide as a real one, so this is stricter than any real window.
Future<void> expectFitsEveryWindow(WidgetTester t, String what) async {
  final errors = <String>{};
  final old = FlutterError.onError;
  for (final s in windowSizes) {
    FlutterError.onError = (d) {
      final where = RegExp(r'\S+:file:///\S+').firstMatch(d.toString())?.group(0)?.split('/').last ?? '';
      errors.add('$what at ${s.width.round()}x${s.height.round()}: ${d.exceptionAsString().split('\n').first} $where');
    };
    for (final e in find.byType(Scrollable).evaluate().toList()) {
      final p = ((e as StatefulElement).state as ScrollableState).position;
      if (p is! PageMetrics && p.hasContentDimensions) p.jumpTo(0);
    }
    t.view.physicalSize = s;
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    // step through what scrolls: a list only lays out what is near the visible part
    for (var step = 0; step < 14; step++) {
      var moved = false;
      for (final e in find.byType(Scrollable).evaluate().toList()) {
        if (!e.mounted) continue;
        final p = ((e as StatefulElement).state as ScrollableState).position;
        // tab pages have their own test
        if (p is PageMetrics || !p.hasContentDimensions || p.pixels >= p.maxScrollExtent) continue;
        p.jumpTo((p.pixels + p.viewportDimension).clamp(0, p.maxScrollExtent));
        moved = true;
      }
      if (!moved) break;
      await t.pump(const Duration(milliseconds: 20));
    }
  }
  FlutterError.onError = old;
  expect(errors, isEmpty, reason: errors.join('\n'));
}

/// Scrolls the row editor's fields until [what] shows.
Future<void> showInEditor(WidgetTester t, Finder what) async {
  final fields = find
      .descendant(of: find.byKey(const ValueKey('editor-fields')), matching: find.byType(Scrollable))
      .first;
  for (var i = 0; i < 60 && what.evaluate().isEmpty; i++) {
    await t.drag(fields, const Offset(0, -150));
    await t.pump();
  }
  await t.ensureVisible(what.first);
  await t.pumpAndSettle();
}
