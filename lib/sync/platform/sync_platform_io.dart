import 'dart:io';
import 'dart:typed_data';

class SyncPlatform {
  static Uint8List gzipEncode(List<int> bytes) =>
      Uint8List.fromList(gzip.encode(bytes));

  static List<int> gzipDecode(List<int> bytes) => gzip.decode(bytes);

  static Future<void> deleteFileIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  static Future<bool> fileExists(String path) => File(path).exists();
}
