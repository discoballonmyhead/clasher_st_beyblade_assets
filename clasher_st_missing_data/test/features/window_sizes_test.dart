import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/features/translations/presentation/pages/translations_page.dart';

import '../support/tap_action.dart';
import '../support/window_sizes.dart';

/// Every screen in every window size, with normal and with large text.
void main() {
  setUp(setUpStudio);

  for (final text in [1.0, 1.5]) {
    group('text x$text', () {
      testWidgets('start page', (t) async {
        await startStudio(t, text: text);
        await expectFitsEveryWindow(t, 'home');
      });
      testWidgets('workbook with a row open, every panel of the narrow window', (t) async {
        await startStudio(t, text: text);
        await openWorkbook(t);
        await expectFitsEveryWindow(t, 'workbook');
        for (var i = 0; i < 3; i++) {
          t.view.physicalSize = const Size(420, 800);
          await t.pumpAndSettle();
          await t.tap(find.byKey(ValueKey('narrow-$i')));
          await t.pumpAndSettle();
          await expectFitsEveryWindow(t, 'workbook, narrow panel $i');
        }
      });
      testWidgets('workbook, ticked rows', (t) async {
        await startStudio(t, text: text);
        await openWorkbook(t, row: null);
        await tapAction(t, 'Tick all listed');
        t.view.physicalSize = const Size(420, 800);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('narrow-1')));
        await expectFitsEveryWindow(t, 'workbook ticked');
      });
      for (var tab = 0; tab < TranslationsPage.tabs.length; tab++) {
        testWidgets('translations: ${TranslationsPage.tabs[tab]}', (t) async {
          await startStudio(t, text: text);
          await openSection(t, 'Translations');
          await t.tap(find.byType(Tab).at(tab));
          await t.pumpAndSettle();
          if (tab == 1 && find.byType(ListTile).evaluate().isNotEmpty) {
            await t.tap(find.byType(ListTile).first);
            await t.pumpAndSettle();
          }
          await expectFitsEveryWindow(t, 'translations ${TranslationsPage.tabs[tab]}');
        });
      }
      for (final tab in ['Data release', 'Translations release', 'Packaging', 'History']) {
        testWidgets('publish: $tab', (t) async {
          await startStudio(t, text: text);
          await openSection(t, 'Publish');
          await t.tap(find.widgetWithText(Tab, tab));
          await t.pumpAndSettle();
          await expectFitsEveryWindow(t, 'publish $tab');
        });
      }
      for (var tab = 0; tab < 4; tab++) {
        testWidgets('scrapers: tab $tab', (t) async {
          await startStudio(t, text: text);
          await openSection(t, 'Scrapers');
          expect(find.byType(Tab), findsNWidgets(4));
          await t.tap(find.byType(Tab).at(tab));
          await t.pumpAndSettle();
          await expectFitsEveryWindow(t, 'scrapers $tab');
        });
      }
      testWidgets('settings', (t) async {
        await startStudio(t, text: text);
        await openSection(t, 'Settings');
        await expectFitsEveryWindow(t, 'settings');
      });
    });
  }
}
