import 'package:flutter/material.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';

/// How art [imageWidth]×[imageHeight] pixels is drawn in a box
/// [boxWidth]×[boxHeight] points (vault: Bubble Style, "Game Art Scale").
///
/// Art that fits at [SceneArt.scale] points per pixel is drawn at exactly
/// that size, unsmoothed. Art too big for the box (today's placeholders,
/// mostly 64–512px pictures) is shrunk to fit, smoothed only while
/// shrinking so it doesn't shimmer. Art is never stretched up to fill.
SpriteFit pixelArtFit(
    int imageWidth, int imageHeight, double boxWidth, double boxHeight) {
  final w = imageWidth * SceneArt.scale;
  final h = imageHeight * SceneArt.scale;
  if (w <= boxWidth && h <= boxHeight) {
    return SpriteFit(Size(w, h), FilterQuality.none);
  }
  final s = boxWidth / imageWidth < boxHeight / imageHeight
      ? boxWidth / imageWidth
      : boxHeight / imageHeight;
  return SpriteFit(Size(imageWidth * s, imageHeight * s),
      s >= 1 ? FilterQuality.none : FilterQuality.medium);
}

/// A piece of game art (skill icon, material, item) at 2pt per art pixel,
/// centred in a box [width]×[height] points, or in the space it's given
/// when those are null. Shows nothing if the asset can't be loaded.
class QvPixelArt extends StatelessWidget {
  final String asset;
  final double? width;
  final double? height;

  const QvPixelArt(this.asset, {super.key, this.width, this.height});

  /// Materials are 18px art, shown at 36pt everywhere.
  const QvPixelArt.material(this.asset, {super.key})
      : width = 36,
        height = 36;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(builder: (context, constraints) {
        return ResolvedAssetImage(
          asset: asset,
          builder: (context, image) {
            if (image == null || !constraints.hasBoundedWidth) {
              return const SizedBox.shrink();
            }
            final fit = pixelArtFit(image.width, image.height,
                constraints.maxWidth, constraints.maxHeight);
            return Center(
              child: RawImage(
                image: image,
                width: fit.size.width,
                height: fit.size.height,
                fit: BoxFit.fill,
                filterQuality: fit.filterQuality,
              ),
            );
          },
        );
      }),
    );
  }
}
