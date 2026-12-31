import 'dart:typed_data';

// Not built yet: the web port brings its own local store and compression.
class SyncPlatform {
  static Uint8List gzipEncode(List<int> bytes) =>
      throw UnsupportedError('Sync on the web is not built yet');

  static List<int> gzipDecode(List<int> bytes) =>
      throw UnsupportedError('Sync on the web is not built yet');

  static Future<void> deleteFileIfExists(String path) =>
      throw UnsupportedError('Sync on the web is not built yet');

  static Future<bool> fileExists(String path) =>
      throw UnsupportedError('Sync on the web is not built yet');
}
