import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

class SpeechService {
  static Future<String?> listen({String lang = 'en-US'}) async {
    final global = globalContext;
    JSFunction? ctor;
    if (global.has('SpeechRecognition')) {
      ctor = global.getProperty('SpeechRecognition'.toJS) as JSFunction?;
    } else if (global.has('webkitSpeechRecognition')) {
      ctor = global.getProperty('webkitSpeechRecognition'.toJS) as JSFunction?;
    }

    if (ctor == null) {
      return null;
    }

    final completer = Completer<String?>();
    final recognition = ctor.callAsConstructor<JSObject>();
    recognition.setProperty('lang'.toJS, lang.toJS);
    recognition.setProperty('interimResults'.toJS, false.toJS);
    recognition.setProperty('maxAlternatives'.toJS, 1.toJS);
    recognition.setProperty('continuous'.toJS, false.toJS);

    void finish(String? text) {
      if (!completer.isCompleted) {
        completer.complete(text);
      }
    }

    recognition.setProperty(
      'onresult'.toJS,
      ((JSObject event) {
        try {
          final results = event.getProperty('results'.toJS) as JSObject?;
          final first = results?.getProperty('0'.toJS) as JSObject?;
          final alt = first?.getProperty('0'.toJS) as JSObject?;
          final transcript = (alt?.getProperty('transcript'.toJS) as JSString?)?.toDart;
          finish(transcript?.trim());
        } catch (_) {
          finish(null);
        }
      }).toJS,
    );

    recognition.setProperty(
      'onerror'.toJS,
      ((JSObject _) {
        finish(null);
      }).toJS,
    );

    recognition.setProperty(
      'onend'.toJS,
      ((JSAny? _) {
        finish(null);
      }).toJS,
    );

    try {
      recognition.callMethod('start'.toJS);
    } catch (_) {
      finish(null);
    }

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        try {
          recognition.callMethod('stop'.toJS);
        } catch (_) {}
        return null;
      },
    );
  }
}
