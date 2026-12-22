import 'package:flutter/material.dart';

import '../../../../../core/widgets/layout.dart';
import '../../../domain/entities/ability_text.dart';
import '../../../domain/entities/field_info.dart';
import 'field_editor.dart';
import 'synced_field.dart';

/// The whacky powers of a part: add, remove and tune them. The cell's text stays what is saved.
class AbilitiesEditor extends StatelessWidget {
  const AbilitiesEditor({
    super.key,
    required this.info,
    required this.value,
    required this.onChanged,
    required this.abilities,
    this.missing = false,
    this.changed = false,
    this.partKind,
    this.arenaPick,
  });

  final FieldInfo info;
  final String value;
  final ValueChanged<String> onChanged;
  final List<AbilityInfo> abilities;
  final bool missing;
  final bool changed;
  final String? partKind;

  /// What the arena gives the part while this is empty.
  final String? arenaPick;

  AbilityInfo? _info(String id) => abilities.where((a) => a.id == id).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final list = readAbilities(value);
    final empty = value.trim().isEmpty;
    final none = !empty && list.isEmpty;

    void replace(int i, AbilityEntry? e) {
      final next = [...list];
      e == null ? next.removeAt(i) : next[i] = e;
      // taking the last one away empties the cell; "none" is its own choice
      onChanged(next.isEmpty ? '' : writeAbilities(next));
    }

    return FieldFrame(
      info: info,
      missing: missing,
      changed: changed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (empty)
            Text(
              arenaPick == null
                  ? 'Empty: the arena picks one that suits its stats.'
                  : 'Empty: the arena gives it "$arenaPick" by itself.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          if (none) const Text('No abilities, on purpose.'),
          for (var i = 0; i < list.length; i++)
            _AbilityCard(
              key: ValueKey('ability-$i-${list[i].id}'),
              entry: list[i],
              info: _info(list[i].id),
              partKind: partKind,
              onChanged: (e) => replace(i, e),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: abilities.isEmpty
                    ? null
                    : () async {
                        final id = await pickAbility(
                          context,
                          abilities: abilities,
                          partKind: partKind,
                          taken: {for (final e in list) e.id},
                        );
                        if (id != null) onChanged(writeAbilities([...list, AbilityEntry(id)]));
                      },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add ability'),
              ),
              if (!none) TextButton(onPressed: () => onChanged('none'), child: const Text('None on purpose')),
              if (!empty) TextButton(onPressed: () => onChanged(''), child: const Text('Empty')),
            ],
          ),
        ],
      ),
    );
  }
}

class _AbilityCard extends StatelessWidget {
  const _AbilityCard({super.key, required this.entry, required this.info, required this.onChanged, this.partKind});

  final AbilityEntry entry;
  final AbilityInfo? info;
  final String? partKind;
  final ValueChanged<AbilityEntry?> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final a = info;
    final fits = a == null || partKind == null || a.parts.isEmpty || a.parts.contains(partKind);
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(a?.name ?? entry.id, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => onChanged(null),
              ),
            ],
          ),
          Text(
            a?.description ?? 'Not an ability the arena knows.',
            style: TextStyle(fontSize: 12, color: a == null ? cs.error : cs.onSurfaceVariant),
          ),
          if (!fits)
            Text('Made for a ${a.parts.join(' or ')}.', style: TextStyle(fontSize: 12, color: cs.tertiary)),
          if (a != null && a.params.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 6),
              child: LayoutBuilder(
                builder: (context, c) {
                  final columns = (c.maxWidth / (120 * textScaleOf(context))).floor().clamp(1, 4);
                  final width = (c.maxWidth - 8 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final p in a.params) SizedBox(width: width, child: _param(p))],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _param(AbilityParam p) {
    final text = entry.params[p.name] ?? '';
    final range = FieldInfo(name: p.name, kind: FieldKind.number, min: p.min, max: p.max);
    return SyncedField(
      key: ValueKey('${entry.id}-${p.name}'),
      value: text,
      onChanged: (v) {
        final next = {...entry.params};
        v.trim().isEmpty ? next.remove(p.name) : next[p.name] = v.trim();
        onChanged(AbilityEntry(entry.id, next));
      },
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: p.name,
        hintText: shortNumber(p.usual),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        errorText: FieldEditor.problem(range, text),
        errorMaxLines: 2,
      ),
    );
  }
}

/// Lets the user pick an ability; the ones made for this kind of part come first.
Future<String?> pickAbility(
  BuildContext context, {
  required List<AbilityInfo> abilities,
  String? partKind,
  Set<String> taken = const {},
}) => showDialog<String>(
  context: context,
  builder: (_) => _AbilityDialog(abilities: abilities, partKind: partKind, taken: taken),
);

class _AbilityDialog extends StatefulWidget {
  const _AbilityDialog({required this.abilities, required this.partKind, required this.taken});

  final List<AbilityInfo> abilities;
  final String? partKind;
  final Set<String> taken;

  @override
  State<_AbilityDialog> createState() => _AbilityDialogState();
}

class _AbilityDialogState extends State<_AbilityDialog> {
  String _query = '';
  late bool _all = widget.partKind == null;

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final list = [
      for (final a in widget.abilities)
        if (!widget.taken.contains(a.id) &&
            (_all || a.parts.contains(widget.partKind)) &&
            '${a.name} ${a.id} ${a.description}'.toLowerCase().contains(q))
          a,
    ];
    return AlertDialog(
      title: const Text('Add an ability'),
      content: DialogBody(
        width: 520,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search abilities'),
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: (_) => list.length == 1 ? Navigator.pop(context, list.single.id) : null,
            ),
            if (widget.partKind != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: FilterChip(
                    label: const Text('Also those made for other parts'),
                    selected: _all,
                    onSelected: (v) => setState(() => _all = v),
                  ),
                ),
              ),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('No ability matches'))
                  : ListView(
                      children: [
                        for (final a in list)
                          ListTile(
                            title: Text(a.name),
                            subtitle: Text('${a.description}\nFor: ${a.parts.join(', ')}'),
                            onTap: () => Navigator.pop(context, a.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
