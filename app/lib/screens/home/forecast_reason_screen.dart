import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/history_chart.dart';
import '../../widgets/impact_bar.dart';
import 'home_screen.dart' show rainShort;

/// Why one reading moved the forecast: what it means, the last 3 hours, and the levels it is judged against.
class ForecastReasonScreen extends StatelessWidget {
  const ForecastReasonScreen({super.key, required this.stationId, required this.factor});
  final String stationId;
  final ForecastFactor factor;

  static const hours = 3;

  String _why(BuildContext context, FactorSource source) {
    final f = factor.feature;
    if (source == FactorSource.river) {
      if (f.startsWith('level_change')) {
        return context.tr(
            'How the river moved in the last few hours is the best sign of where it goes next. A river that has been rising often keeps rising for a while, and a falling one often keeps falling.',
            'Pergerakan sungai dalam beberapa jam lalu ialah petunjuk terbaik ke mana ia akan pergi. Sungai yang sedang naik selalunya terus naik untuk seketika, dan yang sedang turun selalunya terus turun.',
            '河流过去几小时的变化最能说明它接下来的走向。正在上涨的河流往往会继续涨一段时间，正在下降的也往往会继续下降。');
      }
      if (f.startsWith('level_above_normal')) {
        return context.tr('A river that is already high has less room left before it reaches the next JPS level.',
            'Sungai yang sudah tinggi mempunyai ruang lebih kecil sebelum mencapai tahap JPS seterusnya.', '水位已经偏高的河流，离下一个JPS等级的空间更小。');
      }
      if (f.startsWith('same_time') || f == ForecastService.tideFeature || f == 'tide_strength') {
        return context.tr('Rivers near the sea rise and fall with the tide each day, so the AI checks what this river did at the same time before.',
            'Sungai berhampiran laut naik dan turun mengikut pasang surut setiap hari, jadi AI menyemak apa yang berlaku pada sungai ini pada waktu yang sama sebelum ini.',
            '靠近海的河流每天随潮汐涨落，所以AI会参考这条河以前同一时间的变化。');
      }
      return context.tr('Some rivers react to rain faster than others. The AI uses how quickly this river rose after past rain.',
          'Sesetengah sungai bertindak balas terhadap hujan lebih cepat. AI menggunakan kelajuan sungai ini naik selepas hujan lalu.',
          '有些河流对降雨的反应比其他河流快。AI会参考这条河以往雨后上涨的速度。');
    }
    return switch (source) {
      FactorSource.rain => context.tr('Rain takes a few hours to run off the land into the river, so recent rain here is an early sign the river may rise.',
          'Hujan mengambil beberapa jam untuk mengalir dari tanah ke sungai, jadi hujan baru-baru ini ialah tanda awal sungai mungkin naik.',
          '雨水需要几个小时才会从地面流进河里，所以这里最近的降雨是河流可能上涨的早期信号。'),
      FactorSource.upstreamRiver => context.tr('Water upstream flows down to this station, usually within a few hours. A rise upstream often arrives here later.',
          'Air di hulu mengalir ke stesen ini, biasanya dalam beberapa jam. Kenaikan di hulu selalunya tiba di sini kemudian.',
          '上游的水通常会在几小时内流到这个测站。上游上涨，往往稍后也会在这里出现。'),
      FactorSource.upstreamRain => context.tr('Rain upstream drains into the river and flows down to this station a few hours later.',
          'Hujan di hulu mengalir ke dalam sungai dan sampai ke stesen ini beberapa jam kemudian.', '上游的雨水流进河里，几小时后流到这个测站。'),
      FactorSource.nearbyRain => context.tr('Rain at gauges within 15 km can reach this river too, so the AI looks at them together. No single station stands for this reading.',
          'Hujan di tolok dalam lingkungan 15 km juga boleh sampai ke sungai ini, jadi AI melihatnya bersama. Tiada satu stesen yang mewakili bacaan ini.',
          '15公里内雨量站的降雨也可能流进这条河，所以AI会一起参考。这项读数不对应单一测站。'),
      FactorSource.weather => context.tr('This is rain forecast by weather services, not a reading. More rain forecast means more water may reach the river.',
          'Ini ramalan hujan oleh perkhidmatan cuaca, bukan bacaan. Lebih banyak hujan diramal bermakna lebih banyak air mungkin sampai ke sungai.',
          '这是气象部门预报的降雨，不是读数。预报的雨越多，流进河里的水可能越多。'),
      FactorSource.river => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final source = factorSource(factor.feature);
    final ids = factorStations(source, stationId);
    final raises = factor.impactM > 0;
    final color = raises ? impactUpColor : impactDownColor;
    final rainy = source == FactorSource.rain || source == FactorSource.upstreamRain || source == FactorSource.nearbyRain || source == FactorSource.weather;
    return SubPage(
      title: context.tr('About this reading', 'Tentang bacaan ini', '关于这项读数'),
      children: [
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(forecastReason(context, factor).text, key: const ValueKey('reason-title'), style: context.text.titleLarge),
              const SizedBox(height: 8),
              Row(children: [
                Icon(raises ? Icons.arrow_upward : Icons.arrow_downward, color: color, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      raises
                          ? context.tr('Pushed the forecast up by ${metres(factor.impactM.abs())}', 'Menaikkan ramalan sebanyak ${metres(factor.impactM.abs())}',
                              '使预测上升 ${metres(factor.impactM.abs())}')
                          : context.tr('Pulled the forecast down by ${metres(factor.impactM.abs())}', 'Menurunkan ramalan sebanyak ${metres(factor.impactM.abs())}',
                              '使预测下降 ${metres(factor.impactM.abs())}'),
                      style: context.text.bodyLarge!.copyWith(color: color, fontWeight: FontWeight.w600, fontFeatures: AppText.tabular)),
                ),
              ]),
              const SizedBox(height: 12),
              CardLabel(context.tr('Why it matters', 'Kenapa ia penting', '为什么重要')),
              const SizedBox(height: 4),
              Text(_why(context, source), key: const ValueKey('reason-why'), style: context.text.bodyLarge),
            ]),
          ),
        ),
        for (final id in ids) _StationHistory(stationId: id, rain: rainy, upstream: id != stationId),
        if (ids.isEmpty && rainy) ...[
          SectionHeader(context.tr('Rain levels used by MET Malaysia', 'Tahap hujan MET Malaysia', '大马气象局的雨量等级')),
          const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: AppCard(child: _RainClasses())),
        ],
        if (ids.isNotEmpty && app.deps.readingHistory == null)
          NoteText(context.tr('Sample data, so past readings are not shown.', 'Data contoh, jadi bacaan lalu tidak dipaparkan.', '示例数据，因此不显示过去的读数。')),
      ],
    );
  }
}

