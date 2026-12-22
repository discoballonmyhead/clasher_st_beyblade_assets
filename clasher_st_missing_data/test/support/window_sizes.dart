import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/app.dart';
import 'package:missing_data_app/core/di/service_locator.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/field_info.dart';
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
};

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
    ..arenaPick = 'blink';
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
