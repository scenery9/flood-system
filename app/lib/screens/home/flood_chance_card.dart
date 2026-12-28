import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/impact_bar.dart';

Color chanceBandColor(ChanceBand? b) => switch (b) {
      ChanceBand.veryHigh => const Color(0xFFA8221A),
      ChanceBand.high => const Color(0xFFB34700),
      ChanceBand.moderate => const Color(0xFF7A5B00),
      ChanceBand.low => const Color(0xFF176B3A),
      null => const Color(0xFFA8221A), // already at the level
    };

class FloodChanceSummary extends StatelessWidget {
  const FloodChanceSummary({super.key, required this.chance, this.maxReasons = FloodExplainer.maxSupporting, this.head = true, this.reasons = true});
  final FloodChance chance;
  final int maxReasons;

  /// Headline and meaning
  final bool head;

  /// Reason rows and the capped note
  final bool reasons;

  @override
  Widget build(BuildContext context) {
    final e = FloodExplainer.explain(chance);
    final others = otherLevelsLine(context, chance);
    final shown = [...e.supporting.take(maxReasons), ...e.against];
    final showOther = shown.isNotEmpty && e.otherWeight.abs() >= FloodExplainer.minWeight;
    final scale = [for (final r in shown) r.weight.abs(), if (showOther) e.otherWeight.abs()]
        .fold(0.0, (a, b) => b > a ? b : a);
    Widget row(String text, double weight, {bool other = false}) {
      final up = weight > 0;
      final color = other ? context.colors.textMuted : (up ? impactUpColor : impactDownColor);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: MergeSemantics(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(other ? Icons.more_horiz : (up ? Icons.arrow_upward : Icons.arrow_downward), size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(text, style: context.text.bodyLarge),
                if (other)
                  Text(up ? context.tr('Raise the chance', 'Menaikkan peluang', '提高概率') : context.tr('Lower the chance', 'Menurunkan peluang', '降低概率'),
                      style: context.text.bodyMedium!.copyWith(color: color, fontWeight: FontWeight.w600)),
                ImpactBar(share: scale <= 0 ? 0 : weight.abs() / scale, color: color),
              ]),
            ),
          ]),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (head) ...[
        Text(floodHeadline(context, e),
            key: const ValueKey('flood-headline'),
            style: context.text.titleLarge!.copyWith(color: chanceBandColor(e.band))),
        const SizedBox(height: 2),
        Text(floodMeaning(context, chance.headlineLevel), style: context.text.bodyMedium),
        if (others.isNotEmpty) Text(others, style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
      ],
      if (reasons && head && (e.supporting.isNotEmpty || e.against.isNotEmpty)) const SizedBox(height: 8),
      if (reasons) for (final r in shown) row(floodReasonText(context, r), r.weight),
      if (reasons && showOther) row(context.tr('Other readings together', 'Bacaan lain bersama', '其他读数合计'), e.otherWeight, other: true),
      if (reasons && chance.capped)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              context.tr(
                  'Lowered to match the Alert chance, because a river must pass Alert first. The reasons explain the chance before it was lowered.',
                  'Diturunkan supaya sama dengan peluang Waspada, kerana sungai mesti melepasi tahap Waspada dahulu. Sebab di atas menerangkan peluang sebelum ia diturunkan.',
                  '已降至与“警戒”概率相同，因为河流必须先超过警戒水位。上述原因解释的是降低前的概率。'),
              key: const ValueKey('chance-capped-note'),
              style: context.text.bodySmall!.copyWith(color: context.colors.textMuted)),
        ),
    ]);
  }
}

class FloodChanceCard extends StatelessWidget {
  const FloodChanceCard({super.key, required this.forecast, this.short = false});
  final StationForecast forecast;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final fc = short ? forecast.floodChance3h : forecast.floodChance;
    if (fc == null) return const SizedBox.shrink();
    final check = short ? forecast.chanceCheck3h : forecast.chanceCheck;
    final h = fc.horizonHours;
    final lv = context.levelName(fc.headlineLevel);
    final note = context.text.bodyMedium!.copyWith(color: context.colors.textMuted);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(context.tr('Chance of flood in the next $h hours', 'Peluang banjir dalam $h jam akan datang',
          '未来 $h 小时内的水灾概率')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Expandable(
            resetKey: fc.headlineLevel,
            header: Padding(padding: const EdgeInsets.only(top: 4), child: FloodChanceSummary(chance: fc, reasons: false)),
            details: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 12, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FloodChanceSummary(chance: fc, head: false),
                const SizedBox(height: 12),
                Text(context.tr(
                    'The % is how often similar past situations (rain, river height and trend, forecast) led to $lv within $h hours. '
                        'Arrows: up raises the chance, down lowers it. A longer bar means a stronger push.',
                    'Peratusan ialah kekerapan keadaan serupa yang lalu (hujan, paras dan arah sungai, ramalan) membawa kepada $lv dalam $h jam. '
                        'Anak panah: atas menaikkan peluang, bawah menurunkannya. Bar lebih panjang bermaksud kesan lebih kuat.',
                    '百分比表示过去类似情况（降雨、河流水位与趋势、预报）在 $h 小时内达到“$lv”的频率。箭头向上表示提高概率，向下表示降低。条越长表示影响越大。'),
                    style: note),
                if (check != null) ...[
                  const SizedBox(height: 8),
                  Text(
                      check.reliable
                          ? context.tr(
                              'Checked on ${check.day}, a day the model did not learn from: ${check.events} rivers reached $lv. '
                                  'The stated chances are rough; on wetter days than it has seen they can be too low.',
                              'Disemak pada ${check.day}, hari yang tidak dipelajari model: ${check.events} sungai mencapai $lv. '
                                  'Peluang yang dinyatakan adalah anggaran; pada hari lebih basah ia mungkin terlalu rendah.')
                          : context.tr('Too few rivers reached $lv on the check day to trust this number yet.',
                              'Terlalu sedikit sungai mencapai $lv pada hari semakan untuk mempercayai nombor ini.'),
                      style: note),
                ],
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}
