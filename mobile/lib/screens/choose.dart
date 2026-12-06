import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets/chrome.dart';
import '../widgets/figures.dart';

/// Step 1: pick an exercise. Grouped by tier: each group says what its result will say.
class ChooseScreen extends StatelessWidget {
  final AppState s;
  final VoidCallback onSettings;
  const ChooseScreen(this.s, {super.key, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final t = RfTheme.of(context), c = t.c, lib = s.lib;
    final rows = <Widget>[];
    if (lib != null) {
      for (final tier in tierName.keys) {
        final ex = lib.exercises.values.where((e) => e.tier == tier).toList();
        if (ex.isEmpty) continue;
        rows.add(_TierHead(tierName[tier]!, (lib.tiers[tier] ?? '').replaceFirst(RegExp(r'^[^:]*:\s*'), ''), first: rows.isEmpty));
        for (final e in ex) {
          rows.add(_ExRow(id: e.id, name: e.name, blurb: e.blurb, note: e.tier == 'checked' && e.validatedChecks.isEmpty ? 'No automatic checks yet' : null, onTap: () => s.choose(e.id)));
        }
      }
    } else if (s.health != null) {
      (s.health!.raw['exercises'] as Map).forEach((k, v) {
        final parts = '$v'.split(':');
        rows.add(_ExRow(id: '$k', name: s.exName('$k'), blurb: parts.length > 1 ? parts.sublist(1).join(':').trim() : '', onTap: () => s.choose('$k')));
      });
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        const H1('What are we working on today?'),
        const Lead("Pick your exercise. You'll film one short set and get feedback based only on what was measured."),
        if (s.serverError != null) _ServerCard(s, onSettings),
        const SizedBox(height: 22),
        Container(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Ticking(run: !t.reduceMotion && s.screen == Screen.choose, builder: (_, time) => Column(children: [
            for (final (i, r) in rows.indexed) r is _ExRow ? r.withTime(time + i * 0.9, t.reduceMotion) : r,
          ])),
        ),
        _ModelLine(s),
      ],
    );
  }
}

/// The app server can't be reached: say where the app is looking, how to start the server, and keep trying.
class _ServerCard extends StatelessWidget {
  final AppState s;
  final VoidCallback onSettings;
  const _ServerCard(this.s, this.onSettings);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: c.paper2, border: Border(left: BorderSide(color: c.err, width: 5))),
      child: Semantics(
        liveRegion: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("Can't reach the app server", style: bodyStyle(c.ink, size: 18, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Looking for it at', style: bodyStyle(c.ink2, size: 14)),
          SelectableText(s.server, style: plateStyle(20, c.accentText, height: 1.3)),
          const SizedBox(height: 8),
          Text('On the computer, start it with  python app/server.py --host 0.0.0.0  and keep this phone on the same Wi-Fi.',
              style: bodyStyle(c.ink2, size: 14, height: 1.4)),
          const SizedBox(height: 4),
          Row(children: [
            if (s.connecting) ...[SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)), const SizedBox(width: 8)],
            Expanded(child: Text(s.connecting ? 'Trying…' : 'Trying again every 5 seconds.', style: bodyStyle(c.ink2, size: 13))),
          ]),
          Wrap(spacing: 22, children: [
            LinkBtn('Try again', onTap: s.connecting ? null : s.connect),
            LinkBtn('Change address', onTap: onSettings),
          ]),
        ]),
      ),
    );
  }
}

class _TierHead extends StatelessWidget {
  final String name, text;
  final bool first;
  const _TierHead(this.name, this.text, {this.first = false});
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(top: first ? 0 : 26, bottom: 8),
      decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: c.rule))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(name.toUpperCase(), style: capStyle(13, c.ink, weight: FontWeight.w600, spacing: 1.2))),
        if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(text[0].toUpperCase() + text.substring(1), style: bodyStyle(c.ink2, size: 14, height: 1.4))),
      ]),
    );
  }
}

class _ExRow extends StatelessWidget {
  final String id, name, blurb;
  final String? note;
  final VoidCallback onTap;
  final double time;
  final bool still;
  const _ExRow({required this.id, required this.name, required this.blurb, required this.onTap, this.note, this.time = 0, this.still = false});
  _ExRow withTime(double t, bool s) => _ExRow(id: id, name: name, blurb: blurb, onTap: onTap, note: note, time: t, still: s);

  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c, hue = c.spec(rowHue[id] ?? 0.5);
    return Semantics(
      button: true,
      label: '$name. $blurb${note != null ? '. $note' : ''}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 0, 14),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.rule), left: BorderSide(color: hue, width: 4))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Container(
              width: 132, height: 104,
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: hue.withValues(alpha: .35), blurRadius: 40, offset: const Offset(0, 14), spreadRadius: -22)]),
              child: RepaintBoundary(child: ClipRect(child: CustomPaint(painter: RowFigurePainter(id, time, c, still)))),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: plateStyle(27, c.ink, height: 1.1)),
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(blurb, style: bodyStyle(c.ink2, size: 16, height: 1.4))),
                if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note!, style: bodyStyle(c.ink, size: 15, weight: FontWeight.w600))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ModelLine extends StatelessWidget {
  final AppState s;
  const _ModelLine(this.s);
  @override
  Widget build(BuildContext context) {
    final c = RfTheme.of(context).c, st = s.model;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Row(children: [
        Container(
          width: 12, height: 12,
          decoration: BoxDecoration(
            color: st == ModelState.ready ? c.accent : st == ModelState.failed ? c.err : null,
            border: st == ModelState.loading ? Border.all(color: c.ink2, width: 2.5) : null,
            boxShadow: st == ModelState.ready ? [BoxShadow(color: c.accent, blurRadius: 14)] : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(s.connected ? s.modelMsg : 'Waiting for the app server…', style: bodyStyle(c.ink2, size: 15))),
      ]),
    );
  }
}
