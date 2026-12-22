import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/services/data_change_notifier.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../../core/widgets/layout.dart';
import '../../../../core/widgets/split_panels.dart';
import '../../domain/entities/workbook.dart';
import '../cubits/field_catalog/field_catalog_cubit.dart';
import '../cubits/id_check/id_check_cubit.dart';
import '../cubits/row_editor/row_editor_cubit.dart';
import '../cubits/row_editor/row_editor_state.dart';
import '../cubits/sheet/sheet_cubit.dart';
import '../cubits/sheet/sheet_state.dart';
import '../cubits/wiki/wiki_cubit.dart';
import '../cubits/wiki/wiki_state.dart';
import '../cubits/workbook/workbook_cubit.dart';
import '../cubits/workbook/workbook_state.dart';
import '../cubits/workspace/data_workspace_cubit.dart';
import '../widgets/add_column_dialog.dart';
import '../widgets/data_bar.dart';
import '../widgets/autofill_dialog.dart';
import '../widgets/edit_log_dialog.dart';
import '../widgets/formatting.dart';
import '../widgets/id_check_prompt.dart';
import '../widgets/log_panel.dart';
import '../widgets/recent_edits_dialog.dart';
import '../widgets/recycle_bin_dialog.dart';
import '../widgets/row_editor_panel.dart';
import '../widgets/rows_panel.dart';
import '../widgets/sheet_sidebar.dart';
import '../widgets/shortcuts_dialog.dart';
import '../../../submissions/presentation/submissions_dialog.dart';

/// Tabs + missing per field | rows | row editor, with the log below.
class WorkbookPage extends StatefulWidget {
  const WorkbookPage({super.key});

  @override
  State<WorkbookPage> createState() => _WorkbookPageState();
}

class _WorkbookPageState extends State<WorkbookPage> {
  final _searchFocus = FocusNode();

  /// The panel shown when the window is too narrow for all three.
  int _narrow = 0;
  late bool _showSidebar = sl<AppSettings>().isOpen('data.sidebar');
  late bool _showEditor = sl<AppSettings>().isOpen('data.editor');

  void _toggleSidebar() {
    setState(() => _showSidebar = !_showSidebar);
    sl<AppSettings>().setOpen('data.sidebar', _showSidebar);
  }

  void _toggleEditor() {
    setState(() => _showEditor = !_showEditor);
    sl<AppSettings>().setOpen('data.editor', _showEditor);
  }

