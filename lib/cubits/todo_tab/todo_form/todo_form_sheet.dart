import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/ui_style/ui_style_scope.dart';

/// Shared modal-sheet chrome for the add-todo and edit-todo screens.
/// Callers supply their own header (cancel/save actions differ between add
/// and edit) and body content; the actual DraggableScrollableSheet
/// machinery lives in QvDraggableSheet, shared with TownVisitSheet.
class TodoFormSheet extends StatelessWidget {
  const TodoFormSheet({
    super.key,
    required this.header,
    required this.body,
    this.footer,
  });

  final Widget header;
  final Widget body;

  /// Extra content below the body — currently only the edit-todo screen's
  /// delete button; a new todo doesn't exist yet, so add-todo has nothing
  /// to put here.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    // The sheet is its own route, so it opts into the previewed UI style
    // here rather than inheriting it from the page that opened it.
    return UiStyleScope(
      child: QvDraggableSheet(
        header: header,
        headerHeight: TodoFormHeader.totalHeight,
        body: body,
        footer: footer,
      ),
    );
  }
}

/// Shared header row for the add-todo and edit-todo sheets: a close ("x")
/// button on the left, and a confirm button on the right whose icon differs
/// per caller (a "+" for creating, a checkmark for saving edits). Passing
/// null for [onConfirm] dims the confirm button and disables its tap.
class TodoFormHeader extends StatelessWidget {
  const TodoFormHeader({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    this.confirmIcon = Symbols.check,
    this.title,
  });

  /// Names the sheet ("New Task" / "Edit Task") between the two buttons.
  /// Only shown in the Soft Bubble style.
  final String? title;

  final VoidCallback onCancel;
  final VoidCallback? onConfirm;
  final IconData confirmIcon;

  static const double _buttonHeight = 44;
  static const double _buttonWidth = _buttonHeight * 2;
  static const double _iconSize = 22;
  static const double _bottomSpacing = 12;

  /// Total rendered height (buttons + trailing spacing) — TodoFormSheet
  /// renders this header as a fixed overlay above the scrollable body, so it
  /// needs to know how much room to reserve for it.
  static const double totalHeight = _buttonHeight + _bottomSpacing;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bubble = UiStyleScope.isBubble(context);
    final confirmColor =
        colorScheme.onPrimary.withValues(alpha: onConfirm == null ? 0.4 : 1);

    return Padding(
      padding: const EdgeInsets.only(bottom: _bottomSpacing),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          QvButton(
            width: _buttonWidth,
            height: _buttonHeight,
            // The same page colour as every sheet's close button.
            buttonColor:
                bubble ? ButtonColor.surface : ButtonColor.surfaceContainer,
            onTap: onCancel,
            child: bubble
                ? Center(
                    child: QvPixelGlyph(
                      type: QvPixelGlyphType.close,
                      size: 18,
                      color: colorScheme.onSurface,
                    ),
                  )
                : Icon(
                    Symbols.close,
                    weight: 700,
                    size: _iconSize,
                    color: colorScheme.onSurface,
                  ),
          ),
          if (bubble && title != null)
            Expanded(
              child: Text(
                title!,
                textAlign: TextAlign.center,
                style: QvType.title.copyWith(color: colorScheme.onSurface),
              ),
            ),
          QvButton(
            width: _buttonWidth,
            height: _buttonHeight,
            buttonColor: ButtonColor.primary,
            onTap: onConfirm,
            child: bubble
                ? Center(
                    child: confirmIcon == Symbols.add
                        ? QvPixelGlyph(
                            type: QvPixelGlyphType.plus,
                            size: 18,
                            color: confirmColor,
                          )
                        : QvPixelCheckMark(size: 20, color: confirmColor),
                  )
                : Icon(
                    confirmIcon,
                    weight: 700,
                    size: _iconSize,
                    color: confirmColor,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Full-width destructive action for the bottom of the edit-todo sheet.
class TodoFormDeleteButton extends StatelessWidget {
  const TodoFormDeleteButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    return QvButton(
      width: double.infinity,
      height: 48,
      buttonColor: ButtonColor.surfaceContainer,
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            UiStyleScope.isBubble(context)
                ? Symbols.delete_rounded
                : Symbols.delete,
            color: colorScheme.error,
            size: 20,
            weight: 600,
            fill: UiStyleScope.isBubble(context) ? 1 : 0,
          ),
          const SizedBox(width: 8),
          Text(
            'Delete Todo',
            style: (UiStyleScope.isBubble(context)
                    ? QvType.body
                    : QvTextStyles.itemTitle)
                .copyWith(
                    color: colorScheme.error, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
