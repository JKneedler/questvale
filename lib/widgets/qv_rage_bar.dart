import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/warrior_rage.dart';

// The Warrior's Rage bar (vault: Warrior skill tree, Rage → UI), in
// RAGE_COLOR (FF6231), with the amount inside it like the health bar.
class QvRageBar extends StatelessWidget {
  static const resource = QvBarResource(
      colors: QvPixelColors(
          main: Color(0xffff6231),
          light: Color(0xffffb39c),
          dark: Color(0xffe63a04)));

  final WarriorRage rage;
  final double height;
  final QvInsetBackgroundType? insetBackgroundType;

  const QvRageBar(
      {super.key,
      required this.rage,
      required this.height,
      this.insetBackgroundType});

  @override
  Widget build(BuildContext context) {
    return QvBar(
      currentValue: rage.rage,
      maxValue: WarriorRage.cap,
      resource: resource,
      height: height,
      insetBackgroundType: insetBackgroundType ?? QvInsetBackgroundType.surface,
      child: Text(
        '${rage.rage} Rage',
        style: QvType.small.copyWith(
          color: Colors.white,
          height: 1,
          shadows: const [
            Shadow(color: Colors.black, offset: Offset(1, 1)),
            Shadow(color: Colors.black, offset: Offset(-1, 1)),
            Shadow(color: Colors.black, offset: Offset(1, -1)),
            Shadow(color: Colors.black, offset: Offset(-1, -1)),
          ],
        ),
      ),
    );
  }
}
