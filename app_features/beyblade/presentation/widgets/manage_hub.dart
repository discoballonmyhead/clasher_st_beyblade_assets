import 'package:clasher_st/core/constants/trc_constant_tokens.dart';
import 'package:clasher_st/core/services/translation/translation_helper.dart';
import 'package:clasher_st/core/ui/ui_hub.dart';
import 'package:clasher_st/features/bey_arena/routes/bey_arena_routes.dart';
import 'package:clasher_st/features/bey_testing/bt_routes/bey_test_routes.dart';
import 'package:clasher_st/features/beyblade/b_routes/beyblade_routes.dart';
import 'package:clasher_st/features/store_tracker/route_build/store_tracker_routes.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:clasher_st/core/theme/icons/clasher_icon_font.dart';
// =============================================================================
// BEYBLADE HOME — MANAGE: the options grouped into panels (your gear, build &
// test, explore, app), as picture tiles or a list (PictureHub, core/ui).
// Pictures: assets/images/beyblade_home/<key>.webp.
// =============================================================================

class BeybladeManageHub extends StatelessWidget {
  const BeybladeManageHub({super.key});

  @override
  Widget build(BuildContext context) {
    HubItem item(String key, IconData icon, int color, String title,
            String subtitle, String route) =>
        HubItem(
          asset: 'assets/images/beyblade_home/$key.webp',
          icon: icon,
          color: Color(color),
          title: title,
          subtitle: subtitle,
          onTap: () => context.push(route),
        );
    return PictureHub(
      title: TrTokens.manageTxt.tr,
      prefKey: 'beyblade_home_manage_view',
      groups: [
        HubGroup(
            title: 'Your gear',
            //  icon: Icons.inventory_2_outlined,
            showIcon: false,
            items: [
              item(
                  'collection',
                  ClasherCustomIcons.collectionboxicon,
                  0xFF2A6BF5,
                  TrTokens.colHead.tr,
                  TrTokens.myCollectionCardSub.tr,
                  BeybladeRoutes.inventory),
              // item('wishlist', Icons.favorite_border, 0xFFED4D8C, TrTokens.colWishlist.tr, TrTokens.wishlistCardSub.tr,
              //     BeybladeRoutes.wishlist),
              item(
                  'kits',
                  ClasherCustomIcons.kits,
                  0xFF14B3A6,
                  TrTokens.kitsPageTitle.tr,
                  TrTokens.kitsCardSubtitle.tr,
                  BeybladeRoutes.partLists),
            ]),
        HubGroup(
            title: 'Build & test',
            // icon: Icons.construction_outlined,
            showIcon: false,
            items: [
              item(
                  'decks',
                  ClasherCustomIcons.decksicon,
                  0xFF8C5CF5,
                  TrTokens.decksCombosCardTitle.tr,
                  TrTokens.decksCombosCardSub.tr,
                  BeybladeRoutes.combosDecks),
              item(
                  'testing',
                  ClasherCustomIcons.testingicon,
                  0xFF33C759,
                  TrTokens.testingCardTitle.tr,
                  TrTokens.testingCardSub.tr,
                  BeyTestRoutes.home),
            ]),
        HubGroup(
            title: 'Bey Arena',
            showIcon: false,
            items: [
              item(
                  'arena',
                  Icons.stadium_outlined,
                  0xFFE0453A,
                  'Game',
                  'Launch, battle, level up and clear stages',
                  BeyArenaRoutes.hub),
              item(
                  'arena_simulator',
                  Icons.science_outlined,
                  0xFF2AA8C4,
                  'Simulator',
                  'Any beys, any stadium: watch, step, see the odds',
                  BeyArenaRoutes.simulator),
            ]),
        HubGroup(
            title: 'Explore',
            //  icon: Icons.travel_explore,
            showIcon: false,
            items: [
              item(
                  'meta_img',
                  ClasherCustomIcons.analyticsicon,
                  0xFFF9AD1F,
                  'Meta & trends',
                  'What wins right now, part by part',
                  BeybladeRoutes.meta),
              item(
                  'stores',
                  Icons.storefront_outlined,
                  0xFFF97326,
                  TrTokens.storeTrackerHead.tr,
                  TrTokens.storeTrackerHomeSubhead.tr,
                  StoreTrackerRoutes.list),
            ]),
        // HubGroup(title: 'App', icon: Icons.tune, items: [
        //   item(
        //       'settings',
        //       Icons.settings_outlined,
        //       0xFF7385A3,
        //       TrTokens.settingsDataCardTitle.tr,
        //       TrTokens.settingsDataCardSub.tr,
        //       SettingsRoutes.home),
        // ]),
      ],
    );
  }
}
