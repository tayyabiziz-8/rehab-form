// Mini figures that perform each exercise (picker rows and the set-up demo), ported from the web app's fig()/MOTION.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

class FigO {
  final double a, sw, len, drop;
  final List<double> armL, armR;
  const FigO({this.a = 0, this.sw = 0.27, this.len = 1, this.drop = 0, this.armL = const [0, 0], this.armR = const [0, 0]});
  FigO lerp(FigO b, double f) {
    double l(double x, double y) => x + (y - x) * f;
    return FigO(a: l(a, b.a), sw: l(sw, b.sw), len: l(len, b.len), drop: l(drop, b.drop),
        armL: [l(armL[0], b.armL[0]), l(armL[1], b.armL[1])], armR: [l(armR[0], b.armR[0]), l(armR[1], b.armR[1])]);
  }
}

const figEdges = [['LS', 'LE'], ['LE', 'LW'], ['RS', 'RE'], ['RE', 'RW'], ['LS', 'RS'], ['LS', 'LH'], ['RS', 'RH'], ['LH', 'RH'], ['LH', 'LK'], ['LK', 'LA'], ['RH', 'RK'], ['RK', 'RA']];

Map<String, Offset> fig(FigO o) {
  const d2r = math.pi / 180;
  final a = o.a * d2r;
  Offset rot(double x, double y) => Offset(x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a));
  final hy0 = o.drop * 0.5, sc = Offset(0, hy0) + rot(0, -1), ls = sc + rot(o.sw, 0), rs = sc + rot(-o.sw, 0);
  List<Offset> arm(Offset s, double sg, double t1, double t2) {
    final e = s + rot(sg * 0.55 * o.len * math.sin(t1 * d2r), 0.55 * math.cos(t1 * d2r));
    return [e, e + rot(sg * 0.5 * o.len * math.sin(t2 * d2r), 0.5 * math.cos(t2 * d2r))];
  }

  final l = arm(ls, 1, o.armL[0], o.armL[1]), r = arm(rs, -1, o.armR[0], o.armR[1]);
  final ky = (hy0 + 1.55) / 2 - 0.05 * o.drop;
  return {
    'head': sc + rot(0, -0.34), 'LS': ls, 'RS': rs, 'LE': l[0], 'LW': l[1], 'RE': r[0], 'RW': r[1],
    'LH': Offset(0.19, hy0), 'RH': Offset(-0.19, hy0), 'LK': Offset(0.2 + 0.1 * o.drop, ky), 'RK': Offset(-0.2 - 0.1 * o.drop, ky),
    'LA': const Offset(0.21, 1.55), 'RA': const Offset(-0.21, 1.55),
  };
}

const motion = <String, List<FigO>>{
  'ELK': [FigO(armL: [0, 0], armR: [8, 3]), FigO(a: -9, armL: [80, 100], armR: [8, 3]), FigO(a: -20, armL: [165, 185], armR: [8, 3])],
  'CTK': [FigO(), FigO(armL: [14, 110], armR: [14, 110]), FigO(armL: [24, 176], armR: [24, 176])],
  'RTK': [FigO(armL: [90, 90], armR: [90, 90], len: 0.4), FigO(sw: 0.17, armL: [90, 90], armR: [90, 90], len: 0.65), FigO(sw: 0.06, armL: [90, 90], armR: [90, 90], len: 0.9)],
  'ARM_SIDE': [FigO(), FigO(armL: [45, 45], armR: [45, 45]), FigO(armL: [90, 90], armR: [90, 90])],
  'ARM_V': [FigO(), FigO(armL: [25, 30], armR: [25, 30], len: 0.85), FigO(armL: [55, 60], armR: [55, 60], len: 0.78)],
  'BEND_SIDE': [FigO(armL: [8, 3], armR: [8, 3]), FigO(a: -10, armL: [8, 3], armR: [8, 3]), FigO(a: -20, armL: [8, 3], armR: [8, 3])],
  'STS30': [FigO(drop: 1, armL: [25, 150], armR: [25, 150]), FigO(drop: 0.5, armL: [25, 150], armR: [25, 150]), FigO(armL: [25, 150], armR: [25, 150])],
  'SQUAT': [FigO(armL: [15, 25], armR: [15, 25]), FigO(drop: 0.25, armL: [30, 60], armR: [30, 60]), FigO(drop: 0.5, armL: [45, 80], armR: [45, 80])],
  'ROTATE': [FigO(armL: [90, 90], armR: [90, 90], len: 0.4), FigO(sw: 0.17, armL: [90, 90], armR: [90, 90], len: 0.65), FigO(sw: 0.06, armL: [90, 90], armR: [90, 90], len: 0.9)],
};

/// Each exercise keeps one colour from the time ramp.
const rowHue = {'CTK': 0.12, 'ELK': 0.55, 'RTK': 0.93, 'ARM_SIDE': 0.3, 'ARM_V': 0.75, 'BEND_SIDE': 0.55, 'STS30': 0.12, 'SQUAT': 0.75, 'ROTATE': 0.93};

