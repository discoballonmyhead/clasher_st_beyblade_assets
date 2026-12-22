// The picture buttons on the catalog pages open the send page on the right entry.
import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/widgets/catalog_extras.dart';
import 'package:clasher_st/features/contributions/contributions_routes.dart';
import 'package:clasher_st/features/contributions/domain/contributions_repository.dart';
import 'package:clasher_st/features/contributions/domain/entities.dart';
import 'package:clasher_st/features/contributions/domain/usecases.dart';
import 'package:clasher_st/features/contributions/presentation/cubit/contribute_cubit.dart';
import 'package:clasher_st/features/contributions/presentation/widgets/contribute_picture_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Repo implements ContributionsRepository {
  @override
  bool get isConfigured => true;
  @override
  Future<ContributionReceipt> submit(ContributionDraft draft, Contributor by) async => const ContributionReceipt('1');
}

class _Me implements ContributorIdentity {
  @override
  Future<Contributor?> current() async => const Contributor(username: 'kai');
}

class _Search implements ContributionTargetSearch {
  @override
  Future<List<ContributionTarget>> search(String type, String query, {int limit = 30}) async => const [];
}

class _Picker implements ContributionPicturePicker {
  @override
  Future<PickedPicture?> pick({bool camera = false}) async => null;
}

const dran = ContributionTarget(type: 'blades', id: '65', name: 'Dran Sword');

void main() {
  setUp(() async {
    await sl.reset();
    sl.registerFactoryParam<ContributeCubit, ContributionTarget?, void>((target, _) => ContributeCubit(
          submit: SubmitContributionUseCase(_Repo(), _Me()),
          search: _Search(),
          picker: _Picker(),
          initialTarget: target,
        ));
  });

  Future<void> open(WidgetTester t, Widget Function(BuildContext) page) async {
    await t.pumpWidget(MaterialApp.router(
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (context, _) => Scaffold(body: page(context))),
        ...ContributionsRoutes.routes,
      ]),
    ));
    await t.pumpAndSettle();
  }

  Finder picked(String name) =>
      find.descendant(of: find.byKey(const ValueKey('contribute-target')), matching: find.text(name));

  testWidgets('no picture yet: opens the send page on that part', (t) async {
    await open(t, (_) => const ContributePictureButton(target: dran));
    await t.tap(find.text('Add a picture'));
    await t.pumpAndSettle();
    expect(picked('Dran Sword'), findsOneWidget);
  });

  testWidgets('with a picture it asks for a better one', (t) async {
    await open(t, (_) => const ContributePictureButton(target: dran, hasPicture: true));
    expect(find.text('Send a better picture'), findsOneWidget);
    expect(find.text('Add a picture'), findsNothing);
  });

  for (final (label, kind) in [
    ('Add a portrait', ContributionKind.image),
    ('Add a full-body picture', ContributionKind.fullBodyImage),
  ]) {
    testWidgets('blader pop-up: $label', (t) async {
      await open(
        t,
        (context) => TextButton(
          onPressed: () => showBladerSheet(context, const Blader(bladerId: 'BL1', name: 'Blader One')),
          child: const Text('open'),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(picked('Blader One'), findsOneWidget);
      final choice = t.widget<SegmentedButton<ContributionKind>>(find.byKey(const ValueKey('contribute-kind')));
      expect(choice.selected, {kind});
    });
  }
}
