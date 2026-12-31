import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

/// A short message that rises and fades just above the nav bar.
void showMessageToast(BuildContext context, String message) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => themes.wrap(
      _MessageToast(message: message, onDone: () => entry.remove()),
    ),
  );
  overlay.insert(entry);
}

/// Long enough to read: short messages ("Signed out") get 1.8 s, longer
/// ones about 45 ms more per character, up to 6 s.
Duration messageToastDuration(String message) => Duration(
    milliseconds: (1200 + 45 * message.length).clamp(1800, 6000).toInt());

class _MessageToast extends StatefulWidget {
  final String message;
  final VoidCallback onDone;

  const _MessageToast({required this.message, required this.onDone});

  @override
  State<_MessageToast> createState() => _MessageToastState();
}

class _MessageToastState extends State<_MessageToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: messageToastDuration(widget.message),
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    return Positioned(
      left: 24,
      right: 24,
      bottom: MediaQuery.of(context).padding.bottom + 96,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            // Quick fade in, hold, fade out over the last fifth.
            final opacity = t < 0.1 ? t / 0.1 : (t > 0.8 ? (1 - t) / 0.2 : 1.0);
            return Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, t < 0.1 ? 8 * (1 - t / 0.1) : 0),
                child: child,
              ),
            );
          },
          child: Center(
            child: Material(
              type: MaterialType.transparency,
              child: QvPixelBox(
                style: style,
                colors: theme.primaryColors,
                padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + depth),
                child: Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: QvType.body.copyWith(
                    color: theme.colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
