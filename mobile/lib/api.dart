// The app server's API (app/API.md, v0.2): GET /api/health, GET /api/exercises, POST /api/session.
// Only landmarks of one recorded set are sent. Never video.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'pose/geometry.dart';

class ApiError implements Exception {
  final String message;
  final bool canRetry;
  const ApiError(this.message, {this.canRetry = true});
  @override
  String toString() => message;
}

class ExerciseSpec {
  final String id, name, tier, camera, description, instruction;
  final double? defaultTarget, maxTarget, timeLimitS;
  final String? counts, unit;
  final List<String> validatedChecks;
  ExerciseSpec.fromJson(this.id, Map<String, dynamic> j)
      : name = j['name'] ?? id,
        tier = j['tier'] ?? 'checked',
        camera = j['camera'] ?? 'front',
        description = j['description'] ?? '',
        instruction = j['instruction'] ?? '',
        defaultTarget = (j['default_target'] as num?)?.toDouble(),
        maxTarget = (j['max_target'] as num?)?.toDouble(),
        timeLimitS = (j['time_limit_s'] as num?)?.toDouble(),
        counts = j['counts'],
        unit = j['unit'],
        validatedChecks = [for (final c in (j['validated_checks'] as List? ?? [])) '$c'];

  /// One line for the picker, from the library's description ("flank stretch: raise one arm..." → "Raise one arm...").
  String get blurb {
    if (description.isNotEmpty) {
      var s = description.replaceFirst(RegExp(r'^[^:]*:\s*'), '');
      if (!s.endsWith('.')) s = '$s.';
      return s[0].toUpperCase() + s.substring(1);
    }
    final parts = instruction.split(RegExp(r'(?<=\.)\s'));
    return parts.isEmpty ? '' : parts.last;
  }

  String noun(int n) {
    final pl = counts ?? 'repetitions';
    return n == 1 ? pl.replaceFirst(RegExp(r's$'), '') : pl;
  }
}

class Library {
  final Map<String, String> tiers;
  final Map<String, ExerciseSpec> exercises; // in server order
  Library(this.tiers, this.exercises);
}

class Health {
  final bool llm;
  final List<String> strictness;
  final Map<String, dynamic> raw;
  Health(this.raw)
      : llm = raw['llm'] == true,
        strictness = [for (final s in (raw['strictness'] as List? ?? ['strict', 'standard', 'lenient'])) '$s'];
}

