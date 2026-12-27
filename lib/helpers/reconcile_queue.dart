// Runs reconciles one at a time, app-wide. The combat page and the to-do
// tab both reconcile the same encounter (on load, on their once-a-second
// ticks, and after a developer time skip makes many timers due at once);
// two passes overlapping could resolve the same attack or tick twice.
// A queued pass that finds nothing due is a cheap no-op.
//
// Never call run() from inside a function already running in the queue:
// it would wait on itself.
class ReconcileQueue {
  ReconcileQueue._();

  static Future<void> _tail = Future.value();

  static Future<T> run<T>(Future<T> Function() pass) {
    final result = _tail.then((_) => pass());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
