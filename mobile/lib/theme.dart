// Aurora Lab, the same design tokens as the web app (app/web/index.html :root).
// Teal = you, now, act. The purple-to-yellow ramp = time (earliest dim and cool, latest bright and warm).

import 'package:flutter/widgets.dart';

class RfColors {
  final bool night;
  final Color paper, paper2, paper3, ink, ink2, rule, accent, accentText, onAccent, rec, onRec, err;
  final List<Color> ramp; // s0..s5
  final Color grid, gridStrong, halo, veil, core, glow, tint;
  final List<RadialGradient> ambient;

  const RfColors._({
    required this.night,
    required this.paper, required this.paper2, required this.paper3, required this.ink, required this.ink2, required this.rule,
    required this.accent, required this.accentText, required this.onAccent, required this.rec, required this.onRec, required this.err,
    required this.ramp, required this.grid, required this.gridStrong, required this.halo, required this.veil, required this.core,
    required this.glow, required this.tint, required this.ambient,
  });

  static const nightTheme = RfColors._(
    night: true,
    paper: Color(0xFF0F0B26), paper2: Color(0xFF1A1442), paper3: Color(0xFF2A2260),
    ink: Color(0xFFF6F2FF), ink2: Color(0xFFB9AFE9), rule: Color(0x2BF6F2FF),
    accent: Color(0xFF2EE6D0), accentText: Color(0xFF2EE6D0), onAccent: Color(0xFF06241F),
    rec: Color(0xFFFF5C7A), onRec: Color(0xFF2B0813), err: Color(0xFFFF8A9A),
    ramp: [Color(0xFF5B5BFF), Color(0xFFA24DFF), Color(0xFFF04BC0), Color(0xFFFF6C5C), Color(0xFFFFAE3D), Color(0xFFFFE76B)],
    grid: Color(0x12F6F2FF), gridStrong: Color(0x42F6F2FF), halo: Color(0xCC0F0B26), veil: Color(0xBD0F0B26),
    core: Color(0xFFEFFFFC), glow: Color(0x4D2EE6D0), tint: Color(0xFF3A2A9A),
    ambient: [
      RadialGradient(center: Alignment(-0.84, -1.16), radius: 0.9, colors: [Color(0x575B5BFF), Color(0x005B5BFF)]),
      RadialGradient(center: Alignment(1.0, -0.96), radius: 0.7, colors: [Color(0x33F04BC0), Color(0x00F04BC0)]),
      RadialGradient(center: Alignment(0.0, 1.24), radius: 0.75, colors: [Color(0x242EE6D0), Color(0x002EE6D0)]),
    ],
  );

  static const dayTheme = RfColors._(
    night: false,
    paper: Color(0xFFFFF7EC), paper2: Color(0xFFFFEAD3), paper3: Color(0xFFFFD8B5),
    ink: Color(0xFF22103F), ink2: Color(0xFF64558A), rule: Color(0x3322103F),
    accent: Color(0xFF13B8A8), accentText: Color(0xFF087A70), onAccent: Color(0xFF032420),
    rec: Color(0xFFD92B52), onRec: Color(0xFFFFFFFF), err: Color(0xFFB0173A),
    ramp: [Color(0xFF3B3BE0), Color(0xFF8431E0), Color(0xFFC41F94), Color(0xFFE2392F), Color(0xFFE07A00), Color(0xFFB88A00)],
    grid: Color(0x1422103F), gridStrong: Color(0x4222103F), halo: Color(0xDBFFF7EC), veil: Color(0xC7FFF7EC),
    core: Color(0xFF0B6F65), glow: Color(0x4713B8A8), tint: Color(0xFFFFB27A),
    ambient: [
      RadialGradient(center: Alignment(-0.84, -1.16), radius: 0.9, colors: [Color(0x61FF9664), Color(0x00FF9664)]),
      RadialGradient(center: Alignment(1.0, -0.96), radius: 0.7, colors: [Color(0x29C41F94), Color(0x00C41F94)]),
      RadialGradient(center: Alignment(0.0, 1.24), radius: 0.75, colors: [Color(0x2E13B8A8), Color(0x0013B8A8)]),
    ],
  );

  /// The time ramp: 0 = earliest (cool, dim), 1 = latest (warm, bright).
  Color spec(double u, [double a = 1]) {
    final x = u.clamp(0.0, 1.0) * (ramp.length - 1);
    final i = x.floor().clamp(0, ramp.length - 2);
    final c = Color.lerp(ramp[i], ramp[i + 1], x - i)!;
    return a >= 1 ? c : c.withValues(alpha: a);
  }

  LinearGradient get rampGradient => LinearGradient(colors: ramp);
  Color get glowLine => accent.withValues(alpha: 0.30);
  Color rowBg(double hue) => Color.lerp(paper2, spec(hue), 0.16)!;
}

/// Theme holder: the whole app rebuilds from it when Night/Day changes.
class RfTheme extends InheritedWidget {
  final RfColors c;
  final bool reduceMotion;
  const RfTheme({super.key, required this.c, required this.reduceMotion, required super.child});
  static RfTheme of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<RfTheme>()!;
  @override
  bool updateShouldNotify(RfTheme old) => old.c != c || old.reduceMotion != reduceMotion;
}

// ---- type: Plate (display serif, bold), Text (reading serif), Caption (condensed sans for UI)
const plate = 'Plate', textFont = 'Text', caption = 'Caption';

TextStyle capStyle(double size, Color color, {FontWeight weight = FontWeight.w600, double stretch = 76, double spacing = 0.1}) => TextStyle(
      fontFamily: caption, fontSize: size, color: color, fontWeight: weight, letterSpacing: spacing,
      fontVariations: [FontVariation('wdth', stretch), FontVariation('wght', weight.value.toDouble())],
    );

TextStyle plateStyle(double size, Color color, {double height = 1.05}) =>
    TextStyle(fontFamily: plate, fontSize: size, color: color, fontWeight: FontWeight.w700, height: height, letterSpacing: -0.1);

TextStyle bodyStyle(Color color, {double size = 17, double height = 1.5, FontWeight weight = FontWeight.w400, double stretch = 100}) => TextStyle(
      fontFamily: caption, fontSize: size, color: color, height: height, fontWeight: weight,
      fontVariations: [FontVariation('wdth', stretch), FontVariation('wght', weight.value.toDouble())],
    );

TextStyle saidStyle(Color color, double size) => TextStyle(fontFamily: textFont, fontSize: size, color: color, height: 1.42);

/// Clamp like CSS clamp(min, vw, max).
double clampVw(BuildContext context, double min, double vw, double max) =>
    (MediaQuery.sizeOf(context).width * vw / 100).clamp(min, max);
