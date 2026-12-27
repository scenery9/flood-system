import 'dart:math' as math;

import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// A level line on the chart, such as JPS Warning or the start of heavy rain.
class ChartMark {
  const ChartMark(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

/// Past readings as one line with a dot per reading, and level lines across. Readers get [semanticLabel]; the page lists the readings too.
class HistoryChart extends StatelessWidget {
  const HistoryChart({super.key, required this.points, required this.marks, required this.semanticLabel, required this.valueText, this.zoom = false});
  final List<HistoryPoint> points;
  final List<ChartMark> marks;
  final String semanticLabel;
  final String Function(double) valueText;

  /// Scale to the readings, so small rises show. Levels above the view are named under the chart.
  final bool zoom;

  /// A 0.02 m change fills about a sixth of the chart
  static const minSpan = 0.10;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final view = chartView(points, marks, zoom: zoom);
    final hi = points.isEmpty ? 0.0 : points.map((p) => p.value).reduce(math.max);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        label: semanticLabel,
        image: true,
        excludeSemantics: true,
        child: SizedBox(
          height: 200,
          width: double.infinity,
          child: FadeInOnce(
            child: CustomPaint(
              painter: _HistoryPainter(
                points: points,
                view: view,
                valueText: valueText,
                line: c.primary,
                grid: c.divider,
                text: c.textMuted,
                surface: c.surface,
                // Chart labels grow with text size, but only so far, so they still fit
                scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              ),
            ),
          ),
        ),
      ),
      for (final m in view.above)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            context.tr('Next level: ${m.label}, ${metres(m.value - hi)} above the highest reading',
                'Tahap seterusnya: ${m.label}, ${metres(m.value - hi)} di atas bacaan tertinggi', '下一级：${m.label}，比最高读数高 ${metres(m.value - hi)}'),
            key: const ValueKey('chart-next-level'),
            style: TextStyle(fontSize: 13, color: c.textMuted, fontFeatures: AppText.tabular),
          ),
        ),
    ]);
  }
}

/// Keeps the level lines that sit inside the readings, plus the first one above them.
List<ChartMark> marksInView(List<HistoryPoint> points, List<ChartMark> marks) {
  if (points.isEmpty) return const [];
  final hi = points.map((p) => p.value).reduce(math.max);
  final lo = points.map((p) => p.value).reduce(math.min);
  final sorted = [...marks]..sort((a, b) => a.value.compareTo(b.value));
  final above = sorted.where((m) => m.value > hi).toList();
  return [
    ...sorted.where((m) => m.value >= lo && m.value <= hi),
    if (above.isNotEmpty) above.first,
  ];
}

/// The value range drawn, the level lines inside it, and the ones left above it.
typedef ChartView = ({double lo, double hi, List<ChartMark> lines, List<ChartMark> above});

ChartView chartView(List<HistoryPoint> points, List<ChartMark> marks, {bool zoom = false}) {
  if (points.isEmpty) return (lo: 0, hi: 1, lines: const [], above: const []);
  final shown = marksInView(points, marks);
  final readings = [for (final p in points) p.value];
  var lo = readings.reduce(math.min), hi = readings.reduce(math.max);
  if (zoom) {
    final mid = (lo + hi) / 2, half = math.max(hi - lo, HistoryChart.minSpan) / 2;
    lo = mid - half;
    hi = mid + half;
    final pad = (hi - lo) * 0.15;
    // A level just past the view is pulled in, so its line still shows
    final inReach = shown.where((m) => m.value <= hi + pad * 2).map((m) => m.value);
    if (inReach.isNotEmpty) hi = math.max(hi, inReach.reduce(math.max));
  } else {
    for (final m in shown) {
      lo = math.min(lo, m.value);
      hi = math.max(hi, m.value);
    }
  }
  final pad = math.max((hi - lo) * 0.15, zoom ? 0 : 0.05);
  lo -= pad;
  hi += pad;
  return (
    lo: lo,
    hi: hi,
    lines: [for (final m in shown) if (m.value <= hi) m],
    above: [for (final m in shown) if (m.value > hi) m],
  );
}

