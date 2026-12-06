import 'package:flutter/services.dart';

class SpeechService {
  static const MethodChannel _channel = MethodChannel('medisync/speech');

  static Future<String?> listen({String lang = 'en-US'}) async {
    try {
      final result = await _channel.invokeMethod<String>('listen', {'lang': lang});
      final trimmed = result?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } catch (_) {
      return null;
    }
  }
}