class _StationHistory extends StatefulWidget {
  const _StationHistory({required this.stationId, required this.rain, required this.upstream});
  final String stationId;
  final bool rain;
  final bool upstream;

  @override
  State<_StationHistory> createState() => _StationHistoryState();
}

class _StationHistoryState extends State<_StationHistory> {
  String get stationId => widget.stationId;
  bool get rain => widget.rain;
  bool get upstream => widget.upstream;

  // Kept between rebuilds, and loaded again only for a new reading
  Object? _for;
  Future<List<HistoryPoint>>? _points;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.statusOf(stationId);
    final name = s?.station.name ?? stationId;
    final t = s?.station.thresholds;
    final source = app.deps.readingHistory;
    final reading = (source, rain ? s?.reading?.rainfallTime : s?.reading?.time);
    if (source != null && _for != reading) {
      _for = reading;
      _points = rain ? source.rain(stationId, hours: ForecastReasonScreen.hours) : source.river(stationId, hours: ForecastReasonScreen.hours);
    }
    final marks = rain
        ? [
            ChartMark(context.tr('Moderate from 10 mm/h', 'Sederhana dari 10 mm/j', '中雨 10 毫米/时起'), 10, const Color(0xFF8A94A0)),
            ChartMark(context.tr('Heavy from 30 mm/h', 'Lebat dari 30 mm/j', '大雨 30 毫米/时起'), 30, const Color(0xFF8A94A0)),
            ChartMark(context.tr('Very heavy from 60 mm/h', 'Sangat lebat dari 60 mm/j', '暴雨 60 毫米/时起'), 60, const Color(0xFF8A94A0)),
          ]
        : [
            if (t != null)
              for (final (l, v) in [(RiskLevel.alert, t.alert), (RiskLevel.warning, t.warning), (RiskLevel.danger, t.danger)])
                ChartMark('${context.levelName(l)} ${metres(v)}', v, RiskStyle.of(l).color),
          ];
    String fmt(double v) => rain ? '${v.toStringAsFixed(1)} mm/h' : metres(v);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(upstream ? context.tr('Upstream: $name', 'Hulu: $name', '上游：$name') : name),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CardLabel(rain
                ? context.tr('Rain in the last ${ForecastReasonScreen.hours} hours', 'Hujan dalam ${ForecastReasonScreen.hours} jam lalu', '过去${ForecastReasonScreen.hours}小时的降雨')
                : context.tr('River level in the last ${ForecastReasonScreen.hours} hours', 'Paras sungai dalam ${ForecastReasonScreen.hours} jam lalu',
                    '过去${ForecastReasonScreen.hours}小时的河流水位')),
            const SizedBox(height: 8),
            if (source != null)
              FutureBuilder<List<HistoryPoint>>(
                future: _points,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done && !snap.hasData) {
                    return const SkeletonGroup(child: SkeletonBox(height: 200));
                  }
                  final pts = snap.data ?? const <HistoryPoint>[];
                  if (snap.hasError || pts.isEmpty) {
                    return Text(context.tr('No readings in the last ${ForecastReasonScreen.hours} hours.', 'Tiada bacaan dalam ${ForecastReasonScreen.hours} jam lalu.',
                        '过去${ForecastReasonScreen.hours}小时没有读数。'), style: context.text.bodyLarge);
                  }
                  final change = pts.last.value - pts.first.value;
                  final summary = rain
                      ? context.tr('From ${fmt(pts.first.value)} to ${fmt(pts.last.value)}', 'Dari ${fmt(pts.first.value)} ke ${fmt(pts.last.value)}',
                          '从 ${fmt(pts.first.value)} 到 ${fmt(pts.last.value)}')
                      : change.abs() < 0.005
                          ? context.tr('Stayed at ${metres(pts.last.value)}', 'Kekal pada ${metres(pts.last.value)}', '保持在 ${metres(pts.last.value)}')
                          : change > 0
                              ? context.tr('Rose ${metres(change)} to ${metres(pts.last.value)}', 'Naik ${metres(change)} ke ${metres(pts.last.value)}',
                                  '上升 ${metres(change)} 至 ${metres(pts.last.value)}')
                              : context.tr('Fell ${metres(-change)} to ${metres(pts.last.value)}', 'Turun ${metres(-change)} ke ${metres(pts.last.value)}',
                                  '下降 ${metres(-change)} 至 ${metres(pts.last.value)}');
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(summary, key: ValueKey('history-summary-$stationId'), style: context.text.titleMedium!.copyWith(fontFeatures: AppText.tabular)),
                    const SizedBox(height: 8),
                    HistoryChart(
                        key: ValueKey('history-chart-$stationId'),
                        points: pts,
                        marks: marks,
                        zoom: !rain,
                        valueText: (v) => rain ? v.toStringAsFixed(1) : metres(v),
                        semanticLabel: '$name. $summary'),
                    // The same readings as a list, for screen readers and exact values
                    Material(
                      // Own Material, so the tap ripple shows on the card
                      type: MaterialType.transparency,
                      child: ExpansionTile(
                        key: ValueKey('history-list-$stationId'),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(bottom: 8),
                        title: Text(context.tr('Show each reading', 'Tunjuk setiap bacaan', '显示每个读数'), style: context.text.bodyLarge),
                        children: [
                          for (final p in pts.reversed)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(children: [
                                Expanded(child: Text(clock24(p.time), style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular))),
                                Text(fmt(p.value), style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular)),
                              ]),
                            ),
                        ],
                      ),
                    ),
                  ]);
                },
              ),
            const SizedBox(height: 4),
            CardLabel(rain
                ? context.tr('Rain levels used by MET Malaysia', 'Tahap hujan MET Malaysia', '大马气象局的雨量等级')
                : context.tr('JPS levels for this station', 'Tahap JPS untuk stesen ini', '此测站的JPS等级')),
            const SizedBox(height: 8),
            if (rain)
              const _RainClasses()
            else if (t == null)
              Text(context.tr('JPS has not set levels for this station.', 'JPS belum menetapkan tahap untuk stesen ini.', 'JPS尚未为此测站设定等级。'),
                  style: context.text.bodyLarge)
            else
              for (final (l, v) in [(RiskLevel.danger, t.danger), (RiskLevel.warning, t.warning), (RiskLevel.alert, t.alert), (RiskLevel.normal, t.normal)])
                _LevelRow(
                  key: ValueKey('jps-${l.name}-$stationId'),
                  icon: RiskDot(l, label: context.levelName(l), size: 32),
                  name: context.levelName(l),
                  value: l == RiskLevel.normal
                      ? context.tr('around ${metres(v)}', 'sekitar ${metres(v)}', '约 ${metres(v)}')
                      : context.tr('from ${metres(v)}', 'dari ${metres(v)}', '${metres(v)} 起'),
                ),
          ]),
        ),
      ),
    ]);
  }
}

