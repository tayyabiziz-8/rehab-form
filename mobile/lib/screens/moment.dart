import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../api.dart';
import '../app_state.dart';
import '../pose/geometry.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/plates.dart';

/// "That moment": the set's own video at the tapped time with the skeleton over it, looping that repetition; without a
/// video (or if it can't play), the repetition drawn from the person's landmarks.
Future<void> showMoment(BuildContext context, SessionResult r, double a, double b, String label, SetVideo? vid) {
  final c = RfTheme.of(context).c;
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.paper,
    barrierColor: c.paper.withValues(alpha: .72),
    shape: const RoundedRectangleBorder(),
    builder: (ctx) => RfTheme(c: c, reduceMotion: RfTheme.of(context).reduceMotion, child: _Moment(r: r, a: a, b: b, label: label, vid: vid)),
  );
}

class _Moment extends StatefulWidget {
  final SessionResult r;
  final double a, b;
  final String label;
  final SetVideo? vid;
  const _Moment({required this.r, required this.a, required this.b, required this.label, required this.vid});
  @override
  State<_Moment> createState() => _MomentState();
}

class _MomentState extends State<_Moment> with SingleTickerProviderStateMixin {
  VideoPlayerController? vc;
  bool video = false, playing = true;
  late List<SegFrame> seg, all;
  BodyBox? v;
  double pos = 0, dur = 1;
  late final _tk = createTicker(_tick);
  Duration _last = Duration.zero;

  double get v0 => math.max(0, widget.a + (widget.vid?.offsetS ?? 0));
  double get v1 => widget.b + (widget.vid?.offsetS ?? 0) + 0.3;

  @override
  void initState() {
    super.initState();
    final r = widget.r;
    seg = framesSeg(r.frames, r.width, r.height, widget.a, widget.b);
    all = framesSeg(r.frames, r.width, r.height);
    v = seg.length > 1 ? viewOf(seg) : null;
    dur = seg.length > 1 ? math.max(seg.last.t - seg.first.t, 0.01) : widget.b - widget.a;
    if (widget.vid != null && File(widget.vid!.path).existsSync()) {
      video = true;
      dur = v1 - v0;
      vc = VideoPlayerController.file(File(widget.vid!.path))
        ..initialize().then((_) async {
          if (!mounted) return;
          await vc!.setVolume(0);
          await vc!.seekTo(_d(v0));
          if (playing) await vc!.play();
          setState(() {});
        }).catchError((_) {
          if (mounted) setState(() => video = false); // the drawn replay instead
        });
    }
    _tk.start();
  }

  Duration _d(double s) => Duration(microseconds: (s * 1e6).round());

  void _tick(Duration e) {
    if (video) {
      final c = vc;
      if (c != null && c.value.isInitialized) {
        final p = c.value.position.inMicroseconds / 1e6;
        if (p > v1 || c.value.isCompleted) {
          c.seekTo(_d(v0));
          if (playing) c.play();
        }
        pos = (p - v0).clamp(0, dur).toDouble();
      }
    } else if (playing && !RfTheme.of(context).reduceMotion) {
      pos += (e - _last).inMicroseconds / 1e6 * 0.6;
      if (pos > dur + 0.5) pos = 0;
    }
    _last = e;
    setState(() {});
  }

