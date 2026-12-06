// Plates drawn from the person's own landmarks: the live skeleton, the developing plate, the result plate and the gauge.
// Ported from the web app's canvas code (drawSkeleton, plateBg, poseOn, drawPaths, drawGauge, drawPatientPlate).
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../pose/geometry.dart';
import '../theme.dart';
import 'figures.dart';

Paint _stroke(Color c, double w) => Paint()
  ..color = c
  ..strokeWidth = w
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Light, not ink: a soft teal glow, a dark halo for legibility on any video, and a bright core.
void drawSkeleton(Canvas g, Pose p, Offset Function(P3) t, RfColors c, {double k = 1}) {
  for (final (wd, col) in [(13.0, c.glowLine), (7.0, c.halo), (3.2, c.core)]) {
    final paint = _stroke(col, wd * k);
    for (final e in edges) {
      if (ok(p[e[0]]) && ok(p[e[1]])) g.drawLine(t(p[e[0]]!), t(p[e[1]]!), paint);
    }
  }
  final fill = Paint()..color = c.core, ring = _stroke(c.accent, 2.4 * k);
  for (final i in skeletonJoints) {
    if (!ok(p[i])) continue;
    final q = t(p[i]!), r = (i == 0 ? 6.0 : 4.6) * k;
    g.drawCircle(q, r, fill);
    g.drawCircle(q, r, ring);
  }
}

void drawLines(Canvas g, Pose p, Offset Function(P3) t, Color col, double alpha, {double w = 2.6}) {
  final paint = _stroke(col.withValues(alpha: alpha), w);
  for (final e in edges) {
    if (ok(p[e[0]]) && ok(p[e[1]])) g.drawLine(t(p[e[0]]!), t(p[e[1]]!), paint);
  }
}

