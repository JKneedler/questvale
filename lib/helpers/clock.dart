// The game's clock (vault: Developer Test Kit, architecture). Real time
// plus the active character's offset, which is only ever non-zero on a
// developer test character after a time skip. Everything that measures
// game time reads this; the few things that must stay on the real clock
// (notifications, which character was played last, migrations) call
// DateTime.now() directly.
import 'dart:async';

class Clock {
  Clock._();

  static Duration _offset = Duration.zero;

  static DateTime now() =>
      _offset == Duration.zero ? DateTime.now() : DateTime.now().add(_offset);

  static Duration get offset => _offset;

  // Set when the active character changes.
  static void setOffset(Duration offset) => _offset = offset;

  static final _skips = StreamController<Duration>.broadcast();

  // Fires after a developer time skip, with the new offset, so open pages
  // reconcile straight away.
  static Stream<Duration> get skips => _skips.stream;

  static void skipTo(Duration offset) {
    _offset = offset;
    _skips.add(offset);
  }
}
