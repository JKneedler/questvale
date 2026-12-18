import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

/// Which code-drawn UI style (jk_pixel_ui's QV_PIXEL_STYLES) is being
/// previewed; null is the classic PNG look. Experiment-only for now: held
/// in memory, so it resets to Classic on a restart.
class UiStyleCubit extends Cubit<QvPixelStyle?> {
  UiStyleCubit() : super(null);

  void setStyle(String? styleId) => emit(qvPixelStyleById(styleId));

  /// Classic -> each style in turn -> back to Classic.
  void cycle() {
    final current = state;
    final index = current == null ? -1 : QV_PIXEL_STYLES.indexOf(current);
    final next = index + 1;
    emit(next >= QV_PIXEL_STYLES.length ? null : QV_PIXEL_STYLES[next]);
  }
}