void plateBg(Canvas g, Size size, BodyBox v, Fit f, RfColors c) {
  g.drawRect(Offset.zero & size, Paint()..color = c.paper2);
  final base = v.hip0 * f.s + f.oy, step = v.torso * f.s * 0.5;
  if (step > 2) {
    final grid = Paint()
      ..color = c.grid
      ..strokeWidth = 1;
    for (var y = base % step; y < size.height; y += step) {
      g.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }
  g.drawLine(Offset(0, base), Offset(size.width, base), Paint()
    ..color = c.gridStrong
    ..strokeWidth = 1.5);
}

void poseOn(Canvas g, Pose p, Fit f, {required Color col, required double w, double a = 1, Color? joints, Color? glow}) {
  void edgesWith(Paint paint) {
    for (final e in edges) {
      if (ok(p[e[0]]) && ok(p[e[1]])) g.drawLine(f.t(p[e[0]]!), f.t(p[e[1]]!), paint);
    }
    if (ok(p[0]) && ok(p[11]) && ok(p[12])) {
      final r = math.sqrt(math.pow(p[11]![0] - p[12]![0], 2) + math.pow(p[11]![1] - p[12]![1], 2)) * 0.42 * f.s;
      g.drawCircle(f.t(p[0]!), r, paint);
    }
  }

  if (glow != null) edgesWith(_stroke(glow.withValues(alpha: a * 0.28), w * 3.6));
  edgesWith(_stroke(col.withValues(alpha: a), w));
  if (joints != null) {
    final fill = Paint()..color = joints.withValues(alpha: a);
    for (final i in const [11, 12, 13, 14, 15, 16, 23, 24]) {
      if (ok(p[i])) g.drawCircle(f.t(p[i]!), w * 0.9, fill);
    }
  }
}

/// Light painting: the path of both wrists through the repetition, coloured by time.
void drawPaths(Canvas g, List<SegFrame> seg, Fit f, double frac, double w, RfColors c) {
  final n = math.max(2, (seg.length * math.min(1.0, frac)).floor());
  for (final wi in const [15, 16]) {
    for (var i = 1; i < n && i < seg.length; i++) {
      final a = seg[i - 1].p[wi], b = seg[i].p[wi];
      if (!ok(a) || !ok(b)) continue;
      final pa = f.t(a!), pb = f.t(b!);
      if ((pb - pa).distance > 150) continue;
      g.drawLine(pa, pb, _stroke(c.spec(i / (seg.length - 1), 0.85), w));
    }
  }
}

void drawEmptyFigure(Canvas g, Size size, RfColors c) {
  final s = size.height * 0.3, v = BodyBox(0, 1, 0, 1, s, size.height * 0.7);
  plateBg(g, size, v, const Fit(1, 0, 0), c);
  final p = fig(motion['ELK']![0]);
  Offset at(Offset q) => Offset(size.width / 2 + q.dx * s, size.height * 0.7 + q.dy * s);
  final paint = _stroke(c.accent.withValues(alpha: 0.7), 2.6);
  for (final e in figEdges) {
    final a = at(p[e[0]]!), b = at(p[e[1]]!), d = b - a, len = d.distance;
    for (var x = 0.0; x < len; x += 13) {
      g.drawLine(a + d * (x / len), a + d * (math.min(len, x + 6) / len), paint);
    }
  }
  g.drawCircle(at(p['head']!), 0.17 * s, paint);
}

String _ellipsis(String s) => s;

class Gauge {
  final double value, typical;
  final String a, b, label;
  const Gauge(this.value, this.typical, this.a, this.b, this.label);
}

void drawGauge(Canvas g, Size size, Gauge gz, double t, RfColors c, bool reduced) {
  final sc = niceScale(math.max(gz.value, gz.typical) * 1.15), pad = size.width * 0.1, y = size.height * 0.9;
  double x(double v) => pad + v / sc.max * (size.width - 2 * pad);
  final p = reduced ? 1.0 : (t / 0.9).clamp(0.0, 1.0);
  final ink = _stroke(c.ink, 2)..strokeCap = StrokeCap.butt;
  g.drawLine(Offset(pad, y), Offset(size.width - pad, y), ink);
  for (var i = 0; i <= sc.n; i++) {
    g.drawLine(Offset(x(i * sc.step), y), Offset(x(i * sc.step), y + 6), ink);
  }
  final left = gz.value < gz.typical, vx = x(gz.value * (p * p * (3 - 2 * p))), tx = x(gz.typical);
  final tri = Path()
    ..moveTo(tx, y)
    ..lineTo(tx - 8, y - 14)
    ..lineTo(tx + 8, y - 14)
    ..close();
  g.drawPath(tri, Paint()..color = c.paper);
  g.drawPath(tri, ink);
  g.drawPath(Path()
    ..moveTo(vx, y)
    ..lineTo(vx - 8, y - 14)
    ..lineTo(vx + 8, y - 14)
    ..close(), Paint()..color = c.accent);
  final va = TextPainter(text: TextSpan(text: _ellipsis(gz.a), style: plateStyle(20, c.accentText)), textDirection: TextDirection.ltr)..layout();
  va.paint(g, Offset(left ? vx - 10 - va.width : vx + 10, y - 6 - va.height));
  final tb = TextPainter(text: TextSpan(text: '${gz.b} ${gz.label}', style: capStyle(15, c.ink)), textDirection: TextDirection.ltr)..layout();
  tb.paint(g, Offset(left ? tx + 12 : tx - 12 - tb.width, y - 5 - tb.height));
}

/// The patient's result plate: exposures of their own set appear one by one, the wrist path draws itself, then the
/// weakest repetition loops; a gauge only if both numbers are in the feedback text; a tick and a burst of light for praise.
class PatientPlatePainter extends CustomPainter {
  final List<SegFrame> seg;
  final BodyBox? v;
  final bool notSeen, praise, reduced;
  final Gauge? gauge;
  final double el; // seconds since shown
  final RfColors c;
  final List<List<double>> parts; // a, v, u, r, w
  PatientPlatePainter({required this.seg, required this.v, required this.notSeen, required this.praise, required this.gauge, required this.el,
      required this.c, required this.reduced, required this.parts});

  @override
  void paint(Canvas g, Size size) {
    if (notSeen || v == null || seg.length < 2) return drawEmptyFigure(g, size, c);
    const n = 5;
    final f = fitV(v!, size.width, size.height, 0.16, 0.06, gauge != null ? 0.3 : 0.1);
    plateBg(g, size, v!, f, c);
    drawPaths(g, seg, f, reduced ? 1 : math.min(1, el / (n * 0.34 + 0.3)), 3, c);
    final rev = reduced ? n.toDouble() : math.min(n.toDouble(), el / 0.34), done = n * 0.34 + 0.3;
    for (var i = 0; i < n; i++) {
      final a = (rev - i).clamp(0.0, 1.0);
      if (a <= 0) continue;
      poseOn(g, seg[(i * (seg.length - 1) / (n - 1)).round()].p, f, col: c.spec(i / (n - 1)), w: 2.3, a: (0.3 + 0.5 * i / (n - 1)) * a);
    }
    if (reduced || el > done) {
      final dur = (seg.last.t - seg.first.t) == 0 ? 1.0 : seg.last.t - seg.first.t;
      final pos = reduced ? dur * 0.5 : ((el - done) * 0.6) % (dur + 0.8);
      poseOn(g, frameAt(seg, pos).p, f, col: c.core, w: 3.6, joints: c.accent, glow: c.accent);
    }
    if (gauge != null) drawGauge(g, size, gauge!, el - done, c, reduced);
    if (praise) _praise(g, size);
  }

  void _praise(Canvas g, Size size) {
    final p = reduced ? 1.0 : ((el - 0.3) / 0.6).clamp(0.0, 1.0), x0 = size.width - 70, y0 = 46.0;
    final a = Offset(x0, y0), b = Offset(x0 + 16, y0 + 16), d = Offset(x0 + 46, y0 - 18), s1 = math.min(1.0, p / 0.4), s2 = math.max(0.0, (p - 0.4) / 0.6);
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(a.dx + (b.dx - a.dx) * s1, a.dy + (b.dy - a.dy) * s1);
    if (s2 > 0) path.lineTo(b.dx + (d.dx - b.dx) * s2, b.dy + (d.dy - b.dy) * s2);
    g.drawPath(path, _stroke(c.spec(0.95), 6));
    if (reduced) return;
    final t = el - 0.75; // a short burst of light from the tick, once
    if (t <= 0 || t >= 1.8) return;
    for (final q in parts) {
      final x = x0 + 22 + math.cos(q[0]) * q[1] * t, y = y0 + math.sin(q[0]) * q[1] * t + 150 * t * t;
      g.save();
      g.translate(x, y);
      g.rotate(q[4] + t * 4);
      g.drawRect(Rect.fromLTWH(-q[3], -q[3] * 0.5, q[3] * 2, q[3]), Paint()..color = c.spec(q[2], math.max(0, 1 - t / 1.8)));
      g.restore();
    }
  }

  @override
  bool shouldRepaint(PatientPlatePainter o) => true;
}

/// While the server checks the set, exposures of the person's own set appear one by one.
class DevelopPainter extends CustomPainter {
  final List<SegFrame> seg;
  final BodyBox? v;
  final double el;
  final RfColors c;
  final bool reduced;
  DevelopPainter(this.seg, this.v, this.el, this.c, this.reduced);
  @override
  void paint(Canvas g, Size size) {
    if (v == null || seg.length < 2) {
      g.drawRect(Offset.zero & size, Paint()..color = c.paper2);
      return;
    }
    const n = 8;
    final f = fitV(v!, size.width, size.height, 0.16, 0.06, 0.1);
    plateBg(g, size, v!, f, c);
    const cyc = n * 0.42 + 1.4;
    final shown = reduced ? n.toDouble() : math.min(n.toDouble(), (el % cyc) / 0.42);
    for (var i = 0; i < n; i++) {
      final a = (shown - i).clamp(0.0, 1.0);
      if (a <= 0) continue;
      final last = i == n - 1, q = seg[(i * (seg.length - 1) / (n - 1)).round()];
      poseOn(g, q.p, f, col: last ? c.core : c.spec(i / (n - 1)), w: last ? 3.2 : 2.2, a: (last ? 1 : 0.3 + 0.5 * i / n) * a,
          joints: last ? c.accent : null, glow: last ? c.accent : null);
    }
  }

  @override
  bool shouldRepaint(DevelopPainter o) => true;
}
