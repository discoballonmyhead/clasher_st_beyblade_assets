import '../../engine/mechanics/keyword.dart';
import '../../engine/model/part_spec.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';

/// The abilities on a bey's parts, each with what it does and the part it
/// comes from.
class AbilityList extends StatelessWidget {
  const AbilityList({super.key, required this.parts});
  final List<PartSpec> parts;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final theme = Theme.of(context);
    final rows = [
      for (final p in parts)
        for (final k in p.keywords)
          if (KeywordRegistry.instance.isAbility(k.id)) (p, k.id),
    ];
    if (rows.isEmpty) {
      return Text(text.noAbilities, style: theme.textTheme.bodySmall);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (p, id) in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.bolt, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: '${text.keywordLabel(id)} (${p.name}): ',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: text.keywordHelp(id)),
              ])),
            ),
          ]),
        ),
    ]);
  }
}
