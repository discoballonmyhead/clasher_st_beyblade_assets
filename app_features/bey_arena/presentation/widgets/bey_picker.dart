import 'dart:math' as math;

import '../../data/arena_parts_source.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/model/part_spec.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import 'arena_view.dart';
import 'progress_widgets.dart';

/// Opens the bey builder. Returns the new bey, or null when cancelled.
Future<BeyBuild?> showBeyPicker(BuildContext context, ArenaPartsSource parts,
    {BeyBuild? initial}) {
  return showModalBottomSheet<BeyBuild>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(child: _BeyPicker(parts: parts, initial: initial)),
  );
}

/// A random bey from the catalog (null when parts are missing).
BeyBuild? randomBey(math.Random rng, List<PartSpec> blades,
    List<PartSpec> ratchets, List<PartSpec> bits, String id) {
  if (blades.isEmpty || bits.isEmpty) return null;
  final blade = blades[rng.nextInt(blades.length)];
  final fit = bits.where((b) => !PartSpec.conflict(blade, b)).toList();
  if (fit.isEmpty) return null;
  final bit = fit[rng.nextInt(fit.length)];
  final takesRatchet = PartSpec.carrier(blade, bit) == null;
  return BeyBuild(
    id: id,
    blade: blade,
    ratchet: !takesRatchet || ratchets.isEmpty
        ? null
        : ratchets[rng.nextInt(ratchets.length)],
    bit: bit,
    modes: {for (final k in PartKind.values) k: rng.nextInt(2)},
  );
}

class _BeyPicker extends StatefulWidget {
  const _BeyPicker({required this.parts, this.initial});
  final ArenaPartsSource parts;
  final BeyBuild? initial;

  @override
  State<_BeyPicker> createState() => _BeyPickerState();
}

class _BeyPickerState extends State<_BeyPicker> {
  late final Future<
          (List<PartSpec>, List<PartSpec>, List<PartSpec>, List<BeyBuild>)>
      _load = () async {
    final r = await Future.wait([
      widget.parts.blades(),
      widget.parts.ratchets(),
      widget.parts.bits(),
    ]);
    List<BeyBuild> presets = const [];
    try {
      presets = await widget.parts.presets();
    } catch (_) {}
    return (r[0], r[1], r[2], presets);
  }();

  PartSpec? _blade, _ratchet, _bit;
  Map<PartKind, int> _modes = {};

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _blade = i.blade;
      _ratchet = i.ratchet;
      _bit = i.bit;
      _modes = Map.of(i.modes);
    }
  }

  void _usePreset(BeyBuild b) => setState(() {
        _blade = b.blade;
        _ratchet = b.ratchet;
        _bit = b.bit;
        _modes = Map.of(b.modes);
      });

  Future<void> _choose(
      String title, List<PartSpec> list, void Function(PartSpec?) set) async {
    final picked = await showDialog<_Pick>(
      context: context,
      builder: (_) => _PartSearchDialog(title: title, parts: list),
    );
    if (picked != null) setState(() => set(picked.part));
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const SizedBox(
              height: 240, child: Center(child: CircularProgressIndicator()));
        }
        final (blades, ratchets, bits, presets) = snap.data!;
        if (blades.isEmpty || bits.isEmpty) {
          return SizedBox(
              height: 200, child: Center(child: Text(text.noParts)));
        }
        // Blade + ratchet + bit, unless the blade or the bit has the ratchet
        // built in. With no ratchets in the catalog the engine's default
        // ratchet stands in.
        final carrier = PartSpec.carrier(_blade, _bit);
        final ready = _blade != null &&
            _bit != null &&
            !PartSpec.conflict(_blade, _bit) &&
            (carrier != null || _ratchet != null || ratchets.isEmpty);
        return ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text(text.pickBey,
                  style: Theme.of(context).textTheme.titleMedium),
              // The combo being built: blade, with ratchet and bit beside it.
              if (_blade != null) ...[
                const SizedBox(height: 12),
                Center(
                  child: ComboAvatar(
                    blade: _blade,
                    ratchet: carrier != null ? null : _ratchet,
                    bit: _bit,
                    size: 96,
                  ),
                ),
              ],
              if (presets.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(text.presets,
                    style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 6),
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: math.min(presets.length, 40),
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => ActionChip(
                      label: Text(presets[i].displayName,
                          overflow: TextOverflow.ellipsis),
                      onPressed: () => _usePreset(presets[i]),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _PartRow(
                label: text.blade,
                part: _blade,
                onTap: () => _choose(text.blade, blades, (p) {
                  _blade = p;
                  if (PartSpec.conflict(p, _bit)) _bit = null;
                }),
                mode: _blade?.hasDualMode == true
                    ? (_modes[PartKind.blade] ?? 0)
                    : null,
                modeLabels: _blade?.modeLabels ?? const [],
                onMode: (m) => setState(() => _modes[PartKind.blade] = m),
              ),
              if (carrier != null)
                _BuiltInRow(
                    label: text.ratchet, value: text.builtInto(carrier.name))
              else
                _PartRow(
                  label: text.ratchet,
                  part: _ratchet,
                  emptyLabel: text.pickRatchet,
                  onTap: () =>
                      _choose(text.ratchet, ratchets, (p) => _ratchet = p),
                  mode: _ratchet?.hasDualMode == true
                      ? (_modes[PartKind.ratchet] ?? 0)
                      : null,
                  modeLabels: _ratchet?.modeLabels ?? const [],
                  onMode: (m) => setState(() => _modes[PartKind.ratchet] = m),
                ),
              _PartRow(
                label: text.bit,
                part: _bit,
                onTap: () => _choose(
                    text.bit,
                    bits.where((b) => !PartSpec.conflict(_blade, b)).toList(),
                    (p) => _bit = p),
                mode: _bit?.hasDualMode == true
                    ? (_modes[PartKind.bit] ?? 0)
                    : null,
                modeLabels: _bit?.modeLabels ?? const [],
                onMode: (m) => setState(() => _modes[PartKind.bit] = m),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(text.cancel)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: !ready
                        ? null
                        : () => Navigator.pop(
                              context,
                              BeyBuild(
                                id: widget.initial?.id ??
                                    'bey-${DateTime.now().microsecondsSinceEpoch}',
                                blade: _blade!,
                                ratchet: carrier != null ? null : _ratchet,
                                bit: _bit!,
                                modes: _modes,
                                level: widget.initial?.level ?? 1,
                              ),
                            ),
                    child: Text(text.done),
                  ),
                ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// The ratchet slot when the blade or the bit carries the ratchet.
class _BuiltInRow extends StatelessWidget {
  const _BuiltInRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: false,
      title: Text(label,
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      subtitle: Text(value,
          style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant)),
      trailing: Icon(Icons.link, color: cs.onSurfaceVariant),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.label,
    required this.part,
    required this.onTap,
    this.emptyLabel,
    this.mode,
    this.modeLabels = const [],
    required this.onMode,
  });

  final String label;
  final PartSpec? part;
  final VoidCallback onTap;
  final String? emptyLabel;
  final int? mode;
  final List<String> modeLabels;
  final ValueChanged<int> onMode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = ArenaText.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          subtitle: Text(part?.name ?? emptyLabel ?? '—',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface)),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
        if (mode != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Text('${text.mode}: ', style: const TextStyle(fontSize: 12)),
              Expanded(
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment(
                        value: 0,
                        label:
                            Text(modeLabels.isNotEmpty ? modeLabels[0] : '1')),
                    ButtonSegment(
                        value: 1,
                        label:
                            Text(modeLabels.length > 1 ? modeLabels[1] : '2')),
                  ],
                  selected: {mode!},
                  onSelectionChanged: (s) => onMode(s.first),
                ),
              ),
            ]),
          ),
      ],
    );
  }
}

