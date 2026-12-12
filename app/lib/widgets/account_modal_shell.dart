import 'package:flutter/material.dart';

import '../services/yeke_overlay.dart';
import '../theme/filters.dart';
import '../theme/sway.dart';
import '../theme/ye_ke.dart';
import 'bottom_bar.dart';

/// Presents account cards either in the shell's body overlay (bar stays sharp)
/// or in a route-based dialog that covers the whole screen.
Future<void> showAccountModal(
  BuildContext context, {
  required bool behindBottomBar,
  required Widget Function(VoidCallback onClose) builder,
}) {
  if (behindBottomBar) {
    YekeOverlay.show(builder(YekeOverlay.dismiss));
    return Future.value();
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 250),
    transitionBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
        child: child,
      ),
    ),
    pageBuilder: (dialogContext, _, _) {
      final barHeight =
          kBottomBarHeight + MediaQuery.viewPaddingOf(dialogContext).bottom;
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(dialogContext).pop(),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    bottom: barHeight,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: YeKeFilters.blurSm,
                        child: Container(color: Colors.black45),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: barHeight,
                    child: Container(color: Colors.black45),
                  ),
                ],
              ),
            ),
          ),
          Center(child: builder(() => Navigator.of(dialogContext).pop())),
        ],
      );
    },
  );
}

/// Shared account-card frame: paper card, YEKE mark, and brain halo.
class AccountModalFrame extends StatelessWidget {
  const AccountModalFrame({
    super.key,
    required this.brandLabel,
    required this.haloColor,
    required this.content,
    this.cardColor = YeKe.cream,
  });

  final String brandLabel;
  final Color haloColor;
  final Widget content;
  final Color cardColor;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            Material(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [const SizedBox(height: 56), content],
                ),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              left: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    brandLabel,
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 2,
                      fontFamily: 'Faculty',
                      color: YeKe.night,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: haloColor.withValues(alpha: 0.8),
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox(width: 30, height: 30),
                        ),
                        const YeKeBrain(width: 56),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
