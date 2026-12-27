import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/game_icons.dart';

/// A square skill button: a raised keycap
/// in the skill's own colour (red, blue, purple, set per skill in code)
/// with the skill's pixel art on a dark recessed plate of the same hue in
/// the middle — so the colour reads from the rim even when the art itself
/// is busy, and the art keeps a consistent backdrop whether or not it has
/// one drawn in. A Mastered skill (vault: Skills Overview → Mastery) gets a
/// gold star badge on its top-right corner.
class QvSkillButton extends StatelessWidget {
  const QvSkillButton({
    super.key,
    this.onTap,
    this.width,
    this.height,
    required this.skillIconPath,
    required this.skillButtonColor,
    this.darkened = false,
    this.mastered = false,
  });

  final VoidCallback? onTap;
  final String skillIconPath;
  final double? width;
  final double? height;
  final SkillButtonColor skillButtonColor;
  final bool darkened;
  final bool mastered;

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final size = width ?? height ?? 64;
    final trim = skillButtonColor.primaryColor;
    final rim = QvPixelColors(
      main: trim,
      light: Color.lerp(trim, Colors.white, 0.35)!,
      dark: Color.lerp(trim, Colors.black, 0.35)!,
    );
    final plateMain = skillButtonColor.backgroundColor;
    final plate = QvPixelColors(
      main: plateMain,
      light: Color.lerp(plateMain, Colors.white, 0.15)!,
      dark: Color.lerp(plateMain, Colors.black, 0.4)!,
    );
    final px = style.px.toDouble();
    final depth = (style.lip + style.shadow) * px;
    // The coloured rim is three art pixels wide at any size.
    final rimWidth = 3 * px;
    final button = SizedBox(
      width: size,
      height: height ?? size,
      child: QvPixelBox(
        style: style,
        colors: rim,
        padding:
            EdgeInsets.fromLTRB(rimWidth, rimWidth, rimWidth, rimWidth + depth),
        child: QvPixelBox(
          style: style.withRadius(4),
          colors: plate,
          kind: QvPixelBoxKind.inset,
          padding: EdgeInsets.all(px),
          child: Center(
            child: Image.asset(
              skillIconPath,
              filterQuality: FilterQuality.none,
              fit: BoxFit.contain,
              width: double.infinity,
              height: double.infinity,
            ),
          ),
        ),
      ),
    );
    final badgeSize = (size * 0.32).clamp(14.0, 22.0).toDouble();
    final marked = !mastered
        ? button
        : Stack(
            clipBehavior: Clip.none,
            children: [
              button,
              Positioned(
                top: -badgeSize * 0.25,
                right: -badgeSize * 0.25,
                child: QvPixelBox(
                  style: style.withRadius(3),
                  colors: QvPixelColors(
                    main: const Color(0xff2A2418),
                    light: const Color(0xff4A3F28),
                    dark: const Color(0xff120F0A),
                  ),
                  compact: true,
                  padding: EdgeInsets.all(px),
                  child: QvIcon(GameIcons.star,
                      size: badgeSize - 2 * px - 2,
                      color: goldIconColor(context)),
                ),
              ),
            ],
          );
    return GestureDetector(
      onTap: onTap ?? () {},
      child: darkened ? Opacity(opacity: 0.45, child: marked) : marked,
    );
  }
}
