// Body geometry, ported one to one from app/web/index.html so the phone app measures exactly like the web app.
// Conventions (handoff): 33 MediaPipe landmarks; frames are never mirrored; left/right fixed by position (the person faces
// the camera, so their left shoulder and hip are on the image right); angles in pixels, not normalised units.
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'smoothing.dart';

typedef P3 = List<double>; // [x, y, z] in pixels
typedef Pose = List<P3?>; // 33 points

const edges = [[11, 13], [13, 15], [12, 14], [14, 16], [11, 12], [11, 23], [12, 24], [23, 24], [23, 25], [25, 27], [24, 26], [26, 28]];
const skeletonJoints = [0, 11, 12, 13, 14, 15, 16, 23, 24];

final List<int> _swap = () {
  final s = List<int>.generate(33, (i) => i);
  for (final p in const [[1, 4], [2, 5], [3, 6], [7, 8], [9, 10], [11, 12], [13, 14], [15, 16], [17, 18], [19, 20], [21, 22], [23, 24], [25, 26], [27, 28], [29, 30], [31, 32]]) {
    s[p[0]] = p[1];
    s[p[1]] = p[0];
  }
  return s;
}();

bool ok(P3? p) => p != null && p[0].isFinite && p[1].isFinite;
Offset off(P3 p) => Offset(p[0], p[1]);

/// Normalised MediaPipe landmarks (flat x,y,z × 33) to pixels: x·w, y·h, z·w.
Pose toPixels(List<double> flat, double w, double h) =>
    List<P3?>.generate(33, (i) => [flat[i * 3] * w, flat[i * 3 + 1] * h, flat[i * 3 + 2] * w]);

/// Person faces the camera: their left shoulder+hip must be on the image right.
Pose fixSides(Pose p) {
  if (!ok(p[11]) || !ok(p[12]) || !ok(p[23]) || !ok(p[24])) return p;
  final d = (p[11]![0] - p[12]![0]) + (p[23]![0] - p[24]![0]);
  return d < 0 ? [for (final i in _swap) p[i]] : p;
}

double _deg(double r) => r * 180 / math.pi;

class ArmAngle {
  final double deg, len;
  const ArmAngle(this.deg, this.len);
}

/// 0 = down, 90 = out/forward, 180 = overhead; against the shoulder-line perpendicular (trust table v3).
ArmAngle armElevation(Pose p, {required bool left}) {
  final s = left ? 11 : 12, e = left ? 13 : 14, o = left ? 12 : 11;
  final arm = [p[e]![0] - p[s]![0], p[e]![1] - p[s]![1]];
  final line = [p[s]![0] - p[o]![0], p[s]![1] - p[o]![1]];
  final midSh = [(p[11]![0] + p[12]![0]) / 2, (p[11]![1] + p[12]![1]) / 2];
  final midHip = [(p[23]![0] + p[24]![0]) / 2, (p[23]![1] + p[24]![1]) / 2];
  var perp = [-line[1], line[0]];
  if (perp[0] * (midHip[0] - midSh[0]) + perp[1] * (midHip[1] - midSh[1]) < 0) perp = [-perp[0], -perp[1]];
  final pn = math.sqrt(perp[0] * perp[0] + perp[1] * perp[1]), ln = math.sqrt(line[0] * line[0] + line[1] * line[1]);
  final d = [perp[0] / pn, perp[1] / pn], u = [line[0] / ln, line[1] / ln];
  return ArmAngle(_deg(math.atan2(arm[0] * u[0] + arm[1] * u[1], arm[0] * d[0] + arm[1] * d[1])), math.sqrt(arm[0] * arm[0] + arm[1] * arm[1]));
}

/// + = towards the person's left (image right).
double trunkLean(Pose p) {
  final tx = (p[11]![0] + p[12]![0]) / 2 - (p[23]![0] + p[24]![0]) / 2, ty = (p[11]![1] + p[12]![1]) / 2 - (p[23]![1] + p[24]![1]) / 2;
  return _deg(math.atan2(tx, -ty));
}

