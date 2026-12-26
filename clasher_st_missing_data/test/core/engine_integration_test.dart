import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:missing_data_app/core/bridge/engine_pool.dart';
import 'package:missing_data_app/core/error/failure.dart';
import 'package:missing_data_app/features/missing_data/data/datasources/engine_data_source.dart';
import 'package:missing_data_app/features/missing_data/data/repositories/missing_data_repository_impl.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/field_info.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/row.dart';
import 'package:missing_data_app/features/missing_data/domain/entities/structure.dart';
import 'package:missing_data_app/core/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Talks to the real Python engine (missing_data_tool.py serve) on a copy of the sample workbook.
/// Skipped when Python or the tools folder isn't there.
void main() {
  final toolsDir = Directory.current.parent.path;
  final python = Platform.environment['MDT_PYTHON'] ?? 'python3';
  final hasTools = File('$toolsDir/missing_data_tool.py').existsSync();

  late WorkbookEngines engines;
  late MissingDataRepositoryImpl repo;
  late String workbook;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'python': python,
      'toolsDir': toolsDir,
    });
    final settings = AppSettings(await SharedPreferences.getInstance());
    engines = WorkbookEngines();
    repo = MissingDataRepositoryImpl(EngineDataSource(engines, settings));
    final tmp = await Directory.systemTemp.createTemp('mdt');
    workbook = '${tmp.path}/beyblade_parts.xlsx';
    await File('$toolsDir/samples/beyblade_parts.xlsx').copy(workbook);
  });

  tearDownAll(() => engines.dispose());

  test(
    'open, analyse, edit, auto-fill, undo, save against the real engine',
    () async {
      final summary = (await repo.open(workbook)).valueOrNull!;
      expect(summary.sheets.map((s) => s.name), contains('Parts_X_Blades'));
      expect(summary.dirty, isFalse);

      final analysis = (await repo.analyze('Parts_X_Blades')).valueOrNull!;
      expect(analysis.total, greaterThan(0));

      final rows = (await repo.rows(
        'Parts_X_Blades',
        sort: RowSort.missing,
      )).valueOrNull!;
      expect(rows.rows, isNotEmpty);
      final first = rows.rows.first;

      final detail = (await repo.row('Parts_X_Blades', first.id)).valueOrNull!;
      expect(detail.fields, contains('mass'));

      final changed = (await repo.updateRow('Parts_X_Blades', first.id, {
        'edition': 'Edited from Flutter',
      })).valueOrNull;
      expect(changed, 1);
      final after = (await repo.row('Parts_X_Blades', first.id)).valueOrNull!;
      expect(after.values['edition'], 'Edited from Flutter');
      expect(after.updatedAt, isNotNull, reason: 'editing stamps last edited');
      expect((await repo.summary()).valueOrNull!.dirty, isTrue);

      final undone = (await repo.undo()).valueOrNull;
      expect(undone, contains('edit'));
      final reverted = (await repo.row(
        'Parts_X_Blades',
        first.id,
      )).valueOrNull!;
      expect(reverted.values['edition'], detail.values['edition']);

      expect((await repo.proposals('Parts_X_Blades')), isNotNull);
      expect((await repo.save()).fold((f) => f.message, (_) => 'ok'), 'ok');
      expect((await repo.summary()).valueOrNull!.dirty, isFalse);

      // Several cubits ask at once after an auto-fill; the bridge must queue the writes.
      final burst = await Future.wait([
        for (var i = 0; i < 12; i++)
          repo.rows('Parts_X_Blades', sort: RowSort.updated),
        repo.summary(),
        repo.analyze('Parts_X_Blades'),
      ]);
      expect(burst.every((r) => r.valueOrNull != null), isTrue);

      final bad = await repo.row('Parts_X_Blades', '99999');
      expect(bad.fold((f) => f.message, (_) => ''), contains('No row'));
    },
    skip: hasTools ? false : 'missing_data_tool.py not found next to the app',
  );

  test('columns, rows and the change log against the real engine', () async {
    await repo.open(workbook);
    const tab = 'Parts_X_Blades';

    expect(
      (await repo.addColumn(
        sheets: [tab, 'Parts_X_Bits'],
        name: 'gripFeel',
        inherit: true,
      )) is Ok,
      isTrue,
    );
    final dup = await repo.addColumn(sheets: [tab], name: 'gripFeel');
    expect(
      dup.fold((f) => f.message, (_) => ''),
      contains('already has a column'),
    );
    final cols = (await repo.columns(tab)).valueOrNull!;
    expect(cols.last.name, 'gripFeel');
    expect(cols.last.custom && cols.last.inherit, isTrue);
    final gap = (await repo.analyze(tab)).valueOrNull!.fields
        .firstWhere((f) => f.field == 'gripFeel');
    expect(gap.custom, isTrue);

    final base = (await repo.rows(tab)).valueOrNull!.rows.first.id;
    await repo.updateRow(tab, base, {'gripFeel': 'flat'});
    final id = (await repo.addRow(
      tab,
      copyFrom: base,
      mode: NewRowMode.variant,
      values: {'variantLabel': 'Gold'},
    )).valueOrNull!;
    final v = (await repo.row(tab, id)).valueOrNull!;
    expect(v.parentId, base);
    expect(
      v.values['gripFeel'],
      'flat',
      reason: 'inherited custom column copied',
    );
    expect(v.customFields, contains('gripFeel'));

    final log = (await repo.editLog()).valueOrNull!;
    expect(log.entries.first.action, 'add_row');
    expect(log.entries.first.source, 'missing_data_app');
    expect(
      log.entries.map((e) => e.action),
      containsAll(['add_column', 'set', 'add_row']),
    );
    expect(
      (await repo.editLog(query: 'add_column')).valueOrNull!.total,
      2,
      reason: 'one per tab',
    );

    // undo the row: it and its log line are gone
    await repo.undo();
    expect(
      (await repo.row(tab, id)).fold((f) => f.message, (_) => ''),
      contains('No row'),
    );
    expect((await repo.editLog()).valueOrNull!.entries.first.action, 'set');

    // saved and reopened: the column, its registry and the log survive
    await repo.save();
    await repo.open(workbook);
    expect(
      (await repo.columns(tab)).valueOrNull!
          .any((c) => c.name == 'gripFeel' && c.custom),
      isTrue,
    );
    expect((await repo.editLog()).valueOrNull!.total, 3);
    expect((await repo.summary()).valueOrNull!.customColumns, 2);
  }, skip: hasTools ? false : 'missing_data_tool.py not found next to the app');

  test('what the arena needs, and one value on many rows, against the real engine', () async {
    await repo.open(workbook);
    const tab = 'Parts_X_Blades';

    final infos = (await repo.fieldInfo(tab)).valueOrNull!;
    expect(infos['recoil']!.kind, FieldKind.rating);
    expect(infos['abilities']!.kind, FieldKind.abilities);
    expect(infos['diameterMm']!.unit, 'mm');
    final arena = (await repo.arenaInfo()).valueOrNull!;
    expect(arena.abilities.map((a) => a.id), containsAll(['harden', 'magnet']));
    expect((await repo.summary()).valueOrNull!.sheets.firstWhere((s) => s.name == tab).arenaMissing, isNotNull);
    expect(
      (await repo.analyze(tab, scope: GapScope.arena)).valueOrNull!.fields.map((f) => f.field),
      contains('recoil'),
    );

    final ids = [for (final r in (await repo.rows(tab)).valueOrNull!.rows) r.id];
    await repo.updateRow(tab, ids.first, {'recoil': '7'});
    expect((await repo.updateRows(tab, ids, {'recoil': '2.5'}, onlyEmpty: true)).valueOrNull, greaterThan(0));
    expect((await repo.row(tab, ids.first)).valueOrNull!.values['recoil'], 7);
    expect((await repo.row(tab, ids.last)).valueOrNull!.values['recoil'], 2.5);
    expect((await repo.updateRows(tab, ids, {'recoil': '99'})).fold((f) => f.message, (_) => ''), contains('between 0 and 10'));
    expect((await repo.updateRows(tab, ids, {'abilities': 'nope'})).fold((f) => f.message, (_) => ''), contains('nope'));
    await repo.undo(); // all rows at once
    expect((await repo.row(tab, ids.last)).valueOrNull!.values['recoil'], isNot(2.5));
    await repo.undo();
  }, skip: hasTools ? false : 'missing_data_tool.py not found next to the app');

  test('a session stopped without saving loses nothing: reopen offers the edits back', () async {
    final copy = '${File(workbook).parent.path}/crash.xlsx';
    await File(workbook).copy(copy);
    await repo.open(copy);
    final id = (await repo.addRow(
      'Parts_X_Blades',
      values: {'name': 'Typed before the crash'},
    )).valueOrNull!;
    await repo.updateRow('Parts_X_Blades', id, {'attack': '44'});
    await engines.bridge.stop(); // the window closes: the engine ends without saving

    final s = (await repo.open(copy))
        .valueOrNull!; // a new engine starts on the next call
    expect(s.unsavedEntries, 2);
    expect(
      (await repo.row('Parts_X_Blades', id)).fold((f) => f.message, (_) => ''),
      contains('No row'),
    );
    expect((await repo.recoverUnsaved()).valueOrNull, 2);
    final row = (await repo.row('Parts_X_Blades', id)).valueOrNull!;
    expect(row.values['name'], 'Typed before the crash');
    expect(row.values['attack'], 44);
    await repo.save();
    expect(
      (await repo.open(copy)).valueOrNull!.unsavedEntries,
      0,
      reason: 'saved: nothing left to recover',
    );
  }, skip: hasTools ? false : 'missing_data_tool.py not found next to the app');

  test('delete, recently deleted, restore, id check and renumber against the real engine', () async {
    final tmp = await Directory.systemTemp.createTemp('mdt-del');
    final wb = '${tmp.path}/beyblade_parts.xlsx';
    await File('$toolsDir/samples/beyblade_parts.xlsx').copy(wb);
    await File('$toolsDir/samples/beyblade_products.xlsx')
        .copy('${tmp.path}/beyblade_products.xlsx');
    await repo.open(wb);
    final ids = [
      for (final r in (await repo.rows('Parts_X_Blades')).valueOrNull!.rows)
        r.id,
    ];
    expect(ids, containsAll(['1', '65', '66', '72']));

    final del = (await repo.deleteRows('Parts_X_Blades', ['72'])).valueOrNull!;
    expect(del.deleted, ['72']);
    final bin = (await repo.deletedRows()).valueOrNull!;
    expect(bin.single.rowId, '72');
    expect(bin.single.hasImage, isTrue, reason: 'its picture is kept with it');

    final back = (await repo.restoreDeleted([bin.single.key])).valueOrNull!;
    expect(back.single.id, '72');
    expect((await repo.deletedRows()).valueOrNull, isEmpty);
    expect(
      (await repo.row('Parts_X_Blades', '72')).valueOrNull!.image,
      isNotNull,
      reason: 'picture restored',
    );

    final issues = (await repo.idCheck()).valueOrNull!;
    final blades = issues.firstWhere((i) => i.sheet == 'Parts_X_Blades');
    expect(blades.gapCount, greaterThan(0));

    final r = (await repo.renumber('Parts_X_Blades')).valueOrNull!;
    expect(r.pendingFiles, ['beyblade_products.xlsx']);
    final now = [
      for (final x in (await repo.rows('Parts_X_Blades')).valueOrNull!.rows)
        int.parse(x.id),
    ]..sort();
    expect(now, List.generate(now.length, (i) => i + 1));
    expect(
      (await repo.idCheck()).valueOrNull!.where(
        (i) => i.sheet == 'Parts_X_Blades',
      ),
      isEmpty,
    );

    expect(
      (await repo.undo()).valueOrNull,
      startsWith('renumber'),
      reason: 'one undo step, labelled for the app',
    );
    expect([
      for (final x in (await repo.rows('Parts_X_Blades')).valueOrNull!.rows)
        x.id,
    ], containsAll(['65', '72']));
  }, skip: hasTools ? false : 'missing_data_tool.py not found next to the app');

  test('two workbooks open at once: each engine keeps its own unsaved edits', () async {
    final tmp = await Directory.systemTemp.createTemp('mdt-multi');
    final parts = '${tmp.path}/beyblade_parts.xlsx';
    final products = '${tmp.path}/beyblade_products.xlsx';
    await File('$toolsDir/samples/beyblade_parts.xlsx').copy(parts);
    await File('$toolsDir/samples/beyblade_products.xlsx').copy(products);

    await repo.open(parts);
    final id = (await repo.addRow('Parts_X_Blades', values: {'name': 'Only in parts'})).valueOrNull!;
    expect((await repo.summary()).valueOrNull!.dirty, isTrue);

    final p = (await repo.open(products)).valueOrNull!;
    expect(p.path.replaceAll('\\', '/'), endsWith('beyblade_products.xlsx'));
    expect(p.dirty, isFalse, reason: 'the other workbook has its own engine');
    expect(engines.paths.length, greaterThanOrEqualTo(2));

    final back = (await repo.open(parts)).valueOrNull!;
    expect(back.dirty, isTrue, reason: 'switching back keeps the edit in memory, no reload');
    expect((await repo.row('Parts_X_Blades', id)).valueOrNull!.values['name'], 'Only in parts');

    await repo.close(products);
    expect(engines.isOpen(products), isFalse);
    await repo.save();
  }, skip: hasTools ? false : 'missing_data_tool.py not found next to the app');

  test('open points, the game\'s columns and moving accessories against the real engine', () async {
    final products = '${File(workbook).parent.path}/beyblade_products.xlsx';
    await File('$toolsDir/samples/beyblade_products.xlsx').copy(products);
    await repo.open(workbook);
    final infos = (await repo.fieldInfo('Parts_X_Blades')).valueOrNull!;
    expect(infos['arenaAttunements']!.kind, FieldKind.choices);
    expect(infos['arenaAttunements']!.max, 3);
    expect(infos['arenaAttunements']!.choiceLabel('fire'), 'Fire power');
    expect(infos['arenaAttunements']!.only, 'original');
    expect(infos['arenaMedal']!.only, 'variant');

    // an original with a label, and a medal it can't have
    final all = (await repo.rows('Parts_X_Blades')).valueOrNull!.rows;
    final details = [for (final r in all) (await repo.row('Parts_X_Blades', r.id)).valueOrNull!];
    final original = details.firstWhere((d) => d.parentId == null);
    expect(original.gamePicks['arenaAttunements']!.split(', '), hasLength(3));
    await repo.updateRow('Parts_X_Blades', original.id, {'variantLabel': 'Metal Coat', 'arenaMedal': '2'});
    final broken = (await repo.row('Parts_X_Blades', original.id)).valueOrNull!;
    expect(broken.points.where((p) => p.error).map((p) => p.code), containsAll(['label', 'medal']));
    expect(broken.points.firstWhere((p) => p.code == 'medal').fix, {'arenaMedal': ''});

    final points = (await repo.openPoints('Parts_X_Blades')).valueOrNull!;
    final medal = points.firstWhere((p) => p.code == 'medal');
    expect((await repo.rows('Parts_X_Blades', point: 'medal')).valueOrNull!.total, medal.rows);
    final fixes = (await repo.pointFixes('Parts_X_Blades', 'medal')).valueOrNull!;
    expect(fixes.single.replace, isTrue);
    expect((await repo.applyProposals('Parts_X_Blades', fixes)).valueOrNull, 1);
    expect((await repo.openPoints('Parts_X_Blades')).valueOrNull!.map((p) => p.code), isNot(contains('medal')));

    final extras = (await repo.pointFixes('Parts_X_Blades', 'gameExtras')).valueOrNull!;
    expect(extras, isNotEmpty);
    expect((await repo.applyProposals('Parts_X_Blades', extras)).valueOrNull, extras.length);

    final before = (await repo.open(products)).valueOrNull!;
    final id = (await repo.addRow('Accessories', values: {'name': 'String Launcher', 'accessoryType': 'Launcher'})).valueOrNull!;
    expect((await repo.summary()).valueOrNull!.sheets.firstWhere((s) => s.name == 'Accessories').movable, greaterThan(0));
    final move = (await repo.moveGear()).valueOrNull!;
    expect(move.moved['Launchers'], greaterThan(0));
    final launcher = (await repo.row('Launchers', id)).valueOrNull!;
    expect(launcher.values['name'], 'String Launcher');
    expect((await repo.fieldInfo('Launchers')).valueOrNull!['launcherType']!.kind, FieldKind.choice);
    expect((await repo.fieldInfo('Launchers')).valueOrNull!['releaseDate']!.kind, FieldKind.date);
    expect((await repo.fieldInfo('Grips')).valueOrNull!['fits']!.kind, FieldKind.choices);
    expect((await repo.undo()).valueOrNull, contains('move'));
    expect(before.sheets.map((s) => s.name), containsAll(['Launchers', 'Grips', 'Stadiums']));
  }, skip: hasTools ? false : 'tools folder not found');

  test('stock combos from both workbooks, and rows of the other one to pick', () async {
    final dir = await Directory.systemTemp.createTemp('mdt_combos');
    final parts = '${dir.path}/beyblade_parts.xlsx', products = '${dir.path}/beyblade_products.xlsx';
    await File('$toolsDir/samples/beyblade_parts.xlsx').copy(parts);
    await File('$toolsDir/samples/beyblade_products.xlsx').copy(products);
    await repo.open(parts);
    expect((await repo.fieldInfo('Parts_X_Blades')).valueOrNull!['bladerIDs']!.several, isTrue);
    const from = {'code': 'BX-01', 'edition': 'DranSword 3-60F'};
    final ratchet = (await repo.addRow('Parts_X_Ratchets', values: {'name': '3-60', ...from})).valueOrNull!;
    final bit = (await repo.addRow('Parts_X_Bits', values: {'name': 'Flat', 'baseName': 'F', ...from})).valueOrNull!;
    await repo.save();

    final summary = (await repo.open(products)).valueOrNull!;
    expect(summary.sheets.firstWhere((s) => s.name == 'StockCombos').combos, isTrue);
    await repo.deleteRows('StockCombos', ['SC1']);
    final combo = (await repo.comboProposals()).valueOrNull!.firstWhere((c) => c.productId == 'P1');
    expect(combo.name, 'DranSword 3-60F');
    expect(combo.complete, isTrue);
    expect(combo.sure, isFalse); // the only DranSword row is of another release
    expect((await repo.addCombos([combo])).valueOrNull, 1);

    final rows = (await repo.rows('StockCombos')).valueOrNull!.rows;
    final row = (await repo.row('StockCombos', rows.firstWhere((r) => r.name == combo.name).id)).valueOrNull!;
    expect('${row.values['ratchetDataID']}', ratchet);
    expect('${row.values['bitDataID']}', bit);
    expect(row.linkNames['bladeDataID'], 'DranSword');
    final info = (await repo.fieldInfo('StockCombos')).valueOrNull!['bladeDataID']!;
    expect((info.kind, info.sheet), (FieldKind.ref, 'Parts_X_Blades'));
    expect((await repo.lookup(info.sheet!, query: 'sword')).valueOrNull!.rows.single.name, 'DranSword');
    expect((await repo.undo()).valueOrNull, contains('combos'));
  }, skip: hasTools ? false : 'tools folder not found');
}