class _Pick {
  const _Pick(this.part);
  final PartSpec? part;
}

class _PartSearchDialog extends StatefulWidget {
  const _PartSearchDialog({required this.title, required this.parts});
  final String title;
  final List<PartSpec> parts;

  @override
  State<_PartSearchDialog> createState() => _PartSearchDialogState();
}

class _PartSearchDialogState extends State<_PartSearchDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty
        ? widget.parts
        : widget.parts.where((p) => p.name.toLowerCase().contains(q)).toList();
    final palette = const ArenaPalette();
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: '${text.search} - ${widget.title}',
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final p = list[i];
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 8,
                      backgroundColor: switch (p.archetype) {
                        Archetype.attack => palette.sides[1],
                        Archetype.defense => palette.sides[0],
                        Archetype.stamina => const Color(0xFF2EA66B),
                        Archetype.balance => const Color(0xFF9B5DE5),
                        Archetype.unknown => const Color(0xFF8A94A6),
                      },
                    ),
                    title: Text(p.name),
                    subtitle: p.hasDualMode ? Text(text.mode) : null,
                    onTap: () => Navigator.pop(context, _Pick(p)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Up to [max] beys with add / edit / remove.
class TeamEditor extends StatelessWidget {
  const TeamEditor({
    super.key,
    required this.title,
    required this.team,
    required this.parts,
    required this.onChanged,
    this.color,
    this.max = 3,
  });

  final String title;
  final List<BeyBuild> team;
  final ArenaPartsSource parts;
  final ValueChanged<List<BeyBuild>> onChanged;
  final Color? color;
  final int max;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          if (color != null)
            Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(right: 6),
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < team.length; i++)
            _TeamSlot(
              bey: team[i],
              onTap: () async {
                final b = await showBeyPicker(context, parts, initial: team[i]);
                if (b != null) onChanged([...team]..[i] = b);
              },
              onRemove: () => onChanged([...team]..removeAt(i)),
            ),
          if (team.length < max)
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: Text(text.addBey),
              onPressed: () async {
                final b = await showBeyPicker(context, parts);
                if (b != null) onChanged([...team, b]);
              },
            ),
        ]),
      ],
    );
  }
}

/// One bey in a team: the combo picture and its name; tap to change it, ×
/// to take it out.
class _TeamSlot extends StatelessWidget {
  const _TeamSlot(
      {required this.bey, required this.onTap, required this.onRemove});

  final BeyBuild bey;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 112,
      child: Material(
        color: cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ComboAvatar(
                    blade: bey.blade,
                    ratchet: bey.ratchet,
                    bit: bey.bit,
                    size: 52),
                const SizedBox(height: 6),
                Text(
                  bey.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, height: 1.2),
                ),
              ]),
            ),
            // Top-left, clear of the ratchet and bit in the picture's
            // top-right corner.
            Positioned(
              top: 0,
              left: 0,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.close),
                onPressed: onRemove,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
