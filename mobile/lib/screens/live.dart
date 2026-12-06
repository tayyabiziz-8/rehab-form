import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pose/geometry.dart';
import '../pose/framing.dart';
import '../pose/pose_source.dart';
import '../pose/smoothing.dart';
import '../speak.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/plates.dart';

const maxSetS = 90.0, minSetS = 3.0, countdownS = 3;

enum Phase { setup, armed, countdown, recording } // armed: hands-free, waiting for the person to be in place and still

/// Step 3: the live camera. Records the landmarks of one set (and, on this phone only, its video).
class LiveScreen extends StatefulWidget {
  final AppState s;
  final VoidCallback onBack;
  const LiveScreen(this.s, {super.key, required this.onBack});
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _Trail {
  final Pose p;
  final double t;
  _Trail(this.p, this.t);
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  late final PoseSource src;
  StreamSubscription<PoseFrame>? _sub;
  final _clock = Stopwatch()..start();
  Phase phase = Phase.setup;
  bool found = false, hipsOk = true, started = false, _stopping = false;
  double vis = 0, fw = 480, fh = 640;
  String? camErr;
  Pose? pose;
  Measures? m;
  final measurer = Measurer();
  final smoother = PoseSmoother(); // what is drawn is smoothed; what is recorded and sent is not
  int _lost = 0;
  Framing frm = const Framing(Fix.enter, 0.5, 0);
  (double, double)? _stillRef; // hands-free start: where the body was when it last moved
  double _stillSince = 0, _lastSayT = -1e9, _lastGoodMs = 0;
  double? _badSince; // hands-free stop: since when the person has been walking back to the phone (or out of view)
  bool get handsFree => widget.s.handsFree && !widget.s.synthetic;
  RepCounter? rep;
  int count = -1, cd = countdownS;
  Timer? _cdTimer;
  double recStart = 0, lastFrameMs = -1, lastSnap = 0;
  double? pulseT;
  final frames = <Frame>[], trail = <_Trail>[], wrists = <(P3?, P3?, double)>[];
  bool recVideo = false;
  double fps = 0, detMs = 0;
  int _fpsN = 0;
  double _fpsT0 = 0;

  double get now => _clock.elapsedMicroseconds / 1000;
  double get elapsedS => phase == Phase.recording ? (now - recStart) / 1000 : 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = widget.s;
    src = s.synthetic ? SyntheticPose(s.exercise, () => elapsedS) : NativePose(facing: s.camera);
    _sub = src.frames.listen(_onFrame, onError: (e) => setState(() => camErr = 'Pose tracking stopped working: $e'));
    if (s.synthetic) _start();
  }

  Future<void> _start() async {
    if (started) return;
    started = true;
    try {
      await src.start();
    } on PlatformException catch (e) {
      setState(() => camErr = "The camera couldn't start (${e.message}). Close other apps using the camera and try again.");
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.paused && phase != Phase.setup) _cancel(); // the camera stops in the background; a half set is not sent
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cdTimer?.cancel();
    _sub?.cancel();
    if (phase == Phase.recording) src.recordCancel();
    src.stop();
    super.dispose();
  }

