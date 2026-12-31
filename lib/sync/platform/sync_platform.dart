// The few things sync needs from the platform: gzip, and files for the
// local safety copy. Mobile uses dart:io; the web port (vault: Accounts and
// Data Ownership) will need its own implementation in sync_platform_web.dart.
export 'sync_platform_io.dart' if (dart.library.html) 'sync_platform_web.dart';
