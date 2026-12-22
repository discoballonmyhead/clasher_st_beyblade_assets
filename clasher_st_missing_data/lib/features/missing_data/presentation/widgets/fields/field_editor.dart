import 'package:flutter/material.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/entities/ability_text.dart';
import '../../../domain/entities/field_info.dart';
import 'abilities_editor.dart';
import 'synced_field.dart';

/// Edits one column in the way that suits it: a dropdown, yes / no, a slider, a number with its unit, a part to
/// pick, abilities, or plain text. The value is always the text that goes into the cell; '' = empty.
class FieldEditor extends StatelessWidget {
  const FieldEditor({
    super.key,
    required this.info,
    required this.value,
    required this.onChanged,
    this.onSubmit,
    this.missing = false,
    this.changed = false,
    this.custom = false,
    this.optional = false,
    this.helper,
    this.onPick,
    this.pickTooltip,
    this.pickIcon = Icons.search,
    this.abilities = const [],
    this.partKind,
    this.arenaPick,
  });

  final FieldInfo info;
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmit;

  /// Something needs it and it is empty.
  final bool missing;

  /// Changed, not applied yet.
  final bool changed;

  /// A column added with the tool.
  final bool custom;
  final bool optional;

  /// Shown under the field instead of the hint (the name behind an id).
  final String? helper;

  /// A button in the field that finds the value (a file, a part).
  final VoidCallback? onPick;
  final String? pickTooltip;
  final IconData pickIcon;
  final List<AbilityInfo> abilities;

  /// blade / ratchet / bit: which abilities suit this row.
  final String? partKind;
  final String? arenaPick;