double _ease(double x) => x * x * (3 - 2 * x);

Map<String, Offset> motionAt(String ex, double t) {
  final fr = motion[ex] ?? motion['ELK']!;
  const period = 4.6;
  final p = ((t % period) + period) % period / period, k = p < 0.5 ? _ease(p * 2) : _ease(2 - 2 * p), x = k * (fr.length - 1);
  final i = math.min(fr.length - 2, x.floor());
  return fig(fr[i].lerp(fr[i + 1], x - i));
}

void drawFig(Canvas g, Map<String, Offset> p, Offset Function(Offset) at, double s, Color col, double w, double alpha) {
  final paint = Paint()
    ..color = col.withValues(alpha: col.a * alpha)
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final e in figEdges) {
    g.drawLine(at(p[e[0]]!), at(p[e[1]]!), paint);
  }
  g.drawCircle(at(p['head']!), 0.17 * s, paint);
}

void _floor(Canvas g, Size size, double hy, double s, RfColors c, Color bg) {
  g.drawRect(Offset.zero & size, Paint()..color = bg);
  final grid = Paint()
    ..color = c.grid
    ..strokeWidth = 1;
  for (var y = hy % (s * 0.5); y < size.height; y += s * 0.5) {
    g.drawLine(Offset(0, y), Offset(size.width, y), grid);
  }
  g.drawLine(Offset(0, hy), Offset(size.width, hy), Paint()
    ..color = c.gridStrong
    ..strokeWidth = 1.5);
}

/// The picker row: the figure performs its exercise and leaves a short strobe trail.
class RowFigurePainter extends CustomPainter {
  final String ex;
  final double t;
  final RfColors c;
  final bool still;
  RowFigurePainter(this.ex, this.t, this.c, this.still);
  @override
  void paint(Canvas g, Size size) {
    final s = size.height * 0.3, hy = size.height * 0.74, fx = size.width * 0.5;
    Offset at(Offset p) => Offset(fx + p.dx * s, hy + p.dy * s);
    _floor(g, size, hy, s, c, c.rowBg(rowHue[ex] ?? 0.5));
    if (still) {
      final fr = motion[ex] ?? motion['ELK']!;
      for (var i = 0; i < fr.length; i++) {
        final last = i == fr.length - 1;
        drawFig(g, fig(fr[i]), at, s, last ? c.core : c.spec(0.1 + i * 0.35), last ? 2.8 : 2, last ? 1 : 0.55);
      }
      return;
    }
    for (final (i, d) in [1.2, 0.8, 0.4].indexed) {
      drawFig(g, motionAt(ex, t - d), at, s, c.spec(0.1 + i * 0.3), 2, 0.45 + i * 0.15);
    }
    drawFig(g, motionAt(ex, t), at, s, c.core, 2.8, 1);
  }

  @override
  bool shouldRepaint(RowFigurePainter o) => o.t != t || o.c != c || o.ex != ex;
}

/// Set-up demo: where the phone goes, 2–3 m, and the exercise.
class DemoPainter extends CustomPainter {
  final String ex;
  final double t;
  final RfColors c;
  final bool still;
  DemoPainter(this.ex, this.t, this.c, this.still);
  @override
  void paint(Canvas g, Size size) {
    final w = size.width, h = size.height, s = h * 0.25, fx = w * 0.66, hy = h * 0.72;
    Offset at(Offset p) => Offset(fx + p.dx * s, hy + p.dy * s);
    _floor(g, size, hy, s, c, c.paper2);
    final sh = hy - s * 1.0, px = w * 0.12;
    g.drawRect(Rect.fromLTWH(px - 11, sh - 24, 22, 44), Paint()
      ..color = c.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5);
    g.drawCircle(Offset(px, sh + 13), 2, Paint()..color = c.ink);
    final dash = Paint()
      ..color = c.accent
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var x = px + 20; x < fx - s * 0.95; x += 10) {
      g.drawLine(Offset(x, sh), Offset(math.min(x + 2, fx - s * 0.95), sh), dash);
    }
    final tp = TextPainter(text: TextSpan(text: '2–3 m', style: capStyle(14, c.ink2)), textDirection: TextDirection.ltr)..layout();
    tp.paint(g, Offset((px + 20 + fx - s * 0.95) / 2 - tp.width / 2, sh - 9 - tp.height));
    if (!still) {
      for (final (i, d) in [1.3, 0.9, 0.45].indexed) {
        drawFig(g, motionAt(ex, t - d), at, s, c.spec(0.1 + i * 0.3), 2.2, 0.45 + i * 0.15);
      }
    }
    drawFig(g, motionAt(ex, still ? 2.3 : t), at, s, c.core, 3, 1);
  }

  @override
  bool shouldRepaint(DemoPainter o) => o.t != t || o.c != c || o.ex != ex;
}
