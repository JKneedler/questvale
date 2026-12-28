import 'package:flutter/material.dart';

/// An item's pixel art. Art for most tiers above I isn't drawn yet
/// (QUES-15), so a missing image falls back to [fallbackPath] (the item's
/// Tier I art), then to nothing.
class QvEquipmentArt extends StatelessWidget {
  final String path;
  final String? fallbackPath;

  const QvEquipmentArt({super.key, required this.path, this.fallbackPath});

  @override
  Widget build(BuildContext context) {
    Widget image(String path, {Widget Function()? orElse}) => Image.asset(
          path,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.none,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => orElse?.call() ?? const SizedBox(),
        );
    final fallback = fallbackPath;
    return image(path,
        orElse: fallback == null || fallback == path
            ? null
            : () => image(fallback));
  }
}
