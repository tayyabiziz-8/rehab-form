import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'screens/analysing.dart';
import 'screens/choose.dart';
import 'screens/clinician.dart';
import 'screens/live.dart';
import 'screens/result.dart';
import 'screens/setup.dart';
import 'theme.dart';
import 'widgets/chrome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final s = AppState();
  runApp(RehabApp(s));
  s.init();
}

class RehabApp extends StatelessWidget {
  final AppState s;
  const RehabApp(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final c = s.night ? RfColors.nightTheme : RfColors.dayTheme;
        return MaterialApp(
          title: 'Rehab Form',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: c.night ? Brightness.dark : Brightness.light,
            scaffoldBackgroundColor: c.paper,
            colorScheme: ColorScheme.fromSeed(seedColor: c.accent, brightness: c.night ? Brightness.dark : Brightness.light, surface: c.paper),
            fontFamily: caption,
            splashFactory: InkSparkle.splashFactory,
            textSelectionTheme: TextSelectionThemeData(cursorColor: c.accent, selectionColor: c.accent.withValues(alpha: .3)),
          ),
          builder: (context, child) => RfTheme(c: c, reduceMotion: MediaQuery.of(context).disableAnimations, child: child!),
          home: Shell(s),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  final AppState s;
  const Shell(this.s, {super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Screen _prev = Screen.choose;
  bool _fwd = true;
  AppState get s => widget.s;

  @override
  void initState() {
    super.initState();
    s.addListener(_onChange);
  }

  @override
  void dispose() {
    s.removeListener(_onChange);
    s.dropVideos(); // the set's video never outlives the app
    super.dispose();
  }

  void _onChange() {
    if (s.screen != _prev) {
      _fwd = s.screen.index >= _prev.index;
      _prev = s.screen;
    }
    setState(() {});
  }

  VoidCallback? get _back => switch (s.screen) {
        Screen.setup || Screen.result => () => s.go(Screen.choose),
        Screen.clinician => () => s.go(Screen.result),
        _ => null,
      };

  void _recordAgain() => s.go(Screen.setup);

  void _settings() {
    final c = RfTheme.of(context).c, tc = TextEditingController(text: s.server);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.paper,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => RfTheme(
        c: c,
        reduceMotion: RfTheme.of(context).reduceMotion,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 18 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('App server', style: plateStyle(24, c.ink, height: 1.2)),
            const SizedBox(height: 6),
            Text('The computer running python app/server.py --host 0.0.0.0, on the same Wi-Fi. Only body landmarks are sent to it.', style: bodyStyle(c.ink2, size: 15)),
            const SizedBox(height: 12),
            TextField(
              controller: tc,
              keyboardType: TextInputType.url,
              autocorrect: false,
              style: bodyStyle(c.ink, size: 18),
              decoration: InputDecoration(hintText: 'http://192.168.1.30:8000', filled: true, fillColor: c.paper2, border: const OutlineInputBorder(borderRadius: BorderRadius.zero)),
            ),
            const SizedBox(height: 14),
            Btn('Connect', onTap: () {
              Navigator.pop(ctx);
              s.setServer(tc.text);
            }),
            const SizedBox(height: 10),
            Text(s.connected ? 'Connected to ${s.server}.${s.health!.llm ? ' Language-model wording is available.' : ''}' : 'Not connected.', style: bodyStyle(c.ink2, size: 14)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, live = s.screen == Screen.live;
    final screen = switch (s.screen) {
      Screen.choose => ChooseScreen(s, onSettings: _settings),
      Screen.setup => SetupScreen(s, onOpenCamera: () => s.go(Screen.live)),
      Screen.live => LiveScreen(s, onBack: () => s.go(Screen.setup)),
      Screen.analysing => AnalysingScreen(s, onRerecord: _recordAgain),
      Screen.result => ResultScreen(s, onAgain: _recordAgain, onOther: () => s.go(Screen.choose), onClinician: () => s.go(Screen.clinician)),
      Screen.clinician => ClinicianScreen(s),
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.night ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: PopScope(
        canPop: s.screen == Screen.choose,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (s.screen == Screen.live) return s.go(Screen.setup);
          _back?.call();
        },
        child: Scaffold(
          backgroundColor: c.paper,
          resizeToAvoidBottomInset: true,
          body: Ambient(
            child: Column(children: [
              if (!live) Header(step: s.step, onBack: _back, onTheme: s.toggleTheme, onSettings: _settings),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: t.reduceMotion ? 0 : 320),
                  switchInCurve: const Cubic(.2, .7, .2, 1),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: Offset(_fwd ? 0.09 : -0.09, 0), end: Offset.zero).animate(a), child: child),
                  ),
                  layoutBuilder: (cur, prev) => Stack(children: [?cur]),
                  child: KeyedSubtree(key: ValueKey(s.screen), child: screen),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