  // ---------------------------------------------------------------- frames
  void _onFrame(PoseFrame f) {
    if (!mounted) return;
    final t = now;
    fw = f.w;
    fh = f.h;
    detMs = detMs * 0.9 + f.ms * 0.1;
    _fpsN++;
    if (t - _fpsT0 > 1000) {
      fps = _fpsN * 1000 / (t - _fpsT0);
      _fpsN = 0;
      _fpsT0 = t;
    }
    Pose? p;
    if (f.lm != null) {
      _lost = 0;
      // left/right fixed on the raw points first, so a momentary swap is never blended; then smoothed for display only
      p = smoother.apply(fixSides(toPixels(f.lm!, f.w, f.h)), f.tMs / 1000);
      final mm = measurer.measure(p);
      m = mm;
      if (mm != null && rep != null && rep!.update(mm)) {
        pulseT = t;
        HapticFeedback.lightImpact();
        if (handsFree && widget.s.tierOf(widget.s.exercise) == 'counted') Voice.say('${rep!.count}');
      }
      if (t - lastSnap > 380) {
        trail.add(_Trail(p, t));
        lastSnap = t;
        if (trail.length > 6) trail.removeAt(0);
      }
      wrists.add((p[15], p[16], t));
    }
    if (f.lm == null && ++_lost > 5) smoother.reset(); // person gone: start afresh when they come back, no glide in from the old spot
    while (wrists.isNotEmpty && t - wrists.first.$3 > 1500) {
      wrists.removeAt(0);
    }
    pose = p;
    vis = vis * 0.8 + (f.lm != null ? 0.2 : 0);
    if (!found && vis > 0.75) {
      found = true;
    } else if (found && vis < 0.4) {
      found = false;
    }
    hipsOk = f.lm == null || (f.lm![23 * 3 + 1] < 0.97 && f.lm![24 * 3 + 1] < 0.97);
    frm = framing(f.lm, f.w, f.h, sideOk: const {'STS30', 'SQUAT'}.contains(widget.s.exercise)); // from the raw points
    if (phase == Phase.armed) _armedStep(t);
    if (phase == Phase.recording && handsFree) _handsFreeStop(t, f);
    if (phase == Phase.recording) {
      final tm = double.parse(f.tMs.toStringAsFixed(1)); // the server needs strictly increasing times
      if (tm > lastFrameMs) {
        lastFrameMs = tm;
        frames.add(Frame(tm, f.lm == null ? null : [for (final v in f.lm!) double.parse(v.toStringAsFixed(5))]));
        _rt.add(f.rtMs);
      }
      final lim = widget.s.spec(widget.s.exercise)?.timeLimitS;
      if (t - recStart > maxSetS * 1000 || (lim != null && t - recStart >= lim * 1000)) _stopRecording();
    }
    setState(() {});
  }

  final _rt = <double>[];

  // ---------------------------------------------------------------- hands-free: start when in place and still, stop when walking back
  void _speakHint(double t, String text) {
    if (t - _lastSayT < 2200) return; // one cue at a time; the same cue at most every 5 s
    _lastSayT = t;
    Voice.say(text, gap: const Duration(seconds: 5));
  }

  void _armedStep(double t) {
    if (frm.ok) {
      final ref = _stillRef;
      if (ref == null || (frm.cx - ref.$1).abs() > 0.04 || (frm.height - ref.$2).abs() > 0.04) {
        _stillRef = (frm.cx, frm.height);
        _stillSince = t;
      } else if (t - _stillSince > 1500) {
        _stillRef = null;
        _countdown();
        return;
      }
    } else {
      _stillRef = null;
    }
    _speakHint(t, frm.say);
  }

  void _handsFreeStop(double t, PoseFrame f) {
    final leaving = f.lm == null || const {Fix.back, Fix.headOut, Fix.hipsOut}.contains(frm.fix);
    if (!leaving) {
      _lastGoodMs = f.tMs;
      _badSince = null;
      return;
    }
    _badSince ??= t;
    if (elapsedS > minSetS + 1 && t - _badSince! > (f.lm == null ? 1500 : 1000)) _stopRecording(trimToMs: _lastGoodMs + 300); // the walk back is not part of the set
  }

  double get stillProgress => phase == Phase.armed && _stillRef != null ? ((now - _stillSince) / 1500).clamp(0.0, 1.0) : 0;

  // ---------------------------------------------------------------- record / stop
  void _onRecord() {
    switch (phase) {
      case Phase.recording:
        _stopRecording();
      case Phase.countdown || Phase.armed:
        _cancel();
      case Phase.setup:
        if (handsFree) {
          setState(() {
            phase = Phase.armed;
            _stillRef = null;
            _lastSayT = -1e9;
          });
          Voice.say('Walk back into view. Recording starts when you hold still.');
        } else {
          _countdown();
        }
    }
  }