class Measures {
  final double armL, armR, lean, wristHeight, hipUp, turn;
  const Measures({required this.armL, required this.armR, required this.lean, required this.wristHeight, required this.hipUp, required this.turn});
}

/// Live measures, display only: the server's result is what counts.
class Measurer {
  double armMaxL = 0, armMaxR = 0, swMax = 0;
  void reset() => armMaxL = armMaxR = swMax = 0;

  Measures? measure(Pose p) {
    for (final i in const [11, 12, 13, 14, 15, 16, 23, 24]) {
      if (!ok(p[i])) return null;
    }
    final al = armElevation(p, left: true), ar = armElevation(p, left: false);
    armMaxL = math.max(armMaxL, al.len);
    armMaxR = math.max(armMaxR, ar.len);
    final sw = math.sqrt(math.pow(p[11]![0] - p[12]![0], 2) + math.pow(p[11]![1] - p[12]![1], 2)).toDouble();
    final shY = (p[11]![1] + p[12]![1]) / 2, hipY = (p[23]![1] + p[24]![1]) / 2;
    final torso = math.sqrt(math.pow((p[11]![0] + p[12]![0] - p[23]![0] - p[24]![0]) / 2, 2) + math.pow(shY - hipY, 2)).toDouble();
    swMax = math.max(swMax, sw);
    return Measures(
      armL: al.len >= 0.5 * armMaxL ? al.deg : double.nan,
      armR: ar.len >= 0.5 * armMaxR ? ar.deg : double.nan,
      lean: trunkLean(p),
      wristHeight: (shY - math.min(p[15]![1], p[16]![1])) / sw, // shoulder widths above the shoulders
      hipUp: -hipY / torso, // counted exercises: hip height in torso lengths
      turn: 1 - sw / swMax, // how far the shoulders have turned
    );
  }
}

/// Live repetition counter (display only; the server segments for real).
class RepCounter {
  final String exercise;
  int count = 0;
  double lo = double.infinity, hi = double.negativeInfinity;
  bool up = false;
  double? lean0;
  final _leans = <double>[];
  RepCounter(this.exercise);

  static double _armUp(Measures m) => math.max(m.armL.isFinite ? m.armL : double.negativeInfinity, m.armR.isFinite ? m.armR : double.negativeInfinity);
  double _bend(Measures m) => (m.lean - (lean0 ?? m.lean)).abs();

  static const minAmp = {'CTK': 0.5, 'ELK': 8.0, 'RTK': 30.0, 'ARM_SIDE': 30.0, 'ARM_V': 30.0, 'BEND_SIDE': 5.0, 'STS30': 0.25, 'SQUAT': 0.12, 'ROTATE': 0.08};

  double _signal(Measures m) => switch (exercise) {
        'CTK' => m.wristHeight,
        'ELK' || 'BEND_SIDE' => _bend(m),
        'RTK' => (m.armL + m.armR) / 2,
        'ARM_SIDE' || 'ARM_V' => _armUp(m),
        'STS30' => m.hipUp,
        'SQUAT' => -m.hipUp,
        'ROTATE' => m.turn,
        _ => _bend(m),
      };

  /// Returns true when a repetition was just completed.
  bool update(Measures m) {
    if (lean0 == null) {
      _leans.add(m.lean);
      if (_leans.length >= 10) lean0 = (List.of(_leans)..sort())[5];
      return false;
    }
    final v = _signal(m);
    if (!v.isFinite) return false;
    lo = math.min(lo, v);
    hi = math.max(hi, v);
    final amp = hi - lo;
    if (amp < (minAmp[exercise] ?? 8)) return false;
    if (!up && v > lo + 0.6 * amp) {
      up = true;
    } else if (up && v < lo + 0.3 * amp) {
      up = false;
      count++;
      return true;
    }
    return false;
  }

  double? bendNow(Measures m) => lean0 == null ? null : _bend(m);
}

// ---- segments of a recorded set, for plates and replays
class SegFrame {
  final double t; // seconds from the first frame
  final Pose p;
  const SegFrame(this.t, this.p);
}

