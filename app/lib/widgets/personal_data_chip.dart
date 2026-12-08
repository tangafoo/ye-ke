import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

/// A tiny "chip on a card" mark for saved personal data: the astroboy card
/// with a stand-coloured chip inset, reused in the grievance form header and
/// the Profile settings row.
class PersonalDataChip extends StatelessWidget {
  const PersonalDataChip({super.key, this.width = 38, this.height = 22});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = height * 0.18;
    return Container(
      width: width,
      height: height,
      padding: EdgeInsets.all(radius),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: YeKe.astroboy.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.42,
        heightFactor: 0.5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: YeKe.stand,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
