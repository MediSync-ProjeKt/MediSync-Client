import 'package:web/web.dart' as web;

class LocalKv {
  static Future<String?> getString(String key) async {
    return web.window.localStorage.getItem(key);
  }

  static Future<void> setString(String key, String value) async {
    web.window.localStorage.setItem(key, value);
  }
}
