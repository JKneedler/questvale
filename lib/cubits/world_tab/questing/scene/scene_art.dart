import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';

/// The combat scene's art scale (vault: Bubble Style, "Game Art Scale"):
/// every sprite and background is drawn at exactly [SceneArt.scale] points
/// per art pixel, never smoothed and never stretched to fit a box. Boxes
/// are sized from the art's size class instead.
class SceneArt {
  SceneArt._();

  /// Points per art pixel.
  static const double scale = 2;

  /// Backgrounds are painted this many art pixels wide (220×480).
  static const double backgroundWidth = 220;

  /// [value] rounded to the nearest whole device pixel.
  static double snap(double value, double devicePixelRatio) =>
      (value * devicePixelRatio).roundToDouble() / devicePixelRatio;
}

/// A sprite's size class: the canvas it's drawn on, in art pixels.
enum SpriteSize {
  small(36),
  medium(48),
  large(72),
  boss(96),

  /// The chest's frames: Small, on a 40px canvas so its raised lid fits
  /// (vault: Bubble Style, "Small items and scene objects").
  chest(40);

  const SpriteSize(this.canvas);

  /// The canvas, in art pixels.
  final int canvas;

  /// The box on screen, in points.
  double get points => canvas * SceneArt.scale;

  /// An enemy's class comes from its role alone (decided 2026-12-29,
  /// QUES-50; vault: App Structure): bosses are Boss, mini-bosses Large,
  /// everyone else Medium.
  static SpriteSize forRole(EnemyRole role) {
    switch (role) {
      case EnemyRole.boss:
        return SpriteSize.boss;
      case EnemyRole.miniBoss:
        return SpriteSize.large;
      case EnemyRole.normal:
      case EnemyRole.elite:
      case EnemyRole.companion:
        return SpriteSize.medium;
    }
  }
}

/// How a piece of art [imageWidth]×[imageHeight] pixels is drawn in a box
/// [box] points square: its size on screen and its filter.
///
/// Real art fits its canvas, so it's drawn at exactly [SceneArt.scale]
/// points per pixel with [FilterQuality.none], feet on the box's bottom
/// edge. Art bigger than the canvas (today's placeholders, mostly 1024px
/// pictures) is shrunk to fit the box, smoothed only while shrinking so it
/// doesn't shimmer.
class SpriteFit {
  final Size size;
  final FilterQuality filterQuality;

  const SpriteFit(this.size, this.filterQuality);

  factory SpriteFit.of(int imageWidth, int imageHeight, SpriteSize sprite) {
    if (imageWidth <= sprite.canvas && imageHeight <= sprite.canvas) {
      return SpriteFit(
          Size(imageWidth * SceneArt.scale, imageHeight * SceneArt.scale),
          FilterQuality.none);
    }
    final box = sprite.points;
    final s = (box / imageWidth) < (box / imageHeight)
        ? box / imageWidth
        : box / imageHeight;
    return SpriteFit(Size(imageWidth * s, imageHeight * s),
        s >= 1 ? FilterQuality.none : FilterQuality.medium);
  }
}

/// How a background [imageWidth]×[imageHeight] pixels is drawn over a
/// scene [scene] points in size: at [SceneArt.scale] points per pixel for
/// 220px-wide art (anchored to the bottom, cropped at the sides), and for
/// any other size scaled to the same 440pt width, or more if it would leave
/// the top of the scene bare.
SpriteFit backgroundFit(int imageWidth, int imageHeight, Size scene) {
  var s = SceneArt.backgroundWidth * SceneArt.scale / imageWidth;
  if (imageHeight * s < scene.height) s = scene.height / imageHeight;
  if (imageWidth * s < scene.width) s = scene.width / imageWidth;
  return SpriteFit(Size(imageWidth * s, imageHeight * s),
      s >= 1 ? FilterQuality.none : FilterQuality.medium);
}

/// Resolves an asset image and hands it to [builder] (null until it has
/// loaded or if it fails), so art can be sized from its own pixels.
///
/// When [asset] can't be loaded (art not drawn yet), each of [fallbacks] is
/// tried in turn; if none loads, [orElse] is shown instead, when given.
class ResolvedAssetImage extends StatefulWidget {
  final String asset;
  final List<String> fallbacks;
  final Widget Function(BuildContext context, ui.Image? image) builder;
  final WidgetBuilder? orElse;

  const ResolvedAssetImage(
      {super.key,
      required this.asset,
      this.fallbacks = const [],
      required this.builder,
      this.orElse});

