import 'package:clasher_st/core/constants/app_constants.dart';
import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/features/insights/presentation/pages/meta_trends_page.dart';
import 'package:clasher_st/core/router/route_kit.dart';
import 'package:clasher_st/features/beyblade/presentation/cubit/combo_decks_paged_cubit/combo_decks_paged_cubit.dart';
import 'package:clasher_st/features/beyblade/presentation/cubit/part_list_editcubit/part_list_edit_cubit.dart';
import 'package:clasher_st/features/beyblade/domain/entities/entities.dart';
import 'package:clasher_st/features/beyblade/presentation/cubit/parts_list_cubit/parts_list_cubit.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/bey_builder_page.dart';
import 'package:clasher_st/features/beyblade/presentation/deck_export/deck_export_page.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/beyblade_home.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/combo_decks_page.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/detail_page.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/part_list_edit_page.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/part_lists_page.dart';
import 'package:clasher_st/features/beyblade/presentation/pages/part_search_page.dart';
import 'package:clasher_st/features/beyblade_tcg/presentation/tcg_cards_page.dart';
import 'package:clasher_st/features/user_collection/presentation/cubit/build_readiness_cubit/build_readiness_cubit.dart';
import 'package:clasher_st/features/user_collection/presentation/pages/build_readiness_page.dart';
import 'package:clasher_st/features/user_collection/presentation/pages/quick_add_page.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:clasher_st/features/beyblade/parts_list.dart';

class BeybladeRoutes {
  BeybladeRoutes._();

  static const String builder = '/beyblade/builder';
  static const String builderName = 'beybladeBuilder';
  static const String assets = '/beyblade/assets';
  static const String assetsName = 'beybladeAssets';
  static const String search = '/beyblade/search';
  static const String combosDecks = '/beyblade/combos-decks';
  static const String detail = '/beyblade/detail';
  static const String inventory = '/beyblade/inventory';
  static const String wishlist = '/beyblade/wishlist';
  static const String analytics = '/beyblade/analytics';
  static const String lent = '/beyblade/lent';
  static const String borrowed = '/beyblade/borrowed';
  static const String backup = '/beyblade/backup';
  static const String collectionAdd = '/beyblade/collection/add';
  static const String buildCheck = '/beyblade/collection/build-check';

  /// Saved tournament kits (ban lists, allowed parts, pools, deck kits).
  static const String partLists = '/beyblade/part-lists';
  static const String partListNew = '$partLists/new';

  /// A new kit of [kind] (`?kind=deck`).
  static String partListNewOf(PartListKind kind) =>
      '$partListNew?kind=${kind.toJson()}';
  static String partListEdit(String id) => '$partLists/$id';

  /// Beyblade TCG cards (separate hobby, same catalog download).
  static const String tcg = '/beyblade/tcg';

  /// Deck image export (extra: DeckExportArgs).
  static const String deckExport = '/beyblade/deck-image';

  /// LEGACY address: tutorials are the Socials → Tutorials tab now; old
  /// links go there.
  static const String tutorials = '/beyblade/tutorials';

  /// Meta & trends (moved here from Insights).
  static const String meta = '/beyblade/meta';

  static List<RouteBase> get routes => [
        GoRoute(
          path: builder,
          name: builderName,
          // extra: a BeybladeLoadout to start from (a stock combo's
          // "Open in builder"); nothing = an empty build.
          builder: (_, state) => BeyBuilderPage(
            initialLoadout: state.extra is BeybladeLoadout
                ? state.extra as BeybladeLoadout
                : null,
          ),
        ),
        GoRoute(
          path: assets,
          name: assetsName,
          builder: (_, __) => const BeybladeHomePage(), //done
        ),
        GoRoute(
          path: search,
          builder: (_, __) => const PartSearchPage(),
        ), //done
        GoRoute(
          path: combosDecks,
          builder: (context, state) => MultiBlocProvider(
            providers: [
              BlocProvider<CombosPageCubit>(
                create: (_) => sl<CombosPageCubit>()..load(),
              ),
              BlocProvider<DecksPageCubit>(
                create: (_) => sl<DecksPageCubit>()..load(),
              ),
            ],
            child: const CombosDecksPage(), //done partially TODO CHECK AGAIn
          ),
        ),
        GoRoute(
          path: detail,
          builder: (context, state) => state.extra is DetailSubject
              ? DetailPage(subject: state.extra as DetailSubject)
              : const LinkProblemPage(),
        ),
        GoRoute(
          path: inventory,
          builder: (_, __) => const UserCollectionPage(), //done
        ),
        GoRoute(
          path: collectionAdd,
          builder: (_, __) => const QuickAddPage(), //done
        ),
        GoRoute(
          path: buildCheck,
          builder: (_, __) => MultiBlocProvider(
            providers: [
              BlocProvider<InventoryCubit>.value(value: sl<InventoryCubit>()),
              BlocProvider<WishlistCubit>.value(value: sl<WishlistCubit>()),
              BlocProvider(create: (_) => sl<BuildReadinessCubit>()),
            ],
            child: const BuildReadinessPage(),
          ),
        ),
        GoRoute(path: wishlist, builder: (_, __) => const WishlistPage()),
        GoRoute(
          path: partLists,
          builder: (_, __) => BlocProvider(
            create: (_) => sl<PartListsCubit>()..load(),
            child: const PartListsPage(),
          ),
          routes: [
            // 'new' must come before ':id'.
            GoRoute(
              path: 'new',
              builder: (_, state) => BlocProvider(
                create: (_) => sl<PartListEditCubit>()
                  ..open(null,
                      kind: PartListKind.fromJson(
                          state.uri.queryParameters['kind'])),
                child: const PartListEditPage(), //done
              ),
            ),
            GoRoute(
              path: ':id',
              builder: (_, state) => BlocProvider(
                create: (_) =>
                    sl<PartListEditCubit>()..open(state.pathParameters['id']),
                child: const PartListEditPage(), //done
              ),
            ),
          ],
        ),

        GoRoute(path: tcg, builder: (_, __) => const TcgCardsPage()),
        GoRoute(
          path: deckExport,
          builder: (_, state) => DeckExportPage(
            args: state.extra is DeckExportArgs
                ? state.extra as DeckExportArgs
                : null,
          ),
        ),
        GoRoute(
            path: tutorials,
            redirect: (_, __) => '${AppConstants.shellExplore}?tab=tutorials'),
        GoRoute(path: meta, builder: (_, __) => const MetaTrendsPage()),
        GoRoute(
          path: analytics,
          builder: (_, __) => const CollectionAnalyticsPage(),
        ),
        GoRoute(
          path: lent,
          builder: (_, __) => const LendBorrowRecordsPage(lending: true),
        ),
        GoRoute(
          path: borrowed,
          builder: (_, __) => const LendBorrowRecordsPage(lending: false),
        ),
        GoRoute(
          path: backup,
          builder: (_, __) => BlocProvider(
            create: (_) => sl<BackupCubit>(),
            child: const BackupPage(),
          ),
        ),
      ];
}
