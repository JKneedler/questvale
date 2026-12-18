import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';

/// A square skill button. In the Soft Bubble style it is a raised keycap
/// in the skill's own colour (red, blue, purple, set per skill in code)
/// with the skill's pixel art on a dark recessed plate of the same hue in
/// the middle — so the colour reads from the rim even when the art itself
/// is busy, and the art keeps a consistent backdrop whether or not it has
/// one drawn in.
class QvSkillButton extends StatelessWidget {
  const QvSkillButton({
    super.key,
    this.onTap,
    this.width,
    this.height,
    required this.skillIconPath,
    required this.skillButtonColor,
    this.darkened = false,
  });

  final VoidCallback? onTap;
  final String skillIconPath;
  final double? width;
  final double? height;
  final SkillButtonColor skillButtonColor;
  final bool darkened;

  @override
  Widget build(BuildContext context) {
    final style = QvPixelStyleScope.of(context);
    if (style != null && style.bubbleLayout) {
      return _buildBubble(style);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: STANDARD_BORDER_MIN_SIZE.width,
        minHeight: STANDARD_BORDER_MIN_SIZE.height,
      ),
      child: GestureDetector(
        onTap: onTap ?? () {},
        child: ColorFiltered(
          colorFilter: darkened
              ? ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.5), BlendMode.srcATop)
              : const ColorFilter.mode(Colors.transparent, BlendMode.color),
          child: SizedBox(
            width: width ?? 64,
            height: height ?? 64,
            child: Stack(
              children: [
                Center(
                  child: FractionallySizedBox(
                    widthFactor: .8,
                    heightFactor: .8,
                    child: Container(
                      color: skillButtonColor.backgroundColor,
                      padding:
                          EdgeInsets.only(left: 2, right: 2, top: 2, bottom: 4),
                      child: Image.asset(
                        skillIconPath,
                        filterQuality: FilterQuality.none,
                        scale: .1,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      foregroundDecoration: BoxDecoration(
                        image: DecorationImage(
                          image: jkAsset(skillButtonColor.borderImagePath),
                          centerSlice: STANDARD_BORDER_SLICE,
                          fit: BoxFit.fill,
                          filterQuality: FilterQuality.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(QvPixelStyle style) {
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
    return GestureDetector(
      onTap: onTap ?? () {},
      child: darkened ? Opacity(opacity: 0.45, child: button) : button,
    );
  }
}
