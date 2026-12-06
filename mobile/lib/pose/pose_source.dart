// The phone's camera and MediaPipe Pose Landmarker (native, android/.../PoseCamera.kt), seen from Flutter.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One analysed camera frame. lm: 33 × (x, y, z) normalised to the upright frame, or null when nobody was found.
class PoseFrame {
  final double tMs; // camera time, strictly increasing
  final double rtMs; // device clock when it was analysed (for lining up the local video)
  final double w, h; // upright frame size in pixels
  final List<double>? lm;
  final double ms; // detection time
  const PoseFrame(this.tMs, this.rtMs, this.w, this.h, this.lm, this.ms);
}

class LocalVideo {
  final String path;
  final double startRtMs;
  const LocalVideo(this.path, this.startRtMs);
}

abstract class PoseSource {
  Stream<PoseFrame> get frames;
  bool get canRecordVideo;
  bool get mirrored; // the preview is mirrored (front camera); landmarks never are
  bool get canFlip => false;
  String get facing => 'front';
  Future<void> flip() async {}
  Future<void> start();
  Future<void> stop();
  Future<bool> recordStart() async => false;
  Future<LocalVideo?> recordStop() async => null;
  Future<void> recordCancel() async {}
}

class NativePose implements PoseSource {
  NativePose({this.facing = 'front'});
  @override
  String facing; // 'front' (selfie) or 'back'
  static const _m = MethodChannel('rehabform/pose');
  static const _e = EventChannel('rehabform/pose/frames');
  static Stream<PoseFrame>? _stream;
  static String? delegate;
  bool _video = false;

  static Future<String> permission({required bool ask}) async => (await _m.invokeMethod<String>('permission', {'ask': ask})) ?? 'unknown';

  /// Load the model once (GPU first, CPU if the GPU path fails, as on the web).
  static Future<String> prepare(String modelPath) async {
    final r = await _m.invokeMapMethod<String, dynamic>('prepare', {'model': modelPath});
    return delegate = '${r?['delegate']}';
  }

  @override
  Stream<PoseFrame> get frames => _stream ??= _e.receiveBroadcastStream().map((e) {
        final m = (e as Map).cast<String, dynamic>();
        final lm = m['lm'];
        return PoseFrame((m['t'] as num).toDouble(), (m['rt'] as num).toDouble(), (m['w'] as num).toDouble(), (m['h'] as num).toDouble(),
            lm == null ? null : List<double>.from(lm as List), (m['ms'] as num).toDouble());
      }).asBroadcastStream();

  @override
  bool get canRecordVideo => _video;
  @override
  bool get mirrored => facing == 'front'; // only the selfie view is mirrored, like a mirror; the back camera shows the scene as it is
  @override
  bool get canFlip => true;

  @override
  Future<void> flip() async {
    facing = facing == 'front' ? 'back' : 'front';
    await start(); // the native side unbinds and rebinds with the other camera
  }

  @override
  Future<void> start() async {
    final r = await _m.invokeMapMethod<String, dynamic>('start', {'facing': facing});
    _video = r?['video'] == true;
  }

  @override
  Future<void> stop() => _m.invokeMethod('stop');
  @override
  Future<bool> recordStart() async => (await _m.invokeMethod<bool>('recordStart')) ?? false;
  @override
  Future<LocalVideo?> recordStop() async {
    final r = await _m.invokeMapMethod<String, dynamic>('recordStop');
    return r == null ? null : LocalVideo('${r['path']}', (r['startRt'] as num).toDouble());
  }

  @override
  Future<void> recordCancel() => _m.invokeMethod('recordCancel');
}

/// An existing video instead of the camera: the same Pose Landmarker model reads it on the phone (VIDEO mode), so the
/// video never leaves the phone; only its landmarks go on, exactly like a live set.
class VideoAnalysis {
  static const _m = MethodChannel('rehabform/video');
  static const _e = EventChannel('rehabform/video/progress');

  /// The system file picker. Returns the path of a private copy in app storage, or null if nothing was chosen.
  static Future<String?> pick() async => (await _m.invokeMapMethod<String, dynamic>('pick'))?['path'] as String?;

  static Stream<double> get progress => _e.receiveBroadcastStream().map((e) => ((e as Map)['p'] as num).toDouble());

  static Future<void> cancel() => _m.invokeMethod('cancel');

