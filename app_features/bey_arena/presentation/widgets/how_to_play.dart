import '../../engine/mechanics/keyword.dart';
import '../../engine/sim/events.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';

/// The rules and every ability, as a sheet.
Future<void> showHowToPlay(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => HowToPlay(controller: scroll),
      ),
    );

class HowToPlay extends StatelessWidget {
  const HowToPlay({super.key, this.controller});
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final head = Theme.of(context)
        .textTheme
        .titleMedium
        ?.copyWith(fontWeight: FontWeight.w800);
    final ids = KeywordRegistry.instance.abilityIds.toList()
      ..sort((a, b) => text.keywordLabel(a).compareTo(text.keywordLabel(b)));
    Widget row(String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(body),
          ]),
        );
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(text.howToPlay, style: head),
        const SizedBox(height: 10),
        for (final (t, b) in text.rules) row(t, b),
        const SizedBox(height: 8),
        Text(text.finishesTitle, style: head),
        const SizedBox(height: 10),
        for (final r in KoReason.values)
          if (r != KoReason.time) row(text.finish(r), text.finishHelp(r)),
        const SizedBox(height: 8),
        Text(text.abilities, style: head),
        const SizedBox(height: 10),
        for (final id in ids) row(text.keywordLabel(id), text.keywordHelp(id)),
      ],
    );
  }
}