class Frame {
  final double tMs;
  final List<double>? lm; // flat normalised x,y,z × 33, rounded to 5 decimals
  const Frame(this.tMs, this.lm);
  Map<String, dynamic> toJson() => {'t_ms': tMs, 'landmarks': lm == null ? null : [for (var i = 0; i < 33; i++) [lm![i * 3], lm![i * 3 + 1], lm![i * 3 + 2]]]};
}

List<SegFrame> framesSeg(List<Frame> frames, double w, double h, [double a = -1, double b = 1e9]) {
  if (frames.isEmpty) return const [];
  final t0 = frames.first.tMs, out = <SegFrame>[];
  for (final f in frames) {
    if (f.lm == null) continue;
    final t = (f.tMs - t0) / 1000;
    if (t < a || t > b) continue;
    final p = List<P3?>.generate(33, (i) => [f.lm![i * 3] * w, f.lm![i * 3 + 1] * h, 0]);
    out.add(SegFrame(t, fixSides(p)));
  }
  return smoothSeg(out); // segments are only ever drawn (replays, plates, video overlay); the server gets the raw frames
}

class BodyBox {
  final double x0, x1, y0, y1, torso, hip0;
  const BodyBox(this.x0, this.x1, this.y0, this.y1, this.torso, this.hip0);
}

BodyBox? viewOf(List<SegFrame> seg) {
  final pts = <P3>[];
  for (final q in seg) {
    for (final i in const [0, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]) {
      if (ok(q.p[i])) pts.add(q.p[i]!);
    }
  }
  if (pts.isEmpty || seg.isEmpty) return null;
  final s0 = seg.first.p;
  var torso = math.sqrt(math.pow((s0[11]![0] + s0[12]![0]) / 2 - (s0[23]![0] + s0[24]![0]) / 2, 2) + math.pow((s0[11]![1] + s0[12]![1]) / 2 - (s0[23]![1] + s0[24]![1]) / 2, 2)).toDouble();
  if (torso == 0) torso = 100;
  return BodyBox(pts.map((p) => p[0]).reduce(math.min), pts.map((p) => p[0]).reduce(math.max), pts.map((p) => p[1]).reduce(math.min),
      pts.map((p) => p[1]).reduce(math.max), torso, (s0[23]![1] + s0[24]![1]) / 2);
}

/// Scale and offset that fit a view into a W×H plate.
class Fit {
  final double s, ox, oy;
  const Fit(this.s, this.ox, this.oy);
  Offset t(P3 p) => Offset(p[0] * s + ox, p[1] * s + oy);
}

Fit fitV(BodyBox v, double w, double h, double padX, double top, double bottom) {
  final bw = math.max(v.x1 - v.x0, v.torso * 0.8), bh = math.max(v.y1 - v.y0, v.torso);
  final s = math.min(w * (1 - 2 * padX) / bw, h * (1 - top - bottom) / bh);
  return Fit(s, w / 2 - (v.x0 + v.x1) / 2 * s, h * (1 - bottom) - v.y1 * s);
}

SegFrame frameAt(List<SegFrame> seg, double pos) {
  var q = seg.first;
  for (final e in seg) {
    if (e.t - seg.first.t <= pos) {
      q = e;
    } else {
      break;
    }
  }
  return q;
}

class NiceScale {
  final double max, step;
  final int n;
  const NiceScale(this.max, this.step, this.n);
}

/// Same rule as the web app: the first step of 1, 2, 2.5, 5 or 10 × 10^k that gives 3 to 6 ticks.
NiceScale niceScale(double v) {
  final lg = math.log(math.max(v, 1e-9)) / math.ln10;
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    for (var p = math.pow(10, lg.floor() - 1).toDouble(); p <= math.pow(10, lg.ceil()); p *= 10) {
      final step = m * p, n = (v / step - 1e-9).ceil();
      if (n >= 3 && n <= 6) return NiceScale(n * step, step, n);
    }
  }
  return NiceScale(v, v / 3, 3);
}
