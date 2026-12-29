import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/world_tab/world_cubit.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';

/// The shared "you have arrived" shell for every Town Square destination
/// (Quest Board, Shop, Guild Hall, Forge, Lab, Runesmith, Reliquary) — see
/// the Combat & Questing Redesign ticket. Replaces the old
/// TownCubit/TownLocation full-page slide-swap: Town Square is now the
/// permanent root and every destination opens as a tall modal sheet on top
/// of it, the same as AddTodo/EditTodo sitting on top of the Todo Overview
/// page — including covering the bottom nav bar entirely while open (see
/// showNavAwareModalSheet's own doc comment for the mechanics and the
/// provider-scoping fallout that comes with it). [icon] and [title]
/// reuse the same icon/label already shown on the destination's row in
/// Town Square's list, so the banner reads as a continuation of what was
/// just tapped rather than a new, disconnected screen.
class TownVisitSheet extends StatelessWidget {
  const TownVisitSheet({
    super.key,
    required this.title,
    required this.icon,
    required this.body,
    this.scrollableBody = false,
    this.headerArt,
  });

  final String title;
  final QvIconData icon;
  final Widget body;

  /// The place's pixel-art header (vault: Bubble Style, "Game Art Scale" →
  /// Town headers), or null for the plain icon-and-title header.
  final String? headerArt;

  /// See QvDraggableSheet.scrollableBody. Defaults false because every
  /// destination's own content today already manages its own internal
  /// layout/scrolling (built for a full-page Scaffold) — only a plain
  /// "Coming Soon" placeholder needs nothing fancier than the true default.
  final bool scrollableBody;

  static Future<void> showModal(
    BuildContext context, {
    required String title,
    required QvIconData icon,
    required Widget body,
    bool scrollableBody = false,
    String? headerArt,
  }) async {
    // WorldCubit is provided *inside* WorldPage, one level further down
    // than PlayerCubit/GameData — showNavAwareModalSheet already re-provides
    // those two by value since it pushes onto the root Navigator (a sibling
    // route to HomePage's own, which doesn't share HomePage's local
    // providers — see its own doc comment), but has no way to know about
    // WorldCubit, which lives even further down inside WorldPage's own
    // subtree. Captured here, from the real caller's context, and
    // re-provided by value the same way — Quest Board's "Begin Quest" reads
    // it to flip WorldView over to the combat page once a quest is created.
    final worldCubit = context.read<WorldCubit>();
    // A place whose header isn't drawn yet keeps the plain header. Checked
    // before opening, since the sheet reserves its header's height.
    final art =
        headerArt != null && await assetExists(headerArt) ? headerArt : null;
    if (!context.mounted) return;

    await showNavAwareModalSheet<void>(
      context,
      builder: (context) => BlocProvider<WorldCubit>.value(
        value: worldCubit,
        child: TownVisitSheet(
          title: title,
          icon: icon,
          scrollableBody: scrollableBody,
          headerArt: art,
          body: body,
        ),
      ),
    );
  }

  /// Whether [asset] is in the app's bundle.
  static Future<bool> assetExists(String asset) async {
    try {
      await rootBundle.load(asset);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final art = headerArt;
    return QvDraggableSheet(
      header: art == null
          ? _TownVisitHeader(title: title, icon: icon)
          : TownHeaderArt(title: title, asset: art),
      headerHeight: art == null
          ? _TownVisitHeader.totalHeight
          : TownHeaderArt.totalHeight,
      scrollableBody: scrollableBody,
      body: body,
    );
  }
}

/// Plain header — icon + title, a close button, nothing else. Matches
/// QvPickerSheet's header, with the destination's icon in front.
class _TownVisitHeader extends StatelessWidget {
  const _TownVisitHeader({required this.title, required this.icon});

  final String title;
  final QvIconData icon;

  static const double _height = 44;
  static const double _bottomSpacing = 10;

  /// Total rendered height — QvDraggableSheet renders [_TownVisitHeader] as
  /// a fixed overlay above the scrollable/body region, so it needs to know
  /// exactly how much room to reserve.
  static const double totalHeight = _height + _bottomSpacing;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: _bottomSpacing),
      child: SizedBox(
        height: _height,
        child: Row(
          children: [
            QvIcon(icon, size: 32, color: colorScheme.onSurface),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: QvType.title.copyWith(color: colorScheme.onSurface),
              ),
            ),
            const SizedBox(width: 12),
            const QvSheetCloseButton(size: _height),
          ],
        ),
      ),
    );
  }
}

/// A town place's art header (vault: Bubble Style, "Game Art Scale" →
/// Town headers): 184×48 art at 2pt (96pt), centred and cropped at the
/// sides on narrow phones. The title sits centred over its plain middle in
/// a raised box, and the square X sits over its top-right corner.
class TownHeaderArt extends StatelessWidget {
  const TownHeaderArt({super.key, required this.title, required this.asset});

  final String title;
  final String asset;

  /// The art's height on screen: 48px at 2pt.
  static const double artHeight = 48 * SceneArt.scale;
  static const double _bottomSpacing = 10;
  static const double _inset = 6;

  /// Total rendered height, reserved by QvDraggableSheet.
  static const double totalHeight = artHeight + _bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: _bottomSpacing),
      child: SizedBox(
        height: artHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: ResolvedAssetImage(
                  asset: asset,
                  builder: (context, image) => image == null
                      ? const SizedBox.shrink()
                      : OverflowBox(
                          maxWidth: double.infinity,
                          child: RawImage(
                            image: image,
                            width: image.width * SceneArt.scale,
                            height: image.height * SceneArt.scale,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.none,
                          ),
                        ),
                ),
              ),
            ),
            Center(
              child: QvPixelBox(
                style: style.withRadius(5),
                colors: theme.surfaceContainerColors,
                compact: true,
                padding: EdgeInsets.fromLTRB(14, 6, 14, 6 + depth),
                child: Text(
                  title,
                  style: QvType.title
                      .copyWith(color: colorScheme.onSurface, height: 1),
                ),
              ),
            ),
            const Positioned(
              top: _inset,
              right: _inset,
              child: QvSheetCloseButton(),
            ),
          ],
        ),
      ),
    );
  }
}