  void _countdown() {
    setState(() {
      phase = Phase.countdown;
      cd = countdownS;
      count = 0;
    });
    HapticFeedback.selectionClick();
    if (handsFree) Voice.say('$cd');
    _cdTimer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (cd <= 1) {
        tm.cancel();
        _begin();
      } else {
        setState(() => cd--);
        HapticFeedback.selectionClick();
        if (handsFree) Voice.say('$cd');
      }
    });
  }

  Future<void> _begin() async {
    final s = widget.s;
    frames.clear();
    _rt.clear();
    lastFrameMs = -1;
    measurer.reset();
    rep = RepCounter(s.exercise);
    count = 0;
    s.nextVid?.delete();
    s.nextVid = null;
    setState(() {
      phase = Phase.recording;
      recStart = now;
    });
    HapticFeedback.mediumImpact();
    _badSince = null;
    _lastGoodMs = 0;
    if (handsFree) Voice.say(widget.s.tierOf(s.exercise) == 'counted' ? 'Go' : 'Go. Walk back to the phone when you are done.');
    recVideo = await src.recordStart();
  }

  bool _flipping = false;
  Future<void> _flip() async {
    if (_flipping || phase != Phase.setup) return;
    _flipping = true;
    HapticFeedback.selectionClick();
    setState(() {
      found = false;
      vis = 0;
      pose = null;
      trail.clear();
      wrists.clear();
      smoother.reset();
    });
    try {
      await src.flip();
      widget.s.setCamera(src.facing);
    } on PlatformException catch (e) {
      setState(() => camErr = "That camera couldn't start (${e.message}).");
    }
    _flipping = false;
    if (mounted) setState(() {});
  }

  void _cancel() {
    _cdTimer?.cancel();
    if (phase == Phase.recording) src.recordCancel();
    if (phase != Phase.setup) Voice.stop();
    rep = null;
    _stillRef = null;
    setState(() => phase = Phase.setup);
  }

  Future<void> _stopRecording({double? trimToMs}) async {
    if (phase != Phase.recording || _stopping) return;
    _stopping = true;
    final s = widget.s;
    var fr = List<Frame>.of(frames), rt = List<double>.of(_rt);
    if (trimToMs != null) { // drop the frames of the walk back to the phone (the raw frames before it are kept as they are)
      final keep = fr.where((x) => x.tMs <= trimToMs).length;
      fr = fr.sublist(0, keep);
      rt = rt.sublist(0, math.min(keep, rt.length));
    }
    setState(() => phase = Phase.setup);
    HapticFeedback.mediumImpact();
    if (handsFree) Voice.say('Done. Checking your set.');
    final lv = recVideo ? await src.recordStop() : null;
    _stopping = false;
    final secs = fr.length > 1 ? (fr.last.tMs - fr.first.tMs) / 1000 : 0;
    if (secs < minSetS || fr.length < minSetS * 5) {
      if (lv != null) SetVideo(lv.path, 0, true).delete();
      return s.showError('That set was too short. Record at least a few seconds: 3 to 5 full repetitions works best.', false);
    }
    if (lv != null && rt.isNotEmpty) s.nextVid = SetVideo(lv.path, math.max(0, (rt.first - lv.startRtMs) / 1000), src.mirrored);
    await s.submit(fr, fw, fh);
  }

  // ---------------------------------------------------------------- UI
  String _fmtT(double sec) => '${sec ~/ 60}:${(sec % 60).floor().toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, s = widget.s, ex = s.exercise, counted = s.tierOf(ex) == 'counted';
    final recording = phase == Phase.recording, counting = phase == Phase.countdown, armed = phase == Phase.armed;
    final ready = s.model == ModelState.ready && (found || handsFree); // hands-free: tap Record at the phone, then walk back into view
    final lim = s.spec(ex)?.timeLimitS;
    final clock = recording ? (lim != null ? math.max(0, lim - elapsedS).toDouble() : elapsedS) : (lim ?? 0);
    final sub = s.tierOf(ex) == 'measured' ? 'Target ${s.target?.toStringAsFixed(0)}°' : (howMany[ex] ?? 'One short set');
    final hint = s.model == ModelState.failed ? "The pose model didn't load. Go back and try again."
        : s.model != ModelState.ready ? 'Loading the pose model…'
        : camErr ?? (handsFree ? 'Press Record, then walk back.' : !found ? 'Step into view to start.' : frm.ok ? 'Ready when you are.' : frm.text);
    final badge = recording ? (handsFree ? 'Recording · walk to the phone to stop' : 'Recording') : counting ? 'Get ready' : armed ? 'Waiting for you'
        : found ? (frm.ok ? 'We can see you' : 'Adjust your position') : 'Looking for you…';
    final n = rep?.count ?? 0;
    return Column(children: [
      // top: back, exercise, clock
      Padding(
        padding: EdgeInsets.fromLTRB(4, MediaQuery.paddingOf(context).top + 6, 14, 4),
        child: Row(children: [
          IconButton(onPressed: () {
            _cancel();
            widget.onBack();
          }, tooltip: 'Back', icon: Icon(Icons.arrow_back_ios_new_rounded, color: c.ink, size: 22)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.exName(ex), style: bodyStyle(c.ink, size: 17, height: 1.15, weight: FontWeight.w600, stretch: 84)),
              Text(sub, style: bodyStyle(c.ink2, size: 13.5, height: 1.2, weight: FontWeight.w500)),
            ]),
          ),
          if (src.canFlip && phase == Phase.setup)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Semantics(
                button: true,
                label: src.facing == 'front' ? 'Switch to the back camera' : 'Switch to the front camera',
                onTap: _flip,
                excludeSemantics: true,
                child: InkResponse(
                  onTap: _flip,
                  radius: 28,
                  child: Container(width: 46, height: 46, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.rule, width: 1.5)),
                      child: Icon(Icons.cameraswitch_rounded, color: c.ink, size: 24)),
                ),
              ),
            ),
          Text(_fmtT(clock), style: plateStyle(34, c.ink, height: 1).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
      // the stage
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: LayoutBuilder(builder: (context, box) {
            // fill the stage like a camera app (centre-cropped); the native preview uses the same FILL_CENTER rule
            final w = box.maxWidth, h = box.maxHeight, k = math.max(w / fw, h / fh), dx = (w - fw * k) / 2, dy = (h - fh * k) / 2;
            return ClipRect(
              child: ColoredBox(
                color: c.paper3,
                child: Stack(fit: StackFit.expand, children: [
                  if (!s.synthetic) CameraPreviewView(onCreated: _start),
                  IgnorePointer(child: ColoredBox(color: c.tint.withValues(alpha: c.night ? .18 : .10))),
                  RepaintBoundary(child: CustomPaint(painter: _OverlayPainter(this, c, k, dx, dy, s.exercise, counted))),
                  Positioned(left: 10, top: 10, child: _Badge(badge, hollow: !(recording || found))),
                  if (counted && (recording || counting)) Positioned(right: 10, top: 10, child: _BigCount(n, s.spec(ex)?.noun(n) ?? 'reps')),
                  if (counting) Positioned.fill(child: _Veil(cd, w, h)),
                  if (armed) Positioned.fill(child: _ArmedVeil(frm.text, stillProgress, frm.ok)),
                  if (phase == Phase.setup && found && !frm.ok)
                    Positioned(left: 10, right: 10, bottom: 40, child: Center(child: _Guide(frm.text))),
                  if (s.synthetic || const bool.fromEnvironment('DIAG'))
                    Positioned(left: 8, bottom: 8, child: Container(color: c.veil, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text('${s.synthetic ? 'synthetic · ' : ''}${fps.toStringAsFixed(0)} fps · ${detMs.toStringAsFixed(0)} ms · ${NativePose.delegate ?? '-'}', style: capStyle(12, c.accentText)))),
                ]),
              ),
            );
          }),
        ),
      ),
      // the bar: hint or tally, and the one big button
      if (phase == Phase.setup && !s.synthetic)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 0),
          child: Row(children: [
            Icon(Icons.record_voice_over_outlined, size: 20, color: s.handsFree ? c.accent : c.ink2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(s.handsFree ? 'Hands-free: starts when you are in place, stops when you walk back. Spoken cues.' : 'Hands-free is off: tap Record and Stop yourself.',
                  style: bodyStyle(c.ink2, size: 13.5, height: 1.3)),
            ),
            Switch(value: s.handsFree, activeThumbColor: c.accent, onChanged: (v) => setState(() => s.setHandsFree(v))),
          ]),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(10, 10, 10, 10 + MediaQuery.paddingOf(context).bottom),
        child: Row(children: [
          SizedBox(
            width: 112,
            child: recording || counting
                ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(height: 30, width: 96, child: CustomPaint(painter: _TallyPainter(n, c))),
                    const SizedBox(height: 4),
                    Text(counted ? '$n ${s.spec(ex)?.noun(n) ?? 'reps'}' : '$n rep${n == 1 ? '' : 's'}', style: capStyle(14, c.ink2, weight: FontWeight.w500)),
                  ])
                : Semantics(liveRegion: true, child: Text(hint, style: bodyStyle(camErr != null ? c.err : c.ink2, size: 14, height: 1.25, weight: FontWeight.w500, stretch: 84))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Btn(
              recording ? 'Stop' : counting || armed ? 'Cancel' : 'Record',
              height: 64,
              kind: counting || armed ? BtnKind.line : BtnKind.rec,
              glow: recording && !t.reduceMotion,
              icon: counting || armed ? null : Container(width: 16, height: 16, decoration: BoxDecoration(color: recording ? c.onRec : c.onRec, shape: recording ? BoxShape.rectangle : BoxShape.circle)),
              onTap: recording || counting || armed || ready ? _onRecord : null,
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// Hands-free: big enough to read from 3 m. What to fix, or a ring that fills while the person holds still.
class _ArmedVeil extends StatelessWidget {
  final String text;
  final double progress;
  final bool ok;
  const _ArmedVeil(this.text, this.progress, this.ok);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return IgnorePointer(
      child: Container(
        color: c.veil.withValues(alpha: .45),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 92, height: 92,
              child: CircularProgressIndicator(value: ok ? progress : 0, strokeWidth: 9, color: c.accent, backgroundColor: c.paper3.withValues(alpha: .8)),
            ),
            const SizedBox(height: 18),
            Text(text, textAlign: TextAlign.center, style: plateStyle(clampVw(context, 28, 8, 44), ok ? c.accentText : c.ink, height: 1.15)
                .copyWith(shadows: [Shadow(color: c.paper, blurRadius: 12)])),
            const SizedBox(height: 10),
            Text('Recording starts when you are in place and still.', textAlign: TextAlign.center, style: bodyStyle(c.ink, size: 16).copyWith(shadows: [Shadow(color: c.paper, blurRadius: 8)])),
          ]),
        ),
      ),
    );
  }
}

