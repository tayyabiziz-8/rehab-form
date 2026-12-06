import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:rehab_form/pose/geometry.dart';
import 'package:rehab_form/pose/smoothing.dart';

Pose standing(double dx, double dy) => List<P3?>.generate(33, (i) => [240.0 + dx + i, 320.0 + dy + i, 0.0]);

double sd(List<double> v) {
  final m = v.reduce((a, b) => a + b) / v.length;
  return math.sqrt(v.map((x) => (x - m) * (x - m)).reduce((a, b) => a + b) / v.length);
}

void main() {
  test('a still person: the drawn skeleton shakes far less than the raw landmarks', () {
    final r = math.Random(1), s = PoseSmoother(), raw = <double>[], shown = <double>[];
    for (var i = 0; i < 300; i++) { // 10 s at 30 fps, ±4 px of tracking noise
      final p = standing(r.nextDouble() * 8 - 4, r.nextDouble() * 8 - 4);
      raw.add(p[15]![0]);
      shown.add(s.apply(p, i / 30)[15]![0]);
    }
    expect(sd(shown.sublist(30)) < sd(raw.sublist(30)) / 3, isTrue, reason: 'raw ${sd(raw)} shown ${sd(shown)}');
  });

  test('a fast arm: the drawn skeleton keeps up (little lag)', () {
    final s = PoseSmoother();
    var err = 0.0;
    for (var i = 0; i < 60; i++) { // 600 px/s
      final x = i * 20.0, p = standing(x, 0), q = s.apply(p, i / 30);
      if (i > 10) err = math.max(err, (q[15]![0] - p[15]![0]).abs());
    }
    expect(err < 40, isTrue, reason: 'lag $err px'); // under 70 ms behind at 600 px/s
  });

  test('smoothing never changes the measured data', () {
    final p = standing(3, -2), copy = [for (final q in p) [...q!]];
    PoseSmoother().apply(p, 0);
    PoseSmoother().apply(p, 0.03);
    for (var i = 0; i < 33; i++) {
      expect(p[i], copy[i]);
    }
    final frames = [for (var i = 0; i < 10; i++) Frame(i * 33.0, List<double>.generate(99, (k) => (k % 3 == 2) ? 0 : 0.3 + 0.001 * i + (i.isEven ? 0.01 : 0)))];
    final before = [for (final f in frames) f.toJson()];
    framesSeg(frames, 480, 640); // the replay copy is smoothed...
    expect([for (final f in frames) f.toJson()], before); // ...the frames sent to the server are not
  });

  test('replay smoothing has no delay: a symmetric bump keeps its peak time', () {
    final seg = [for (var i = 0; i < 31; i++) SegFrame(i / 10, standing(0, -100 * math.exp(-math.pow(i - 15, 2) / 18)))];
    final sm = smoothSeg(seg);
    var best = 0;
    for (var i = 0; i < sm.length; i++) {
      if (sm[i].p[0]![1] < sm[best].p[0]![1]) best = i;
    }
    expect(best, 15);
  });
}
