import 'dart:async';

import 'package:flutter/widgets.dart';

// When backups run (vault: Cloud Sync, "Backups"): as the app goes to the
// background, when it comes back (after catching up with the account's
// holds, and to retry anything that failed), and every 15 minutes while
// it's open. The backup itself skips characters that haven't changed, so a
// pass with nothing to do costs only the hashes.
//
// Every minute while open it also runs [stamp], which marks characters
// with not-yet-uploaded progress in the account (vault: Cloud Sync,
// "Take-over").
class AutoBackup with WidgetsBindingObserver {
  static const interval = Duration(minutes: 15);
  static const stampInterval = Duration(minutes: 1);

  final Future<void> Function() backup;
  final Future<void> Function() sync;
  final Future<void> Function() stamp;
  Timer? _timer;
  Timer? _stampTimer;

  AutoBackup({required this.backup, required this.sync, required this.stamp});

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _startTimers();
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
  }

  void _startTimers() {
    _stopTimers();
    _timer = Timer.periodic(interval, (_) => backup());
    _stampTimer = Timer.periodic(stampInterval, (_) => stamp());
  }

  void _stopTimers() {
    _timer?.cancel();
    _stampTimer?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _stopTimers();
        backup();
        break;
      case AppLifecycleState.resumed:
        _startTimers();
        sync();
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }
}
