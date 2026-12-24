import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/tap_action.dart';
import '../support/window_sizes.dart';

/// Every dialog in every window size, with normal and with large text.
void main() {
  setUp(setUpStudio);

  void expectDialog() => expect(find.byWidgetPredicate((w) => w is Dialog || w is AlertDialog), findsWidgets);

  for (final text in [1.0, 1.5]) {
    group('text x$text', () {
      for (final name in const [
        'Auto-fill',
        'Fill from wiki',
        'Add column',
        'Change log',
        'Recently edited',
        'Recently deleted',
        'Submissions (sent from the app)',
        'Shortcuts (F1)',
        'New row',
      ]) {
        testWidgets(name, (t) async {
          await startStudio(t, text: text);
          await openWorkbook(t);
          await tapAction(t, name);
          expectDialog();
          await expectFitsEveryWindow(t, name);
        });
      }
      testWidgets('set a value on ticked rows', (t) async {
        await startStudio(t, text: text);
        await openWorkbook(t, row: null);
        await tapAction(t, 'Tick all listed');
        await tapAction(t, 'Set a value');
        expectDialog();
        await expectFitsEveryWindow(t, 'bulk');
      });
      for (final (label, open) in <(String, Future<void> Function(WidgetTester))>[
        ('delete a row', (t) => rowAction(t, 'Delete row')),
        ('add an ability', (t) => _inEditor(t, find.text('Add ability'))),
        ('fix open points', (t) async {
          await t.ensureVisible(find.byTooltip('See 1 suggested value'));
          await t.pumpAndSettle();
          await t.tap(find.byTooltip('See 1 suggested value'));
          await t.pumpAndSettle();
        }),
        ('find combos', (t) async {
          await t.ensureVisible(find.text('Find combos'));
          await t.tap(find.text('Find combos'));
          await t.pumpAndSettle();
        }),
        ('pick bladers', (t) => _inEditor(t, find.byTooltip('Choose the rows'))),
        ('pick a part', (t) => _inEditor(t, find.byTooltip('Find the row'))),
      ]) {
        testWidgets(label, (t) async {
          await startStudio(t, text: text);
          await openWorkbook(t);
          await open(t);
          expectDialog();
          await expectFitsEveryWindow(t, label);
        });
      }
      testWidgets('edit hobbies', (t) async {
        await startStudio(t, text: text);
        await t.ensureVisible(find.text('Edit hobbies'));
        await t.tap(find.text('Edit hobbies'));
        await t.pumpAndSettle();
        expectDialog();
        await expectFitsEveryWindow(t, 'hobbies');
      });
      testWidgets('add an app', (t) async {
        await startStudio(t, text: text);
        await openSection(t, 'Translations');
        await t.tap(find.byTooltip('Add an app'));
        await t.pumpAndSettle();
        expectDialog();
        await expectFitsEveryWindow(t, 'project');
      });
      testWidgets('add a language', (t) async {
        await startStudio(t, text: text);
        await openSection(t, 'Translations');
        await t.tap(find.byType(Tab).at(3));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Add a language'));
        await t.tap(find.text('Add a language'));
        await t.pumpAndSettle();
        expectDialog();
        await expectFitsEveryWindow(t, 'language');
      });
    });
  }
}

/// Scrolls the row editor to [what] and taps it.
Future<void> _inEditor(WidgetTester t, Finder what) async {
  await showInEditor(t, what);
  await t.tap(what.first);
  await t.pumpAndSettle();
}