  @override
  State<ResolvedAssetImage> createState() => _ResolvedAssetImageState();
}

class _ResolvedAssetImageState extends State<ResolvedAssetImage> {
  ImageStream? _stream;
  ImageInfo? _info;
  // Which of [asset] and its fallbacks is being tried.
  int _attempt = 0;
  // True once every candidate has failed to load.
  bool _failed = false;
  late final ImageStreamListener _listener =
      ImageStreamListener(_onImage, onError: _onError);

  List<String> get _candidates => [widget.asset, ...widget.fallbacks];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ResolvedAssetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset) {
      _attempt = 0;
      _failed = false;
      _resolve();
    }
  }

  void _resolve() {
    final stream = AssetImage(_candidates[_attempt])
        .resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _onError(Object error, StackTrace? stackTrace) {
    if (!mounted) return;
    if (_attempt >= _candidates.length - 1) {
      if (!_failed) setState(() => _failed = true);
      return;
    }
    _attempt++;
    _resolve();
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    if (!mounted) {
      info.dispose();
      return;
    }
    setState(() {
      _info?.dispose();
      _info = info;
    });
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _failed && widget.orElse != null
      ? widget.orElse!(context)
      : widget.builder(context, _info?.image);
}

/// The player's sprite (vault: Bubble Style, "Game Art Scale"): one per
/// weapon type, so it holds what's equipped. With no weapon, or one of
/// another class's types, the class's high-attack type is shown.
String characterSpriteAsset(
    CharacterClass characterClass, EquipmentType? weapon) {
  switch (characterClass) {
    case CharacterClass.mage:
      return weapon == EquipmentType.wandAndFocus
          ? 'images/characters/mage-wand-and-focus.png'
          : 'images/characters/mage-staff.png';
    case CharacterClass.warrior:
      return weapon == EquipmentType.swordAndShield
          ? 'images/characters/warrior-sword-and-shield.png'
          : 'images/characters/warrior-two-handed-sword.png';
    case CharacterClass.rogue:
      return weapon == EquipmentType.daggers
          ? 'images/characters/rogue-daggers.png'
          : 'images/characters/rogue-bow.png';
  }
}

/// An enemy's sprite after [breaks] breaks: a boss that changes look
/// mid-fight has `{id}-break1.png`, `{id}-break2.png` beside `{id}.png`
/// (vault: Art Generation Guide, "Batches"). Most enemies have only the
/// base sprite, so each later look falls back to the one before it.
List<String> enemySpriteAssets(String enemyId, {int breaks = 0}) {
  final id = enemyId.toLowerCase();
  return [
    for (int b = breaks; b >= 1; b--) 'images/enemies/$id-break$b.png',
    'images/enemies/$id.png',
  ];
}

/// A scene sprite in its size class's box, feet on the box's bottom edge,
/// centred across it. Enemies are drawn facing right and [flip]ped to face
/// the player.
class SceneSprite extends StatelessWidget {
  final String asset;
  final List<String> fallbacks;
  final SpriteSize size;
  final bool flip;

  const SceneSprite(
      {super.key,
      required this.asset,
      this.fallbacks = const [],
      required this.size,
      this.flip = false});

  @override
  Widget build(BuildContext context) {
    final box = size.points;
    return SizedBox(
      width: box,
      height: box,
      child: ResolvedAssetImage(
        asset: asset,
        fallbacks: fallbacks,
        builder: (context, image) {
          if (image == null) return const SizedBox.shrink();
          final fit = SpriteFit.of(image.width, image.height, size);
          Widget art = RawImage(
            image: image,
            width: fit.size.width,
            height: fit.size.height,
            fit: BoxFit.fill,
            filterQuality: fit.filterQuality,
          );
          if (flip) {
            art = Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(-1, 1, 1),
              child: art,
            );
          }
          return Align(alignment: Alignment.bottomCenter, child: art);
        },
      ),
    );
  }
}

/// The status-bar style over [zone]'s scene (QUES-51; vault: Bubble Style,
/// "Dark backgrounds need light status-bar icons"): light icons on a zone
/// flagged `"darkScene": true`, dark ones otherwise, whatever the theme.
SystemUiOverlayStyle sceneOverlayStyle(QuestZone zone) =>
    zone.darkScene ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

/// The zone's painted background, anchored to the bottom of the scene and
/// cropped at the sides (see [backgroundFit]).
class SceneBackground extends StatelessWidget {
  final String zoneName;

