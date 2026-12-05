import 'dart:io';
import 'package:path_provider/path_provider.dart';

class LocalKv {
  static final Map<String, String> _memoryFallback = {};

  static Future<File?> _fileFor(String key) async {
    try {
      final dir = await getApplicationDocumentsDirectory().timeout(const Duration(seconds: 2));
      final vaultDir = Directory('${dir.path}/medisync_vault');
      if (!await vaultDir.exists()) {
        await vaultDir.create(recursive: true);
      }
      final safeKey = key.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${vaultDir.path}/$safeKey.json');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getString(String key) async {
    final file = await _fileFor(key);
    if (file != null && await file.exists()) {
      return await file.readAsString();
    }
    return _memoryFallback[key];
  }

  static Future<void> setString(String key, String value) async {
    _memoryFallback[key] = value;
    final file = await _fileFor(key);
    if (file != null) {
      await file.writeAsString(value);
    }
  }
}