class _RainClasses extends StatelessWidget {
  const _RainClasses();

  @override
  Widget build(BuildContext context) {
    final rows = [
      (RainIntensity.veryHeavy, context.tr('above 60 mm/h', 'melebihi 60 mm/j', '每小时 60 毫米以上')),
      (RainIntensity.heavy, context.tr('30 to 60 mm/h', '30 hingga 60 mm/j', '每小时 30 至 60 毫米')),
      (RainIntensity.moderate, context.tr('10 to 30 mm/h', '10 hingga 30 mm/j', '每小时 10 至 30 毫米')),
      (RainIntensity.light, context.tr('up to 10 mm/h', 'sehingga 10 mm/j', '每小时 10 毫米以下')),
    ];
    return Column(children: [
      for (final (i, v) in rows)
        _LevelRow(
          key: ValueKey('rain-class-${i.name}'),
          icon: ExcludeSemantics(child: Icon(Icons.water_drop, size: 16.0 + 4 * i.index, color: context.colors.primary)),
          name: rainShort(context, i),
          value: v,
        ),
    ]);
  }
}

class _LevelRow extends StatelessWidget {
  const _LevelRow({super.key, required this.icon, required this.name, required this.value});
  final Widget icon;
  final String name;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 40, child: Center(child: icon)),
            const SizedBox(width: 10),
            Expanded(child: Text(name, style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600))),
            const SizedBox(width: 8),
            Flexible(child: Text(value, textAlign: TextAlign.end, style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular))),
          ]),
        ),
      );
}