  @override
  void dispose() {
    _tk.dispose();
    vc?.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => playing = !playing);
    if (video) {
      if (playing) {
        if (pos >= dur - 0.05) vc?.seekTo(_d(v0));
        vc?.play();
      } else {
        vc?.pause();
      }
    }
  }

  void _scrub(double f) {
    setState(() {
      playing = false;
      pos = dur * f;
    });
    if (video) {
      vc?.pause();
      vc?.seekTo(_d(v0 + pos));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c, h = (MediaQuery.sizeOf(context).height * 0.5).clamp(220.0, 440.0);
    final setT = video ? (v0 + pos - (widget.vid?.offsetS ?? 0)) : (seg.isEmpty ? widget.a : seg.first.t + math.min(pos, dur));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('That moment', style: plateStyle(24, c.ink, height: 1.2))),
                const SizedBox(height: 2),
                Text(widget.label, style: bodyStyle(c.ink2, size: 15)),
              ]),
            ),
            LinkBtn('Close', onTap: () => Navigator.pop(context)),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: h,
            child: video && vc != null && vc!.value.isInitialized ? _video(c) : _plate(c),
          ),
          const SizedBox(height: 12),
          Row(children: [
            LinkBtn(playing ? 'Pause' : 'Play', onTap: _toggle),
            const SizedBox(width: 8),
            Expanded(
              child: Slider(
                value: (pos / dur).clamp(0, 1).toDouble(),
                onChanged: _scrub,
                activeColor: c.accent,
                inactiveColor: c.paper3,
                semanticFormatterCallback: (_) => '${setT.toStringAsFixed(1)} seconds',
              ),
            ),
            SizedBox(width: 62, child: Text('${setT.toStringAsFixed(1)} s', textAlign: TextAlign.right, style: plateStyle(20, c.ink, height: 1).copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
          ]),
          if (video)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('This video is only on this phone. It is deleted when you record again or close the app.', style: bodyStyle(c.ink2, size: 13))),
        ]),
      ),
    );
  }

  Widget _video(RfColors c) {
    final val = vc!.value, ar = val.aspectRatio;
    final p = val.position.inMicroseconds / 1e6 - (widget.vid?.offsetS ?? 0);
    SegFrame? q;
    for (final e in all) {
      if ((e.t - p).abs() < ((q?.t ?? 1e9) - p).abs()) q = e;
    }
    if (q != null && (q.t - p).abs() > 0.3) q = null;
    return ColoredBox(
      color: const Color(0xFF05060A),
      child: Center(
        child: AspectRatio(
          aspectRatio: ar,
          child: Transform.flip(
            flipX: widget.vid!.mirror,
            child: Stack(fit: StackFit.expand, children: [
              VideoPlayer(vc!),
              if (q != null)
                CustomPaint(painter: _OverlayOnVideo(q.p, widget.r.width, widget.r.height, c)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _plate(RfColors c) {
    if (v == null || seg.length < 2) return ColoredBox(color: c.paper2);
    return Container(
      decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.rule)),
      child: CustomPaint(painter: _ReplayPainter(seg, v!, pos, c)),
    );
  }
}

class _OverlayOnVideo extends CustomPainter {
  final Pose p;
  final double w, h;
  final RfColors c;
  _OverlayOnVideo(this.p, this.w, this.h, this.c);
  @override
  void paint(Canvas g, Size size) => drawSkeleton(g, p, (q) => Offset(q[0] / w * size.width, q[1] / h * size.height), c, k: 0.8);
  @override
  bool shouldRepaint(_OverlayOnVideo o) => o.p != p;
}

class _ReplayPainter extends CustomPainter {
  final List<SegFrame> seg;
  final BodyBox v;
  final double pos;
  final RfColors c;
  _ReplayPainter(this.seg, this.v, this.pos, this.c);
  @override
  void paint(Canvas g, Size size) {
    final f = fitV(v, size.width, size.height, 0.14, 0.08, 0.1);
    plateBg(g, size, v, f, c);
    drawPaths(g, seg, f, 1, 3.2, c);
    const n = 5;
    for (var i = 0; i < n; i++) {
      poseOn(g, seg[(i * (seg.length - 1) / (n - 1)).round()].p, f, col: c.spec(i / (n - 1)), w: 2.3, a: 0.55);
    }
    poseOn(g, frameAt(seg, pos).p, f, col: c.core, w: 3.8, joints: c.accent, glow: c.accent);
  }

  @override
  bool shouldRepaint(_ReplayPainter o) => true;
}

