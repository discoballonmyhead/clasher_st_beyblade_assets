import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/core/di/service_locator.dart';
import 'package:missing_data_app/core/settings/app_settings.dart';
import 'package:missing_data_app/features/missing_data/presentation/widgets/fields/field_editor.dart';

import '../support/fake_repository.dart';
import '../support/tap_action.dart';
import '../support/window_sizes.dart';

/// Filling in the arena's columns, and the panels around them.
void main() {
  late FakeRepository repo;
  setUp(() async => repo = await setUpStudio());

  Finder editorOf(String field, [String id = '204']) => find.byKey(ValueKey('Parts_X_Blades-$id-$field'));
  Future<void> apply(WidgetTester t) async {
    await t.tap(find.textContaining(RegExp(r'^Apply \d')));
    await t.pumpAndSettle();
  }

  testWidgets('a rating is empty until the slider moves, and 0 is not the same as empty', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('recoil'));
    final slider = find.descendant(of: editorOf('recoil'), matching: find.byType(Slider));
    expect(t.widget<Slider>(slider).label, 'empty');
    expect(find.text('Apply'), findsOneWidget);

    await t.tapAt(t.getCenter(slider));
    await t.pumpAndSettle();
    await apply(t);
    expect(repo.rowsData['204']!['recoil'], '5');

    await t.enterText(find.descendant(of: editorOf('recoil'), matching: find.byType(TextField)), '0');
    await t.pumpAndSettle();
    await apply(t);
    expect(repo.rowsData['204']!['recoil'], '0');
  });

  testWidgets('a number out of range says so', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('diameterMm'));
    await t.enterText(find.descendant(of: editorOf('diameterMm'), matching: find.byType(TextField)), '500');
    await t.pumpAndSettle();
    expect(find.text('20 to 100 mm'), findsOneWidget);
  });

  testWidgets('yes / no / empty', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, find.byKey(const ValueKey('wbolegality-Yes')));
    await t.tap(find.byKey(const ValueKey('wbolegality-Yes')));
    await t.pumpAndSettle();
    await apply(t);
    expect(repo.rowsData['204']!['wbolegality'], '1');
  });

  testWidgets('abilities: remove an unknown one, change a number, add one, none on purpose', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, find.byKey(const ValueKey('ability-1-nope')));
    expect(find.text('Not an ability the arena knows.'), findsOneWidget);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('ability-1-nope')), matching: find.byTooltip('Remove')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('harden-range')), '6');
    await t.pumpAndSettle();
    await showInEditor(t, find.text('Add ability'));
    await t.tap(find.text('Add ability'));
    await t.pumpAndSettle();
    // a blade row: abilities made for bits only show when asked for
    expect(find.widgetWithText(ListTile, 'Magnet'), findsNothing);
    await t.tap(find.text('Also those made for other parts'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, 'Magnet'));
    await t.pumpAndSettle();
    await apply(t);
    final text = '${repo.rowsData['204']!['abilities']}';
    expect(text, contains('seconds=3'));
    expect(text, contains('range=6'));
    expect(text, endsWith('; magnet'));

    await showInEditor(t, find.text('None on purpose'));
    await t.tap(find.text('None on purpose'));
    await t.pumpAndSettle();
    await apply(t);
    expect(repo.rowsData['204']!['abilities'], 'none');
  });

  testWidgets('the Bey Arena chip lists what the arena misses', (t) async {
    repo.combos = const []; // its card is for another tab, and the list would start further down
    await startStudio(t);
    await openWorkbook(t);
    expect(editorOf('diameterMm'), findsNothing); // further down
    final sidebar = find.byKey(const ValueKey('panel-sidebar'));
    expect(find.descendant(of: sidebar, matching: find.textContaining('recoil')), findsNothing);
    await t.tap(find.widgetWithText(FilterChip, 'Bey Arena'));
    await t.pumpAndSettle();
    expect(find.descendant(of: sidebar, matching: find.textContaining('recoil')), findsWidgets);
    // and its fields lead in the open row
    expect(
      t.getTopLeft(find.byKey(const ValueKey('section-arena'))).dy,
      lessThan(t.getTopLeft(find.byType(FieldEditor).first).dy),
    );
    expect(editorOf('diameterMm'), findsOneWidget);
    await t.tap(find.widgetWithText(FilterChip, 'Bey Arena'));
    await t.pumpAndSettle();
    expect(find.descendant(of: sidebar, matching: find.textContaining('recoil')), findsNothing);
  });

  testWidgets('what was typed is kept when another row is opened', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, editorOf('diameterMm'));
    await t.enterText(find.descendant(of: editorOf('diameterMm'), matching: find.byType(TextField)), '49.5');
    await t.pump();
    await t.tap(find.text('Dran Sword').first);
    await t.pumpAndSettle();
    expect(repo.rowsData['204']!['diameterMm'], '49.5');
    expect(repo.rowsData['65']!['diameterMm'], isNull);
  });

  testWidgets('one value on the ticked rows leaves filled ones alone', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tapAction(t, 'Tick all listed');
    await tapAction(t, 'Set a value');
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('type').last);
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(of: find.byKey(const ValueKey('bulk-type')), matching: find.byType(TextField)),
      'stamina',
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Set'));
    await t.pumpAndSettle();
    expect([for (final id in ['65', '203', '204']) repo.rowsData[id]!['type']], ['attack', 'stamina', 'stamina']);
    expect(repo.undoSteps, 1);
  });

  testWidgets('a panel is dragged wider, stays that way, and a double click puts it back', (t) async {
    await startStudio(t);
    await openWorkbook(t);
    final panel = find.byKey(const ValueKey('panel-editor'));
    final line = find.byKey(const ValueKey('split-editor')).evaluate().isNotEmpty
        ? find.byKey(const ValueKey('split-editor'))
        : find.byKey(const ValueKey('split-rows'));
    final before = t.getSize(panel).width;
    await t.drag(line, const Offset(-120, 0));
    await t.pumpAndSettle();
    final wide = t.getSize(panel).width;
    expect(wide, greaterThan(before + 60));
    expect(sl<AppSettings>().panelSizes('data'), isNotEmpty);

    await t.pumpWidget(const SizedBox());
    await startStudio(t);
    await openWorkbook(t);
    expect(t.getSize(panel).width, closeTo(wide, 1));

    await t.tap(line);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(line);
    await t.pumpAndSettle();
    expect(t.getSize(panel).width, closeTo(before, 1));
  });

  testWidgets('a narrow window shows one panel at a time; a picked row opens the editor', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    t.view.physicalSize = const Size(500, 900);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('narrow-1')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-fields')), findsNothing);
    await t.tap(find.text('Dran Sword').first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-fields')), findsOneWidget);
  });

  testWidgets('Alt+Down goes to the next row, F1 shows the shortcuts', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: 'Dran Sword');
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(find.textContaining('#203'), findsWidgets);
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
