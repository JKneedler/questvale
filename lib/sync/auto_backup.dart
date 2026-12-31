import 'dart:async';

import 'package:flutter/widgets.dart';

// When backups run (vault: Cloud Sync, "Backups"): as the app goes to the
// background, when it comes back (to retry anything that failed), and
// every 15 minutes while it's open. The backup itself skips characters
// that haven't changed, so a pass with nothing to do costs only the hashes.
class AutoBackup with WidgetsBindingObserver {
  static const interval = Duration(minutes: 15);

  final Future<void> Function() backup;
  Timer? _timer;

  AutoBackup({required this.backup});

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => backup());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _timer?.cancel();
        backup();
        break;
      case AppLifecycleState.resumed:
        _startTimer();
        backup();
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }
}
