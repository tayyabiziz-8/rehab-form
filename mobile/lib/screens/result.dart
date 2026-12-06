import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_state.dart';
import '../pose/geometry.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/plates.dart';
import 'moment.dart';

/// Times as people and the language model write them: "4.1–8 s", "4 to 8 s", "4.1 s - 8 s", "at 5.2 s", "around 6 seconds".
final timeRe = RegExp(r'(\d+(?:\.\d+)?)\s*(?:s\s*)?(?:–|—|-|to)\s*(\d+(?:\.\d+)?)\s*(?:s|secs?|seconds)\b|(?<=\b(?:at|around|near|about)\s+)(\d+(?:\.\d+)?)\s*(?:s|secs?|seconds)\b');

class TimeHit {
  final int start, end;
  final double a;
  final double? b;
  final String text;
  TimeHit(this.start, this.end, this.a, this.b, this.text);
}

List<TimeHit> timesIn(String text, double setSecs) => [
      for (final m in timeRe.allMatches(text))
        if (_valid(m, setSecs)) TimeHit(m.start, m.end, double.parse(m.group(1) ?? m.group(3)!), m.group(2) == null ? null : double.parse(m.group(2)!), m.group(0)!),
    ];

bool _valid(RegExpMatch m, double dur) {
  final a = double.parse(m.group(1) ?? m.group(3)!), b = m.group(2) == null ? null : double.parse(m.group(2)!);
  return !(a > dur + 0.5 || (b != null && (b < a || b > dur + 1)));
}

Gauge? gaugeFor(Finding? f, String text) {
  if (f == null) return null;
  if (f.kind == 'target' && f.quotable && f.value != null && f.target != null) {
    final a = f.fval(f.value), b = f.fval(f.target);
    return a.isNotEmpty && text.contains(a) && text.contains(b) ? Gauge(f.value!, f.target!, a, b, 'target') : null;
  }
  if (f.status != 'error' || !f.quotable || f.value == null || f.typical == null) return null; // only numbers already in the sentence are drawn
  final a = f.fval(f.value), b = f.fval(f.typical);
  return a.isNotEmpty && text.contains(a) && text.contains(b) ? Gauge(f.value!, f.typical!, a, b, 'typical') : null;
}

/// Step 4: the patient's result. Exactly the server's text, nothing added; a time in it (template or language model) opens
/// that moment, and a sentence about a mistake without a time opens it as a whole.
class ResultScreen extends StatefulWidget {
  final AppState s;
  final VoidCallback onAgain, onOther, onClinician;
  const ResultScreen(this.s, {super.key, required this.onAgain, required this.onOther, required this.onClinician});
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool paused = false;
  final _sw = Stopwatch()..start();
  double _pausedAt = 0, _shift = 0;
  final _recs = <TapGestureRecognizer>[];
  late final parts = List.generate(42, (_) {
    final r = math.Random();
    return [r.nextDouble() * math.pi * 2, 80 + r.nextDouble() * 190, r.nextDouble(), 2 + r.nextDouble() * 3.4, r.nextDouble() * 6];
  });

  @override
  void dispose() {
    for (final r in _recs) {
      r.dispose();
    }
    super.dispose();
  }

  void _open({double? a, double? b, Finding? f}) {
    final r = widget.s.result!;
    double aa, bb;
    String label;
    if (a != null) {
      aa = a;
      if (b == null) {
        bb = a + 2.5;
        label = 'Your set at ${_n(a)} s.';
      } else {
        bb = b;
        label = f != null && (a - f.startS!).abs() < .6 && (b - f.endS!).abs() < .6 ? 'The repetition from ${_n(a)} to ${_n(b)} s of your set.' : 'Your set from ${_n(a)} to ${_n(b)} s.';
      }
    } else if (f != null && f.hasWin) {
      aa = f.startS!;
      bb = f.endS!;
      label = 'The repetition from ${_n(aa)} to ${_n(bb)} s of your set.';
    } else {
      return;
    }
    showMoment(context, r, aa, bb, label, widget.s.vid);
  }

  String _n(double v) => (v * 10).round() % 10 == 0 ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, s = widget.s, r = s.result!;
    final fx = r.findings, text = r.text;
    final f = fx.where((x) => x.status == 'error' && x.hasWin).firstOrNull ?? fx.where((x) => x.hasWin).firstOrNull;
    var seg = f != null ? framesSeg(r.frames, r.width, r.height, f.startS!, f.endS!) : <SegFrame>[];
    if (seg.length < 3) seg = framesSeg(r.frames, r.width, r.height);
    final v = seg.isEmpty ? null : viewOf(seg);
    final praise = r.status == 'ok' && fx.isNotEmpty && fx.every((x) => x.status != 'error') && fx.any((x) => x.status == 'ok');

