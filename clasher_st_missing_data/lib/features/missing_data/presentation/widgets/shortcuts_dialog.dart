import 'package:flutter/material.dart';

/// What the keyboard can do on the Data page.
Future<void> showShortcutsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Shortcuts'),
    content: SizedBox(
      width: 420,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final (keys, what) in const [
            ('Ctrl+S', 'Save the workbook'),
            ('Ctrl+Z', 'Undo the last change'),
            ('Ctrl+F', 'Search the rows'),
            ('Enter', 'Apply what you typed on the row'),
            ('Ctrl+Enter', 'Next row with something missing'),
            ('Alt+Down / Alt+Up', 'Next / previous row'),
            ('Ctrl+B', 'Show or hide the tabs'),
            ('Ctrl+E', 'Show or hide the row editor'),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(what),
              subtitle: Text(keys),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'On a Mac use Cmd instead of Ctrl. Drag the lines between the panels to resize them; '
              'double-click a line to go back to its usual size.',
            ),
          ),
        ],
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  ),
);