/// Readings nearest each whole hour back from the newest, so labels stay few and evenly spaced.
List<int> hourlyIndexes(List<HistoryPoint> points) {
  if (points.isEmpty) return const [];
  final t1 = points.last.time, t0 = points.first.time;
  final picked = <int>{points.length - 1};
  for (var k = 1; !t1.subtract(Duration(hours: k)).isBefore(t0.subtract(const Duration(minutes: 10))); k++) {
    final target = t1.subtract(Duration(hours: k));
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if (points[i].time.difference(target).abs() < points[best].time.difference(target).abs()) best = i;
    }
    picked.add(best);
  }
  return picked.toList()..sort();
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter(
      {required this.points, required this.view, required this.valueText, required this.line, required this.grid, required this.text, required this.surface, required this.scaler});
  final List<HistoryPoint> points;
  final ChartView view;
  final String Function(double) valueText;
  final Color line, grid, text, surface;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final labelH = scaler.scale(14);
    final bottom = labelH + 10;
    // Room above for the value over the highest dot
    final plot = Rect.fromLTRB(4, labelH + 10, size.width - 4, size.height - bottom);
    final lo = view.lo, hi = view.hi;
    double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
    final t0 = points.first.time, t1 = points.last.time;
    final span = math.max(1, t1.difference(t0).inSeconds);
    double x(DateTime t) => plot.left + t.difference(t0).inSeconds / span * plot.width;

    // Baseline only; the level lines do the job of a grid
    canvas.drawLine(Offset(plot.left, plot.bottom), Offset(plot.right, plot.bottom), Paint()..color = grid);

    for (final m in view.lines) {
      final yy = y(m.value);
      final dash = Paint()
        ..color = m.color
        ..strokeWidth = 1.5;
      for (var xx = plot.left; xx < plot.right; xx += 10) {
        canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + 6, plot.right), yy), dash);
      }
      _label(canvas, m.label, Offset(plot.right, yy - 2), alignRight: true, above: true, backing: true);
    }

    final dots = [for (final p in points) Offset(x(p.time), y(p.value))];
    final path = Path();
    for (var i = 0; i < dots.length; i++) {
      i == 0 ? path.moveTo(dots[i].dx, dots[i].dy) : path.lineTo(dots[i].dx, dots[i].dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round);
    // Every reading gets a dot with a surface ring, the newest a bigger one
    for (var i = 0; i < dots.length; i++) {
      final last = i == dots.length - 1;
      canvas.drawCircle(dots[i], last ? 6 : 4, Paint()..color = surface);
      canvas.drawCircle(dots[i], last ? 4.5 : 2.75, Paint()..color = line);
    }

    final hourly = hourlyIndexes(points);
    for (final i in hourly) {
      final first = i == hourly.first && hourly.length > 1, last = i == points.length - 1;
      final at = dots[i];
      // Value above the dot, or below it when the line climbs to it
      final rising = i > 0 && points[i - 1].value < points[i].value;
      final dy = rising || at.dy - 8 - labelH < 0 ? at.dy + 8 : at.dy - 8;
      _label(canvas, valueText(points[i].value), Offset(at.dx, dy),
          alignRight: last, centre: !first && !last, above: dy < at.dy, backing: true, strong: true);
      _label(canvas, clock24(points[i].time), Offset(at.dx, plot.bottom + 4), alignRight: last, centre: !first && !last);
    }
  }

  void _label(Canvas canvas, String s, Offset at,
      {bool alignRight = false, bool centre = false, bool above = false, bool backing = false, bool strong = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s, style: TextStyle(fontSize: 12, color: strong ? line : text, fontWeight: FontWeight.w600, fontFeatures: AppText.tabular)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final o = Offset(
        centre
            ? at.dx - tp.width / 2
            : alignRight
                ? at.dx - tp.width
                : at.dx,
        above ? at.dy - tp.height : at.dy);
    // A surface patch so the line never runs through the words
    if (backing) canvas.drawRect(Rect.fromLTWH(o.dx - 3, o.dy, tp.width + 6, tp.height).inflate(1), Paint()..color = surface.withValues(alpha: 0.9));
    tp.paint(canvas, o);
  }

  @override
  bool shouldRepaint(_HistoryPainter old) => old.points != points || old.view != view || old.line != line || old.scaler != scaler;
}
