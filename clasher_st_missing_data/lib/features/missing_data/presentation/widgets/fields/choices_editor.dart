import 'package:flutter/material.dart';

import '../../../domain/entities/field_info.dart';
import 'field_editor.dart';

/// 'fire, Ice;ice' -> [fire, ice]
List<String> readChoices(String text) => {
  for (final x in text.split(RegExp(r'[,;\n]+')))
    if (x.trim().isNotEmpty) x.trim().toLowerCase(),
}.toList();

String? choicesProblem(FieldInfo info, String text) {
  final given = readChoices(text);
  final unknown = given.where((x) => !info.choices.contains(x));
  if (unknown.isNotEmpty) return 'Not in the list: ${unknown.join(', ')}';
  final max = info.max?.toInt();
  return max != null && given.length > max ? '$max at most' : null;
}

/// Several values of a list: chips to tick when the list is short, one pick list per value when it is long and
/// only a few fit (three attunements out of twenty-one).
class ChoicesEditor extends StatelessWidget {
  const ChoicesEditor({
    super.key,
    required this.info,
    required this.value,
    required this.onChanged,
    this.missing = false,
    this.changed = false,
    this.custom = false,
    this.gamePick,
  });

  final FieldInfo info;
  final String value;
  final ValueChanged<String> onChanged;
  final bool missing;
  final bool changed;
  final bool custom;

  /// What the game uses while this is empty.
  final String? gamePick;

  static const _short = 8;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final given = readChoices(value);
    final max = info.max?.toInt() ?? info.choices.length;
    final lists = info.choices.length > _short && max < info.choices.length;
    void set(List<String> v) => onChanged(v.join(', '));

    return FieldFrame(
      info: info,
      missing: missing,
      changed: changed,
      custom: custom,
      error: choicesProblem(info, value),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (gamePick != null && given.isEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  'Empty: the game uses ${readChoices(gamePick!).map(info.choiceLabel).join(', ')}.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                TextButton(onPressed: () => onChanged(gamePick!), child: const Text('Use these')),
              ],
            ),
          if (lists)
            for (var i = 0; i < max || i < given.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _PickList(
                  key: ValueKey('${info.name}-$i'),
                  info: info,
                  number: i + 1,
                  value: i < given.length ? given[i] : null,
                  taken: given,
                  // lists fill from the top: one further down waits for the ones above
                  enabled: i <= given.length,
                  onPicked: (v) => set([
                    for (var k = 0; k < given.length; k++)
                      if (k != i) given[k] else if (v.isNotEmpty) v,
                    if (i >= given.length && v.isNotEmpty) v,
                  ]),
                ),
              )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final c in [...info.choices, ...given.where((x) => !info.choices.contains(x))])
                  FilterChip(
                    key: ValueKey('${info.name}-$c'),
                    label: Text(info.choiceLabel(c)),
                    visualDensity: VisualDensity.compact,
                    selected: given.contains(c),
                    // in the list's order, whatever the order they were ticked in
                    onSelected: (on) => set([
                      for (final x in [...info.choices, ...given.where((x) => !info.choices.contains(x))])
                        if (x == c ? on : given.contains(x)) x,
                    ]),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PickList extends StatelessWidget {
  const _PickList({
    super.key,
    required this.info,
    required this.number,
    required this.value,
    required this.taken,
    required this.enabled,
    required this.onPicked,
  });

  final FieldInfo info;
  final int number;
  final String? value;
  final List<String> taken;
  final bool enabled;

  /// '' = take it away.
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final v = value;
    final known = v == null || info.choices.contains(v);
    return PopupMenuButton<String>(
      enabled: enabled,
      tooltip: '',
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(maxHeight: 420, minWidth: 220),
      onSelected: onPicked,
      itemBuilder: (_) => [
        if (v != null) const PopupMenuItem(value: '', child: Text('(empty)')),
        for (final c in info.choices)
          if (c == v || !taken.contains(c))
            CheckedPopupMenuItem(value: c, checked: c == v, child: Text(info.choiceLabel(c))),
      ],
      child: InputDecorator(
        isEmpty: v == null,
        decoration: InputDecoration(
          isDense: true,
          enabled: enabled,
          hintText: 'Pick number $number',
          hintMaxLines: 1,
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: v == null
            ? null
            : Text(
                known ? info.choiceLabel(v) : '$v (not in the list)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: known ? null : TextStyle(color: cs.error),
              ),
      ),
    );
  }
}
