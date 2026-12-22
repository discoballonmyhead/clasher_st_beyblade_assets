import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs an action of a bar that folds: by its label, else its icon, else from the "More" menu.
Future<void> tapAction(WidgetTester t, String name) async {
  Finder found() {
    final text = find.text(name);
    return text.evaluate().isNotEmpty ? text : find.byTooltip(name);
  }

  if (found().evaluate().isEmpty) {
    for (final e in find.byTooltip('More').evaluate().toList()) {
      await t.tap(find.byWidget(e.widget));
      await t.pumpAndSettle();
      if (found().evaluate().isNotEmpty) break;
      await t.tapAt(const Offset(2, 2)); // the other bar's menu: close it
      await t.pumpAndSettle();
    }
  }
  await t.tap(found().last);
  await t.pumpAndSettle();
}

/// Runs one of the row editor's "Row" actions.
Future<void> rowAction(WidgetTester t, String name) async {
  await t.tap(find.byTooltip('Row actions'));
  await t.pumpAndSettle();
  await t.tap(find.text(name));
  await t.pumpAndSettle();
}
