import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_state.dart';
import '../pose/geometry.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/plates.dart';

/// The clinician's view: every finding with its measurement and evidence, the referred repetition replayed from the
/// person's landmarks, the measure over time, strictness and wording. Measurements to support judgement, not a diagnosis.
class ClinicianScreen extends StatefulWidget {
  final AppState s;
  const ClinicianScreen(this.s, {super.key});
  @override
  State<ClinicianScreen> createState() => _ClinicianScreenState();
}

class _Replay {
  final Finding f;
  final List<SegFrame> seg;
  final List<double?> tl;
  final double tlDur, dur, torso, hip0, lean0;
  final Rect bbox;
  final List<SegFrame> ghosts;
  final bool lean;
  _Replay(this.f, this.seg, this.tl, this.tlDur, this.dur, this.torso, this.hip0, this.lean0, this.bbox, this.ghosts, this.lean);
  double? valAt(double t) {
    final i = (t * 10).round();
    return i >= 0 && i < tl.length ? tl[i] : null;
  }
}

class _ClinicianScreenState extends State<ClinicianScreen> with SingleTickerProviderStateMixin {
  String? sel, note;
  bool seq = false, playing = true, busyS = false, busyW = false, draftOpen = false;
  double pos = 0;
  _Replay? rp;
  late final _tk = createTicker(_tick);
  Duration _last = Duration.zero;

  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _tk.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) { // the theme (reduced motion) is readable from here, not from initState
      _ready = true;
      _pickFirst();
    }
  }

  @override
  void dispose() {
    _tk.dispose();
    super.dispose();
  }

  void _pickFirst() {
    final fx = widget.s.result!.findings;
    final first = fx.where((f) => f.hasWin && f.status == 'error').firstOrNull ?? fx.where((f) => f.hasWin).firstOrNull ?? fx.firstOrNull;
    if (first != null) _select(first.id, play: true);
  }

  void _tick(Duration e) {
    final r = rp;
    if (r != null && playing && !RfTheme.of(context).reduceMotion) {
      pos += (e - _last).inMicroseconds / 1e6 * 0.6;
      if (pos > r.dur + 0.5) pos = 0;
      setState(() {});
    }
    _last = e;
  }

  void _select(String id, {bool play = false}) {
    final r = widget.s.result!, f = r.findings.firstWhere((x) => x.id == id);
    sel = id;
    rp = null;
    pos = 0;
    if (f.hasWin) {
      final seg = framesSeg(r.frames, r.width, r.height, f.startS!, f.endS!);
      if (seg.isNotEmpty) {
        final tl = r.timeline(f.id), dur = math.max(seg.last.t - seg.first.t, 0.01);
        final v = viewOf(seg)!;
        SegFrame pick(double fr) => seg.reduce((b, q) => (q.t - (seg.first.t + dur * fr)).abs() < (b.t - (seg.first.t + dur * fr)).abs() ? q : b);
        final s0 = seg.first.p;
        rp = _Replay(f, seg, tl, math.max(math.max((tl.length - 1) / 10, seg.last.t), 1), dur, v.torso, v.hip0, trunkLean(s0),
            Rect.fromLTRB(v.x0, v.y0, v.x1, v.y1), [pick(0.25), pick(0.6), pick(0.9)], '${f.j['feature'] ?? ''}'.startsWith('lean'));
      }
    }
    playing = play && !(context.mounted && RfTheme.of(context).reduceMotion);
    setState(() {});
  }

  Future<void> _strict(String st) async {
    if (busyS || st == widget.s.strictness) return;
    setState(() => busyS = true);
    final err = await widget.s.recheck(strict: st);
    if (!mounted) return;
    setState(() {
      busyS = false;
      note = err;
    });
    _pickFirst();
  }

  Future<void> _wording(bool llm) async {
    if (busyW || llm == widget.s.useLlm) return;
    setState(() => busyW = true);
    final err = await widget.s.recheck(llm: llm);
    if (!mounted) return;
    setState(() {
      busyW = false;
      note = err == null ? null : '$err Your recording is kept; try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c, s = widget.s, r = s.result!, fx = r.findings, fb = r.feedback, tr = r.tier, has = s.health?.llm ?? false;
    final rej = [for (final x in (fb['llm_rejected_reasons'] as List? ?? [])) '$x'];
    final wnote = note ?? (s.useLlm && !has ? 'The language model is switched on, but this server was started without --llm, so the template wording is used.'
        : r.source == 'llm' ? 'Written by a language model, then checked sentence by sentence against the measurements.'
        : fb['llm_error'] != null ? 'Template wording. The language model could not be used: ${fb['llm_error']}'
        : r.source == 'template' ? "Template wording. The language model's draft was rejected by the claim checker${rej.isEmpty ? '' : ' (${rej.join(', ')})'}."
        : has ? 'Template wording. Choose Language model to have the model write it and the claim checker verify it.'
        : 'Template wording. For language-model wording, start the server with --llm (see the README).');
    final f = sel == null ? null : fx.where((x) => x.id == sel).firstOrNull;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      H1(s.exName(r.exercise), size: 34),
      const SizedBox(height: 6),
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(border: Border.all(color: tr == 'measured' ? c.ramp[3] : tr == 'counted' ? c.ramp[1] : c.accent)),
          child: Text((tierName[tr] ?? tr).toUpperCase(), style: capStyle(12, tr == 'measured' ? c.ramp[3] : tr == 'counted' ? c.ramp[1] : c.accent, spacing: 1)),
        ),
        Text('${r.target != null ? 'Target ${r.target!.toStringAsFixed(0)}°. ' : ''}${_n(r.durationS)} s, person found ${(r.personFound * 100).round()}%.', style: bodyStyle(c.ink2, size: 15)),
      ]),
      Padding(padding: const EdgeInsets.only(top: 6), child: Text(wnote, style: bodyStyle(c.ink2, size: 14, height: 1.4))),
      const SizedBox(height: 10),
      _Seg(label: 'Wording', options: const ['Template', 'Language model'], selected: s.useLlm ? 1 : 0, busy: busyW, disabled: has ? const {} : const {1}, onPick: (i) => _wording(i == 1)),
      if (tr == 'checked')
        _Seg(label: 'Strictness', options: [for (final x in s.health?.strictness ?? const ['strict', 'standard', 'lenient']) x[0].toUpperCase() + x.substring(1)],
            selected: (s.health?.strictness ?? const ['strict', 'standard', 'lenient']).indexOf(s.strictness), busy: busyS,
            onPick: (i) => _strict((s.health?.strictness ?? const ['strict', 'standard', 'lenient'])[i])),
      const SizedBox(height: 14),
      // the sentences, each linked to the findings it cites
      if (r.sentences.isEmpty) RampEdge(child: Text(r.text, style: saidStyle(c.ink, 22))),
      for (final x in r.sentences)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            onTap: x.cites.isEmpty ? null : () => _select(x.cites.first, play: true),
            child: RampEdge(width: 5, on: f != null && x.cites.contains(f.id), child: Text(x.text, style: saidStyle(c.ink, 22))),
          ),
        ),
      if (rp != null) ...[
        const SizedBox(height: 6),
        Container(
          height: (MediaQuery.sizeOf(context).height * 0.5).clamp(260.0, 520.0),
          decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.rule), boxShadow: [BoxShadow(color: c.glow, blurRadius: 70, offset: const Offset(0, 22), spreadRadius: -30)]),
          child: Stack(fit: StackFit.expand, children: [
            Semantics(label: 'Replay of the selected repetition, drawn from the landmarks', child: ClipRect(child: CustomPaint(painter: seq ? _SeqPainter(rp!, c) : _StackPainter(rp!, pos, c)))),
            Positioned(
              right: 10, top: 6,
              child: Container(
                color: c.paper2, padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(spacing: 14, children: [
                  LinkBtn('Stack', size: 15, on: !seq, onTap: () => setState(() => seq = false)),
                  LinkBtn('Sequence', size: 15, on: seq, onTap: () => setState(() => seq = true)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 86, height: 172,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Padding(padding: const EdgeInsets.only(top: 16), child: LinkBtn(playing ? 'Pause' : 'Play', onTap: () => setState(() => playing = !playing))),
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${(rp!.seg.first.t + math.min(pos, rp!.dur)).toStringAsFixed(1)} s', style: plateStyle(26, c.ink, height: 1).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  if (rp!.f.fval(rp!.valAt(rp!.seg.first.t + pos)).isNotEmpty) Text(rp!.f.fval(rp!.valAt(rp!.seg.first.t + pos)), style: bodyStyle(c.ink2, size: 13, weight: FontWeight.w500)),
                ]),
              ),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              void seek(double x) {
                final t = (x - _wm.left) / (box.maxWidth - _wm.left - _wm.right) * rp!.tlDur;
                setState(() {
                  pos = (t - rp!.seg.first.t).clamp(0, rp!.dur).toDouble();
                  playing = false;
                });
              }

              return Semantics(
                slider: true,
                label: 'Scrub through the selected repetition',
                value: '${(rp!.seg.first.t + pos).toStringAsFixed(1)} seconds',
                child: GestureDetector(
                  onTapDown: (d) => seek(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
                  child: SizedBox(height: 172, child: CustomPaint(painter: _WavePainter(rp!, pos, c))),
                ),
              );
            }),
          ),
        ]),
      ],
      const SizedBox(height: 14),
      if (f == null)
        Text(r.status == 'no_checks' ? 'No validated checks for this exercise yet.' : r.status == 'no_reps' ? 'No repetitions were found in this set.' : 'No checks could be run on this set.', style: bodyStyle(c.ink, size: 15))
      else
        _details(f, c),
      if (fb['llm_draft'] != null) ...[
        const SizedBox(height: 10),
        InkWell(
          onTap: () => setState(() => draftOpen = !draftOpen),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('${draftOpen ? '▾' : '▸'} Language-model draft${r.source == 'llm' ? '' : ' (not used)'}', style: bodyStyle(c.ink2, size: 14)),
          ),
        ),
        if (draftOpen)
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: c.ramp[1], width: 3))),
            child: Text('${fb['llm_draft']}', style: bodyStyle(c.ink, size: 14)),
          ),
      ],
      const SizedBox(height: 14),
      Text("Measurements to support a clinician's judgement, not a diagnosis.", style: bodyStyle(c.ink2, size: 13.5)),
    ]);
  }

  String _sentence(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}${RegExp(r'[.!?]$').hasMatch(t) ? '' : '.'}';

  String _n(double v) => (v * 100).round() / 100 == v.roundToDouble() ? v.round().toString() : v.toString();

  Widget _details(Finding f, RfColors c) {
    final r = widget.s.result!, fx = r.findings, ev = f.evidence, cnt = f.counts;
    String status() => f.kind == 'count' ? 'Counted' : f.kind == 'target' ? (f.status == 'error' ? 'Below target' : 'Target reached')
        : '${{'error': 'Error', 'borderline': 'Borderline', 'ok': 'On track'}[f.status] ?? f.status}${f.severity != null ? ', ${f.severity}' : ''}';
    final win = f.hasWin
        ? '${f.windowSource == 'worst_rep' ? 'Weakest repetition' : f.windowSource == 'count' ? 'Whole set' : 'Peak moment'} ${_n(f.startS!)}–${_n(f.endS!)} s. ${f.reps.length} repetition${f.reps.length == 1 ? '' : 's'} found.'
        : '';
    String pct(dynamic x) => '${((x as num) * 100).round()}%';
    final spec = widget.s.spec(r.exercise);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
      if (fx.length > 1)
        Wrap(spacing: 20, runSpacing: 6, children: [for (final x in fx) LinkBtn(x.issue[0].toUpperCase() + x.issue.substring(1), size: 16, on: x.id == f.id, onTap: () => _select(x.id, play: true))]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${f.issue[0].toUpperCase()}${f.issue.substring(1)}. ${status()}.', style: bodyStyle(c.ink, size: 19, height: 1.3, weight: FontWeight.w600)),
        Text('${f.measureLabel.isEmpty ? '' : f.measureLabel[0].toUpperCase() + f.measureLabel.substring(1)}${f.quotable || f.kind == 'count' ? '' : ': measured, not quoted as a number'}', style: bodyStyle(c.ink2, size: 15)),
        if (win.isNotEmpty) Text(win, style: bodyStyle(c.ink2, size: 15)),
      ]),
      if (f.kind == 'count')
        Text.rich(TextSpan(children: [
          TextSpan(text: '${cnt['count']} ', style: plateStyle(clampVw(context, 46, 14, 72), c.accent, height: 1)),
          TextSpan(text: '${spec?.noun((cnt['count'] as num?)?.toInt() ?? 0) ?? 'repetitions'} in ${cnt['seconds']} s${ev['pace'] != null ? ', pace ${ev['pace']}' : ''}', style: saidStyle(c.ink, clampVw(context, 22, 6, 30))),
        ])),
      if (f.kind == 'target')
        Text.rich(TextSpan(style: bodyStyle(c.ink, size: 15, height: 1.55), children: [
          TextSpan(text: '${cnt['reached']} of ${cnt['reps']}', style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: ' repetition${cnt['reps'] == 1 ? '' : 's'} reached the target of ${f.target?.toStringAsFixed(0)}°.'),
        ])),
      if (f.quotable && f.value != null) SizedBox(height: 74, width: 470, child: CustomPaint(painter: _RulerPainter(f, c))),
      if (f.kind != 'check') Text('${(widget.s.lib?.tiers[r.tier] ?? '')} ${_sentence(f.trustNote)}'.trim(), style: bodyStyle(c.ink, size: 15, height: 1.55)),
      if (f.status == 'borderline') Text('Just past the threshold: shown here only, never to the patient.', style: bodyStyle(c.ink, size: 15, height: 1.55)),
      if (ev['loso_sensitivity'] != null)
        Text.rich(TextSpan(style: bodyStyle(c.ink, size: 15, height: 1.55), children: [
          const TextSpan(text: 'On people it was not tuned on: ', style: TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: 'catches ${pct(ev['loso_sensitivity'])} of clinician-marked errors and leaves ${pct(ev['loso_specificity'])} of correct sets alone.'
              '${ev['kappa_system_A'] != null ? ' Agreement with clinician A is ${(ev['kappa_system_A'] as num).toStringAsFixed(2)} and with B ${(ev['kappa_system_B'] as num).toStringAsFixed(2)} (kappa); the two clinicians agree with each other at ${(ev['kappa_clinicians'] as num).toStringAsFixed(2)}.' : ''}'),
        ])),
    ]);
  }
}