  const SceneBackground({super.key, required this.zoneName});

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return ResolvedAssetImage(
      asset: 'images/backgrounds/${zoneName.toLowerCase()}-encounter.png',
      builder: (context, image) {
        if (image == null) return const SizedBox.expand();
        return LayoutBuilder(builder: (context, constraints) {
          final scene = constraints.biggest;
          final fit = backgroundFit(image.width, image.height, scene);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: SceneArt.snap((scene.width - fit.size.width) / 2, dpr),
                bottom: 0,
                width: fit.size.width,
                height: fit.size.height,
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: fit.filterQuality,
                ),
              ),
            ],
          );
        });
      },
    );
  }
}

/// Where things stand in the scene (vault: Bubble Style, "Battlefield
/// layout"). Everyone's feet are on one ground line, a fixed distance up
/// from the scene's bottom edge so it meets the background's ground band
/// (backgrounds are anchored to the same edge). The player stands on the
/// left; the middle slot's front edge (enemies face left) is just past the
/// middle of the scene.
class SceneGeometry {
  /// The ground line, in points up from the scene's bottom edge.
  static const double groundFromBottom = 150;

  /// The player's centre, as a share of the scene's width.
  static const double playerCentre = 0.17;

  /// The middle slot's front (left) edge, as a share of the width.
  static const double middleFront = 0.38;

  final Size scene;
  final double devicePixelRatio;

  const SceneGeometry(this.scene, this.devicePixelRatio);

  double _snap(double v) => SceneArt.snap(v, devicePixelRatio);

  double get groundY => _snap(scene.height - groundFromBottom);

  double get playerCentreX => _snap(scene.width * playerCentre);

  /// A [size] sprite's box with its feet on [feetY], centred on [centreX].
  Rect boxAt(SpriteSize size, {required double centreX, double? feetY}) {
    final box = size.points;
    final feet = feetY ?? groundY;
    return Rect.fromLTWH(_snap(centreX - box / 2), _snap(feet - box), box, box);
  }

  /// A [size] sprite's box with its front (left) edge at [frontX].
  Rect boxFrom(SpriteSize size, {required double frontX, double? feetY}) =>
      boxAt(size, centreX: frontX + size.points / 2, feetY: feetY);

  Rect get playerBox => boxAt(SpriteSize.medium, centreX: playerCentreX);

  /// The middle slot: a lone enemy, a chest, a Shrine or a Campfire.
  Rect middleBox(SpriteSize size) =>
      boxFrom(size, frontX: scene.width * middleFront);

  // The staggered formation's back pair: centred here (a share of the
  // width), standing this far behind (up) and in front of (down) the
  // ground line.
  static const double backCentre = 0.79;
  static const double upperRise = 80;
  static const double lowerDrop = 56;

  // A boss's guards: centred here, one above and one below the ground
  // line, close to the player.
  static const double guardCentre = 0.46;
  static const double guardRise = 64;
  static const double guardDrop = 58;

  /// How much higher than centred between its guards a boss at the back
  /// stands, to read as further away.
  static const double bossBackLift = 0;

  /// Space kept clear at the scene's right edge.
  static const double edge = 8;

  /// Where a [size] enemy stands in [slot].
  Rect slotBox(BattleSlot slot, SpriteSize size) {
    final w = scene.width;
    // Never past the right edge.
    double centre(double share) {
      final half = size.points / 2;
      final c = w * share;
      return c + half > w - edge ? w - edge - half : c;
    }

    switch (slot) {
      case BattleSlot.middle:
        return middleBox(size);
      case BattleSlot.upper:
        return boxAt(size,
            centreX: centre(backCentre), feetY: groundY - upperRise);
      case BattleSlot.lower:
        return boxAt(size,
            centreX: centre(backCentre), feetY: groundY + lowerDrop);
      case BattleSlot.guardUpper:
        return boxAt(size,
            centreX: centre(guardCentre), feetY: groundY - guardRise);
      case BattleSlot.guardLower:
        return boxAt(size,
            centreX: centre(guardCentre), feetY: groundY + guardDrop);
      case BattleSlot.bossBack:
        // Centred between its guards (Medium sprites), at the right edge.
        final guardHalf = SpriteSize.medium.points / 2;
        final between = groundY + (guardDrop - guardRise) / 2 - guardHalf;
        return boxAt(size,
            centreX: w - edge - size.points / 2,
            feetY: between + size.points / 2 - bossBackLift);
    }
  }
}

