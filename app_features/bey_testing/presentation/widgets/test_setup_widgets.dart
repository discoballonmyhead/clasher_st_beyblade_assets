import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/core/responsive/responsive_provider.dart';
import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/domain/repositories/beyblade_data_repo.dart';
import 'package:clasher_st/features/beyblade/domain/usecases/usecases.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/resolved_bey_thumb.dart';
import 'package:material_ui/material_ui.dart';

// Small pieces shared by the testing pages:
//   AccessoryPickerSheet  pick a stadium or launcher from the catalog
//   AccessoryName         an accessory's name from its data id
//   SetupTile             one "Stadium: X" row that opens the picker
//   TestBeyName           a build's name from its part data ids

/// Result of [AccessoryPickerSheet]: [dataId] null means "none".
class AccessoryChoice {
  const AccessoryChoice(this.dataId);
  final String? dataId;
}

/// Catalog accessories, loaded once per app run.
class _AccessoryCache {
  static Future<List<Accessory>>? _all;

  static Future<List<Accessory>> all() => _all ??= _loadAll();

  static Future<List<Accessory>> _loadAll() async {
    try {
      final list = await sl<BeybladeDataRepo>().getAllAccessories();
      return [...list]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (_) {
      _all = null; // try again next time
      rethrow;
    }
  }

  static Future<Accessory?> byId(String dataId) async {
    for (final a in await all()) {
      if (a.dataId == dataId) return a;
    }
    return null;
  }
}

String accessoryTypeLabel(AccessoryType t) => switch (t) {
      AccessoryType.stadium => 'Stadium',
      AccessoryType.launcher => 'Launcher',
      AccessoryType.grip => 'Grip',
      AccessoryType.deckBox => 'Deck box',
      AccessoryType.battlePass => 'Battle pass',
      AccessoryType.unknown => 'Accessory',
    };

class AccessoryPickerSheet extends StatefulWidget {
  const AccessoryPickerSheet({
    super.key,
    required this.type,
    required this.title,
    this.selectedId,
  });

  final AccessoryType type;
  final String title;
  final String? selectedId;

  /// Null when dismissed; otherwise the pick (possibly "none").
  static Future<AccessoryChoice?> show(
    BuildContext context, {
    required AccessoryType type,
    required String title,
    String? selectedId,
  }) =>
      showModalBottomSheet<AccessoryChoice>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.8,
            child: AccessoryPickerSheet(
                type: type, title: title, selectedId: selectedId),
          ),
        ),
      );

  @override
  State<AccessoryPickerSheet> createState() => _AccessoryPickerSheetState();
}

class _AccessoryPickerSheetState extends State<AccessoryPickerSheet> {
  late Future<List<Accessory>> _items = _load();
  String _query = '';

