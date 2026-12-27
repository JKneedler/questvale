import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/shadow_service.dart';

// The Rogue's Shadow bar (vault: Rogue skill tree, Shadow), in SHADOW_COLOR
// (5CE1A6). It refills on the clock, so it settles [shadow] to now and
// redraws every 30 seconds. While the lurk delay holds the refill it says
// so ("Lurking… 42m"), so a bar that isn't filling never looks like a bug.
class QvShadowBar extends StatefulWidget {
  static const resource = QvBarResource(
      colors: QvPixelColors(
          main: Color(0xff5ce1a6),
          light: Color(0xffaaf0cf),
          dark: Color(0xff2fb57a)));

  final RogueShadow shadow;
  final double height;
  final QvInsetBackgroundType? insetBackgroundType;

  const QvShadowBar(
      {super.key,
      required this.shadow,
      required this.height,
      this.insetBackgroundType});

  // The words inside the bar at [now]: the lurk countdown while it holds
  // the refill, else the amount. Pure.
  static String label(RogueShadow shadow, DateTime now) {
    final lurk = ShadowService.lurkLeft(shadow, now);
    if (lurk != null) {
      final minutes = (lurk.inSeconds / 60).ceil();
      if (minutes < 60) return 'Lurking… ${minutes}m';
      final rest = minutes % 60;
      return 'Lurking… ${minutes ~/ 60}h${rest > 0 ? ' ${rest}m' : ''}';
    }
    return '${ShadowService.settle(shadow, now).value} Shadow';
  }

  @override
  State<QvShadowBar> createState() => _QvShadowBarState();
}

class _QvShadowBarState extends State<QvShadowBar> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = Clock.now();
    final settled = ShadowService.settle(widget.shadow, now);
    return QvBar(
      currentValue: settled.value,
      maxValue: RogueShadow.cap,
      resource: QvShadowBar.resource,
      height: widget.height,
      insetBackgroundType:
          widget.insetBackgroundType ?? QvInsetBackgroundType.surface,
      child: Text(
        QvShadowBar.label(widget.shadow, now),
        maxLines: 1,
        overflow: TextOverflow.clip,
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