  /// What is wrong with the number typed, or null.
  static String? problem(FieldInfo info, String text) {
    if (text.trim().isEmpty) return null;
    if (info.kind != FieldKind.number && info.kind != FieldKind.integer && info.kind != FieldKind.rating) return null;
    final n = double.tryParse(text.trim());
    if (n == null) return 'A number';
    if (info.kind == FieldKind.integer && n != n.roundToDouble()) return 'A whole number';
    final unit = info.unit.isEmpty ? '' : ' ${info.unit}';
    if (info.min != null && n < info.min! || info.max != null && n > info.max!) {
      return '${shortNumber(info.min ?? 0)} to ${shortNumber(info.max ?? 0)}$unit';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => switch (info.kind) {
    FieldKind.flag => _flag(context),
    FieldKind.rating => _rating(context),
    FieldKind.abilities => AbilitiesEditor(
      info: info,
      value: value,
      onChanged: onChanged,
      missing: missing,
      changed: changed,
      abilities: abilities,
      partKind: partKind,
      arenaPick: arenaPick,
    ),
    _ => _text(context),
  };

  InputDecoration _decoration(BuildContext context, {Widget? suffix, bool label = true}) {
    final cs = Theme.of(context).colorScheme;
    final hint = helper ?? (info.hint.isEmpty ? null : info.hint);
    return InputDecoration(
      // + marks a column added with the tool (purple header in the workbook)
      labelText: !label ? null : '${info.label ?? info.name}${custom ? '  +' : ''}',
      labelStyle: custom
          ? TextStyle(color: cs.tertiary)
          : optional
          ? TextStyle(color: cs.outline)
          : null,
      filled: missing,
      fillColor: missingColor(context),
      helperText: hint,
      helperMaxLines: 3,
      errorText: problem(info, value),
      errorMaxLines: 2,
      suffixText: info.unit.isEmpty ? null : info.unit,
      suffixIcon: suffix,
    );
  }

  Widget _text(BuildContext context) {
    final number = info.kind == FieldKind.number || info.kind == FieldKind.integer;
    final icons = [
      if (info.choices.isNotEmpty)
        PopupMenuButton<String>(
          tooltip: 'Choose',
          icon: const Icon(Icons.arrow_drop_down),
          onSelected: onChanged,
          itemBuilder: (_) => [
            for (final c in info.choices) CheckedPopupMenuItem(value: c, checked: value.trim() == c, child: Text(c)),
            if (value.isNotEmpty) const PopupMenuItem(value: '', child: Text('(empty)')),
          ],
        ),
      if (onPick != null)
        IconButton(tooltip: pickTooltip ?? 'Choose', icon: Icon(pickIcon, size: 20), onPressed: onPick),
    ];
    return SyncedField(
      value: value,
      onChanged: onChanged,
      onSubmit: onSubmit,
      minLines: 1,
      maxLines: info.kind == FieldKind.long ? 8 : 1,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      decoration: _decoration(
        context,
        suffix: icons.length == 1
            ? icons.single
            : icons.isNotEmpty
            ? Row(mainAxisSize: MainAxisSize.min, children: icons)
            : changed
            ? Icon(Icons.edit, size: 16, color: Theme.of(context).colorScheme.primary)
            : null,
      ),
    );
  }

  /// yes / no / empty as the text a cell holds: 1, 0, ''.
  static bool? flagOf(String text) => switch (text.trim().toLowerCase()) {
    '1' || '1.0' || 'true' || 'yes' => true,
    '0' || '0.0' || 'false' || 'no' => false,
    _ => null,
  };

  Widget _flag(BuildContext context) {
    final now = flagOf(value);
    return FieldFrame(
      info: info,
      missing: missing,
      changed: changed,
      custom: custom,
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final (label, v, text) in const [('Yes', true, '1'), ('No', false, '0'), ('Empty', null, '')])
            ChoiceChip(
              key: ValueKey('${info.name}-$label'),
              label: Text(label),
              selected: now == v,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onChanged(text),
            ),
        ],
      ),
    );
  }

  Widget _rating(BuildContext context) {
    final lo = info.min ?? 0, hi = info.max ?? 10;
    final n = double.tryParse(value.trim());
    final step = info.step ?? 0.5;
    return FieldFrame(
      info: info,
      missing: missing,
      changed: changed,
      custom: custom,
      trailing: SizedBox(
        width: 64 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
        child: SyncedField(
          value: value,
          onChanged: onChanged,
          onSubmit: onSubmit,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '-', contentPadding: EdgeInsets.symmetric(vertical: 8)),
        ),
      ),
      error: problem(info, value),
      child: Slider(
        value: (n ?? lo).clamp(lo, hi),
        min: lo,
        max: hi,
        divisions: ((hi - lo) / step).round(),
        label: n == null ? 'empty' : shortNumber(n),
        // grey until someone gives it a value: 0 and "not filled in" are not the same
        activeColor: n == null ? Theme.of(context).colorScheme.outline : null,
        onChanged: (v) => onChanged(shortNumber(v)),
      ),
    );
  }
}

Color missingColor(BuildContext context) => Theme.of(context).brightness == Brightness.light
    ? AppTheme.missing
    : Theme.of(context).colorScheme.tertiaryContainer;

/// The box around editors that aren't a text field: name, hint, and the editor under it.
class FieldFrame extends StatelessWidget {
  const FieldFrame({
    super.key,
    required this.info,
    required this.child,
    this.trailing,
    this.error,
    this.missing = false,
    this.changed = false,
    this.custom = false,
  });

  final FieldInfo info;
  final Widget child;
  final Widget? trailing;
  final String? error;
  final bool missing;
  final bool changed;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      decoration: BoxDecoration(
        color: missing ? missingColor(context) : null,
        border: Border.all(color: changed ? cs.primary : cs.outline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${info.label ?? info.name}${custom ? '  +' : ''}',
                      style: TextStyle(color: custom ? cs.tertiary : null),
                    ),
                    if (info.hint.isNotEmpty)
                      Text(info.hint, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
          const SizedBox(height: 4),
          child,
          if (error != null) Text(error!, style: TextStyle(fontSize: 12, color: cs.error)),
        ],
      ),
    );
  }
}
