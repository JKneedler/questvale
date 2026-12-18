import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/constants.dart';

/// Questvale's own pixel icons, shown with [QvIcon]. The basic controls
/// (plus, close, chevrons...) are [QvIcons], in jk_pixel_ui.
abstract class GameIcons {
  static const heart = QvIconData('images/icons/heart.png', nudgeY: 0.5);
  static const star =
      QvIconData('images/icons/star.png', nudgeX: 0.5, nudgeY: 0.5);
  static const timer = QvIconData('images/icons/timer.png', nudgeX: 0.5);
  static const lock = QvIconData('images/icons/lock.png');
  static const question = QvIconData('images/icons/question.png');
  static const swords = QvIconData('images/icons/swords.png');
  static const flee = QvIconData('images/icons/flee.png');
  static const goldCoin =
      QvIconData('images/icons/gold-coin.png', nudgeX: 0.5, nudgeY: 0.5);

  static const all = [
    heart,
    star,
    timer,
    lock,
    question,
    swords,
    flee,
    goldCoin,
  ];
}

/// The tint for gold and experience icons: the usual yellow, or a deeper gold
/// on light themes, where the yellow fades into the background.
Color goldIconColor(BuildContext context) =>
    Theme.of(context).colorScheme.brightness == Brightness.light
        ? const Color(0xffD6980F)
        : GOLD_COLOR;
