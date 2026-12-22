import 'package:flutter/material.dart';

/// A text field that follows [value] when something else changes it (a slider, a picker, an undo) and leaves
/// what is being typed alone.
class SyncedField extends StatefulWidget {
  const SyncedField({
    super.key,
    required this.value,
    required this.onChanged,
    this.onSubmit,
    this.decoration = const InputDecoration(),
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.textAlign = TextAlign.start,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmit;
  final InputDecoration decoration;
  final int? minLines;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextAlign textAlign;

  @override
  State<SyncedField> createState() => _SyncedFieldState();
}

class _SyncedFieldState extends State<SyncedField> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(SyncedField old) {
    super.didUpdateWidget(old);
    // "4 " and "4" are the same value: don't take the space away while it is being typed
    if (widget.value.trim() != _c.text.trim()) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: _c,
    onChanged: widget.onChanged,
    onFieldSubmitted: widget.onSubmit == null ? null : (_) => widget.onSubmit!(),
    minLines: widget.maxLines == 1 ? null : widget.minLines,
    maxLines: widget.maxLines,
    keyboardType: widget.maxLines > 1 ? TextInputType.multiline : widget.keyboardType,
    textAlign: widget.textAlign,
    decoration: widget.decoration,
  );
}