  Future<List<Accessory>> _load() async => [
        for (final a in await _AccessoryCache.all())
          if (a.accessoryType == widget.type) a,
      ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rc = ResponsiveProvider.config(context);
    return Padding(
      padding:
          EdgeInsets.fromLTRB(rc.horizontalPadding, 0, rc.horizontalPadding, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HoloSectionLabel(title: widget.title),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search',
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<List<Accessory>>(
              future: _items,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: () => setState(() => _items = _load()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Couldn’t load the catalog. Retry'),
                    ),
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = [
                  for (final a in snap.data!)
                    if (_query.isEmpty ||
                        a.name.toLowerCase().contains(_query) ||
                        a.hobbyName.toLowerCase().contains(_query) ||
                        a.manufacturer.toLowerCase().contains(_query))
                      a,
                ];
                return ListView(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.block),
                      title: const Text('None / not tracked'),
                      selected: widget.selectedId == null,
                      onTap: () => Navigator.of(context)
                          .pop(const AccessoryChoice(null)),
                    ),
                    if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          snap.data!.isEmpty
                              ? 'No ${accessoryTypeLabel(widget.type).toLowerCase()}s '
                                  'in your catalog yet. Sync the catalog in '
                                  'Settings → Beyblade data.'
                              : 'Nothing matches “$_query”.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ),
                    for (final a in list)
                      ListTile(
                        title: Text(a.name),
                        subtitle: Text([
                          a.manufacturer,
                          if (a.subType != null && a.subType!.isNotEmpty)
                            a.subType!,
                          a.hobbyGeneration,
                        ].where((x) => x.isNotEmpty).join(' - ')),
                        selected: a.dataId == widget.selectedId,
                        trailing: a.dataId == widget.selectedId
                            ? Icon(Icons.check, color: cs.primary)
                            : null,
                        onTap: () => Navigator.of(context)
                            .pop(AccessoryChoice(a.dataId)),
                      ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// An accessory's name from its data id ([fallback] while loading or when
/// the id isn't in the catalog).
class AccessoryName extends StatelessWidget {
  const AccessoryName(
      {super.key, required this.dataId, this.fallback = '—', this.style});

  final String? dataId;
  final String fallback;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final id = dataId;
    if (id == null) {
      return Text(fallback,
          style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return FutureBuilder<Accessory?>(
      future: _AccessoryCache.byId(id),
      builder: (context, snap) => Text(
        snap.data?.name ??
            (snap.connectionState == ConnectionState.done
                ? 'Unknown ($id)'
                : '…'),
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class SetupTile extends StatelessWidget {
  const SetupTile({
    super.key,
    required this.icon,
    required this.label,
    required this.dataId,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? dataId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 20, color: cs.primary),
            const SizedBox(width: 12),
            SizedBox(
              width: 96,
              child: Text(label,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
            ),
            Expanded(
              child: AccessoryName(
                dataId: dataId,
                fallback: 'Not set',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: dataId == null ? cs.onSurfaceVariant : cs.onSurface),
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// A build's display name from its part data ids.
class TestBeyName extends StatelessWidget {
  const TestBeyName({
    super.key,
    required this.loadout,
    this.style,
    this.prefix = '',
  });

  final BeybladeLoadout? loadout;
  final TextStyle? style;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final l = loadout;
    Text text(String s) => Text('$prefix$s',
        maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    if (l == null) return text('Unknown build');
    return ResolvedBeyBuilder(
      loadout: l,
      builder: (context, bey) => text(bey.nomenclatureName),
      loading: (_) => text('…'),
      failed: (_) => text('Unavailable build'),
    );
  }
}

// ── Opponent names ──────────────────────────────────────────────────────────

/// "Opponent 3": a name the app made up when none was typed (opponents are
/// now named after their builds instead).
bool isPlaceholderOpponentLabel(String label) =>
    RegExp(r'^Opponent \d+$').hasMatch(label.trim());

/// The builds' names, joined: "Phoenix Wing 3-60F / Wizard Rod 5-70DB".
/// Empty when none of them can be resolved.
Future<String> opponentNameFromBuilds(List<BeybladeLoadout> beys) async {
  final resolve = sl<ResolveBeybladeUseCase>();
  final names = <String>[];
  for (final b in beys) {
    try {
      final bey = await resolve(b);
      final n = bey?.nomenclatureName.trim() ?? '';
      if (n.isNotEmpty) names.add(n);
    } catch (_) {}
  }
  return names.join(' / ');
}

/// The name to show for an opponent: the one given, or, for a made-up
/// "Opponent N", their builds' names.
Future<String> opponentDisplayName(
    String label, List<BeybladeLoadout> beys) async {
  if (!isPlaceholderOpponentLabel(label) || beys.isEmpty) return label;
  final n = await opponentNameFromBuilds(beys);
  return n.isEmpty ? label : n;
}

/// An opponent's name as text (see [opponentDisplayName]).
class OpponentName extends StatefulWidget {
  const OpponentName(
      {super.key,
      required this.label,
      required this.beys,
      this.style,
      this.prefix = ''});

  final String label;
  final List<BeybladeLoadout> beys;
  final TextStyle? style;
  final String prefix;

  @override
  State<OpponentName> createState() => _OpponentNameState();
}

class _OpponentNameState extends State<OpponentName> {
  late Future<String> _name = opponentDisplayName(widget.label, widget.beys);

  @override
  void didUpdateWidget(OpponentName old) {
    super.didUpdateWidget(old);
    if (old.label != widget.label || old.beys != widget.beys) {
      _name = opponentDisplayName(widget.label, widget.beys);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _name,
      builder: (context, snap) => Text(
          '${widget.prefix}${snap.data ?? widget.label}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: widget.style),
    );
  }
}
