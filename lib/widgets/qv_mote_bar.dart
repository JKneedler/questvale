import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/mage_motes.dart';

// The Mage's motes as one bar split into a slot per mote the bank holds
// (3 to 7 by level): banked Fire motes fill from the left, then Ice, with
// a thin gap between slots. One bar instead of a row of small ones, so
// the bank still fits beside health at 7.
class QvMoteBar extends StatelessWidget {
  final MageMotes motes;
  final int cap;
  final double height;
  final QvInsetBackgroundType insetBackgroundType;

  const QvMoteBar({
    super.key,
    required this.motes,
    required this.cap,
    required this.height,
    this.insetBackgroundType = QvInsetBackgroundType.surface,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final trough = insetBackgroundType.colorsFor(theme);
    const style = QvPixelStyle.standard;
    final fire = motes.fireMotes.clamp(0, cap).toInt();
    final ice = motes.iceMotes.clamp(0, cap - fire).toInt();
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: QvPixelBoxPainter(
          style: style,
          colors: trough,
          kind: QvPixelBoxKind.inset,
        ),
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          final slot = cap > 0 ? width / cap : width;
          // A fill is the whole bar's shape in its colour, cut to its
          // slots: only the bar's own ends are rounded, and the edges
          // between slots are square.
          Widget fill(double left, int count, QvBarResource resource) =>
              Positioned.fill(
                child: ClipRect(
                  clipper: _SpanClipper(left, left + slot * count),
                  child: CustomPaint(
                    painter: QvPixelBoxPainter(
                      style: style,
                      colors: resource.colors,
                      compact: true,
                    ),
                  ),
                ),
              );
          return Stack(
            children: [
              if (fire > 0) fill(0, fire, QvBarResource.fire),
              if (ice > 0) fill(slot * fire, ice, QvBarResource.ice),
              // The gaps that split the bar into slots.
              for (var i = 1; i < cap; i++)
                Positioned(
                  left: slot * i - 1,
                  top: 0,
                  bottom: 0,
                  width: 2,
                  child: ColoredBox(color: trough.dark),
                ),
            ],
          );
        }),
      ),
    );
  }
}

class _SpanClipper extends CustomClipper<Rect> {
  final double left;
  final double right;

  const _SpanClipper(this.left, this.right);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(left, 0, right.clamp(left, size.width), size.height);

  @override
  bool shouldReclip(_SpanClipper old) => old.left != left || old.right != right;
}