/// A framing hint on the stage (when not hands-free).
class _Guide extends StatelessWidget {
  final String text;
  const _Guide(this.text);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: c.veil, border: Border.all(color: c.ramp[3])),
      child: Text(text, style: bodyStyle(c.ink, size: 17, weight: FontWeight.w600)),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final bool hollow;
  const _Badge(this.text, {required this.hollow});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: c.veil, border: Border.all(color: c.accent)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: hollow ? null : c.accent, border: hollow ? Border.all(color: c.accent, width: 2) : null)),
          const SizedBox(width: 8),
          Text(text, style: capStyle(15, c.accentText, weight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _BigCount extends StatelessWidget {
  final int n;
  final String noun;
  const _BigCount(this.n, this.noun);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        decoration: BoxDecoration(color: c.paper.withValues(alpha: .72), border: Border(right: BorderSide(color: c.accent, width: 4))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$n', style: plateStyle(clampVw(context, 44, 15, 76), c.accent, height: .95).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          Text(noun.toUpperCase(), style: capStyle(14, c.ink, spacing: 1)),
        ]),
      ),
    );
  }
}

/// 3, 2, 1 with two time-ramp echoes.
class _Veil extends StatelessWidget {
  final int n;
  final double w, h;
  const _Veil(this.n, this.w, this.h);
  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, size = math.min(w * 0.95, h * 0.7);
    Widget num(Color col, double dx, double a) => Transform.translate(offset: Offset(dx * size, 0), child: Opacity(opacity: a, child: Text('$n', style: plateStyle(size, col, height: 1))));
    return Semantics(
      liveRegion: true,
      label: 'Starting in $n',
      child: ColoredBox(
        color: c.veil,
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(n),
            tween: Tween(begin: t.reduceMotion ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: const Cubic(.2, .7, .2, 1),
            builder: (_, v, _) => Transform.translate(
              offset: Offset((1 - v) * size * 0.5, 0),
              child: Opacity(
                opacity: v,
                child: Stack(alignment: Alignment.center, children: [
                  num(c.ramp[0], -.22, .32),
                  num(c.ramp[2], -.11, .5),
                  ShaderMask(shaderCallback: (r) => c.rampGradient.createShader(r), child: Text('$n', style: plateStyle(size, Colors.white, height: 1))),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TallyPainter extends CustomPainter {
  final int n;
  final RfColors c;
  _TallyPainter(this.n, this.c);
  @override
  void paint(Canvas g, Size size) {
    for (var i = 0; i < n; i++) {
      final x = 8.0 + (i % 4) * 14 + (i ~/ 5) * 0;
      final p = Paint()
        ..strokeWidth = i % 5 == 4 ? 3 : 3.5
        ..strokeCap = StrokeCap.round;
      if (i % 5 == 4) {
        g.drawLine(const Offset(4, 24), const Offset(64, 6), p..color = c.spec(0.95));
      } else {
        g.drawLine(Offset(x, 5), Offset(x, 25), p..color = c.spec(math.min(1, i / 5)));
      }
    }
  }

  @override
  bool shouldRepaint(_TallyPainter o) => o.n != n || o.c != c;
}

/// Live overlay: crop marks, head/hip guides, the strobe trail, wrist light trails, the skeleton, the bend arc and callouts.
class _OverlayPainter extends CustomPainter {
  final _LiveScreenState st;
  final RfColors c;
  final double k, dx, dy;
  final String ex;
  final bool counted;
  _OverlayPainter(this.st, this.c, this.k, this.dx, this.dy, this.ex, this.counted);

  @override
  void paint(Canvas g, Size size) {
    final w = size.width, h = size.height, mir = st.src.mirrored, now = st.now;
    Offset t(P3 p) => Offset((mir ? st.fw - p[0] : p[0]) * k + dx, p[1] * k + dy);
    // crop marks and guides (never mirrored)
    final mk = Paint()
      ..color = c.accent
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    const m = 12.0, ln = 24.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (w - m, m, -1.0, 1.0), (m, h - m, 1.0, -1.0), (w - m, h - m, -1.0, -1.0)]) {
      g.drawPath(Path()
        ..moveTo(x, y + dy * ln)
        ..lineTo(x, y)
        ..lineTo(x + dx * ln, y), mk);
    }
    final guide = Paint()
      ..color = c.accent
      ..strokeWidth = 1.5;
    for (final (y, name) in [(h * 0.14, 'head'), (h * 0.64, 'hips')]) {
      g.drawLine(Offset(m + 4, y), Offset(m + 26, y), guide);
      g.drawLine(Offset(w - m - 26, y), Offset(w - m - 4, y), guide);
      _text(g, name, Offset(m + 30, y - 8), capStyle(12, c.ink2));
    }
    final p = st.pose;
    // strobe trail: short on purpose, so it never clutters
    for (final e in st.trail) {
      final a = 1 - (now - e.t) / 2400;
      if (a > 0 && e.p != p) drawLines(g, e.p, t, c.spec(a), 0.6 * a, w: 2.6);
    }
    // wrists leave light-painting trails (oldest violet and dim, freshest warm and bright)
    for (var i = 1; i < st.wrists.length; i++) {
      final age = math.min(1.0, (now - st.wrists[i].$3) / 1500), f = 1 - age;
      for (final j in [0, 1]) {
        final a = j == 0 ? st.wrists[i - 1].$1 : st.wrists[i - 1].$2, b = j == 0 ? st.wrists[i].$1 : st.wrists[i].$2;
        if (!ok(a) || !ok(b)) continue;
        final pa = t(a!), pb = t(b!);
        if ((pb - pa).distance > 160 * k) continue;
        g.drawLine(pa, pb, Paint()
          ..color = c.spec(f, 0.9 * f + 0.05)
          ..strokeWidth = (2 + 6 * f)
          ..strokeCap = StrokeCap.round);
      }
    }
    if (p == null || st.phase == Phase.countdown) return;
    drawSkeleton(g, p, t, c);
    if (!ok(p[23]) || !ok(p[24]) || !ok(p[11]) || !ok(p[12])) return;
    final hc = t([(p[23]![0] + p[24]![0]) / 2, (p[23]![1] + p[24]![1]) / 2, 0]), sc = t([(p[11]![0] + p[12]![0]) / 2, (p[11]![1] + p[12]![1]) / 2, 0]);
    final torso = (sc - hc).distance;
    // a ring of light marks each counted repetition
    final pu = st.pulseT;
    if (pu != null) {
      final age = (now - pu) / 700;
      if (age < 1) {
        g.drawCircle(Offset.lerp(hc, sc, 0.5)!, torso * (0.3 + 1.2 * age), Paint()
          ..color = c.spec(1 - age * 0.6, 1 - age)
          ..strokeWidth = 7 - 5 * age
          ..style = PaintingStyle.stroke);
      }
    }
    final rec = st.phase == Phase.recording, mm = st.m;
    void call(Offset a, String text, double y) {
      final x = w - 22;
      g.drawLine(a, Offset(x, y), Paint()
        ..color = c.accent
        ..strokeWidth = 1.3);
      _tag(g, text, Offset(w - 18, y));
    }

    String f(double? v) => v != null && v.isFinite ? '${v.round()}°' : '–';
    if (ex == 'ELK' || ex == 'BEND_SIDE') {
      final plumb = Paint()
        ..color = c.ink2
        ..strokeWidth = 1.5;
      for (var y = 0.0; y < torso * 1.45; y += 10) {
        g.drawLine(Offset(hc.dx, hc.dy - y), Offset(hc.dx, hc.dy - math.min(y + 5, torso * 1.45)), plumb);
      }
      final r = st.rep, l0 = r?.lean0;
      if (r != null && l0 != null && mm != null) {
        final dth = mm.lean - l0, a0 = -math.pi / 2, sweep = (mir ? -1 : 1) * dth * math.pi / 180;
        g.drawArc(Rect.fromCircle(center: hc, radius: torso * 0.6), a0, sweep, false, Paint()
          ..color = c.accent
          ..strokeWidth = 3
          ..style = PaintingStyle.stroke);
      }
      if (rec && mm != null) {
        final yBend = math.min(h * 0.6, hc.dy - torso * 0.5);
        call(Offset.lerp(sc, hc, 0.5)!, 'side bend ${f(r?.bendNow(mm))}', yBend);
        if (ex == 'ELK') {
          final rightUp = mm.armR.isFinite && !(mm.armR < mm.armL), lw = rightUp ? p[16] : p[15];
          if (ok(lw)) {
            var yArm = math.max(h * 0.2, t(lw!).dy - 0.1 * torso);
            if ((yArm - yBend).abs() < 30) yArm = yBend + (yArm < yBend ? -1 : 1) * 30;
            call(t(lw), 'arm ${f(math.max(mm.armL.isFinite ? mm.armL : -1e9, mm.armR.isFinite ? mm.armR : -1e9))}', yArm);
          }
        }
      }
    } else if (rec && !counted && mm != null) { // counted exercises judge no angle, so none is shown
      if (ok(p[15])) call(t(p[15]!), 'left arm ${f(mm.armL)}', math.max(h * 0.2, t(p[15]!).dy - 0.1 * torso));
      if (ok(p[16])) call(t(p[16]!), 'right arm ${f(mm.armR)}', math.max(h * 0.2, t(p[16]!).dy + 0.35 * torso));
    }
  }

  void _text(Canvas g, String s, Offset at, TextStyle st) => (TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr)..layout()).paint(g, at);

  void _tag(Canvas g, String s, Offset rightMid) {
    final tp = TextPainter(text: TextSpan(text: s, style: capStyle(14, c.accentText)), textDirection: TextDirection.ltr)..layout();
    final r = Rect.fromLTWH(rightMid.dx - tp.width - 12, rightMid.dy - (tp.height + 6) / 2, tp.width + 12, tp.height + 6);
    g.drawRect(r, Paint()..color = c.halo);
    g.drawRect(r, Paint()
      ..color = c.accent
      ..style = PaintingStyle.stroke);
    tp.paint(g, Offset(r.left + 6, r.top + 3));
  }

  @override
  bool shouldRepaint(_OverlayPainter o) => true;
}