/// Where an enemy stands (vault: Bubble Style, "Battlefield layout").
/// Normally the middle enemy steps out toward the player and the other two
/// stand behind it, one [upper] and one [lower]. A boss or mini-boss with
/// company stands at the back ([bossBack]) with its company as two
/// [guardUpper] / [guardLower] close to the player.
enum BattleSlot { middle, upper, lower, guardUpper, guardLower, bossBack }

/// One living enemy, for [assignSlots].
class SlotEnemy {
  final String id;
  final bool isBoss;

  const SlotEnemy(this.id, {this.isBoss = false});
}

/// Gives each living enemy (in battlefield order) a slot. The middle slot
/// fills first, then upper, then lower; a boss or mini-boss always takes
/// the middle, or the back when it has company, and steps up to the middle
/// once alone. Enemies keep the slot they had in [previous] where they
/// can, so a summon or a death moves as few as possible.
Map<String, BattleSlot> assignSlots(
    List<SlotEnemy> living, Map<String, BattleSlot> previous) {
  final result = <String, BattleSlot>{};
  if (living.isEmpty) return result;
  SlotEnemy? boss;
  for (final e in living) {
    if (e.isBoss) {
      boss = e;
      break;
    }
  }
  final withCompany = boss != null && living.length > 1;

  // The two side slots for this formation, and where each old slot maps.
  final sides = withCompany
      ? const [BattleSlot.guardUpper, BattleSlot.guardLower]
      : const [BattleSlot.upper, BattleSlot.lower];
  BattleSlot? side(BattleSlot? old) {
    switch (old) {
      case BattleSlot.upper:
      case BattleSlot.guardUpper:
        return sides[0];
      case BattleSlot.lower:
      case BattleSlot.guardLower:
        return sides[1];
      default:
        return null;
    }
  }

  final rest = <SlotEnemy>[];
  if (boss != null) {
    result[boss.id] = withCompany ? BattleSlot.bossBack : BattleSlot.middle;
    rest.addAll(living.where((e) => e.id != boss!.id));
  } else {
    // Whoever held the middle keeps it; otherwise the first in line.
    final holder = living.firstWhere((e) => previous[e.id] == BattleSlot.middle,
        orElse: () => living.first);
    result[holder.id] = BattleSlot.middle;
    rest.addAll(living.where((e) => e.id != holder.id));
  }

  // Keep a side slot where possible, then fill the free ones in order.
  final unplaced = <SlotEnemy>[];
  for (final e in rest) {
    final kept = side(previous[e.id]);
    if (kept != null && !result.containsValue(kept)) {
      result[e.id] = kept;
    } else {
      unplaced.add(e);
    }
  }
  for (final e in unplaced) {
    final free = sides.where((s) => !result.containsValue(s));
    if (free.isEmpty) break;
    result[e.id] = free.first;
  }
  return result;
}

/// A scene with the player on the left and, optionally, one thing in the
/// middle slot (a chest, a Shrine, a Campfire), both on the ground line,
/// with a label under each one's feet.
class SceneStage extends StatelessWidget {
  final Widget player;
  final Widget? playerBelow;
  final SpriteSize objectSize;
  final Widget? object;
  final Widget? objectBelow;

  /// Whether the object walks in from the right as the room starts, its
  /// label fading in once it lands ([SceneArrival]).
  final bool arrives;

  const SceneStage({
    super.key,
    required this.player,
    this.playerBelow,
    this.objectSize = SpriteSize.medium,
    this.object,
    this.objectBelow,
    this.arrives = false,
  });

  /// The gap between the ground line and a label under someone's feet.
  static const double belowGap = 6;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return LayoutBuilder(builder: (context, constraints) {
      final g = SceneGeometry(constraints.biggest, dpr);
      Widget below(Rect box, Widget child) => Positioned(
            top: g.groundY + belowGap,
            left: box.center.dx - 90,
            width: 180,
            child: Align(alignment: Alignment.topCenter, child: child),
          );
      final objectBox = g.middleBox(objectSize);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fromRect(rect: g.playerBox, child: player),
          if (playerBelow != null) below(g.playerBox, playerBelow!),
          if (object != null)
            Positioned.fromRect(
              rect: objectBox,
              child: SceneArrivalIn(
                enabled: arrives,
                distance: g.scene.width - objectBox.left,
                child: object!,
              ),
            ),
          if (objectBelow != null)
            below(
              objectBox,
              SceneArrivalIn(
                enabled: arrives,
                fadeOnly: true,
                delay: SceneArrival.labelDelayFor(0),
                child: objectBelow!,
              ),
            ),
        ],
      );
    });
  }
}