class _Seg extends StatelessWidget {
  final String label;
  final List<String> options;
  final int selected;
  final bool busy;
  final Set<int> disabled;
  final void Function(int) onPick;
  const _Seg({required this.label, required this.options, required this.selected, required this.onPick, this.busy = false, this.disabled = const {}});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Opacity(
      opacity: busy ? .5 : 1,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 20, children: [
          Text(label, style: capStyle(16, c.ink2, weight: FontWeight.w500)),
          for (final (i, o) in options.indexed)
            Semantics(
              inMutuallyExclusiveGroup: true,
              checked: i == selected,
              child: LinkBtn(o, size: 16, on: i == selected, color: i == selected ? c.accentText : c.ink, onTap: busy || disabled.contains(i) ? null : () => onPick(i)),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- painters
const _wm = EdgeInsets.fromLTRB(46, 28, 12, 26);

TextPainter _tp(String s, TextStyle st) => TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr)..layout();

/// Stack (Marey): the repetition superimposed, ghosts a/b/c at three moments, the wrists' path and the moving pose.
class _StackPainter extends CustomPainter {
  final _Replay rp;
  final double pos;
  final RfColors c;
  _StackPainter(this.rp, this.pos, this.c);
  @override
  void paint(Canvas g, Size size) {
    final b = rp.bbox, bw = math.max(b.width, rp.torso * 0.8), bh = math.max(b.height, rp.torso), w = size.width, h = size.height;
    final s = math.min(w * (1 - 0.28) / bw, h * (1 - 0.24) / bh), f = Fit(s, w / 2 - (b.left + b.right) / 2 * s, h * 0.9 - b.bottom * s);
    plateBg(g, size, BodyBox(b.left, b.right, b.top, b.bottom, rp.torso, rp.hip0), f, c);
    drawPaths(g, rp.seg, f, 1, 3.4, c);
    var i = 0;
    while (i < rp.seg.length - 1 && rp.seg[i + 1].t - rp.seg.first.t <= pos) {
      i++;
    }
    final cur = rp.seg[i];
    final hc = f.t([(cur.p[23]![0] + cur.p[24]![0]) / 2, (cur.p[23]![1] + cur.p[24]![1]) / 2, 0]);
    if (rp.lean) {
      final plumb = Paint()
        ..color = c.ink2
        ..strokeWidth = 1.5;
      for (var y = 0.0; y < rp.torso * s * 1.45; y += 12) {
        g.drawLine(Offset(hc.dx, hc.dy - y), Offset(hc.dx, hc.dy - math.min(y + 6, rp.torso * s * 1.45)), plumb);
      }
    }
    for (final (n, gh) in rp.ghosts.indexed) {
      final col = c.spec(0.12 + n * 0.4);
      poseOn(g, gh.p, f, col: col, w: 2.6, a: 0.7);
      if (ok(gh.p[0])) {
        final hd = f.t(gh.p[0]!), up = rp.torso * s * (0.46 + n * 0.22);
        g.drawLine(Offset(hd.dx, hd.dy - rp.torso * s * 0.3), Offset(hd.dx, hd.dy - up), Paint()
          ..color = col.withValues(alpha: .8)
          ..strokeWidth = 1.4);
        final tp = _tp('abc'[n], plateStyle(math.max(14, rp.torso * s * 0.2), col));
        tp.paint(g, Offset(hd.dx - tp.width / 2, hd.dy - up - 4 - tp.height));
      }
    }
    final dl = rp.lean ? trunkLean(cur.p) - rp.lean0 : 0.0;
    if (rp.lean && dl.abs() > 0.6) {
      g.drawArc(Rect.fromCircle(center: hc, radius: rp.torso * s * 0.62), -math.pi / 2, dl * math.pi / 180, false, Paint()
        ..color = c.accent
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke);
    }
    poseOn(g, cur.p, f, col: c.core, w: 4.5, joints: c.accent);
    final v = rp.f.fval(rp.valAt(cur.t));
    if (rp.lean && v.isNotEmpty) {
      final tp = _tp(v, capStyle(17, c.accentText));
      final r = Rect.fromLTWH(hc.dx - rp.torso * s * 0.75 - tp.width - 14, hc.dy - rp.torso * s * 0.8 - 13, tp.width + 14, 26);
      g.drawRect(r, Paint()..color = c.paper);
      g.drawRect(r, Paint()
        ..color = c.ink
        ..style = PaintingStyle.stroke);
      tp.paint(g, Offset(r.left + 7, r.top + (26 - tp.height) / 2));
    }
    final ws = rp.f.windowSource == 'worst_rep' ? 'weakest repetition' : rp.f.windowSource == 'count' ? 'whole set' : 'peak moment';
    _tp('$ws, ${rp.f.startS!.toStringAsFixed(1)} to ${rp.f.endS!.toStringAsFixed(1)} s', capStyle(14, c.ink2)).paint(g, Offset(14, h - 30));
  }

  @override
  bool shouldRepaint(_StackPainter o) => true;
}

/// Sequence (Muybridge): the repetition as a numbered contact sheet.
class _SeqPainter extends CustomPainter {
  final _Replay rp;
  final RfColors c;
  _SeqPainter(this.rp, this.c);
  @override
  void paint(Canvas g, Size size) {
    const n = 6;
    final cols = size.width > size.height * 1.15 ? 3 : 2, rows = n ~/ cols, cw = size.width / cols, ch = size.height / rows;
    g.drawRect(Offset.zero & size, Paint()..color = c.paper2);
    final b = rp.bbox, v = BodyBox(b.left, b.right, b.top, b.bottom, rp.torso, rp.hip0);
    for (var i = 0; i < n; i++) {
      final q = rp.seg[(i * (rp.seg.length - 1) / (n - 1)).round()], x = (i % cols) * cw, y = (i ~/ cols) * ch;
      g.save();
      g.translate(x, y);
      g.clipRect(Rect.fromLTWH(0, 0, cw, ch));
      final f = fitV(v, cw, ch, 0.12, 0.16, 0.08);
      g.drawLine(Offset(0, v.hip0 * f.s + f.oy), Offset(cw, v.hip0 * f.s + f.oy), Paint()
        ..color = c.gridStrong
        ..strokeWidth = 1);
      poseOn(g, q.p, f, col: i == n - 1 ? c.core : c.spec(i / (n - 1)), w: 2.6, joints: i == n - 1 ? c.accent : null);
      _tp('${i + 1}', plateStyle(18, c.spec(i / (n - 1)))).paint(g, const Offset(8, 4));
      _tp('${q.t.toStringAsFixed(1)} s', capStyle(12.5, c.ink2)).paint(g, Offset(8, ch - 20));
      g.restore();
      g.drawRect(Rect.fromLTWH(x, y, cw, ch), Paint()
        ..color = c.rule
        ..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_SeqPainter o) => o.rp != rp || o.c != c;
}

/// The measure over time: repetitions, the referred window, threshold / typical / target lines and the playhead.
class _WavePainter extends CustomPainter {
  final _Replay rp;
  final double pos;
  final RfColors c;
  _WavePainter(this.rp, this.pos, this.c);
  @override
  void paint(Canvas g, Size size) {
    final f = rp.f, w = size.width, h = size.height, q = f.quotable;
    final fin = [for (final v in rp.tl) if (v != null && v.isFinite) v];
    if (fin.length < 2) return;
    final refsMax = [if (q && f.typical != null) f.typical!, if (q && f.threshold != null) f.threshold!, if (q && f.kind == 'target' && f.target != null) f.target!];
    final sc = niceScale([...fin, ...refsMax].reduce(math.max) * 1.1), ymax = sc.max, ymin = math.min(0.0, fin.reduce(math.min));
    double tx(double t) => _wm.left + (w - _wm.left - _wm.right) * t / rp.tlDur;
    double ty(double d) => _wm.top + (h - _wm.top - _wm.bottom) * (1 - (d - ymin) / (ymax - ymin));
    final lab = capStyle(12.5, c.ink2), s0 = rp.seg.first.t, s1 = rp.seg.last.t, tt = s0 + pos;
    g.drawRect(Rect.fromLTRB(tx(s0), _wm.top, tx(s1), h - _wm.bottom), Paint()..color = c.accent.withValues(alpha: .1));
    // repetitions: the longest wording that fits, the same for all of them
    final reps = f.reps, room = [for (final (i, r) in reps.indexed) (i + 1 < reps.length ? tx((reps[i + 1]['start_s'] as num).toDouble()) : w - _wm.right + 4) - tx((r['start_s'] as num).toDouble()) - 10];
    String Function(int) form = (i) => '$i';
    for (final fm in <String Function(int)>[(i) => 'repetition $i', (i) => 'rep $i', (i) => '$i']) {
      if ([for (var i = 0; i < reps.length; i++) _tp(fm(i + 1), lab).width <= room[i]].every((x) => x)) {
        form = fm;
        break;
      }
    }
    for (final (i, r) in reps.indexed) {
      final x = tx((r['start_s'] as num).toDouble());
      g.drawLine(Offset(x, _wm.top), Offset(x, h - _wm.bottom + 6), Paint()
        ..color = c.ink.withValues(alpha: .35)
        ..strokeWidth = 1);
      final tp = _tp(form(i + 1), lab);
      if (tp.width <= room[i]) tp.paint(g, Offset(x + 6, _wm.top - 8 - tp.height));
    }
    final ticks = [for (var i = 0; i <= sc.n; i++) i * sc.step];
    for (final (i, d) in ticks.indexed) {
      if (!(i == 0 || i % (ticks.length / 4).ceil() == 0 || i == ticks.length - 1)) continue;
      g.drawLine(Offset(_wm.left, ty(d)), Offset(w - _wm.right, ty(d)), Paint()
        ..color = c.ink.withValues(alpha: d == 0 ? .55 : .16)
        ..strokeWidth = 1);
      if (q) {
        final tp = _tp('${d % 1 == 0 ? d.toInt() : d}${f.unit == '°' ? '°' : ''}', lab);
        tp.paint(g, Offset(_wm.left - 8 - tp.width, ty(d) - tp.height / 2));
      }
    }
    // reference lines; when two are close the lower one's label goes under its line
    final refs = <(String, double, List<double>)>[
      if (q && f.threshold != null) ('threshold', f.threshold!, [4, 4]),
      if (q && f.typical != null) ('typical', f.typical!, [1.5, 4]),
      if (q && f.kind == 'target' && f.target != null) ('target', f.target!, [4, 4]),
    ];
    final close = refs.length == 2 && (ty(refs[0].$2) - ty(refs[1].$2)).abs() < 20;
    final lowest = refs.length == 2 ? math.min(refs[0].$2, refs[1].$2) : null;
    for (final (name, val, dash) in refs) {
      final y = ty(val), below = close && val == lowest && refs[0].$2 != refs[1].$2;
      final p = Paint()
        ..color = c.ink
        ..strokeWidth = 1.3;
      for (var x = _wm.left; x < w - _wm.right; x += dash[0] + dash[1]) {
        g.drawLine(Offset(x, y), Offset(math.min(x + dash[0], w - _wm.right), y), p);
      }
      final tp = _tp('$name ${f.fval(val)}', lab.copyWith(shadows: [Shadow(color: c.paper, blurRadius: 4)]));
      tp.paint(g, Offset(w - _wm.right - 4 - tp.width, below ? y + 3 : y - 6 - tp.height));
    }
    // the whole measure, then the selected repetition in the time ramp
    final all = Path(), sel = Path();
    var started = false, startedSel = false;
    for (final (i, d) in rp.tl.indexed) {
      if (d == null || !d.isFinite) continue;
      final pt = Offset(tx(i / 10), ty(d));
      started ? all.lineTo(pt.dx, pt.dy) : all.moveTo(pt.dx, pt.dy);
      started = true;
      if (i >= (s0 * 10).round() && i <= (s1 * 10).round()) {
        startedSel ? sel.lineTo(pt.dx, pt.dy) : sel.moveTo(pt.dx, pt.dy);
        startedSel = true;
      }
    }
    g.drawPath(all, Paint()
      ..color = c.ink2.withValues(alpha: .6)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round);
    g.drawPath(sel, Paint()
      ..shader = LinearGradient(colors: c.ramp).createShader(Rect.fromLTRB(tx(s0), 0, tx(s1), h))
      ..strokeWidth = 4.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
    for (final (n, gh) in rp.ghosts.indexed) {
      final v = rp.valAt(gh.t);
      if (v == null) continue;
      final x = tx(gh.t), y = ty(v), col = c.spec(0.12 + n * 0.4);
      g.drawLine(Offset(x, y - 5), Offset(x, y - 17), Paint()
        ..color = col
        ..strokeWidth = 1.5);
      final tp = _tp('abc'[n], plateStyle(17, col).copyWith(shadows: [Shadow(color: c.paper, blurRadius: 3)]));
      tp.paint(g, Offset(x - tp.width / 2, y - 21 - tp.height));
    }
    final step = rp.tlDur > 40 ? 10 : rp.tlDur > 20 ? 5 : 2;
    for (var x = 0; x <= rp.tlDur; x += step) {
      final tp = _tp('$x s', lab);
      tp.paint(g, Offset(tx(x.toDouble()) - tp.width / 2, h - 8 - tp.height));
    }
    final cv = rp.valAt(tt), px = tx(tt);
    g.drawLine(Offset(px, _wm.top - 2), Offset(px, h - _wm.bottom), Paint()
      ..color = c.accent
      ..strokeWidth = 2);
    if (cv != null && cv.isFinite) {
      g.drawCircle(Offset(px, ty(cv)), 6.5, Paint()..color = c.paper);
      g.drawCircle(Offset(px, ty(cv)), 6.5, Paint()
        ..color = c.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => true;
}

/// The ruler: measured value against typical (checked) or target (measured), with the threshold.
class _RulerPainter extends CustomPainter {
  final Finding f;
  final RfColors c;
  _RulerPainter(this.f, this.c);
  @override
  void paint(Canvas g, Size size) {
    final thr = f.kind == 'target' ? f.target : f.threshold, thrName = f.kind == 'target' ? 'target' : 'threshold';
    final pts = [f.value, f.typical, thr].whereType<double>().toList();
    final sc = niceScale(pts.reduce(math.max) * 1.15), k = size.width / 470;
    double x(double d) => (12 + d / sc.max * 446) * k;
    final ink = Paint()
      ..color = c.ink
      ..strokeWidth = 2;
    g.drawLine(Offset(12 * k, 46), Offset(458 * k, 46), ink);
    final lab = capStyle(12.5, c.ink2);
    for (var i = 0; i <= sc.n; i++) {
      final d = sc.step * i;
      g.drawLine(Offset(x(d), 46), Offset(x(d), 54), ink..strokeWidth = 1.5);
      final tp = _tp('${d % 1 == 0 ? d.toInt() : d.toStringAsFixed(1)}${f.unit == '°' ? '°' : ''}', lab);
      tp.paint(g, Offset(x(d) - tp.width / 2, 58));
    }
    if (thr != null) {
      for (var y = 12.0; y < 46; y += 6) {
        g.drawLine(Offset(x(thr), y), Offset(x(thr), math.min(y + 3, 46)), Paint()
          ..color = c.ink
          ..strokeWidth = 1.5);
      }
      _tp('$thrName ${f.fval(thr)}', lab).paint(g, Offset(x(thr) + 5, 10));
    }
    final left = f.value! < (f.typical ?? double.infinity);
    g.drawPath(Path()
      ..moveTo(x(f.value!), 46)
      ..relativeLineTo(-9, -16)
      ..relativeLineTo(18, 0)
      ..close(), Paint()..color = c.accent);
    final vt = _tp(f.fval(f.value), plateStyle(20, c.accentText).copyWith(shadows: [Shadow(color: c.paper, blurRadius: 6)]));
    vt.paint(g, Offset(left ? x(f.value!) - 12 - vt.width : x(f.value!) + 12, 40 - vt.height));
    if (f.typical != null) {
      final tri = Path()
        ..moveTo(x(f.typical!), 46)
        ..relativeLineTo(-9, -16)
        ..relativeLineTo(18, 0)
        ..close();
      g.drawPath(tri, Paint()..color = c.paper);
      g.drawPath(tri, Paint()
        ..color = c.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
      _tp('${f.fval(f.typical)} typical', capStyle(13, c.ink)).paint(g, Offset(x(f.typical!) + 14, 28));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) => o.f != f || o.c != c;
}
