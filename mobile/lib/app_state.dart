// The app's state in one place (the web app's `state` object), with the few choices that persist.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'pose/geometry.dart';
import 'pose/pose_source.dart';
import 'dart:math' as math;

enum Screen { choose, setup, live, analysing, result, clinician }

enum ModelState { loading, ready, failed }

const tierName = {'checked': 'Checked against clinicians', 'measured': 'Measured against your target', 'counted': 'Counted and timed'};
const howMany = {
  'CTK': '3 to 5 repetitions', 'ELK': '3 to 5 repetitions', 'ARM_SIDE': '5 to 10 repetitions', 'ARM_V': '5 to 10 repetitions',
  'BEND_SIDE': 'both sides', 'STS30': '30 seconds', 'SQUAT': '8 to 10 repetitions', 'ROTATE': '5 each side',
};

/// The set's own video, kept on this phone only and deleted when the next set starts or the app closes.
class SetVideo {
  final String path;
  final double offsetS; // video time = set time + offset
  final bool mirror;
  const SetVideo(this.path, this.offsetS, this.mirror);
  void delete() {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }
}

class AppState extends ChangeNotifier {
  late SharedPreferences _prefs;
  late Api api;
  Screen screen = Screen.choose;
  Health? health;
  Library? lib;
  String? serverError;
  ModelState model = ModelState.loading;
  String modelMsg = 'Preparing the pose model…';
  String exercise = 'ELK', strictness = 'standard';
  double? target;
  bool useLlm = false, night = true, synthetic = false;
  String camera = 'front'; // which camera the live view opens with; remembered
  bool handsFree = true; // start when in place and still, stop when walking back to the phone; spoken cues
  SessionResult? result;
  ({List<Frame> frames, double w, double h, String strictness})? pending;
  SetVideo? vid, nextVid;
  String? errorText;
  bool errorCanRetry = true;
  bool fileReading = false; // an existing video is being read on the phone
  double fileProgress = 0;

