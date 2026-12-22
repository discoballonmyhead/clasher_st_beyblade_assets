import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/bey_tests_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/test_session_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/pages/bey_tests_home_page.dart';
import 'package:clasher_st/features/bey_testing/presentation/pages/matchup_score_page.dart';
import 'package:clasher_st/features/bey_testing/presentation/pages/test_session_page.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// Routes for the testing feature. Add `...BeyTestRoutes.routes` to your
/// top-level GoRouter routes list, and link to [home] from wherever the
/// feature should be reachable (e.g. the Beyblade home or the drawer).
class BeyTestRoutes {
  BeyTestRoutes._();

  static const home = '/tests'; //dopne
  static String session(String id) => '/tests/$id';
  static String matchup(String id, String matchupId) =>
      '/tests/$id/matchups/$matchupId';

  static final List<RouteBase> routes = [
    GoRoute(
      path: home,
      builder: (context, state) => BlocProvider.value(
        value: sl<BeyTestsCubit>()..load(),
        child: const BeyTestsHomePage(),
      ),
      routes: [
        GoRoute(
          path: ':id',
          builder: (context, state) => BlocProvider(
            create: (_) =>
                sl<TestSessionCubit>(param1: state.pathParameters['id']!)
                  ..load(),
            child: const TestSessionPage(),
          ),
          routes: [
            GoRoute(
              path: 'matchups/:matchupId',
              builder: (context, state) {
                final matchupId = state.pathParameters['matchupId']!;
                // Opened from the test page: share its cubit so both pages
                // show the same live state. Opened directly (deep link):
                // load a fresh one.
                final shared = state.extra;
                if (shared is TestSessionCubit && !shared.isClosed) {
                  return BlocProvider.value(
                    value: shared,
                    child: MatchupScorePage(matchupId: matchupId),
                  );
                }
                return BlocProvider(
                  create: (_) =>
                      sl<TestSessionCubit>(param1: state.pathParameters['id']!)
                        ..load(),
                  child: MatchupScorePage(matchupId: matchupId),
                );
              },
            ),
          ],
        ),
      ],
    ),
  ];
}
