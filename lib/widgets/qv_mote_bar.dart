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
              // The gaps that split the bar into slots, with each slot's
              // corners beside a gap bevelled by one art pixel.
              if (cap > 1)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SlotGapPainter(
                      count: cap,
                      color: trough.dark,
                      artPixel: style.px.toDouble(),
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}

// The gaps between mote slots: a 2px bar per gap, with a two-step stair
// notched off both neighbouring slots at the top and bottom, so each
// slot's edges beside a gap read as a small stepped bevel (not rounded).
class _SlotGapPainter extends CustomPainter {
  final int count;
  final Color color;
  final double artPixel;

  const _SlotGapPainter(
      {required this.count, required this.color, required this.artPixel});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = false;
    final slot = size.width / count;
    final px = artPixel;
    for (var i = 1; i < count; i++) {
      final x = slot * i;
      // The gap itself.
      canvas.drawRect(Rect.fromLTRB(x - 1, 0, x + 1, size.height), paint);
      // The bevels: a two-step stair on each side, top and bottom — two
      // art pixels off the outer row, one off the next.
      for (var step = 0; step < 2; step++) {
        final reach = px * (2 - step);
        final top = px * step;
        canvas.drawRect(
            Rect.fromLTRB(x - 1 - reach, top, x + 1 + reach, top + px), paint);
        canvas.drawRect(
            Rect.fromLTRB(x - 1 - reach, size.height - top - px, x + 1 + reach,
                size.height - top),
            paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SlotGapPainter old) =>
      old.count != count || old.color != color || old.artPixel != artPixel;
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
