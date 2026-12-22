import 'package:clasher_st/core/widgets/holow_components.dart';
import 'package:clasher_st/features/contributions/contributions_routes.dart';
import 'package:clasher_st/features/contributions/domain/entities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// "Add a picture" on a part, box or accessory page: opens the send page with [target] already picked.
class ContributePictureButton extends StatelessWidget {
  const ContributePictureButton({super.key, required this.target, this.hasPicture = false});

  /// What the page shows.
  final ContributionTarget target;

  /// The catalog already has a picture of it: then it asks for a better one.
  final bool hasPicture;

  @override
  Widget build(BuildContext context) => HoloActionButton(
        label: hasPicture ? 'Send a better picture' : 'Add a picture',
        icon: Icons.add_a_photo_outlined,
        variant: HoloButtonVariant.outline,
        dense: true,
        onPressed: () => context.push(ContributionsRoutes.send, extra: target),
      );
}
