import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// «صوّر وافهم»: what the customer points the camera at. The server adds a
/// short guide for each kind (`lens`), so the octopus answers what matters.
enum SnapLens {
  any('any', Icons.center_focus_strong_rounded),
  invoice('invoice', Icons.receipt_long_rounded),
  medicine('medicine', Icons.medication_rounded),
  car('car', Icons.car_repair_rounded),
  menu('menu', Icons.restaurant_menu_rounded),
  paper('paper', Icons.description_rounded);

  const SnapLens(this.apiName, this.icon);
  final String apiName;
  final IconData icon;

  String label(ChatFlexLocalizations l10n) => switch (this) {
    SnapLens.any => l10n.snapAny,
    SnapLens.invoice => l10n.snapInvoice,
    SnapLens.medicine => l10n.snapMedicine,
    SnapLens.car => l10n.snapCar,
    SnapLens.menu => l10n.snapMenu,
    SnapLens.paper => l10n.snapPaper,
  };

  /// Sent when the customer just takes the photo without typing.
  String question(ChatFlexLocalizations l10n) => switch (this) {
    SnapLens.any => l10n.snapAnyQuestion,
    SnapLens.invoice => l10n.snapInvoiceQuestion,
    SnapLens.medicine => l10n.snapMedicineQuestion,
    SnapLens.car => l10n.snapCarQuestion,
    SnapLens.menu => l10n.snapMenuQuestion,
    SnapLens.paper => l10n.snapPaperQuestion,
  };
}

/// The sheet: pick what it is, then the camera (or a photo you already have).
class SnapLensSheet extends StatefulWidget {
  const SnapLensSheet({super.key, required this.onPick});

  /// Called with the chosen kind and whether to open the camera.
  final void Function(SnapLens lens, {required bool camera}) onPick;

  @override
  State<SnapLensSheet> createState() => _SnapLensSheetState();
}

class _SnapLensSheetState extends State<SnapLensSheet> {
  SnapLens _lens = SnapLens.any;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        key: const ValueKey('snap-sheet'),
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.snapTitle,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.snapIntro,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.15,
              children: [
                for (final lens in SnapLens.values)
                  Material(
                    color: lens == _lens
                        ? ChatFlexColors.orange.withValues(alpha: .16)
                        : scheme.onSurface.withValues(alpha: .06),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(
                        color: lens == _lens
                            ? ChatFlexColors.orange
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: InkWell(
                      key: ValueKey('snap-${lens.apiName}'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => setState(() => _lens = lens),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            lens.icon,
                            size: 28,
                            color: lens == _lens ? ChatFlexColors.orange : null,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            lens.label(l10n),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('snap-camera'),
              style: FilledButton.styleFrom(
                backgroundColor: ChatFlexColors.orange,
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Icons.photo_camera_rounded),
              label: Text(l10n.snapTakePhoto),
              onPressed: () => widget.onPick(_lens, camera: true),
            ),
            TextButton.icon(
              key: const ValueKey('snap-gallery'),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(l10n.snapFromPhotos),
              onPressed: () => widget.onPick(_lens, camera: false),
            ),
          ],
        ),
      ),
    );
  }
}
