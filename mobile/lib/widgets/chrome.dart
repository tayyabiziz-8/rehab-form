// Shared pieces in the web app's style: ambient background, header (logo, step, theme), ramp ribbon, buttons and links.
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class Ambient extends StatelessWidget {
  final Widget child;
  const Ambient({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.paper),
      child: Stack(fit: StackFit.expand, children: [
        for (final g in c.ambient) DecoratedBox(decoration: BoxDecoration(gradient: g)),
        child,
      ]),
    );
  }
}

/// Three overlapping figures: the logo (a stroboscopic exposure of one person).
class LogoPainter extends CustomPainter {
  final RfColors c;
  LogoPainter(this.c);
  @override
  void paint(Canvas g, Size s) {
    final k = s.width / 34;
    for (final (dx, col, a) in [(-7.0, c.ramp[1], .55), (-2.0, c.ramp[3], .8), (4.0, c.accent, 1.0)]) {
      final p = Paint()
        ..color = col.withValues(alpha: a)
        ..strokeWidth = 2.2 * k
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      Offset o(double x, double y) => Offset((x + dx) * k, y * k);
      g.drawCircle(o(17, 5.5), 2.8 * k, p);
      g.drawLine(o(17, 9), o(17, 18), p);
      g.drawPath(Path()
        ..moveTo(o(10.5, 12.5).dx, o(10.5, 12.5).dy)
        ..lineTo(o(17, 10).dx, o(17, 10).dy)
        ..lineTo(o(23.5, 12.5).dx, o(23.5, 12.5).dy), p);
      g.drawPath(Path()
        ..moveTo(o(13, 26).dx, o(13, 26).dy)
        ..lineTo(o(17, 18).dx, o(17, 18).dy)
        ..lineTo(o(21, 26).dx, o(21, 26).dy), p);
    }
  }

  @override
  bool shouldRepaint(LogoPainter o) => o.c != c;
}

class Header extends StatelessWidget {
  final int step;
  final VoidCallback? onBack;
  final VoidCallback onTheme, onSettings;
  const Header({super.key, required this.step, required this.onBack, required this.onTheme, required this.onSettings});
  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(onBack == null ? 16 : 4, MediaQuery.paddingOf(context).top + 6, 12, 6),
        child: Row(children: [
          if (onBack != null)
            Semantics(button: true, label: 'Back', child: IconButton(onPressed: onBack, icon: Icon(Icons.arrow_back_ios_new_rounded, color: c.ink, size: 22))),
          GestureDetector(
            onLongPress: onSettings,
            child: Row(children: [
              CustomPaint(size: const Size(31, 26), painter: LogoPainter(c)),
              const SizedBox(width: 8),
              Text('Rehab Form', style: plateStyle(18, c.ink, height: 1)),
            ]),
          ),
          const Spacer(),
          Text('Step $step of 4', style: capStyle(14, c.ink2, weight: FontWeight.w500)),
          const SizedBox(width: 8),
          _Round(onTap: onTheme, label: c.night ? 'Switch to day theme' : 'Switch to night theme', child: Icon(c.night ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 20, color: c.ink2)),
          const SizedBox(width: 4),
          _Round(onTap: onSettings, label: 'Server and settings', child: Icon(Icons.tune_rounded, size: 19, color: c.ink2)),
        ]),
      ),
      Ribbon(p: step / 4),
    ]);
  }
}

class _Round extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  final String label;
  const _Round({required this.onTap, required this.child, required this.label});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(width: 36, height: 36, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.rule, width: 1.5)), child: Center(child: child)),
      ),
    );
  }
}

/// The time ramp as a progress ribbon.
class Ribbon extends StatelessWidget {
  final double p;
  const Ribbon({super.key, required this.p});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return SizedBox(
      height: 4,
      child: Stack(fit: StackFit.expand, children: [
        DecoratedBox(decoration: BoxDecoration(gradient: c.rampGradient)),
        Align(
          alignment: Alignment.centerRight,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: 1 - p),
            duration: const Duration(milliseconds: 700),
            curve: const Cubic(.2, .7, .2, 1),
            builder: (_, v, _) => FractionallySizedBox(widthFactor: v, child: ColoredBox(color: c.paper2)),
          ),
        ),
      ]),
    );
  }
}

enum BtnKind { solid, line, rec, stop }

