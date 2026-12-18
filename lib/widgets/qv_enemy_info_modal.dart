import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class QvEnemyInfoModal extends StatelessWidget {
  final EnemyData enemyData;
  const QvEnemyInfoModal({super.key, required this.enemyData});

  static Future<void> showModal(BuildContext context, EnemyData enemyData) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return QvEnemyInfoModal(
          enemyData: enemyData,
        );
      },
    );
  }

  double _calculateMaxElementsHeight() {
    double maxHeight = 24;
    if (enemyData.immunities.isNotEmpty) {
      double immunitiesHeight = enemyData.immunities.length * 18;
      if (immunitiesHeight > maxHeight) {
        maxHeight = immunitiesHeight;
      }
    }
    if (enemyData.resistances.isNotEmpty) {
      double resistancesHeight = enemyData.resistances.length * 18;
      if (resistancesHeight > maxHeight) {
        maxHeight = resistancesHeight;
      }
    }
    if (enemyData.weaknesses.isNotEmpty) {
      double weaknessesHeight = enemyData.weaknesses.length * 18;
      if (weaknessesHeight > maxHeight) {
        maxHeight = weaknessesHeight;
      }
    }
    return maxHeight;
  }

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final themeId = context.watch<ThemeCubit>().state.theme.id;
    final pixelStyle = QvPixelStyleScope.of(context);
    final bubble = pixelStyle?.bubbleLayout ?? false;
    final dividerColor = bubble
        ? colorScheme.onSurface.withValues(alpha: 0.12)
        : colorScheme.secondary;
    final content = Column(
      spacing: 8,
      children: [
        Row(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.only(left: 8),
                height: 50,
                child: _TexturedBox(
                  width: 260,
                  padding: const EdgeInsets.only(left: 16),
                  assetPath: enemyData.rarity.buttonAssetPath,
                  raisedColors: enemyData.rarity.pixelColors,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      enemyData.name,
                      style: TextStyle(
                        fontSize: bubble ? 26 : 32,
                        color: bubble
                            ? Colors.black.withValues(alpha: 0.8)
                            : colorScheme.secondary,
                      ),
                      textAlign: TextAlign.start,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: SizedBox.shrink()),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.only(right: 12),
                height: 50,
                width: 40,
                child: bubble
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: QvPixelGlyph(
                          type: QvPixelGlyphType.close,
                          size: 16,
                          color: colorScheme.onSurface,
                        ),
                      )
                    : Text(
                        'x',
                        style: QvTextStyles.display
                            .copyWith(color: colorScheme.onSurface),
                        textAlign: TextAlign.end,
                      ),
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.only(left: 12, right: 12),
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QvCardBorder(
                rarityBorderAssetPath: enemyData.rarity.borderAssetPath,
                rarityColors: enemyData.rarity.pixelColors,
                width: 100,
                height: 140,
                bgColor: bubble ? colorScheme.surface : colorScheme.secondary,
                child: Image.asset(
                  'images/enemies/${enemyData.id.toLowerCase()}.png',
                  filterQuality: FilterQuality.none,
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.only(left: 12, right: 12),
                  height: 140,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      EnemyInfoLine(
                          label: 'Type',
                          value: enemyData.enemyType.name.toUpperCase()),
                      Center(
                        child: Container(
                          height: 1.5,
                          width: 175,
                          color: dividerColor,
                        ),
                      ),
                      EnemyInfoLine(
                          label: 'Rarity',
                          value: enemyData.rarity.name.toUpperCase()),
                      Center(
                        child: Container(
                          height: 1.5,
                          width: 175,
                          color: dividerColor,
                        ),
                      ),
                      EnemyInfoLine(
                          label: 'Health', value: enemyData.health.toString()),
                      Center(
                        child: Container(
                          height: 1.5,
                          width: 175,
                          color: dividerColor,
                        ),
                      ),
                      EnemyInfoLine(
                          label: 'Exp.',
                          value: enemyData.experience.toString()),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.only(left: 12, right: 12),
          height: 325,
          width: 320,
          child: QvFadingScrollable(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 320,
                    height: 26 + // Title height
                        10 + // Container padding
                        _calculateMaxElementsHeight(),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      spacing: 8,
                      children: [
                        ElementsView(
                          title: 'Immunities',
                          elements: enemyData.immunities,
                          height: 10 + _calculateMaxElementsHeight(),
                        ),
                        Container(
                          width: 1.5,
                          height: 26 + 10 + _calculateMaxElementsHeight() * .75,
                          color: dividerColor,
                        ),
                        ElementsView(
                          title: 'Resistances',
                          elements: enemyData.resistances,
                          height: 10 + _calculateMaxElementsHeight(),
                        ),
                        Container(
                          width: 1.5,
                          height: 26 + 10 + _calculateMaxElementsHeight() * .75,
                          color: dividerColor,
                        ),
                        ElementsView(
                          title: 'Weaknesses',
                          elements: enemyData.weaknesses,
                          height: 10 + _calculateMaxElementsHeight(),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.only(left: 12, right: 12),
                    height: 30,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Attacks',
                            style: QvTextStyles.label
                                .copyWith(color: colorScheme.onSecondary),
                            textAlign: TextAlign.start,
                          ),
                        ),
                        SizedBox(
                            width: 50,
                            child: Text(
                              'DMG',
                              style: QvTextStyles.body
                                  .copyWith(color: colorScheme.onSecondary),
                              textAlign: TextAlign.center,
                            )),
                        SizedBox(
                            width: 50,
                            child: Text(
                              'SPD',
                              style: QvTextStyles.body
                                  .copyWith(color: colorScheme.onSecondary),
                              textAlign: TextAlign.center,
                            )),
                        SizedBox(
                            width: 50,
                            child: Text(
                              'TYPE',
                              style: QvTextStyles.body
                                  .copyWith(color: colorScheme.onSecondary),
                              textAlign: TextAlign.center,
                            )),
                      ],
                    ),
                  ),
                  _TexturedBox(
                    height: enemyData.attacks.length * 53,
                    assetPath:
                        'images/ui/backgrounds/$themeId/background-secondary.png',
                    child: ListView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: enemyData.attacks.length,
                      itemBuilder: (context, index) {
                        return EnemyAttackView(
                          attack: enemyData.attacks[index],
                          includeSeparator:
                              index != enemyData.attacks.length - 1,
                        );
                      },
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.only(left: 12, right: 12),
                    height: 30,
                    child: Row(
                      children: [
                        Expanded(
                            child: Text(
                          'Drops',
                          style: QvTextStyles.label
                              .copyWith(color: colorScheme.onSecondary),
                          textAlign: TextAlign.start,
                        )),
                        SizedBox(
                            width: 80,
                            child: Text(
                              'USES',
                              style: QvTextStyles.body
                                  .copyWith(color: colorScheme.onSecondary),
                              textAlign: TextAlign.center,
                            )),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    height: 82.0 * enemyData.drops.length,
                    child: ListView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: enemyData.drops.length,
                      itemBuilder: (context, index) {
                        return EnemyDropView(
                            enemyName: enemyData.name,
                            drop: enemyData.drops[index]);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    if (bubble) {
      return Center(
        child: SizedBox(
          width: 360,
          height: 560,
          child: QvMetalCornerBorder(
            color: colorScheme.surfaceContainer,
            padding: const EdgeInsets.all(6),
            child: content,
          ),
        ),
      );
    }
    return Center(
      child: SizedBox(
        width: 360,
        height: 560,
        child: Stack(
          children: [
            Center(
              child: FractionallySizedBox(
                widthFactor: .95,
                heightFactor: .95,
                child: Container(
                  color: colorScheme.surface,
                  padding: const EdgeInsets.all(6),
                  child: content,
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    image: DecorationImage(
                      image: jkAsset(
                          'images/ui/borders/$themeId/border-primary-metal-edge.png'),
                      centerSlice: METAL_CORNER_BORDER_SLICE,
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
    );
  }
}

class EnemyInfoLine extends StatelessWidget {
  const EnemyInfoLine({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style:
                  QvTextStyles.label.copyWith(color: colorScheme.onSecondary),
            ),
          ),
          Text(
            value,
            style: QvTextStyles.label.copyWith(color: colorScheme.onSecondary),
          ),
        ],
      ),
    );
  }
}

class ElementsView extends StatelessWidget {
  final String title;
  final List<DamageType> elements;
  final double height;

  const ElementsView(
      {super.key,
      required this.title,
      required this.elements,
      required this.height});

  String _capitalize(String string) {
    return string.substring(0, 1).toUpperCase() + string.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final themeId = context.watch<ThemeCubit>().state.theme.id;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: QvTextStyles.detail.copyWith(color: colorScheme.onSecondary),
            textAlign: TextAlign.center,
          ),
          _TexturedBox(
            height: height,
            assetPath:
                'images/ui/backgrounds/$themeId/background-secondary.png',
            padding:
                const EdgeInsets.only(left: 8, right: 8, top: 4, bottom: 6),
            child: elements.isNotEmpty
                ? SizedBox(
                    child: ListView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: elements.length,
                      itemBuilder: (context, index) {
                        return SizedBox(
                          height: 18,
                          child: Text(
                            _capitalize(elements[index].name),
                            style: QvTextStyles.note
                                .copyWith(color: elements[index].color),
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    ),
                  )
                : SizedBox(
                    height: 18,
                    child: Text(
                      'None',
                      style: QvTextStyles.note
                          .copyWith(color: colorScheme.onSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class EnemyAttackView extends StatelessWidget {
  final EnemyAttackData attack;
  final bool includeSeparator;
  const EnemyAttackView(
      {super.key, required this.attack, this.includeSeparator = true});

  String _capitalize(String string) {
    return string.substring(0, 1).toUpperCase() + string.substring(1);
  }

  String _getAttackCooldown(double cooldown) {
    int hours = cooldown.floor();
    int minutes = ((cooldown % 1) * 60).round();
    return '$hours:${minutes.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.only(left: 12, right: 12),
          height: 50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Expanded(
                child: Text(
                  attack.name,
                  style: QvTextStyles.label
                      .copyWith(color: colorScheme.onSecondary),
                  textAlign: TextAlign.start,
                ),
              ),
              AttackAttributeSlice(value: attack.damage.toString()),
              AttackAttributeSlice(value: _getAttackCooldown(attack.cooldown)),
              AttackAttributeSlice(
                  value: _capitalize(attack.damageType.name),
                  color: attack.damageType.color),
            ],
          ),
        ),
        if (includeSeparator)
          Container(
            width: 240,
            height: 1.5,
            color: (QvPixelStyleScope.of(context)?.bubbleLayout ?? false)
                ? colorScheme.onSurface.withValues(alpha: 0.12)
                : colorScheme.surface,
          ),
      ],
    );
  }
}

class AttackAttributeSlice extends StatelessWidget {
  final String value;
  final Color? color;
  const AttackAttributeSlice({super.key, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 50,
      // Shrinks a long value ("Physical") to fit rather than wrapping it.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: QvTextStyles.note
              .copyWith(color: color ?? colorScheme.onSecondary),
          textAlign: TextAlign.center,
          softWrap: false,
        ),
      ),
    );
  }
}

class EnemyDropView extends StatelessWidget {
  final String enemyName;
  final EnemyDropData drop;
  const EnemyDropView({super.key, required this.enemyName, required this.drop});

  String _capitalize(String string) {
    return string.substring(0, 1).toUpperCase() + string.substring(1);
  }

  String _getDropString() {
    return drop.itemQuantityMin == drop.itemQuantityMax
        ? '${(drop.dropChance * 100).toStringAsFixed(0)}%  :  ${drop.itemQuantityMin.toString()}'
        : '${(drop.dropChance * 100).toStringAsFixed(0)}%  :  ${drop.itemQuantityMin.toString()}-${drop.itemQuantityMax.toString()}';
  }

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final themeId = context.watch<ThemeCubit>().state.theme.id;

    // TODO: Add discovered logic
    bool discovered = true;
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      child: QvCardBorder(
        rarityBorderAssetPath: drop.rarity.borderAssetPath,
        rarityColors: drop.rarity.pixelColors,
        height: 80,
        widthFactor: .96,
        bgColor: (QvPixelStyleScope.of(context)?.bubbleLayout ?? false)
            ? colorScheme.surface
            : colorScheme.secondary,
        padding: const EdgeInsets.only(left: 12, right: 12, top: 8, bottom: 12),
        child: Row(
          spacing: 8,
          children: [
            Center(
              child: _TexturedBox(
                width: 50,
                height: 50,
                padding: const EdgeInsets.all(8),
                assetPath:
                    'images/ui/backgrounds/$themeId/background-surface.png',
                // Sits inside a dark card already, so it steps back up.
                insetColors: context
                    .watch<ThemeCubit>()
                    .state
                    .theme
                    .surfaceContainerColors,
                child: discovered
                    ? Image.asset(
                        'images/enemies/drops/${enemyName.toLowerCase().replaceAll(' ', '-')}-${drop.itemName.toLowerCase().replaceAll(' ', '-')}.png',
                        filterQuality: FilterQuality.none,
                      )
                    : QVGrayFilter(
                        child: Image.asset(
                          'images/pixel-icons/question-mark.png',
                          filterQuality: FilterQuality.none,
                        ),
                      ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 16,
                    child: Text(
                      discovered ? drop.itemName : '',
                      style: QvTextStyles.label
                          .copyWith(color: colorScheme.onSecondary, height: .8),
                    ),
                  ),
                  SizedBox(
                    height: 16,
                    child: Text(
                      discovered ? _getDropString() : '',
                      style: QvTextStyles.note
                          .copyWith(color: colorScheme.onSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 80,
              child: Text(
                discovered
                    ? drop.useCases.map((e) => _capitalize(e.name)).join('\n')
                    : '',
                style: QvTextStyles.micro
                    .copyWith(color: colorScheme.onSecondary, height: 1.0),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A 9-sliced texture box in the Classic look; in a code-drawn style, the
/// painted equivalent: a recessed well by default, or a raised box when
/// [raisedColors] is given.
class _TexturedBox extends StatelessWidget {
  final String assetPath;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final QvPixelColors? raisedColors;
  final QvPixelColors? insetColors;
  final Widget child;

  const _TexturedBox({
    required this.assetPath,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.raisedColors,
    this.insetColors,
  });

  @override
  Widget build(BuildContext context) {
    final style = QvPixelStyleScope.of(context);
    if (style != null) {
      final theme = context.watch<ThemeCubit>().state.theme;
      return SizedBox(
        width: width,
        height: height,
        child: QvPixelBox(
          style: style.withRadius(5),
          colors: raisedColors ?? insetColors ?? theme.surfaceColors,
          kind: raisedColors != null
              ? QvPixelBoxKind.raised
              : QvPixelBoxKind.inset,
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        image: DecorationImage(
          image: jkAsset(assetPath),
          centerSlice: STANDARD_BORDER_SLICE,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.none,
        ),
      ),
      child: child,
    );
  }
}