    // the patient's text, with times (and mistake sentences without a time) as buttons
    for (final rc in _recs) {
      rc.dispose();
    }
    _recs.clear();
    final spans = <InlineSpan>[];
    var times = 0, whole = 0;
    Finding? tapFor(Sentence x) => x.cites.map((id) => fx.where((q) => q.id == id).firstOrNull).where((q) => q != null && q.status == 'error' && q.hasWin).firstOrNull;
    final style = saidStyle(c.ink, clampVw(context, 19, 5.4, 28));
    void addTimes(String txt, Finding? ff) {
      var i = 0;
      for (final h in timesIn(txt, r.setSecs)) {
        spans.add(TextSpan(text: txt.substring(i, h.start)));
        final rc = TapGestureRecognizer()..onTap = () => _open(a: h.a, b: h.b, f: ff);
        _recs.add(rc);
        spans.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 3), child: Icon(Icons.play_arrow_rounded, size: style.fontSize! * 0.8, color: c.accent))));
        spans.add(TextSpan(text: h.text, recognizer: rc, semanticsLabel: '${h.text}: watch this moment', style: TextStyle(color: c.accent, decoration: TextDecoration.underline, decorationColor: c.accent, decorationThickness: 2)));
        i = h.end;
        times++;
      }
      spans.add(TextSpan(text: txt.substring(i)));
    }

    final sents = r.sentences;
    if (sents.isNotEmpty && sents.map((x) => x.text).join(' ') == text) {
      for (final (i, x) in sents.indexed) {
        if (i > 0) spans.add(const TextSpan(text: ' '));
        final ff = tapFor(x);
        if (timesIn(x.text, r.setSecs).isNotEmpty) {
          addTimes(x.text, ff);
        } else if (ff != null) {
          final rc = TapGestureRecognizer()..onTap = () => _open(f: ff);
          _recs.add(rc);
          spans.add(TextSpan(text: x.text, recognizer: rc, style: TextStyle(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted, decorationColor: c.spec(0.6), decorationThickness: 2)));
          whole++;
        } else {
          spans.add(TextSpan(text: x.text));
        }
      }
    } else {
      addTimes(text, null);
    }
    final hint = times > 0 ? (s.vid != null ? 'Tap a time to watch that moment of your video.' : 'Tap a time to see that moment.') : whole > 0 ? 'Tap the underlined sentence to see that moment.' : null;

    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16), children: [
          GestureDetector(
            onTap: () => setState(() {
              paused = !paused;
              if (paused) {
                _pausedAt = _sw.elapsedMicroseconds / 1e6;
              } else {
                _shift += _sw.elapsedMicroseconds / 1e6 - _pausedAt;
              }
            }),
            child: Container(
              height: (MediaQuery.sizeOf(context).height * 0.25).clamp(140.0, 330.0),
              decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.rule), boxShadow: [BoxShadow(color: c.glow, blurRadius: 70, offset: const Offset(0, 22), spreadRadius: -30)]),
              child: Semantics(
                label: 'Your set, drawn from your own movement',
                child: ClipRect(child: Ticking(
                  run: !t.reduceMotion && !paused,
                  builder: (_, _) => CustomPaint(
                      painter: PatientPlatePainter(seg: seg, v: v, notSeen: r.status == 'not_seen', praise: praise, gauge: gaugeFor(f, text),
                          el: paused ? _pausedAt - _shift : (_sw.elapsedMicroseconds / 1e6) - _shift, c: c, reduced: t.reduceMotion, parts: parts)),
                )),
              ),
            ),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Icon(Icons.play_arrow_rounded, size: 18, color: c.spec(0.6)),
                const SizedBox(width: 6),
                Expanded(child: Text(hint, style: bodyStyle(c.ink2, size: 14))),
              ]),
            ),
          const SizedBox(height: 12),
          RampEdge(child: Text.rich(TextSpan(children: spans), style: style)),
          const SizedBox(height: 12),
          Text('Feedback is based only on what was measured.', style: bodyStyle(c.ink2, size: 15)),
        ]),
      ),
      StickyBar(children: [
        Btn(r.status == 'not_seen' || r.status == 'no_reps' ? 'Record again' : 'Record again', onTap: widget.onAgain),
        Wrap(alignment: WrapAlignment.center, spacing: 22, runSpacing: 6, children: [
          LinkBtn('Another exercise', onTap: widget.onOther),
          if (fx.isNotEmpty || r.status == 'no_reps') LinkBtn('Clinician view', onTap: widget.onClinician),
        ]),
      ]),
    ]);
  }
}
