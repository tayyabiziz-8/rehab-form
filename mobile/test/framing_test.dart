import 'package:flutter_test/flutter_test.dart';
import 'package:rehab_form/pose/framing.dart';

/// A person facing the camera, as MediaPipe reports them (normalised, never mirrored): their left shoulder and hip are
/// on the image right. [cx] centre, [s] size (nose-to-hip height), [sw] shoulder half-width.
List<double> person({double cx = .5, double s = .35, double top = .2, double sw = .07}) {
  final lm = List<double>.filled(99, 0);
  void set(int i, double x, double y) {
    lm[i * 3] = x;
    lm[i * 3 + 1] = y;
  }

  final nose = top, sh = top + s * 0.3, hip = top + s;
  set(0, cx, nose);
  set(11, cx + sw, sh); // left shoulder: image right
  set(12, cx - sw, sh);
  set(23, cx + sw * 0.7, hip);
  set(24, cx - sw * 0.7, hip);
  return lm;
}

void main() {
  const w = 480.0, h = 640.0;
  test('a centred person facing the phone is ready', () => expect(framing(person(), w, h).fix, Fix.ok));
  test('nobody: step into view', () => expect(framing(null, w, h).fix, Fix.enter));
  test('too far: come closer', () => expect(framing(person(s: .1), w, h).fix, Fix.closer));
  test('too close: step back', () => expect(framing(person(s: .8, top: .05), w, h).fix, Fix.back));
  test('hips below the frame', () => expect(framing(person(s: .5, top: .5), w, h).fix, Fix.hipsOut));
  test('head above the frame', () => expect(framing(person(top: .0), w, h).fix, Fix.headOut));
  // at the image left = on the person's right side of the view: they should move to THEIR left (towards the image right)
  test('at the image left: move to your left', () => expect(framing(person(cx: .15), w, h).fix, Fix.left));
  test('at the image right: move to your right', () => expect(framing(person(cx: .85), w, h).fix, Fix.right));
  test('turned side-on: face the phone', () => expect(framing(person(sw: .01), w, h).fix, Fix.face));
  test('side-on is fine for sit-to-stand and squats', () => expect(framing(person(sw: .01), w, h, sideOk: true).fix, Fix.ok));
  test('every guidance has a sentence for the screen and a short spoken form', () {
    for (final f in Fix.values) {
      final fr = Framing(f, .5, .3);
      expect(fr.text.isNotEmpty && fr.say.isNotEmpty, isTrue);
    }
  });
}
