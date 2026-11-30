import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// The 3-day rain forecast for one station (Open-Meteo and MET Malaysia) and the
/// plain reasons why the area is, or may become, high risk (JointRiskCalculator).
class RainOutlookSection extends StatelessWidget {
  const RainOutlookSection({super.key, required this.stationId});
  final String stationId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final j = app.jointFor(stationId);
    final o = j?.rainOutlook ?? app.cardForecastFor(stationId)?.rainOutlook;
    if (j == null && o == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (o != null) ...[
        SectionHeader(context.tr('Rain forecast, next 3 days', 'Ramalan hujan, 3 hari akan datang', '未来3天降雨预报')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, d) in o.days.indexed) ...[
                if (i > 0) Divider(height: 24, color: context.colors.divider),
                _DayRow(day: d),
              ],
              if (o.warning != MetWarningLevel.none)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      context.tr('MET Malaysia warning: ${o.warningTitle ?? ''} (${o.warning.labelEn})',
                          'Amaran MET Malaysia: ${o.warningTitle ?? ''} (${o.warning.labelBm})'),
                      style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
                ),
              if (o.days.any((d) => d.chancePct != null)) ...[
                const SizedBox(height: 12),
                Text(
                    context.tr(
                        "%: how many of Open-Meteo's 8 weather models expect rain in that window (88% = 7 of 8).",
                        '%: berapa daripada 8 model cuaca Open-Meteo menjangka hujan dalam tempoh itu (88% = 7 daripada 8).',
                        '%：Open-Meteo 的 8 个天气模型中预计该时段会下雨的比例（88% = 8个中有7个）。'),
                    key: const ValueKey('rain-models-note'),
                    style: context.text.bodySmall!.copyWith(color: context.colors.textMuted)),
              ],
            ]),
          ),
        ),
      ],
      if (j != null && j.reasons.isNotEmpty) ...[
        // "At risk" only when the river or the outlook is above Normal.
        SectionHeader((j.outlook ?? j.measured ?? RiskLevel.normal) == RiskLevel.normal
            ? context.tr('What could change the risk here', 'Apa yang boleh mengubah risiko di sini', '什么可能改变这里的风险')
            : context.tr('Why this area is at risk', 'Kenapa kawasan ini berisiko', '为什么该地区有风险')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: _ReasonsCard(j: j, station: app.statusOf(stationId)?.station),
        ),
      ],
      // Sources of the bands and forecasts: How the prediction works, and docs/rain-forecast-evidence.md.
      NoteText(context.tr('A forecast can be wrong. The river level now is always the measured one.',
          'Ramalan boleh silap. Paras sungai kini sentiasa bacaan sebenar.', '预报可能有误。目前河流水位始终是实测值。')),
    ]);
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day});
  final DayRain day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mm = day.mm;
    final band = day.band;
    final muted = context.text.bodyMedium!.copyWith(color: c.textMuted);
    final value = context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular);
    final chance = day.chancePct == null
        ? null
        : context.tr('${day.chancePct!.round()}% of models expect rain', '${day.chancePct!.round()}% model menjangka hujan',
            '${day.chancePct!.round()}% 的模型预计下雨');
    // MET Malaysia writes in Malay; English and Chinese get its class in words.
    final met = day.met == null
        ? day.metText
        : AppScope.of(context).language == AppLanguage.ms
            ? (day.metText ?? metClassText(context, day.met!))
            : '${_cap(metClassText(context, day.met!))}${day.metThunder == true ? context.tr(', thunderstorms', ', ribut petir', '，雷暴') : ''}';
    Widget source(String name, Widget body) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 104, child: Text(name, style: muted)),
            Expanded(child: body),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: Text(_cap(forecastWindow(context, day.day)),
                style: context.text.titleSmall!.copyWith(fontWeight: FontWeight.w700))),
        if (band != null) _BandPill(band: band),
      ]),
      source(
          'Open-Meteo',
          mm == null
              ? Text(context.tr('No forecast', 'Tiada ramalan', '无预报'), style: muted)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${mm.round()} mm', style: value.copyWith(fontWeight: FontWeight.w600)),
                  if (chance != null) Text(chance, style: muted.copyWith(fontFeatures: AppText.tabular)),
                ])),
      if (met != null) source('MET Malaysia', Text(met, style: value)),
      if (day.sourcesAgree == false)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: StatusPill(
              text: context.tr('The two forecasts disagree', 'Dua ramalan tidak sependapat', '两个预报不一致'),
              color: c.text,
              tint: c.divider,
              icon: Icons.compare_arrows),
        ),
    ]);
  }
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// The day's Open-Meteo band as a pill: icon + word, darker blue for more rain.
class _BandPill extends StatelessWidget {
  const _BandPill({required this.band});
  final DailyRainBand band;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, strong) = switch (band) {
      DailyRainBand.dry => (Icons.wb_sunny_outlined, false),
      DailyRainBand.rainDay => (Icons.water_drop_outlined, false),
      DailyRainBand.heavy => (Icons.water_drop, true),
      DailyRainBand.veryHeavy => (Icons.thunderstorm, true),
    };
    return StatusPill(
        text: context.tr(band.labelEn, band.labelBm),
        color: strong ? c.surface : c.primary,
        tint: band == DailyRainBand.dry ? c.divider : (strong ? c.primary : c.primaryTint),
        icon: icon,
        fontSize: 13);
  }
}

