import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class NavBar extends StatelessWidget {
  const NavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    this.showSeparator = false,
  });

  final List<NavBarItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool showSeparator;

  // Width of the sliding QvInsetBackground highlight and the height of the
  // band it (and the icons) sit in — matches the old per-item
  // QvInsetBackground's own width and its icon and padding.
  static const double _highlightWidth = 100;
  static const double _bandHeight = 44;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    // Secondary is nearly the bar's own shade on dark themes.
    final unselectedColor = colorScheme.brightness == Brightness.light
        ? colorScheme.secondary
        : colorScheme.onSurface.withValues(alpha: 0.45);

    final Widget band = SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSeparator) Container(height: 2, color: colorScheme.secondary),
          SizedBox(height: 8),
          SizedBox(
            width: MediaQuery.of(context).size.width + 20,
            // Fits the band with a little headroom above it.
            // The device's bottom safe-area inset (home indicator etc.)
            // is already handled by the SafeArea above — adding it here
            // too just pushed the row up with dead space above it rather
            // than clearance below it.
            height: 50,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / items.length;
                return Stack(
                  children: [
                    // The highlight is now a single shared widget that
                    // slides between slots (via AnimatedPositioned)
                    // instead of each item toggling its own copy on/off.
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                      left: itemWidth * currentIndex +
                          (itemWidth - _highlightWidth) / 2,
                      bottom: 0,
                      width: _highlightWidth,
                      height: _bandHeight,
                      child: QvInsetBackground(
                        type: QvInsetBackgroundType.secondary,
                        width: _highlightWidth,
                        height: _bandHeight,
                        padding: EdgeInsets.zero,
                        child: const SizedBox.shrink(),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: _bandHeight,
                      child: Row(
                        children: List.generate(items.length, (i) {
                          return Expanded(
                            child: GestureDetector(
                              onTap: () => onTap(i),
                              behavior: HitTestBehavior.translucent,
                              child: Center(
                                child: QvIcon(
                                  items[i].icon,
                                  size: 32,
                                  color: items[i].selected
                                      ? colorScheme.primary
                                      : unselectedColor,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );

    // color here (not just the inner band Container below) is what was
    // missing before: Material has no color of its own by default, so the
    // 8px gap above the icon band and the SafeArea's bottom home-indicator
    // padding were both falling through to Scaffold's own background
    // otherwise — a visible seam around the one region that *did* have a
    // color set.
    return Material(
      color: colorScheme.surface,
      child: band,
    );
  }
}

class NavBarItem {
  const NavBarItem({
    required this.icon,
    required this.label,
    this.selected = false,
  });

  final QvIconData icon;
  final String label;
  final bool selected;
}
