import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart' show largeText;
import 'flood_chance_card.dart' show chanceBandColor;

Color _colour(RiverDangerChance r) => r.atDanger ? chanceBandColor(null) : chanceBandColor(ChanceBand.fromChance(r.chance!));

String _value(BuildContext c, RiverDangerChance r) => r.atDanger ? c.tr('Danger', 'Bahaya', '危险') : percentText(r.chance!);

class AreaChanceStat extends StatelessWidget {
  const AreaChanceStat(this.a, {super.key});
  final AreaFloodChance a;

  @override
  Widget build(BuildContext context) {
    final r = a.nearest;
    final colour = _colour(r);
    final label = r.atDanger ? context.tr('river now', 'sungai kini', '河流现在') : context.tr('flood chance', 'peluang banjir', '水灾概率');
    return Semantics(
      key: const ValueKey('forecast-chance'),
      label: '${_value(context, r)} $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: colour.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(_value(context, r), style: TextStyle(fontSize: 26, height: 1.1, fontWeight: FontWeight.w800, color: colour, fontFeatures: AppText.tabular)),
          Text(label, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
        ]),
      ),
    );
  }
}

/// [compact] on Home shows only the number and meaning. Urgent lines always stay.
class AreaChanceBlock extends StatelessWidget {
  const AreaChanceBlock(this.a, {super.key, this.compact = false});
  final AreaFloodChance a;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final r = a.nearest;
    final h = compact && a.higher?.atDanger != true ? null : a.higher;
    final c = context.colors;
    String kmOf(RiverDangerChance x) => x.distanceKm == null || x.distanceKm! < 0.1 ? '' : ' · ${x.distanceKm!.toStringAsFixed(1)} km';
    final km = kmOf(r);
    final n = r.hoursAhead;
    final main = Text(
        r.atDanger
            ? context.tr('The nearest river is at the JPS Danger level now. Follow JPS and NADMA instructions.',
                'Sungai terdekat kini di paras Bahaya JPS. Ikut arahan JPS dan NADMA.', '最近的河流现已达到 JPS 危险水位。请遵从 JPS 和 NADMA 的指示。')
            : context.tr('Chance the nearest river reaches Danger in $n hours', 'Peluang sungai terdekat mencapai Bahaya dalam $n jam',
                '最近的河流在 $n 小时内达到危险水位的概率'),
        style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600));
    final source = r.atDanger
        ? null
        : r.fromModel
            ? context.tr("From the AI forecast: this river's level, its trend and the rain.",
                'Daripada ramalan AI: paras sungai ini, arah alirannya dan hujan.', '依据 AI 预报：这条河的水位、趋势和降雨。')
            : r.ownHistory
            ? context.tr('From ${r.hours} past hours of this river at a similar level, ${a.from} to ${a.to}.',
                'Daripada ${r.hours} jam lepas sungai ini pada paras yang sama, ${a.from} hingga ${a.to}.',
                '依据这条河在相近水位的 ${r.hours} 个历史小时（${a.from} 至 ${a.to}）。')
            : context.tr('From ${r.hours} past hours of rivers at a similar level, ${a.from} to ${a.to}.',
                'Daripada ${r.hours} jam lepas sungai-sungai pada paras yang sama, ${a.from} hingga ${a.to}.',
                '依据各河流在相近水位的 ${r.hours} 个历史小时（${a.from} 至 ${a.to}）。');
    return Column(key: const ValueKey('area-chance'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(context.tr('Next $n hours', '$n jam akan datang', '未来 $n 小时'), style: context.text.labelMedium)),
      const SizedBox(height: 8),
      // Large text puts the number above the words
      if (largeText(context))
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [AreaChanceStat(a), const SizedBox(height: 8), main])
      else
        Row(children: [AreaChanceStat(a), const SizedBox(width: 12), Expanded(child: main)]),
      if (!compact) ...[
        const SizedBox(height: 10),
        Text('${r.gauge.station.name}$km', style: context.text.bodyMedium!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
      ],
      if (source != null && !compact) ...[
        const SizedBox(height: 2),
        Text(source, style: context.text.bodySmall!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
      ],
      // A riskier river nearby, so a storm upstream is not hidden
      if (h != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.arrow_upward_rounded, size: 18, color: _colour(h)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                  key: const ValueKey('higher-river'),
                  h.atDanger
                      ? context.tr('${h.gauge.station.name}${kmOf(h)} is at Danger now', '${h.gauge.station.name}${kmOf(h)} di paras Bahaya kini',
                          '${h.gauge.station.name}${kmOf(h)} 现已达到危险水位')
                      : context.tr('Higher nearby: ${h.gauge.station.name}${kmOf(h)}, ${_value(context, h)}',
                          'Lebih tinggi berdekatan: ${h.gauge.station.name}${kmOf(h)}, ${_value(context, h)}',
                          '附近较高：${h.gauge.station.name}${kmOf(h)}，${_value(context, h)}'),
                  style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular)),
            ),
          ]),
        ),
      if (a.heavyRainNow)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Icon(Icons.thunderstorm_outlined, size: 18, color: RiskStyle.of(RiskLevel.warning).onTint),
            const SizedBox(width: 6),
            Expanded(
              child: Text(context.tr('Heavy rain nearby now: drains can overflow, flash floods possible.',
                  'Hujan lebat berdekatan sekarang: longkang boleh melimpah, banjir kilat mungkin berlaku.', '附近正下大雨：排水沟可能溢出，可能发生暴洪。'),
                  key: const ValueKey('flash-flood'),
                  style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
    ]);
  }
}