class Finding {
  final Map<String, dynamic> j;
  Finding(this.j);
  String get id => j['id'];
  String get status => j['status'] ?? '';
  String get kind => j['kind'] ?? 'check';
  String get issue => j['issue'] ?? '';
  String get measureLabel => j['measure_label'] ?? '';
  String get unit => j['unit'] ?? '';
  bool get quotable => j['quotable'] == true;
  double? _d(String k) => (j[k] as num?)?.toDouble();
  double? get value => _d('value');
  double? get typical => _d('typical');
  double? get threshold => _d('threshold');
  double? get target => _d('target');
  double? get startS => _d('start_s');
  double? get endS => _d('end_s');
  bool get hasWin => startS != null && endS != null;
  String? get severity => j['severity'];
  String get windowSource => j['window_source'] ?? '';
  String get trustNote => j['trust_note'] ?? '';
  Map<String, dynamic> get evidence => (j['evidence'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic> get counts => (j['counts'] as Map?)?.cast<String, dynamic>() ?? const {};
  List<Map<String, dynamic>> get reps => [for (final r in (j['reps'] as List? ?? [])) (r as Map).cast<String, dynamic>()];

  /// "12°" or "0.8 shoulder widths": only for quotable values (never invent a number).
  String fval(double? v) {
    if (!quotable || v == null || !v.isFinite) return '';
    final n = unit == '°' ? v.toStringAsFixed(0) : _trim(v.toStringAsFixed(1));
    return unit == '°' ? '$n°' : '$n $unit';
  }

  static String _trim(String s) => s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

class Sentence {
  final String text;
  final List<String> cites;
  Sentence(this.text, this.cites);
}

class SessionResult {
  final Map<String, dynamic> j;
  final List<Frame> frames;
  final double width, height;
  SessionResult(this.j, this.frames, this.width, this.height);
  String get status => j['status'] ?? 'ok';
  String get exercise => j['exercise'] ?? '';
  String get tier => j['tier'] ?? 'checked';
  double? get target => (j['target'] as num?)?.toDouble();
  double get durationS => (j['duration_s'] as num?)?.toDouble() ?? 0;
  double get personFound => (j['person_found'] as num?)?.toDouble() ?? 0;
  Map<String, dynamic> get feedback => (j['feedback'] as Map).cast<String, dynamic>();
  String get text => feedback['text'] ?? '';
  String get source => feedback['source'] ?? '';
  List<Sentence> get sentences => [
        for (final s in (feedback['sentences'] as List? ?? [])) Sentence(s['text'] ?? '', [for (final c in (s['cites'] as List? ?? [])) '$c'])
      ];
  List<Finding> get findings => [for (final f in (j['findings'] as List? ?? [])) Finding((f as Map).cast<String, dynamic>())];
  List<double?> timeline(String id) => [for (final v in ((j['timelines'] as Map?)?[id] as List? ?? [])) (v as num?)?.toDouble()];
  double get setSecs => frames.length > 1 ? (frames.last.tMs - frames.first.tMs) / 1000 : 0;
  SessionResult withJson(Map<String, dynamic> nj) => SessionResult(nj, frames, width, height);
}

class Api {
  String base; // e.g. http://192.168.1.30:8000
  final http.Client _c = http.Client();
  Api(this.base);

  Uri _u(String p) => Uri.parse(base.replaceFirst(RegExp(r'/+$'), '') + p);

  Future<Map<String, dynamic>> _getJson(String p, {Duration timeout = const Duration(seconds: 8)}) async {
    final r = await _c.get(_u(p)).timeout(timeout);
    if (r.statusCode != 200) throw ApiError('The server answered ${r.statusCode} for $p.');
    return (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
  }

  Future<Health> health() async => Health(await _getJson('/api/health'));

  Future<Library?> library() async {
    try {
      final j = await _getJson('/api/exercises');
      final ex = <String, ExerciseSpec>{};
      (j['exercises'] as Map).forEach((k, v) => ex['$k'] = ExerciseSpec.fromJson('$k', (v as Map).cast<String, dynamic>()));
      return Library(((j['tiers'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v')), ex);
    } catch (_) {
      return null; // an older server without the library: the three Keraal exercises from /api/health
    }
  }

  /// One recorded set → findings and checked feedback.
  Future<Map<String, dynamic>> session({required String exercise, required String strictness, required bool useLlm, required double width,
      required double height, required List<Frame> frames, double? target}) async {
    final body = jsonEncode({
      'exercise': exercise, 'strictness': strictness, 'use_llm': useLlm, 'width': width.round(), 'height': height.round(),
      'mirrored': false, 'frames': [for (final f in frames) f.toJson()], 'target': ?target,
    });
    http.Response r;
    try {
      r = await _c.post(_u('/api/session'), headers: {'Content-Type': 'application/json'}, body: body).timeout(const Duration(seconds: 70));
    } on TimeoutException {
      throw const ApiError('The server took too long to answer. Your recording is kept; try again.');
    } catch (_) {
      throw const ApiError("We couldn't reach the app server. Check that it is running and that your phone is on the same network.");
    }
    Map<String, dynamic> j;
    try {
      j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {
      throw ApiError('The server sent an unreadable reply (${r.statusCode}).');
    }
    if (j['ok'] != true) throw ApiError('${j['error'] ?? r.reasonPhrase}');
    return j;
  }

  /// The pose model, the same file the web app uses, fetched once from the server and kept in app storage.
  Future<String> poseModel(void Function(double)? progress) async {
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}/pose_landmarker_full.task');
    if (await f.exists() && await f.length() > 1000000) return f.path;
    final req = http.Request('GET', _u('/models/pose_landmarker_full.task'));
    final res = await _c.send(req).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw ApiError('The server could not send the pose model (${res.statusCode}).');
    final tmp = File('${f.path}.part'), sink = tmp.openWrite();
    var got = 0;
    final total = res.contentLength ?? 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) progress?.call(got / total);
    }
    await sink.close();
    await tmp.rename(f.path);
    return f.path;
  }
}