/// How a room's contents arrive (vault: Animations and Transitions,
/// "Arriving in a room"): the player stays where they stand while
/// enemies, a chest or a Shrine walk in from off-screen right, one after
/// another, and each one's nameplate or label fades in once it has landed.
class SceneArrival {
  /// How long one walk-in takes.
  static const Duration walk = Duration(milliseconds: 500);

  /// The gap between one arrival starting and the next.
  static const Duration stagger = Duration(milliseconds: 120);

  /// How long a nameplate or label takes to fade in after its owner lands.
  static const Duration labelFade = Duration(milliseconds: 200);

  /// A room counts as just entered for this long after it was made, so
  /// reopening the app on an old room doesn't replay the walk-in.
  static const Duration freshFor = Duration(minutes: 1);

  /// When the [order]th arrival (0 first) starts walking.
  static Duration delayFor(int order) => stagger * order;

  /// When the [order]th arrival's label starts to fade in.
  static Duration labelDelayFor(int order) => delayFor(order) + walk;

  /// Whether a room made at [createdAt] is still arriving at [now].
  static bool isFresh(DateTime createdAt, DateTime now) =>
      now.difference(createdAt) < freshFor;
}

/// Plays one arrival on its child when first built: a walk in from
/// [distance] points to the right ([SceneArrival.walk], easing out), or,
/// with [fadeOnly], a fade in. Both wait [delay] first, the child hidden.
/// With [enabled] false the child just shows.
class SceneArrivalIn extends StatefulWidget {
  final bool enabled;
  final Duration delay;
  final double distance;
  final bool fadeOnly;
  final Widget child;

  const SceneArrivalIn({
    super.key,
    required this.enabled,
    this.delay = Duration.zero,
    this.distance = 0,
    this.fadeOnly = false,
    required this.child,
  });

  @override
  State<SceneArrivalIn> createState() => _SceneArrivalInState();
}

class _SceneArrivalInState extends State<SceneArrivalIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.fadeOnly ? SceneArrival.labelFade : SceneArrival.walk,
      value: widget.enabled ? 0 : 1,
    );
    if (!widget.enabled) return;
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _wait = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        if (widget.fadeOnly) return Opacity(opacity: t, child: child);
        // Hidden until it sets off, so nothing flickers at its slot.
        if (t == 0) return Opacity(opacity: 0, child: child);
        final eased = Curves.easeOut.transform(t);
        // Whole points, so the art stays on the grid as it walks.
        final dx = (widget.distance * (1 - eased)).roundToDouble();
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// The scene shown under the room while the quest is still loading: the
/// player alone, and the loading indicator if the wait passes [after]
/// (vault: Animations and Transitions, "Entering a quest").
class DelayedSceneLoader extends StatefulWidget {
  static const Duration after = Duration(milliseconds: 300);

  const DelayedSceneLoader({super.key});

  @override
  State<DelayedSceneLoader> createState() => _DelayedSceneLoaderState();
}

class _DelayedSceneLoaderState extends State<DelayedSceneLoader> {
  bool _show = false;
  late final Timer _timer = Timer(DelayedSceneLoader.after, () {
    if (mounted) setState(() => _show = true);
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _show ? const QvLoadingIndicator() : const SizedBox.shrink();
}

/// Swaps one room's scene for the next (vault: Animations and
/// Transitions, "Arriving in a room"). The new scene is there at once,
/// underneath; the old one fades out on top of it. Every scene draws the
/// player at the same spot, so the player stays still while whatever
/// stood across from them fades away and the new room's contents walk in.
class SceneHandOver extends StatelessWidget {
  static const Duration fadeOut = Duration(milliseconds: 400);

  final Widget child;

  const SceneHandOver({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: fadeOut,
      // Outgoing scenes on top of the incoming one.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [
          if (current != null) current,
          ...previous,
        ],
      ),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          // The incoming scene runs forward and shows in full; the
          // outgoing one runs in reverse and fades with it.
          final outgoing = animation.status == AnimationStatus.reverse ||
              animation.status == AnimationStatus.dismissed;
          return Opacity(
            opacity: outgoing ? animation.value : 1,
            child: IgnorePointer(ignoring: outgoing, child: child),
          );
        },
      ),
      child: child,
    );
  }
}
