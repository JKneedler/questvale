import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';

/// The Shield's share of a health bar, as fractions of the bar
/// (vault: Combat Feedback, "Shield on the health bar"): a segment after
/// current health, drawn from the right-hand end inward when health plus
/// Shield would pass the maximum. Null when there's no Shield.
class ShieldSegment {
  final double start;
  final double end;

  const ShieldSegment(this.start, this.end);

  static ShieldSegment? of(
      {required int health, required int shield, required int maxHealth}) {
    if (shield <= 0 || maxHealth <= 0) return null;
    final width = math.min(shield / maxHealth, 1.0);
    final start = math.min(health / maxHealth, 1.0 - width).clamp(0.0, 1.0);
    return ShieldSegment(start, math.min(start + width, 1.0));
  }
}

/// How much Shield an owner's statuses hold (0 when none).
int shieldIn(List<StatusEffectInstance> statuses) {
  for (final effect in statuses) {
    if (effect.effectType == StatusEffectType.shield) {
      return math.max(0, effect.magnitude.round());
    }
  }
  return 0;
}

/// A health text with the Shield after it: "82 +30".
String healthWithShield(String health, int shield) =>
    shield > 0 ? '$health +$shield' : health;

/// A [QvBar] for health with the Shield drawn over it as a pale segment.
class QvShieldedHealthBar extends StatelessWidget {
  final int currentHealth;
  final int maxHealth;
  final int shield;
  final QvInsetBackgroundType insetBackgroundType;
  final double height;
  final int? radius;
  final Widget child;

  const QvShieldedHealthBar({
    super.key,
    required this.currentHealth,
    required this.maxHealth,
    required this.shield,
    required this.insetBackgroundType,
    required this.height,
    this.radius,
    this.child = const SizedBox.shrink(),
  });

  @override
  Widget build(BuildContext context) {
    final segment = ShieldSegment.of(
        health: currentHealth, shield: shield, maxHealth: maxHealth);
    final bar = QvBar(
      currentValue: currentHealth,
      maxValue: maxHealth,
      resource: QvBarResource.health,
      insetBackgroundType: insetBackgroundType,
      height: height,
      radius: radius,
      child: segment == null ? child : const SizedBox.shrink(),
    );
    if (segment == null) return bar;
    final style = QvPixelStyle.standard
        .withRadius(radius ?? QvPixelStyle.standard.radius);
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned.fill(child: bar),
          Positioned.fill(
            child: LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final left = width * segment.start;
              final segmentWidth =
                  math.max(width * (segment.end - segment.start), 4.0);
              return Stack(children: [
                Positioned(
                  left: math.min(left, width - segmentWidth),
                  top: 0,
                  bottom: 0,
                  width: segmentWidth,
                  child: Opacity(
                    opacity: 0.9,
                    child: CustomPaint(
                      painter: QvPixelBoxPainter(
                        style: style,
                        colors: QvInfoChip.glowColors(shieldColor),
                        kind: QvPixelBoxKind.raised,
                      ),
                    ),
                  ),
                ),
              ]);
            }),
          ),
          // The bar's text sits above the Shield so it stays readable.
          Positioned.fill(child: Center(child: child)),
        ],
      ),
    );
  }
}
