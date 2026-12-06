// Smoothing for what the person SEES. Never for what is measured or sent: the recorded frames stay the raw MediaPipe
// landmarks, so the server's results are unchanged.
import 'dart:math' as math;

import 'geometry.dart';

/// One Euro filter (Casiez, Roussel and Vogel, CHI 2012): strong smoothing when still (no shake), light smoothing when
/// moving fast (no lag). Units here are pixels and seconds.
class _OneEuro {
  final double minCutoff, beta, dCutoff;
  double? _x, _dx, _t;
  _OneEuro(this.minCutoff, this.beta, this.dCutoff);

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }

  double filter(double x, double t) {
    final px = _x, pt = _t;
    if (px == null || pt == null || t <= pt) {
      _x = x;
      _dx = 0;
      _t = t;
      return x;
    }
    final dt = t - pt, dx = (x - px) / dt;
    final edx = _dx! + _alpha(dCutoff, dt) * (dx - _dx!);
    final cutoff = minCutoff + beta * edx.abs();
    _x = px + _alpha(cutoff, dt) * (x - px);
    _dx = edx;
    _t = t;
    return _x!;
  }
}

/// Live display smoothing for a whole pose (33 points, x and y). Reset it when the person is lost or the camera changes.
class PoseSmoother {
  // Tuned for a 480×640 frame: a still body jitters a few px/s (cut-off about 1 Hz, steady); an arm moving 600 px/s
  // gets a cut-off of about 6 Hz, so the drawn skeleton keeps up with the person.
  final double minCutoff, beta;
  final List<_OneEuro> _f;
  PoseSmoother({this.minCutoff = 1.0, this.beta = 0.008})
      : _f = List.generate(66, (_) => _OneEuro(minCutoff, beta, 1.0));

  void reset() {
    for (var i = 0; i < _f.length; i++) {
      _f[i] = _OneEuro(minCutoff, beta, 1.0);
    }
  }

  /// A smoothed copy; the input pose is not changed.
  Pose apply(Pose p, double tSeconds) => [
        for (var i = 0; i < 33; i++)
          ok(p[i]) ? [_f[i * 2].filter(p[i]![0], tSeconds), _f[i * 2 + 1].filter(p[i]![1], tSeconds), p[i]![2]] : p[i],
      ];
}

/// For replays drawn after the set: a centred blur over neighbouring frames (no delay, unlike a live filter).
List<SegFrame> smoothSeg(List<SegFrame> seg, {int radius = 2, double sigma = 1.0, double maxGapS = 0.3}) {
  if (seg.length < 3) return seg;
  final w = [for (var k = -radius; k <= radius; k++) math.exp(-k * k / (2 * sigma * sigma))];
  return [
    for (var i = 0; i < seg.length; i++)
      SegFrame(seg[i].t, [
        for (var j = 0; j < 33; j++)
          () {
            final c = seg[i].p[j];
            if (!ok(c)) return c;
            var sx = 0.0, sy = 0.0, sw = 0.0;
            for (var k = -radius; k <= radius; k++) {
              final n = i + k;
              if (n < 0 || n >= seg.length || (seg[n].t - seg[i].t).abs() > maxGapS) continue;
              final q = seg[n].p[j];
              if (!ok(q)) continue;
              sx += q![0] * w[k + radius];
              sy += q[1] * w[k + radius];
              sw += w[k + radius];
            }
            return <double>[sx / sw, sy / sw, c![2]];
          }(),
      ]),
  ];
}
