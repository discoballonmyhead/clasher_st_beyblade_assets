import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/field_info.dart';
import 'package:missing_data_app/features/missing_data/presentation/widgets/fields/field_editor.dart';

import '../support/fake_repository.dart';
import '../support/window_sizes.dart';

/// The game's columns for originals and variants, the new kinds of fields, and the list of things to check.
void main() {
  late FakeRepository repo;
  setUp(() async => repo = await setUpStudio());

  Finder editorOf(String field, [String id = '204']) => find.byKey(ValueKey('Parts_X_Blades-$id-$field'));
  Finder inEditor(String field, Finder what) => find.descendant(of: editorOf(field), matching: what);
  Future<void> tap(WidgetTester t, Finder what) async {
    await t.tap(what);
    await t.pumpAndSettle();
  }

  Future<void> apply(WidgetTester t) => tap(t, find.textContaining(RegExp(r'^Apply \d')));

  testWidgets('attunements: three pick lists, or what the game picks', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('arenaAttunements'));
    expect(find.text('Empty: the game uses Fire power, Ice power, Storm power.'), findsOneWidget);
    expect(inEditor('arenaAttunements', find.byType(InputDecorator)), findsNWidgets(3));
    expect(editorOf('arenaMedal'), findsNothing);

    await tap(t, find.byKey(const ValueKey('arenaAttunements-0')));
    final storm = find.widgetWithText(CheckedPopupMenuItem<String>, 'Storm power');
    await t.ensureVisible(storm);
    await t.pumpAndSettle();
    await tap(t, storm);
    await tap(t, find.byKey(const ValueKey('arenaAttunements-1')));
    expect(storm, findsNothing); // what is picked already isn't offered again
    await tap(t, find.widgetWithText(CheckedPopupMenuItem<String>, 'Attack'));
    await apply(t);
    expect(repo.rowsData['204']!['arenaAttunements'], 'storm, attack');

    await tap(t, find.byKey(const ValueKey('arenaAttunements-0')));
    await tap(t, find.text('(empty)'));
    await apply(t);
    expect(repo.rowsData['204']!['arenaAttunements'], 'attack');
  });

  testWidgets('the medal is for variants, attunements for originals', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('parentPartId'));
    await t.enterText(inEditor('parentPartId', find.byType(TextField)), '65');
    await t.pumpAndSettle();
    await showInEditor(t, editorOf('arenaMedal'));
    expect(editorOf('arenaAttunements'), findsNothing);
    expect(find.text('Empty: the game counts it as 7'), findsOneWidget);
    await tap(t, find.byTooltip('Use 7'));
    await apply(t);
    expect(repo.rowsData['204']!['arenaMedal'], '7');
  });

  testWidgets('a column of the wrong kind of row shows, to be emptied', (t) async {
    repo.rowsData['204']!['arenaMedal'] = 3;
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('arenaMedal'));
    expect(find.text('Only for variants: empty it'), findsOneWidget);
  });

  testWidgets('several of a short list are chips, kept in the order of the list', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('fits'));
    await tap(t, find.byKey(const ValueKey('fits-winder')));
    await tap(t, find.byKey(const ValueKey('fits-string')));
    await apply(t);
    expect(repo.rowsData['204']!['fits'], 'string, winder');
  });

  testWidgets('a date is typed or picked', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('releaseDate'));
    await t.enterText(inEditor('releaseDate', find.byType(TextField)), '2024-02-31');
    await t.pumpAndSettle();
    expect(find.text('A date like 2024-07-13'), findsOneWidget);
    await t.enterText(inEditor('releaseDate', find.byType(TextField)), '2024-07-13');
    await t.pumpAndSettle();
    await tap(t, inEditor('releaseDate', find.byTooltip('Pick a day')));
    await tap(t, find.text('20'));
    await tap(t, find.text('OK'));
    await apply(t);
    expect(repo.rowsData['204']!['releaseDate'], '2024-07-20');
  });

  test('what is wrong with a value', () {
    String? of(FieldKind k, String v, {double? min, double? max, List<String> choices = const []}) =>
        FieldEditor.problem(FieldInfo(name: 'x', kind: k, min: min, max: max, choices: choices), v);
    expect(of(FieldKind.link, 'https://example.com/a'), isNull);
    expect(of(FieldKind.link, 'example.com'), isNotNull);
    expect(of(FieldKind.number, '-1', min: 0), 'At least 0');
    expect(of(FieldKind.number, '100000', min: 0), isNull);
    expect(of(FieldKind.choices, 'fire, fier', choices: const ['fire']), 'Not in the list: fier');
    expect(of(FieldKind.choices, 'a, b, c', max: 2, choices: const ['a', 'b', 'c']), '2 at most');
  });

  testWidgets('to check: lists its rows, fixes one in the editor or all in the dialog', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tap(t, find.byKey(const ValueKey('open-point-parent')));
    expect(find.text('1 row: Variant points at the wrong part'), findsOneWidget);
    expect(find.text('Dran Sword'), findsNothing);

    await tap(t, find.text(longName).first);
    expect(find.text('No weight'), findsNothing); // only what has to be fixed
    await tap(t, find.textContaining('Point at #65'));
    expect(find.text('Filled in below. Apply to keep it.'), findsOneWidget);
    expect(repo.rowsData['204']!['parentPartId'], isNull);
    await apply(t);
    expect(repo.rowsData['204']!['parentPartId'], '65');

    await tap(t, find.byTooltip('See 1 suggested value'));
    expect(find.textContaining('parentPartId: 76 -> 65'), findsOneWidget);
    await tap(t, find.widgetWithText(FilledButton, 'Apply 1'));
    expect(repo.rowsData['204']!['parentPartId'], 65);

    await tap(t, find.byKey(const ValueKey('open-point-parent')));
    expect(find.text('Dran Sword'), findsWidgets);
  });

  testWidgets('launchers, grips and stadiums move out of Accessories', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tap(t, find.text('Move 25'));
    expect(find.textContaining('25 to Launchers'), findsOneWidget);
    expect(find.text('Move 25'), findsNothing);
  });
}
