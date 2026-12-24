import 'package:flutter/material.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/services/data_change_notifier.dart';
import '../../domain/usecases/fill_usecases.dart';

/// Offers to move the launchers, grips and stadiums out of Accessories, where their own columns are.
class MoveGearCard extends StatefulWidget {
  const MoveGearCard({super.key, required this.count});

  final int count;

  @override
  State<MoveGearCard> createState() => _MoveGearCardState();
}

class _MoveGearCardState extends State<MoveGearCard> {
  bool _busy = false;

  Future<void> _move() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final res = await sl<MoveGear>()();
    if (mounted) setState(() => _busy = false);
    final text = res.fold(
      (f) => f.message,
      (m) =>
          '${[for (final e in m.moved.entries) '${e.value} to ${e.key}'].join(', ')} - save to keep (Ctrl+Z undoes)',
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (res.valueOrNull != null) sl<DataChangeNotifier>().notify(DataChange.idsChanged);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.count} ${widget.count == 1 ? 'row belongs' : 'rows belong'} on the Launchers, Grips or '
              'Stadiums tab, which have columns for launcher type, spin, shape and more. Ids and pictures stay the '
              'same.',
              style: TextStyle(fontSize: 12, color: cs.onSecondaryContainer),
            ),
            const SizedBox(height: 4),
            FilledButton(onPressed: _busy ? null : _move, child: Text('Move ${widget.count}')),
          ],
        ),
      ),
    );
  }
}
