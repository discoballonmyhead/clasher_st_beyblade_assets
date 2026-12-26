import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repository.dart';
import '../support/tap_action.dart';
import '../support/window_sizes.dart';

/// Stock combos put together by the engine, and picking rows of other tabs instead of typing their ids.
void main() {
  late FakeRepository repo;
  setUp(() async => repo = await setUpStudio());

  Future<void> tap(WidgetTester t, Finder what) async {
    await t.tap(what);
    await t.pumpAndSettle();
  }

  Finder box(String title) => find.ancestor(of: find.text(title), matching: find.byType(CheckboxListTile));
  bool? ticked(WidgetTester t, String title) => t.widget<CheckboxListTile>(box(title)).value;

  testWidgets('certain combos are ticked, the others are looked at first', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tap(t, find.text('Find combos'));
    expect(ticked(t, 'Starter DranSword 3-60F'), isTrue);
    expect(ticked(t, 'BrachioWhip OW5-70Nr  -  $longName Deck Set'), isFalse);
    expect(find.textContaining('assist blade: taken from another release'), findsOneWidget);
    // no blade yet: it can't be ticked, not even with the others
    expect(t.widget<CheckboxListTile>(box('Courage Dran S 6-60V')).onChanged, isNull);
    expect(find.textContaining('No blade for it'), findsOneWidget);

    await tap(t, find.text('To check 1'));
    expect(box('Starter DranSword 3-60F'), findsNothing);
    await tap(t, find.text('Tick these'));
    await tap(t, find.text('All 3'));
    await tap(t, find.text('Tick these'));
    await tap(t, find.text('Also add the parts to the box contents'));
    await tap(t, find.text('Add 2'));
    expect(repo.addedCombos.map((c) => c.productId), ['P1', 'P71']);
    expect(repo.combosWithContents, isFalse);
    expect(find.text('2 combos added - save to keep (Ctrl+Z undoes)'), findsOneWidget);
  });

  testWidgets('search by part; ticks outside the search stay', (t) async {
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tap(t, find.text('Find combos'));
    await t.enterText(find.widgetWithText(TextField, 'Search product, combo, part'), 'wheel p71');
    await t.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(2)); // the combo and the contents option
    await tap(t, find.text('Untick these'));
    expect(find.text('Add 1'), findsOneWidget);
  });

  testWidgets('bladers of a part: ticked by name, stored as ids', (t) async {
    repo.rowsData['204']!['bladerIDs'] = 'BL1';
    await startStudio(t);
    await openWorkbook(t);
    await showInEditor(t, find.byTooltip('Choose the rows'));
    await tap(t, find.byTooltip('Choose the rows'));
    expect(ticked(t, 'Ekusu Kurosu  #BL1'), isTrue);
    await tap(t, box('$longName  #BL2'));
    await tap(t, find.text('Use 2'));
    expect(find.text('Ekusu Kurosu, $longName'), findsOneWidget);
    await tap(t, find.textContaining(RegExp(r'^Apply \d')));
    expect(repo.rowsData['204']!['bladerIDs'], 'BL1, BL2');
  });

  testWidgets('the same bladers on ticked rows', (t) async {
    repo.customColumns.add('bladerIDs');
    await startStudio(t);
    await openWorkbook(t, row: null);
    await tapAction(t, 'Tick all listed');
    await tapAction(t, 'Set a value');
    await tap(t, find.byType(DropdownButtonFormField<String>));
    await tap(t, find.textContaining('(bladerIDs)').last);
    await tap(t, find.byTooltip('Find the row'));
    await tap(t, box('Ekusu Kurosu  #BL1'));
    await tap(t, find.text('Use 1'));
    expect(find.text('Ekusu Kurosu'), findsOneWidget);
  });
}
