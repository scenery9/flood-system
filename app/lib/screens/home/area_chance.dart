import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart' show largeText;
import 'flood_chance_card.dart' show chanceBandColor;

Color _colour(RiverDangerChance r) => r.atDanger ? chanceBandColor(null) : chanceBandColor(ChanceBand.fromChance(r.chance!));

String _value(BuildContext c, RiverDangerChance r) => r.atDanger ? c.tr('Danger', 'Bahaya', '危险') : percentText(r.chance!);

/// The big number: "17%" over "flood chance" (the block's heading already says 24 hours).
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

/// The "Next 24 hours" block, on Home and the station page:
///   heading
///   [17%]  Chance the nearest river reaches Danger     <- number beside its meaning
///   JALAN MERANTI · 8.1 km                              <- which river, full width
///   From 132 past hours ...                             <- where the number comes from
///   ↑ Higher nearby: Sg. Duyong · 7.1 km, 11%          <- only when another river is riskier
///
/// [compact] (Home): the number and its meaning only; the river name, the source line and a
/// higher river nearby are on the "Why" screen. Urgent lines (a river at Danger, heavy rain now) stay.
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
    final main = Text(
        r.atDanger
            ? context.tr('The nearest river is at the JPS Danger level now. Follow JPS and NADMA instructions.',
                'Sungai terdekat kini di paras Bahaya JPS. Ikut arahan JPS dan NADMA.', '最近的河流现已达到 JPS 危险水位。请遵从 JPS 和 NADMA 的指示。')
            : context.tr('Chance the nearest river reaches Danger in 24 hours', 'Peluang sungai terdekat mencapai Bahaya dalam 24 jam',
                '最近的河流在 24 小时内达到危险水位的概率'),
        style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600));
    final source = r.atDanger
        ? null
        : r.ownHistory
            ? context.tr('From ${r.hours} past hours of this river at a similar level, ${a.from} to ${a.to}.',
                'Daripada ${r.hours} jam lepas sungai ini pada paras yang sama, ${a.from} hingga ${a.to}.',
                '依据这条河在相近水位的 ${r.hours} 个历史小时（${a.from} 至 ${a.to}）。')
            : context.tr('From ${r.hours} past hours of rivers at a similar level, ${a.from} to ${a.to}.',
                'Daripada ${r.hours} jam lepas sungai-sungai pada paras yang sama, ${a.from} hingga ${a.to}.',
                '依据各河流在相近水位的 ${r.hours} 个历史小时（${a.from} 至 ${a.to}）。');
    return Column(key: const ValueKey('area-chance'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(context.tr('Next 24 hours', '24 jam akan datang', '未来 24 小时'), style: context.text.labelMedium)),
      const SizedBox(height: 8),
      // Large text: the number above the words, so neither is squeezed.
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
      // A riskier river nearby, so a storm upstream is not hidden behind a calm nearest river.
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
