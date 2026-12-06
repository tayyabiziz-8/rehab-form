// Spoken cues for hands-free recording (android/.../Speaker.kt). Only positioning hints, the countdown, counts and
// "done" are spoken: never the feedback, so nothing reaches the patient that the claim checker has not seen.
import 'package:flutter/services.dart';

class Voice {
  static const _m = MethodChannel('rehabform/speak');
  static bool enabled = true;
  static String? _last;
  static DateTime _lastAt = DateTime(0);

  /// Say [text]. Repeats of the same text within [gap] are skipped, so a hint is not nagged every frame.
  static void say(String text, {bool flush = true, Duration gap = Duration.zero}) {
    if (!enabled) return;
    final now = DateTime.now();
    if (text == _last && now.difference(_lastAt) < gap) return;
    _last = text;
    _lastAt = now;
    _m.invokeMethod('say', {'text': text, 'flush': flush}).catchError((_) => null);
  }

  static void stop() => _m.invokeMethod('stop').catchError((_) => null);
}