  // the Android emulator's address for this computer; a phone build passes --dart-define=SERVER=http://<computer>:8000
  static const defaultServer = String.fromEnvironment('SERVER', defaultValue: 'http://10.0.2.2:8000');

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    night = _prefs.getString('rf-theme') != 'day';
    useLlm = _prefs.getBool('rf-llm') ?? false;
    camera = _prefs.getString('rf-camera') == 'back' ? 'back' : 'front';
    handsFree = _prefs.getBool('rf-handsfree') ?? true;
    api = Api(_prefs.getString('rf-server') ?? defaultServer);
    synthetic = const bool.fromEnvironment('SYNTH');
    await connect();
  }

  bool get connected => health != null;
  String get server => api.base;

  Future<void> setServer(String url) async {
    var u = url.trim();
    if (u.isEmpty) return;
    if (!u.startsWith('http')) u = 'http://$u';
    if (!RegExp(r':\d+$').hasMatch(Uri.parse(u).authority)) u = '${u.replaceFirst(RegExp(r'/+$'), '')}:8000';
    api.base = u;
    await _prefs.setString('rf-server', u);
    await connect();
  }

  Timer? _retry;
  bool connecting = false;

  /// Reach the server; while it can't be reached, try again every 5 s on its own (the phone may join the Wi-Fi later).
  Future<void> connect() async {
    if (connecting) return;
    connecting = true;
    notifyListeners();
    try {
      health = await api.health();
      lib = await api.library();
      serverError = null;
      _retry?.cancel();
      _retry = null;
    } catch (e) {
      health = null;
      serverError = '$e';
      _retry ??= Timer.periodic(const Duration(seconds: 5), (_) => connect());
    }
    connecting = false;
    notifyListeners();
    if (health != null && model != ModelState.ready) await loadModel();
  }

  Future<void> loadModel() async {
    if (synthetic) {
      model = ModelState.ready;
      modelMsg = 'Synthetic person (test mode). Results come from the camera only.';
      return notifyListeners();
    }
    model = ModelState.loading;
    modelMsg = 'Preparing the pose model…';
    notifyListeners();
    try {
      final path = await api.poseModel((p) {
        modelMsg = 'Downloading the pose model… ${(p * 100).round()}%';
        notifyListeners();
      });
      final d = await NativePose.prepare(path);
      model = ModelState.ready;
      modelMsg = 'Pose model ready (MediaPipe, ${d == 'GPU' ? 'graphics chip' : 'processor'}).';
    } catch (e) {
      model = ModelState.failed;
      modelMsg = "The pose model didn't load: $e";
    }
    notifyListeners();
  }

  // ---- exercises
  ExerciseSpec? spec(String k) => lib?.exercises[k];
  String tierOf(String k) => spec(k)?.tier ?? 'checked';
  String exName(String k) {
    final s = spec(k);
    if (s != null) return s.name;
    final v = '${health?.raw['exercises']?[k] ?? k}'.split(':').first;
    return v.isEmpty ? k : v[0].toUpperCase() + v.substring(1);
  }

  double maxTarget(String k) => spec(k)?.maxTarget ?? 110;

  void choose(String k) {
    exercise = k;
    target = tierOf(k) == 'measured' ? spec(k)?.defaultTarget : null;
    go(Screen.setup);
  }

  void setTarget(double v) {
    target = ((v / 5).round() * 5).toDouble().clamp(5, maxTarget(exercise)).toDouble();
    notifyListeners();
  }

  // ---- screens
  void go(Screen s) {
    screen = s;
    notifyListeners();
  }

  int get step => switch (screen) { Screen.choose => 1, Screen.setup => 2, Screen.live => 3, Screen.analysing => 3, _ => 4 };

  void setHandsFree(bool v) {
    handsFree = v;
    _prefs.setBool('rf-handsfree', v);
    notifyListeners();
  }

  void setCamera(String f) {
    camera = f;
    _prefs.setString('rf-camera', f);
  }

  void toggleTheme() {
    night = !night;
    _prefs.setString('rf-theme', night ? 'night' : 'day');
    notifyListeners();
  }

  // ---- a recorded set → the server
  void dropVideos() {
    nextVid?.delete();
    nextVid = null;
    vid?.delete();
    vid = null;
  }

  Future<void> submit(List<Frame> frames, double w, double h, {String? strict, bool fresh = true}) async {
    pending = (frames: frames, w: w, h: h, strictness: strict ?? strictness);
    errorText = null;
    go(Screen.analysing);
    try {
      final j = await api.session(
          exercise: exercise, strictness: pending!.strictness, useLlm: useLlm && (health?.llm ?? false), width: w, height: h, frames: frames,
          target: tierOf(exercise) == 'measured' ? target : null);
      result = SessionResult(j, frames, w, h);
      strictness = pending!.strictness;
      if (fresh) {
        if (vid?.path != nextVid?.path) vid?.delete();
        vid = nextVid;
        nextVid = null;
      }
      go(Screen.result);
    } on ApiError catch (e) {
      showError(e.message, true);
    } catch (e) {
      showError('$e', true);
    }
  }

  /// An existing video instead of the camera. The same Pose Landmarker reads it on the phone; only landmarks go on.
  Future<void> useVideoFile() async {
    if (model != ModelState.ready) return showError(modelMsg, false);
    String? path;
    try {
      path = await VideoAnalysis.pick();
    } catch (e) {
      return showError("That video couldn't be opened ($e). Try another file.", false);
    }
    if (path == null) return;
    fileReading = true;
    fileProgress = 0;
    errorText = null;
    pending = null;
    go(Screen.analysing);
    final sub = VideoAnalysis.progress.listen((p) {
      fileProgress = p;
      notifyListeners();
    });
    try {
      final modelPath = await api.poseModel(null), lim = spec(exercise)?.timeLimitS;
      final r = await VideoAnalysis.analyse(path, modelPath, maxS: math.min(lim ?? 90, 90).toDouble());
      fileReading = false;
      if (r == null) { // cancelled
        SetVideo(path, 0, false).delete();
        return go(Screen.setup);
      }
      final frames = [for (final f in r.frames) Frame(f.tMs, f.lm == null ? null : [for (final v in f.lm!) double.parse(v.toStringAsFixed(5))])];
      final secs = frames.length > 1 ? (frames.last.tMs - frames.first.tMs) / 1000 : 0;
      if (secs < 3 || frames.length < 15) {
        SetVideo(path, 0, false).delete();
        return showError('That video is too short. Use one with at least a few seconds: 3 to 5 full repetitions works best.', false);
      }
      nextVid?.delete();
      nextVid = SetVideo(path, frames.first.tMs / 1000, false); // times are the video's own, so video time = set time + first frame
      await submit(frames, r.w, r.h);
    } catch (e) {
      fileReading = false;
      SetVideo(path, 0, false).delete();
      showError("That video couldn't be read ($e). Try another file.", false);
    } finally {
      sub.cancel();
    }
  }

  void cancelVideo() => VideoAnalysis.cancel();

  void showError(String text, bool canRetry) {
    errorText = text;
    errorCanRetry = canRetry;
    go(Screen.analysing);
  }

  /// Re-check the same landmarks with another strictness or wording (clinician view). The patient text updates too.
  Future<String?> recheck({String? strict, bool? llm}) async {
    final r = result;
    if (r == null) return null;
    try {
      final j = await api.session(
          exercise: r.exercise, strictness: strict ?? strictness, useLlm: (llm ?? useLlm) && (health?.llm ?? false), width: r.width,
          height: r.height, frames: r.frames, target: r.target);
      result = r.withJson(j);
      if (strict != null) strictness = strict;
      if (llm != null) {
        useLlm = llm;
        await _prefs.setBool('rf-llm', llm);
      }
      notifyListeners();
      return null;
    } catch (e) {
      notifyListeners();
      return '$e';
    }
  }
}
