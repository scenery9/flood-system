import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import 'flood_chance_card.dart' show chanceBandColor;

Color _colour(RiverDangerChance r) => r.atDanger ? chanceBandColor(null) : chanceBandColor(ChanceBand.fromChance(r.chance!));

String _value(BuildContext c, RiverDangerChance r) => r.atDanger ? c.tr('Danger', 'Bahaya', '危险') : percentText(r.chance!);

/// The big number in the forecast card's corner: "4%" over "flood chance · 24 h".
class AreaChanceStat extends StatelessWidget {
  const AreaChanceStat(this.a, {super.key});
  final AreaFloodChance a;

  @override
  Widget build(BuildContext context) {
    final r = a.top;
    final colour = _colour(r);
    final label = r.atDanger ? context.tr('river now', 'sungai kini', '河流现在') : context.tr('flood chance · 24 h', 'peluang banjir · 24 j', '水灾概率 · 24 小时');
    return Semantics(
      key: const ValueKey('forecast-chance'),
      label: '${_value(context, r)} $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: colour.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Text(_value(context, r), style: TextStyle(fontSize: 22, height: 1.1, fontWeight: FontWeight.w800, color: colour, fontFeatures: AppText.tabular)),
          Text(label, style: TextStyle(fontSize: 11, color: context.colors.textMuted)),
        ]),
      ),
    );
  }
}

/// What the number means, in one or two lines, and where it comes from; plus a
/// flash-flood note when the rain near the area is heavy now.
class AreaChanceLine extends StatelessWidget {
  const AreaChanceLine(this.a, {super.key});
  final AreaFloodChance a;

  @override
  Widget build(BuildContext context) {
    final r = a.top;
    final c = context.colors;
    final name = r.gauge.station.name;
    final km = r.distanceKm == null || r.distanceKm! < 0.1 ? '' : ' (${r.distanceKm!.toStringAsFixed(1)} km)';
    final main = r.atDanger
        ? context.tr('$name$km is at the JPS Danger level now. Follow JPS and NADMA instructions.',
            '$name$km kini di paras Bahaya JPS. Ikut arahan JPS dan NADMA.', '$name$km 现已达到 JPS 危险水位。请遵从 JPS 和 NADMA 的指示。')
        : context.tr('Chance a river near you reaches Danger in 24 hours: ${percentText(r.chance!)} ($name$km).',
            'Peluang sungai berdekatan mencapai Bahaya dalam 24 jam: ${percentText(r.chance!)} ($name$km).',
            '附近河流在 24 小时内达到危险水位的概率：${percentText(r.chance!)}（$name$km）。');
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
      Text(main, style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
      if (source != null) Text(source, style: context.text.bodySmall!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
      if (a.heavyRainNow)
        Padding(
          padding: const EdgeInsets.only(top: 6),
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