class Btn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final BtnKind kind;
  final Widget? icon;
  final double height;
  final bool glow;
  const Btn(this.label, {super.key, this.onTap, this.kind = BtnKind.solid, this.icon, this.height = 58, this.glow = false});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c, disabled = onTap == null;
    final bg = disabled ? c.paper3 : switch (kind) { BtnKind.solid => c.accent, BtnKind.rec || BtnKind.stop => c.rec, BtnKind.line => Colors.transparent };
    final fg = disabled ? c.ink2 : switch (kind) { BtnKind.solid => c.onAccent, BtnKind.rec || BtnKind.stop => c.onRec, BtnKind.line => c.accentText };
    final shadow = disabled || kind == BtnKind.line ? <BoxShadow>[] : [BoxShadow(color: (kind == BtnKind.solid ? c.accent : c.rec).withValues(alpha: .55), blurRadius: 34, offset: const Offset(0, 12), spreadRadius: -14)];
    return Semantics(
      button: true,
      enabled: !disabled,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: height,
        decoration: BoxDecoration(color: bg, boxShadow: [...shadow, if (glow && !disabled) BoxShadow(color: c.rec.withValues(alpha: .24), spreadRadius: 6)], border: kind == BtnKind.line ? Border.all(color: c.accent, width: 2.5) : null),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap == null ? null : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
            child: Center(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[IconTheme(data: IconThemeData(color: fg, size: 18), child: icon!), const SizedBox(width: 12)],
                Text(label, style: capStyle(21, fg, weight: FontWeight.w600, stretch: 88)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class LinkBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final double size;
  final bool on;
  final Color? color;
  const LinkBtn(this.label, {super.key, this.onTap, this.size = 17, this.on = true, this.color});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Container(
            padding: const EdgeInsets.only(bottom: 3),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? c.accent : Colors.transparent, width: 3))),
            child: Text(label, style: capStyle(size, onTap == null ? c.ink2.withValues(alpha: .45) : (color ?? (on ? c.accentText : c.ink2)), weight: FontWeight.w600, stretch: 90)),
          ),
        ),
      ),
    );
  }
}

/// The bottom action bar: frosted, always on screen, with the main action.
class StickyBar extends StatelessWidget {
  final List<Widget> children;
  const StickyBar({super.key, required this.children});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          decoration: BoxDecoration(color: c.paper.withValues(alpha: .88), border: Border(top: BorderSide(color: c.rule))),
          padding: EdgeInsets.fromLTRB(16, 12, 16, 14 + MediaQuery.paddingOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children),
        ),
      ),
    );
  }
}

class H1 extends StatelessWidget {
  final String text;
  final double? size;
  const H1(this.text, {super.key, this.size});
  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(text, style: plateStyle(size ?? clampVw(context, 30, 7.4, 46), RfTheme.of(context).c.ink)));
}

class Lead extends StatelessWidget {
  final String text;
  const Lead(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 10), child: Text(text, style: bodyStyle(RfTheme.of(context).c.ink2)));
}

class ErrNote extends StatelessWidget {
  final String text;
  const ErrNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 6, 0, 6),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: c.err, width: 5))),
      child: Semantics(liveRegion: true, child: Text(text, style: bodyStyle(c.err, weight: FontWeight.w600))),
    );
  }
}

/// A card with the ramp along its left edge (the web's .said border-image).
class RampEdge extends StatelessWidget {
  final Widget child;
  final double width;
  final bool on;
  const RampEdge({super.key, required this.child, this.width = 6, this.on = true});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Container(width: width, decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [c.ramp[0], c.ramp[2], c.ramp[4], c.ramp[5]]))),
        ),
        SizedBox(width: width * 3),
        Expanded(child: child),
      ]),
    );
  }
}

/// Repaints a CustomPaint every frame while mounted (or once, when motion is reduced).
class Ticking extends StatefulWidget {
  final Widget Function(BuildContext, double t) builder;
  final bool run;
  const Ticking({super.key, required this.builder, this.run = true});
  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> with SingleTickerProviderStateMixin {
  late final _tk = createTicker((d) => setState(() => _t = d.inMicroseconds / 1e6));
  double _t = 0;
  @override
  void initState() {
    super.initState();
    if (widget.run) _tk.start();
  }

  @override
  void didUpdateWidget(Ticking o) {
    super.didUpdateWidget(o);
    if (widget.run && !_tk.isActive) _tk.start();
    if (!widget.run && _tk.isActive) _tk.stop();
  }

  @override
  void dispose() {
    _tk.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _t);
}
