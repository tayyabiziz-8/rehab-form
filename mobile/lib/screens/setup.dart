import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pose/pose_source.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/figures.dart';

/// Step 2: how to stand, what the exercise looks like, the physio's target (measured exercises), then the camera.
/// It always waits for the person: it never skips ahead because the camera is already allowed.
class SetupScreen extends StatefulWidget {
  final AppState s;
  final VoidCallback onOpenCamera;
  const SetupScreen(this.s, {super.key, required this.onOpenCamera});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  String? _err, _perm;
  bool _busy = false;
  final _tc = TextEditingController();
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _tc.text = _fmt(widget.s.target);
    if (!widget.s.synthetic) NativePose.permission(ask: false).then((p) => mounted ? setState(() => _perm = p) : null);
  }

  String _fmt(double? v) => v == null ? '' : v.toStringAsFixed(0);

  Future<void> _open() async {
    final s = widget.s;
    if (s.model != ModelState.ready) {
      setState(() => _err = s.model == ModelState.failed ? s.modelMsg : 'The pose model is still loading. One moment…');
      return;
    }
    if (s.synthetic) return widget.onOpenCamera();
    setState(() {
      _busy = true;
      _err = null;
    });
    final p = await NativePose.permission(ask: true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (p == 'granted') return widget.onOpenCamera();
    setState(() => _err = p == 'blocked'
        ? 'The camera is blocked for this app. Allow it in your phone settings (Apps → Rehab Form → Permissions), then try again.'
        : 'The app needs the camera to see your movement. Your video stays on this phone; only body points are sent.');
  }

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, s = widget.s, spec = s.spec(s.exercise), measured = s.tierOf(s.exercise) == 'measured';
    if (!_invalid && _tc.text != _fmt(s.target)) _tc.text = _fmt(s.target);
    final mx = s.maxTarget(s.exercise);
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), children: [
          const H1('Set up your camera'),
          Lead(spec?.instruction ?? '${s.exName(s.exercise)}. One short set of 3 to 5 repetitions.'),
          if (measured) ...[
            const SizedBox(height: 14),
            Text('Your target, from your physio', style: bodyStyle(c.ink, size: 15, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(children: [
              _StepBtn('−', 'Lower the target by 5 degrees', () => s.setTarget((s.target ?? 0) - 5)),
              const SizedBox(width: 8),
              SizedBox(
                width: 88, height: 46,
                child: TextField(
                  controller: _tc,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  style: plateStyle(26, c.ink, height: 1),
                  cursorColor: c.accent,
                  decoration: InputDecoration(
                    contentPadding: EdgeInsets.zero, filled: true, fillColor: c.paper2,
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: _invalid ? c.rec : c.rule, width: 2)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: _invalid ? c.rec : c.accent, width: 2)),
                  ),
                  onChanged: (v) {
                    final n = double.tryParse(v), good = n != null && n >= 5 && n <= mx;
                    setState(() => _invalid = !good);
                    if (good) s.target = n;
                  },
                  onEditingComplete: () {
                    setState(() => _invalid = false);
                    _tc.text = _fmt(s.target);
                    FocusScope.of(context).unfocus();
                  },
                ),
              ),
              const SizedBox(width: 6),
              Text('°', style: plateStyle(24, c.ink)),
              const SizedBox(width: 6),
              _StepBtn('+', 'Raise the target by 5 degrees', () => s.setTarget((s.target ?? 0) + 5)),
            ]),
            const SizedBox(height: 6),
            Text(_invalid ? 'Choose a target between 5° and ${mx.toStringAsFixed(0)}°.' : 'Between 5° and ${mx.toStringAsFixed(0)}°. Your repetitions are compared with this height.',
                style: bodyStyle(_invalid ? c.err : c.ink2, size: 13)),
          ],
          Container(
            margin: const EdgeInsets.only(top: 14),
            height: 178,
            decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.rule), boxShadow: [BoxShadow(color: c.glow, blurRadius: 70, offset: const Offset(0, 22), spreadRadius: -30)]),
            child: Semantics(
              label: 'The exercise shown as a moving figure, with where to put the phone',
              child: ClipRect(child: Ticking(run: !t.reduceMotion, builder: (_, time) => CustomPaint(painter: DemoPainter(s.exercise, time, c, t.reduceMotion)))),
            ),
          ),
          const SizedBox(height: 10),
          for (final (i, tip) in ['Rest your phone at chest height.', 'Stand 2–3 m back, facing the camera.', 'Keep your head to your hips in view.'].indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 8, height: 8, margin: const EdgeInsets.only(top: 9, right: 10), color: c.spec([0.2, 0.6, 1.0][i])),
                Expanded(child: Text(tip, style: bodyStyle(c.ink, size: 17, height: 1.4))),
              ]),
            ),
          if (_err != null) ErrNote(_err!),
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(s.synthetic ? 'Test mode: a synthetic person stands in for the camera.' : 'Your video stays on this phone. Only body landmarks are sent for checking.',
                style: bodyStyle(c.ink2, size: 15)),
          ),
        ]),
      ),
      StickyBar(children: [
        if (_perm == 'granted')
          Container(
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: c.accent, width: 3))),
            child: Text('Camera already allowed. It stays off until you press the button.', style: bodyStyle(c.ink2, size: 15)),
          ),
        Btn(_busy ? 'Waiting for camera permission…' : 'Open camera', onTap: _busy || _invalid ? null : _open),
        if (!s.synthetic) Center(child: LinkBtn('Use a video file instead', onTap: _invalid ? null : () => s.useVideoFile())),
      ]),
    ]);
  }
}

class _StepBtn extends StatelessWidget {
  final String glyph, label;
  final VoidCallback onTap;
  const _StepBtn(this.glyph, this.label, this.onTap);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(width: 46, height: 46, decoration: BoxDecoration(color: c.paper2, border: Border.all(color: c.ink, width: 2)), child: Center(child: Text(glyph, style: plateStyle(24, c.ink, height: 1)))),
      ),
    );
  }
}