  /// Landmarks every 1/[fps] s for up to [maxS] seconds (t in ms of video time, like the web app). Null if cancelled.
  static Future<({double w, double h, double durationS, List<({double tMs, List<double>? lm})> frames})?> analyse(String path, String model,
      {double maxS = 90, double fps = 12}) async {
    final r = await _m.invokeMapMethod<String, dynamic>('analyse', {'path': path, 'model': model, 'maxS': maxS, 'fps': fps});
    if (r == null) return null;
    return (
      w: (r['w'] as num).toDouble(), h: (r['h'] as num).toDouble(), durationS: (r['durationS'] as num).toDouble(),
      frames: [for (final f in (r['frames'] as List)) (tMs: ((f as Map)['t'] as num).toDouble(), lm: f['lm'] == null ? null : List<double>.from(f['lm'] as List))],
    );
  }
}

/// The live camera preview (a native view; Flutter draws the skeleton over it).
class CameraPreviewView extends StatelessWidget {
  final VoidCallback onCreated;
  const CameraPreviewView({super.key, required this.onCreated});
  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) return const SizedBox.shrink();
    return PlatformViewLink(
      viewType: 'rehabform/preview',
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        final c = PlatformViewsService.initSurfaceAndroidView(
          id: params.id, viewType: 'rehabform/preview', layoutDirection: TextDirection.ltr, creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        );
        c.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
        c.addOnPlatformViewCreatedListener((_) => onCreated());
        c.create();
        return c;
      },
    );
  }
}

/// A synthetic person doing the chosen exercise, for screenshots and tests without a camera (the web tests use the same idea).
/// It is never used for a real result: results come from the camera only, and the app labels synthetic mode clearly.
class SyntheticPose implements PoseSource {
  final String exercise;
  final double Function() elapsedS; // seconds since recording started, or 0 before
  final _c = StreamController<PoseFrame>.broadcast();
  Timer? _t;
  final _sw = Stopwatch();
  SyntheticPose(this.exercise, this.elapsedS);

  @override
  Stream<PoseFrame> get frames => _c.stream;
  @override
  bool get canRecordVideo => false;
  @override
  bool get mirrored => true;
  @override
  bool get canFlip => false;
  @override
  String get facing => 'front';
  @override
  Future<void> flip() async {}

  @override
  Future<void> start() async {
    _sw.start();
    _t = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final t = elapsedS();
      _c.add(PoseFrame(_sw.elapsedMicroseconds / 1000, _sw.elapsedMicroseconds / 1000, 480, 640, _pose(t), 8));
    });
  }

  @override
  Future<void> stop() async => _t?.cancel();
  @override
  Future<bool> recordStart() async => false;
  @override
  Future<LocalVideo?> recordStop() async => null;
  @override
  Future<void> recordCancel() async {}

  List<double> _pose(double t) {
    final lm = List<double>.filled(99, 0);
    void set(int i, double x, double y) {
      lm[i * 3] = x;
      lm[i * 3 + 1] = y;
    }

    double hipy = .6, lean = 0, arm = 6, sh = .06;
    final u = (t % 4) / 4, bump = math.pow(math.sin(math.pi * u), 2).toDouble();
    switch (exercise) {
      case 'ELK' || 'BEND_SIDE':
        lean = (t > 1 ? 1 : 0) * 18 * math.pi / 180 * bump;
        arm = exercise == 'ELK' ? 6 + 150 * bump : 6;
      case 'CTK' || 'ARM_SIDE' || 'ARM_V':
        arm = 6 + (exercise == 'CTK' ? 160 : 95) * bump;
      case 'STS30' || 'SQUAT':
        final ph = .5 - .5 * math.cos(2 * math.pi * t / 2.5);
        hipy = (exercise == 'STS30' ? .72 : .6) - (exercise == 'STS30' ? .12 : -.05) * ph;
      case 'ROTATE':
        sh = .06 * (0.2 + 0.8 * (math.cos(2 * math.pi * t / 4)).abs());
        arm = 85;
    }
    final sy = hipy - .25, sx = .5 + .25 * math.sin(lean);
    set(11, sx + sh, sy);
    set(12, sx - sh, sy);
    set(23, .54, hipy);
    set(24, .46, hipy);
    set(0, sx, sy - .085);
    set(25, .55, hipy + .15);
    set(26, .45, hipy + .15);
    set(27, .55, hipy + .3);
    set(28, .45, hipy + .3);
    final a = arm * math.pi / 180;
    for (final (sg, s, e, w) in [(1.0, 11, 13, 15), (-1.0, 12, 14, 16)]) {
      final aa = (exercise == 'ELK' && sg < 0) ? 6 * math.pi / 180 : a;
      set(e, lm[s * 3] + sg * .1 * math.sin(aa), lm[s * 3 + 1] + .1 * math.cos(aa));
      set(w, lm[s * 3] + sg * .2 * math.sin(aa), lm[s * 3 + 1] + .2 * math.cos(aa));
    }
    return lm;
  }
}
