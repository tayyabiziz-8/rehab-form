import 'dart:math' as math;

// Framing guide: is the person placed so the checks can see them? Computed from the raw landmarks of the current frame
// (normalised to the upright frame the camera saw). Guidance only: it never changes what is recorded.
//
// Directions are the person's own left and right. The camera faces the person, so their left side is on the image
// right; moving to their left moves them towards the image right. That holds for both cameras, because the landmarks
// are never mirrored (only the front-camera preview is).

enum Fix { none, enter, headOut, hipsOut, closer, back, left, right, face, ok }

class Framing {
  final Fix fix;
  final double cx, height; // body centre x (0..1) and nose-to-hip height (0..1), for stillness and "walking away"
  const Framing(this.fix, this.cx, this.height);
  bool get ok => fix == Fix.ok;

  String get text => switch (fix) {
        Fix.none || Fix.enter => 'Step into view.',
        Fix.headOut => 'Step back so your head is in view.',
        Fix.hipsOut => 'Step back so your hips are in view.',
        Fix.closer => 'Come a little closer.',
        Fix.back => 'Step back a little.',
        Fix.left => 'Move a little to your left.',
        Fix.right => 'Move a little to your right.',
        Fix.face => 'Turn to face the phone.',
        Fix.ok => 'Good. Hold still.',
      };

  /// Short spoken form (the screen shows the full sentence).
  String get say => switch (fix) {
        Fix.none || Fix.enter => 'Step into view',
        Fix.headOut || Fix.hipsOut || Fix.back => 'Step back a little',
        Fix.closer => 'Come a little closer',
        Fix.left => 'Move to your left',
        Fix.right => 'Move to your right',
        Fix.face => 'Turn to face the phone',
        Fix.ok => 'Good. Hold still',
      };
}

/// [sideOk]: exercises that may be filmed from the side (sit-to-stand, mini squats) skip the "face the phone" check.
Framing framing(List<double>? lm, double w, double h, {bool sideOk = false}) {
  if (lm == null) return const Framing(Fix.enter, 0.5, 0);
  double x(int i) => lm[i * 3];
  double y(int i) => lm[i * 3 + 1];
  final shX = (x(11) + x(12)) / 2, shY = (y(11) + y(12)) / 2, hipX = (x(23) + x(24)) / 2, hipY = (y(23) + y(24)) / 2;
  final cx = (shX + hipX) / 2, height = hipY - y(0);
  Framing f(Fix k) => Framing(k, cx, height);
  if (y(0) < 0.02) return f(Fix.headOut);
  if (y(23) > 0.97 || y(24) > 0.97) return f(Fix.hipsOut);
  if (height > 0.72) return f(Fix.back); // the upper body fills the frame: too close for the whole movement
  if (height < 0.16) return f(Fix.closer); // very small: landmarks get noisy
  if (cx < 0.25) return f(Fix.left); // at the image left = on the person's right: they should move to their left
  if (cx > 0.75) return f(Fix.right);
  final sw = ((x(11) - x(12)) * w).abs(), torso = _dist((shX - hipX) * w, (shY - hipY) * h);
  if (!sideOk && torso > 0 && sw / torso < 0.35) return f(Fix.face); // shoulders foreshortened: turned sideways
  return f(Fix.ok);
}

double _dist(double a, double b) => math.sqrt(a * a + b * b);
