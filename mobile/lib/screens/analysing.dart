import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pose/geometry.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/plates.dart';

/// While the server checks the set the plate "develops"; on an error the recording is kept so it can be resent.
class AnalysingScreen extends StatelessWidget {
  final AppState s;
  final VoidCallback onRerecord;
  const AnalysingScreen(this.s, {super.key, required this.onRerecord});

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, err = s.errorText, pend = s.pending;
    final seg = pend == null ? const <SegFrame>[] : framesSeg(pend.frames, pend.w, pend.h), v = seg.isEmpty ? null : viewOf(seg);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (err == null && s.fileReading) ...[
              H1('Reading your video', size: 30),
              const SizedBox(height: 8),
              Text('Finding your body points in each moment of the video, on this phone. The video itself is not sent anywhere.', style: bodyStyle(c.ink2)),
              const SizedBox(height: 18),
              ClipRect(child: LinearProgressIndicator(value: s.fileProgress.clamp(0.0, 1.0), minHeight: 8, color: c.accent, backgroundColor: c.paper3)),
              const SizedBox(height: 8),
              Text('${(s.fileProgress * 100).round()}%', style: plateStyle(26, c.ink, height: 1)),
              const SizedBox(height: 16),
              Align(alignment: Alignment.centerLeft, child: LinkBtn('Cancel', onTap: s.cancelVideo)),
            ] else if (err == null) ...[
              Container(
                height: (MediaQuery.sizeOf(context).height * 0.46).clamp(200, 340),
                decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.rule), boxShadow: [BoxShadow(color: c.glow, blurRadius: 70, offset: const Offset(0, 22), spreadRadius: -30)]),
                child: Ticking(run: !t.reduceMotion, builder: (_, el) => CustomPaint(painter: DevelopPainter(seg, v, el, c, t.reduceMotion))),
              ),
              const SizedBox(height: 14),
              H1('Checking your set', size: 30),
              const SizedBox(height: 8),
              Text('Your body landmarks are being measured against the checks. Your video stays on this phone.', style: bodyStyle(c.ink2)),
              const SizedBox(height: 12),
              const _Sweep(),
            ] else ...[
              H1(s.errorCanRetry ? "We couldn't check that set" : "Let's try that again", size: 30),
              ErrNote(err),
              const SizedBox(height: 22),
              if (s.errorCanRetry && pend != null) ...[
                Btn('Try again', onTap: () => s.submit(pend.frames, pend.w, pend.h, strict: pend.strictness)),
                const SizedBox(height: 14),
              ],
              Btn('Record again', kind: s.errorCanRetry ? BtnKind.line : BtnKind.solid, onTap: onRerecord),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Sweep extends StatefulWidget {
  const _Sweep();
  @override
  State<_Sweep> createState() => _SweepState();
}

class _SweepState extends State<_Sweep> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c;
    return SizedBox(
      height: 6,
      child: ClipRect(
        child: ColoredBox(
          color: c.paper3,
          child: t.reduceMotion
              ? null
              : AnimatedBuilder(
                  animation: a,
                  builder: (_, _) => FractionallySizedBox(
                    alignment: Alignment(-1 + Curves.easeInOut.transform(a.value) * 2.6 - 0.3, 0),
                    widthFactor: .34,
                    child: ColoredBox(color: c.accent),
                  ),
                ),
        ),
      ),
    );
  }
}