/// The "why at risk" card: the level (the verdict) first, then only the top
/// reasons, the rest one tap away. Lindenlaub et al. 2026 (people chose about 5 items
/// for a warning: severity, place, time first); Jansen et al. 2024 (users new to AI
/// manage short, situated explanations better). docs/literature.md, "Showing the reasons".
class _ReasonsCard extends StatefulWidget {
  const _ReasonsCard({required this.j, this.station});
  final JointAssessment j;
  final Station? station;

  @override
  State<_ReasonsCard> createState() => _ReasonsCardState();
}

class _ReasonsCardState extends State<_ReasonsCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final j = widget.j;
    final c = context.colors;
    final (main, rest) = mainReasons(j.reasons);
    final shown = _all ? [...main, ...rest] : main;
    final st = widget.station;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (st != null) ...[
          CardLabel('${st.name} · ${st.district}, ${st.state}'),
          const SizedBox(height: 8),
        ],
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(context.tr('River now', 'Sungai kini', '目前河流'), style: context.text.bodyLarge),
          RiskBadge(j.measured),
          if (j.raised) ...[
            Icon(Icons.arrow_forward, size: 18, color: c.textMuted),
            Text(context.tr('with forecast rain', 'dengan ramalan hujan', '加上预报降雨'), style: context.text.bodyLarge),
            RiskBadge(j.outlook),
          ],
        ]),
        const SizedBox(height: 12),
        Text(context.tr('Main reasons', 'Sebab utama', '主要原因'),
            style: context.text.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
        for (final r in shown)
          Padding(
            key: ValueKey('reason-${r.factor}'),
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(_reasonIcon(r.factor), size: 22, color: c.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_reasonTitle(context, r.factor), style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
                  Text(_placed(context, jointReasonText(context, r, j), st), style: context.text.bodyMedium!.copyWith(color: c.textMuted)),
                ]),
              ),
            ]),
          ),
        if (rest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton.icon(
              key: const ValueKey('reasons-toggle'),
              onPressed: () => setState(() => _all = !_all),
              icon: Icon(_all ? Icons.expand_less : Icons.expand_more),
              label: Text(_all
                  ? context.tr('Show fewer', 'Tunjuk kurang', '收起')
                  : context.tr('Show all ${j.reasons.length} details', 'Tunjuk semua ${j.reasons.length} butiran',
                      '显示全部 ${j.reasons.length} 项')),
            ),
          ),
      ]),
    );
  }
}

/// Top [max] reasons, most decisive first, one per kind (the heaviest rain day,
/// the wettest MET day), and everything else. Order: official warning, the
/// raised outlook, the river itself, then the rain that could change it.
(List<RiskReason>, List<RiskReason>) mainReasons(List<RiskReason> all, {int max = 3}) {
  int rank(String f) => switch (f) {
        'met_warning' => 0,
        'outlook' => 1,
        'river_level' => 2,
        'outlook_possible' => 3,
        _ when f.startsWith('forecast_day') => 4,
        'forecast_next_3h' => 5,
        _ when f.startsWith('met_day') => 6,
        _ when f.startsWith('sources_disagree') => 7,
        _ => 8,
      };
  String kind(String f) => f.replaceAll(RegExp(r'\d+$'), '');
  // The first of a kind wins; forecast days are sorted heaviest first by their mm.
  int mm(RiskReason r) => int.tryParse(RegExp(r'(\d+) mm').firstMatch(r.text)?.group(1) ?? '') ?? 0;
  final sorted = [...all]..sort((a, b) {
      final d = rank(a.factor) - rank(b.factor);
      return d != 0 ? d : mm(b) - mm(a);
    });
  final seen = <String>{};
  final main = <RiskReason>[];
  for (final r in sorted) {
    if (main.length < max && seen.add(kind(r.factor))) main.add(r);
  }
  return (main, [for (final r in all) if (!main.contains(r)) r]);
}