  void _search() {
    if (_narrow != 1) setState(() => _narrow = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  StreamSubscription<DataChange>? _changesSub;
  StreamSubscription<DataChange>? _openedSub;
  bool _askingIds = false;
  bool _checkAgain = false;

  /// Asks about every tab whose ids don't run 1..N (one at a time; "not now" lasts until its ids change).
  Future<void> _checkIds() async {
    if (_askingIds) {
      _checkAgain = true;
      return;
    }
    _askingIds = true;
    try {
      final ids = sl<IdCheckCubit>();
      await ids.check();
      for (final issue in [...ids.state.pending]) {
        if (!mounted) return;
        if (!issue.canRenumber) {
          _snack(
            '${issue.sheet}: ${issue.nonNumeric} id(s) aren\'t numbers - fix them to renumber this tab',
          );
          ids.snooze(issue);
          continue;
        }
        if (await askAboutIds(context, issue) == IdChoice.renumber) {
          await ids.renumber(issue);
          final s = ids.state;
          if (s.error != null || s.message != null) {
            _snack(s.error ?? s.message!);
          }
        } else {
          ids.snooze(issue);
        }
      }
    } finally {
      _askingIds = false;
    }
    if (_checkAgain && mounted) {
      _checkAgain = false;
      await _checkIds();
    }
  }

  @override
  void initState() {
    super.initState();
    final sheets =
        context.read<WorkbookCubit>().state.summary?.sheets ?? const [];
    final sheetCubit = context.read<SheetCubit>();
    final ws = context.read<DataWorkspaceCubit>();
    if (sheetCubit.state.generation != ws.state.generation) sheetCubit.setGeneration(ws.state.generation);
    final summaryNow = context.read<WorkbookCubit>().state.summary;
    if (summaryNow != null) ws.followWorkbook(summaryNow.path);
    if (sheetCubit.state.sheet == null && sheets.isNotEmpty) {
      final visible = [for (final x in sheets) if (x.belongsTo(ws.state.generation)) x.name];
      sheetCubit.selectSheet(visible.firstOrNull ?? sheets.first.name);
    }
    // the listeners below only hear about later changes
    if (sheetCubit.state.sheet != null) context.read<FieldCatalogCubit>().need(sheetCubit.state.sheet!);
    // Columns a newer schema defines (e.g. simpleRatchet) were added on open: say so once the page is up.
    final summary = context.read<WorkbookCubit>().state.summary;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if ((summary?.unsavedEntries ?? 0) > 0) await _offerRecovery(summary!);
      await _checkIds(); // after the recovery, so it sees the recovered rows
    });
    // Rows added, deleted, restored or renumbered: check again that ids run 1..N.
    _changesSub = sl<DataChangeNotifier>().stream
        .where(
          (c) => c == DataChange.structureChanged || c == DataChange.idsChanged,
        )
        .listen((_) => _checkIds());
    // Another workbook became current (a tab, a hobby). Listened to here, after the sheet cubit (read above) has
    // reset itself for the same event, so the tab picked below isn't wiped by that reset.
    _openedSub = sl<DataChangeNotifier>().stream
        .where((c) => c == DataChange.workbookOpened)
        .listen((_) {
          if (mounted) _onWorkbookChanged(context.read<WorkbookCubit>().state);
        });
    final added = summary?.addedColumns ?? const [];
    if (added.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _snack(
            'New columns added to this workbook: ${added.join(', ')} - save to keep',
          );
        }
      });
    }
  }

  Future<void> _offerRecovery(WorkbookSummary s) async {
    if (!mounted) return;
    final wb = context.read<WorkbookCubit>();
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Recover unsaved changes?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            '${s.unsavedEntries} change(s) made in this workbook were never saved - the app was closed '
            'or stopped${s.unsavedLast != null ? ' (last one ${formatWhen(s.unsavedLast)})' : ''}. They are kept '
            'in a recovery file next to the workbook.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'later'),
            child: const Text('Ask me next time'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'discard'),
            child: const Text('Discard them'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'recover'),
            child: const Text('Recover'),
          ),
        ],
      ),
    );
    if (choice == 'recover') await wb.recoverUnsaved();
    if (choice == 'discard') await wb.discardUnsaved();
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _openedSub?.cancel();
    _searchFocus.dispose();
    super.dispose();
  }

  void _snack(String text, {bool error = false}) {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: error ? cs.error : null,
          duration: Duration(seconds: error ? 6 : 3),
        ),
      );
  }

  Future<void> _autofill() async {
    final sheet = context.read<SheetCubit>().state.sheet;
    if (sheet == null) return;
    final info = context.read<WorkbookCubit>().state.summary?.sheets.where((s) => s.name == sheet).firstOrNull;
    final n = await showAutofillDialog(context, sheet, arena: info?.arenaMissing != null);
    if (n != null && mounted) {
      _snack('Auto-fill: $n cells filled - save to keep (Ctrl+Z undoes)');
    }
  }

  Future<void> _wiki() async {
    final st = context.read<SheetCubit>().state;
    final ids = st.selected.isNotEmpty
        ? st.selected.toList()
        : [if (st.focusedId != null) st.focusedId!];
    if (st.sheet == null || ids.isEmpty) {
      _snack('Tick rows (or click one) first');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Fill from wiki'),
        content: Text(
          'Re-read the wiki pages of ${ids.length} row(s)? Only empty cells are filled. '
          'The workbook is saved first; requests go one at a time (safe for your IP).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Start'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await context.read<WikiCubit>().start(st.sheet!, ids);
    }
  }

  Future<void> _recent() async {
    final e = await showRecentEditsDialog(context);
    if (e == null || !mounted) return;
    final sheet = context.read<SheetCubit>();
    if (sheet.state.sheet != e.sheet) await sheet.selectSheet(e.sheet);
    sheet.focus(e.id);
  }

  Future<void> _addColumn() async {
    final sheet = context.read<SheetCubit>().state.sheet;
    final all = <String>[
      for (final s
          in context.read<WorkbookCubit>().state.summary?.sheets ??
              const <SheetInfo>[])
        s.name,
    ];
    if (sheet == null) return;
    final gen = context.read<SheetCubit>().state.generation;
    final genSheets = gen == null
        ? null
        : [
            for (final s in context.read<WorkbookCubit>().state.summary?.sheets ?? const <SheetInfo>[])
              if (s.generation == gen) s.name,
          ];
    final ok = await showAddColumnDialog(
      context,
      sheet: sheet,
      allSheets: all,
      generation: gen,
      generationSheets: genSheets,
    );
    if (ok == true && mounted) {
      _snack(
        'Column added - save to keep (Ctrl+Z undoes). It shows in the field list and editor.',
      );
    }
  }

  Future<void> _changeLog() async {
    final e = await showEditLogDialog(
      context,
      sheet: context.read<SheetCubit>().state.sheet,
    );
    if (e == null || e.rowId == null || !mounted) return;
    final sheet = context.read<SheetCubit>();
    if (sheet.state.sheet != e.sheet) await sheet.selectSheet(e.sheet);
    sheet.focus(e.rowId!);
  }

  Future<void> _close() async {
    final path = context.read<WorkbookCubit>().state.summary?.path;
    if (path != null) await _closeDoc(path);
  }

  /// Closes a workbook tab; asks first when it has unsaved changes.
  Future<void> _closeDoc(String path) async {
    final wb = context.read<WorkbookCubit>();
    final dirty = wb.state.dirtyDocs.contains(path) ||
        (wb.state.summary?.path == path && (wb.state.summary?.dirty ?? false));
    if (dirty) {
      final save = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Unsaved changes'),
          content: Text('Save ${path.split(RegExp(r'[\\/]')).last} before closing it? If you don\'t, the changes stay '
              'in its recovery file and are offered back when you open it again.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text("Don't save")),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      );
      if (save == null || !mounted) return;
      if (save) {
        await wb.switchTo(path);
        if (!await wb.save()) return;
      }
    }
    await wb.closeDoc(path);
    if (mounted && wb.state.docs.isEmpty) context.go(Routes.home);
  }

  /// Picks a tab when a workbook becomes current: the one used last in it, else the first of the generation.
  final _lastSheet = <String, String>{};

  void _onWorkbookChanged(WorkbookState s) {
    final summary = s.summary;
    if (summary == null) return;
    context.read<DataWorkspaceCubit>().followWorkbook(summary.path);
    final gen = context.read<SheetCubit>().state.generation;
    final visible = [for (final x in summary.sheets) if (x.belongsTo(gen)) x.name];
    final pick = _lastSheet[summary.path] ?? visible.firstOrNull ?? summary.sheets.firstOrNull?.name;
    if (pick != null) context.read<SheetCubit>().selectSheet(pick);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (summary.unsavedEntries > 0) await _offerRecovery(summary);
      await _checkIds(); // each workbook has its own ids
    });
  }

  @override
  Widget build(BuildContext context) {
    final wb = context.read<WorkbookCubit>();
    return MultiBlocListener(
      listeners: [
        BlocListener<WorkbookCubit, WorkbookState>(
          listenWhen: (a, b) => b.message != null || b.error != null,
          listener: (_, s) =>
              _snack(s.error ?? s.message!, error: s.error != null),
        ),
        BlocListener<SheetCubit, SheetState>(
          listenWhen: (a, b) =>
              a.focusedId != b.focusedId && b.focusedId != null,
          listener: (context, s) =>
              context.read<RowEditorCubit>().load(s.sheet!, s.focusedId!),
        ),
        BlocListener<SheetCubit, SheetState>(
          listenWhen: (a, b) => b.sheet != null && a.sheet != b.sheet,
          listener: (context, s) {
            final p = context.read<WorkbookCubit>().state.summary?.path;
            if (p != null) _lastSheet[p] = s.sheet!;
            context.read<FieldCatalogCubit>().need(s.sheet!);
          },
        ),
        BlocListener<SheetCubit, SheetState>(
          listenWhen: (a, b) => b.error != null && a.error != b.error,
          listener: (_, s) => _snack(s.error!, error: true),
        ),
        BlocListener<RowEditorCubit, RowEditorState>(
          listenWhen: (a, b) => b.message != null || b.error != null,
          listener: (_, s) =>
              _snack(s.error ?? s.message!, error: s.error != null),
        ),
        BlocListener<WikiCubit, WikiState>(
          listenWhen: (a, b) => b.message != null || b.error != null,
          listener: (_, s) =>
              _snack(s.error ?? s.message!, error: s.error != null),
        ),
      ],
      child: CallbackShortcuts(
        bindings: {
          // Ctrl on Windows and Linux, Cmd on a Mac
          for (final cmd in [false, true]) ...{
            SingleActivator(LogicalKeyboardKey.keyS, control: !cmd, meta: cmd): wb.save,
            SingleActivator(LogicalKeyboardKey.keyZ, control: !cmd, meta: cmd): wb.undo,
            SingleActivator(LogicalKeyboardKey.keyF, control: !cmd, meta: cmd): _search,
            SingleActivator(LogicalKeyboardKey.enter, control: !cmd, meta: cmd): context.read<SheetCubit>().nextGap,
            SingleActivator(LogicalKeyboardKey.keyB, control: !cmd, meta: cmd): _toggleSidebar,
            SingleActivator(LogicalKeyboardKey.keyE, control: !cmd, meta: cmd): _toggleEditor,
          },
          const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () => context.read<SheetCubit>().step(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () => context.read<SheetCubit>().step(-1),
          const SingleActivator(LogicalKeyboardKey.f1): () => showShortcutsDialog(context),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close workbook',
                icon: const Icon(Icons.close),
                onPressed: _close,
              ),
              titleSpacing: 0,
              title: LayoutBuilder(builder: (context, c) => _bar(context, wb, c.maxWidth)),
            ),
            body: LayoutBuilder(builder: (context, c) => _body(context, c.maxWidth, c.maxHeight)),
          ),
        ),
      ),
    );
  }

  /// The workbook's name, then the actions: labels and then whole buttons fold away as the window gets narrower.
  Widget _bar(BuildContext context, WorkbookCubit wb, double width) => BlocBuilder<WorkbookCubit, WorkbookState>(
    builder: (context, s) => BlocBuilder<WikiCubit, WikiState>(
      buildWhen: (a, b) => a.running != b.running,
      builder: (context, wiki) {
        final sum = s.summary;
        final wide = width >= 560;
        final saveWidth = wide ? textWidth(context, 'Save', Theme.of(context).textTheme.labelLarge) + 64 : 48.0;
        final title = math.min(280.0, width * 0.3);
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${sum?.dirty == true ? '● ' : ''}${sum?.fileName ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    sum == null
                        ? ''
                        : '${sum.dirty ? 'Unsaved changes' : 'All changes saved'} - '
                              'last saved ${ago(sum.lastSaved)} - ${sum.undoSteps} undo step(s)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            FoldingActions(
              width: width - title - saveWidth - 20,
              actions: [
                BarAction(Icons.undo, 'Undo (Ctrl+Z)', (sum?.undoSteps ?? 0) > 0 ? wb.undo : null),
                BarAction(Icons.auto_fix_high, 'Auto-fill', _autofill, wide: true),
                BarAction(Icons.travel_explore, 'Fill from wiki', wiki.running ? null : _wiki, wide: true),
                BarAction(Icons.view_column_outlined, 'Add column', _addColumn, wide: true),
                BarAction(Icons.receipt_long, 'Change log', _changeLog, wide: true),
                BarAction(Icons.history, 'Recently edited', _recent),
                BarAction(Icons.delete_sweep_outlined, 'Recently deleted', () => showRecycleBin(context)),
                BarAction(
                  Icons.inbox_outlined,
                  'Submissions (sent from the app)',
                  () => showSubmissionsDialog(context),
                ),
                BarAction(
                  Icons.view_sidebar_outlined,
                  _showSidebar ? 'Hide the tabs (Ctrl+B)' : 'Show the tabs (Ctrl+B)',
                  _toggleSidebar,
                ),
                BarAction(
                  Icons.vertical_split_outlined,
                  _showEditor ? 'Hide the row editor (Ctrl+E)' : 'Show the row editor (Ctrl+E)',
                  _toggleEditor,
                ),
                BarAction(Icons.keyboard_outlined, 'Shortcuts (F1)', () => showShortcutsDialog(context)),
                BarAction(Icons.settings_outlined, 'Settings', () => context.go(Routes.settings)),
              ],
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: saveWidth,
              child: _saveButton(wide, s.saving, s.saving || sum?.dirty != true ? null : wb.save),
            ),
            const SizedBox(width: 12),
          ],
        );
      },
    ),
  );

  Widget _saveButton(bool wide, bool saving, VoidCallback? onPressed) {
    final icon = saving
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.save);
    return wide
        ? FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: onPressed,
            icon: icon,
            label: const Text('Save', maxLines: 1),
          )
        : IconButton.filled(tooltip: 'Save', onPressed: onPressed, icon: icon);
  }

  Widget _body(BuildContext context, double width, double height) {
    final scale = math.max(1.0, textScaleOf(context));
    final narrow = width < 760 * scale;
    // what the bars above and below leave for the log, after the panels got the room they need
    final room = height - 41 * scale - 42 * scale - (narrow ? 48 * scale : 0) - 220;
    return Column(
      children: [
        DataBar(onClose: _closeDoc),
        const Divider(height: 1),
        Expanded(child: narrow ? _onePanel(context) : _threePanels()),
        LogPanel(room: room),
      ],
    );
  }

  Widget _threePanels() => SplitPanels(
    key: ValueKey('data-$_showSidebar-$_showEditor'),
    id: 'data',
    panels: [
      if (_showSidebar) const SplitPanel(id: 'sidebar', size: 280, min: 180, max: 640, child: SheetSidebar()),
      SplitPanel(id: 'rows', min: 260, child: RowsPanel(searchFocus: _searchFocus)),
      if (_showEditor) const SplitPanel(id: 'editor', size: 420, min: 260, max: 1200, child: RowEditorPanel()),
    ],
  );

  /// One panel at a time, with a bar to switch. Picking a tab goes to its rows, picking a row to the editor.
  Widget _onePanel(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          for (final (i, icon, label) in const [
            (0, Icons.table_chart_outlined, 'Tabs'),
            (1, Icons.list, 'Rows'),
            (2, Icons.edit_outlined, 'Row editor'),
          ])
            Expanded(
              child: TextButton.icon(
                key: ValueKey('narrow-$i'),
                style: TextButton.styleFrom(
                  backgroundColor: _narrow == i ? Theme.of(context).colorScheme.secondaryContainer : null,
                  shape: const RoundedRectangleBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: () => setState(() => _narrow = i),
                icon: Icon(icon, size: 18),
                label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ),
      Expanded(
        child: switch (_narrow) {
          0 => SheetSidebar(onPicked: () => setState(() => _narrow = 1)),
          1 => RowsPanel(searchFocus: _searchFocus, onPicked: () => setState(() => _narrow = 2)),
          _ => const RowEditorPanel(),
        },
      ),
    ],
  );
}