IconData _reasonIcon(String f) => switch (f) {
      'river_level' => Icons.water,
      'met_warning' => Icons.warning_amber_rounded,
      'outlook' || 'outlook_possible' => Icons.trending_up,
      _ when f.startsWith('sources_disagree') => Icons.compare_arrows,
      _ when f.startsWith('met_day') => Icons.cloud_outlined,
      _ => Icons.water_drop_outlined,
    };

String _reasonTitle(BuildContext c, String f) => switch (f) {
      'river_level' => c.tr('River level', 'Paras sungai', '河流水位'),
      'met_warning' => c.tr('MET Malaysia warning', 'Amaran MET Malaysia', '马来西亚气象局警告'),
      'outlook' => c.tr('Raised by forecast rain', 'Dinaikkan oleh ramalan hujan', '因预报降雨而提高'),
      'outlook_possible' => c.tr('Heavy rain possible', 'Mungkin hujan lebat', '可能有大雨'),
      'forecast_next_3h' => c.tr('Rain in the next 3 hours', 'Hujan 3 jam akan datang', '未来3小时降雨'),
      'rain_days_3d' => c.tr('Several rainy days', 'Beberapa hari hujan', '多日降雨'),
      _ when f.startsWith('sources_disagree') => c.tr('Forecasts disagree', 'Ramalan tidak sependapat', '预报不一致'),
      _ when f.startsWith('met_day') => c.tr('MET Malaysia forecast', 'Ramalan MET Malaysia', '马来西亚气象局预报'),
      _ => c.tr('Heavy rain forecast', 'Ramalan hujan lebat', '大雨预报'),
    };

/// Says where each source's forecast is for: Open-Meteo at the station's own
/// spot, MET Malaysia for its district (logger/jps_logger/weather.py).
String _placed(BuildContext c, String text, Station? s) {
  if (s == null) return text;
  if (text.startsWith('Open-Meteo:')) {
    return text.replaceFirst('Open-Meteo:', c.tr('Open-Meteo, at ${s.name}:', 'Open-Meteo, di ${s.name}:'));
  }
  if (text.startsWith('MET Malaysia:') && s.district.isNotEmpty) {
    return text.replaceFirst('MET Malaysia:', c.tr('MET Malaysia, ${s.district} district:', 'MET Malaysia, daerah ${s.district}:'));
  }
  return text;
}

String metClassText(BuildContext c, MetRainClass k) => c.tr(k.labelEn, k.labelBm);

/// A [RiskReason] in the app's language. English is flood_core's own sentence;
/// Malay is built from the same numbers.
String jointReasonText(BuildContext c, RiskReason r, JointAssessment j) {
  if (AppScope.of(c).language != AppLanguage.ms) return r.text;
  final o = j.rainOutlook;
  final f = r.factor;
  DayRain? dayOf(String key) {
    final d = int.tryParse(key.substring(key.length - 1));
    return o == null || d == null || d < 1 || d > 3 ? null : o.days[d - 1];
  }

  if (f.startsWith('forecast_day')) {
    final d = dayOf(f)!;
    return 'Open-Meteo: ${d.mm!.round()} mm hujan diramal untuk ${forecastWindow(c, d.day)} '
        '(${d.band!.labelBm.toLowerCase()}${d.chancePct == null ? '' : ', ${d.chancePct!.round()}% model cuaca menjangka hujan'})';
  }
  if (f.startsWith('met_day')) {
    final d = dayOf(f)!;
    return 'MET Malaysia: ${d.metText ?? d.met!.labelBm} (${forecastWindow(c, d.day)})';
  }
  if (f.startsWith('sources_disagree_day')) {
    final d = dayOf(f)!;
    return 'Dua ramalan tidak sependapat untuk ${forecastWindow(c, d.day)}: Open-Meteo ${d.mm!.round()} mm, '
        'MET Malaysia "${d.metText ?? d.met!.labelBm}"';
  }
  return switch (f) {
    'forecast_next_3h' => 'Open-Meteo: ${o!.next3hMm!.round()} mm hujan diramal dalam 3 jam akan datang',
    'met_warning' => 'Amaran MET Malaysia berkuat kuasa: ${o!.warningTitle ?? 'amaran hujan'} (${o.warning.labelBm})',
    'rain_days_3d' => 'Hujan diramal pada ${o!.rainDays3d} daripada 3 hari akan datang (${o.total3dMm!.round()} mm semuanya)',
    'outlook' => 'Tinjauan dinaikkan ke ${j.outlook!.labelBm}: hujan sangat lebat diramal sementara sungai '
        '${j.measured == RiskLevel.normal ? 'hampir ke tahap Waspada' : 'sudah pada tahap ${j.measured!.labelBm}'}',
    'outlook_possible' => 'Mungkin hujan lebat (hanya satu ramalan menjangkanya): tinjauan tidak dinaikkan',
    _ => r.text,
  };
}
