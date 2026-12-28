import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../widgets/no_forecast_note.dart';
import '../../widgets/read_aloud_button.dart';
import '../../widgets/river_gauge.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../../widgets/impact_bar.dart';
import '../more/info_screens.dart';
import 'area_chance.dart';
import 'flood_chance_card.dart';
import 'forecast_reason_screen.dart';
import 'rain_outlook_section.dart';

class ForecastWhyScreen extends StatefulWidget {
  const ForecastWhyScreen({super.key, required this.stationId});
  final String stationId;

  @override
  State<ForecastWhyScreen> createState() => _ForecastWhyScreenState();
}

/// Why 3 h and 24 h is in docs/literature.md.
enum _Horizon { short, day }

class _ForecastWhyScreenState extends State<ForecastWhyScreen> {
  _Horizon _h = _Horizon.short;

  @override
  Widget build(BuildContext context) {
    final stationId = widget.stationId;
    final app = AppScope.of(context);
    final f = app.cardForecastFor(stationId);
    final s = app.statusOf(stationId);
    return SubPage(
      title: context.tr('Why the AI says this', 'Kenapa AI kata begini'),
      children: [
        const SizedBox(height: 8),
        if (f == null || s == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: AppCard(
              child: NoForecastNote(stationId),
            ),
          ),
        if (f == null || s == null)
          RainOutlookSection(stationId: stationId)
        else ...[
          if (AppController.show24hChance)
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 8),
              child: PillSegments<_Horizon>(
                key: const ValueKey('why-horizon'),
                semanticsLabel: context.tr('Forecast time', 'Tempoh ramalan', '预报时段'),
                values: _Horizon.values,
                selected: _h,
                label: (h) {
                  final n = h == _Horizon.short ? f.horizonHours : (f.floodChance?.horizonHours ?? 24);
                  return context.tr('Next $n hours', '$n jam akan datang', '未来 $n 小时');
                },
                onChanged: (h) => setState(() => _h = h),
              ),
            ),
          if (_h == _Horizon.short || !AppController.show24hChance) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CardLabel(s.station.name),
                    const SizedBox(height: 4),
                    Text(forecastSummary(context, f), style: context.text.titleLarge),
                    const SizedBox(height: 12),
                    ReadAloudButton(id: 'why-${s.station.id}', text: () => forecastSpeech(context, s, f)),
                    const SizedBox(height: 12),
                    if (s.riverLevel != null) ...[ForecastGauge(status: s, forecast: f), const SizedBox(height: 12)],
                    _Row(context.tr('Now', 'Kini'), s.riverLevel == null ? '—' : metres(s.riverLevel!)),
                    _Row(
                      context.tr(
                        'By ${forecastTime(context, f)} (most likely)',
                        'Menjelang ${forecastTime(context, f)} (paling mungkin)',
                        '到 ${forecastTime(context, f)}（最可能）',
                      ),
                      metres(f.predictedLevelM),
                    ),
                    _Row(
                      context.tr('Likely range', 'Julat mungkin', '可能范围'),
                      '${metres(f.lowM)} – ${metres(f.highM)}',
                      note: hitRateText(context, f.rangeCoverage),
                    ),
                    if (f.worstCaseRisk != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              context.tr('If it reaches the top of the range:', 'Jika sampai ke atas julat:'),
                              style: context.text.bodyMedium,
                            ),
                            RiskBadge(f.worstCaseRisk),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            FloodChanceCard(forecast: f, short: true),
            // Shows the 3-hour chance in full while the 24-hour tab is hidden
            if (!AppController.show24hChance)
              if (app.areaChanceFor(app.currentArea?.station.id == stationId ? app.currentArea! : s) case final a?
                  when f.floodChance3h == null || _addsToCard(a))
                Padding(
                  padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
                  child: AppCard(child: AreaChanceBlock(a, meaning: f.floodChance3h == null)),
                ),
            _HelpHeader(practice: f.isPracticeData),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(
                  children: [
                    if (f.factors.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          context.tr('No single reading stood out.', 'Tiada bacaan yang menonjol.'),
                          style: context.text.bodyLarge,
                        ),
                      ),
                    for (var i = 0; i < f.factors.length; i++)
                      _Reason(
                        key: ValueKey('why-reason-$i'),
                        text: forecastReason(context, f.factors[i]).text,
                        impactM: f.factors[i].impactM,
                        scale: _scale(f),
                        last: i == f.factors.length - 1 && !_showOther(f),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => ForecastReasonScreen(stationId: stationId, factor: f.factors[i]))),
                      ),
                    if (f.factors.isNotEmpty && _showOther(f))
                      _Reason(
                        text: context.tr('Other readings together', 'Bacaan lain bersama', '其他读数合计'),
                        impactM: f.otherImpactM,
                        scale: _scale(f),
                        last: true,
                        other: true,
                      ),
                  ],
                ),
              ),
            ),
            NoteText(context.tr('Tap a reading to see why it mattered.', 'Ketik bacaan untuk melihat kenapa ia penting.', '点按读数可查看它为什么重要。')),
            if (!AppController.show24hChance) RainOutlookSection(stationId: stationId),
          ] else ...[
            // The AI 24-hour chance is hidden because it missed the real flash floods
            if (app.areaChanceFor(app.currentArea?.station.id == stationId ? app.currentArea! : s, model: false) case final a?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: kMargin),
                child: AppCard(child: AreaChanceBlock(a)),
              ),
            RainOutlookSection(stationId: stationId),
          ],
          NoteText(
            context.tr(
              'This is a computer prediction, not an official warning.',
              'Ini ramalan komputer, bukan amaran rasmi.',
              '这是电脑预测，不是官方警报。',
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HowAiWorksScreen())),
              child: Text(context.tr('How the prediction works', 'Cara ramalan berfungsi')),
            ),
          ),
        ],
      ],
    );
  }
}

/// The chance card above already covers this river, so the area block needs something new to say
bool _addsToCard(AreaFloodChance a) => a.nearest.atDanger || a.nearest.distanceKm != null || a.higher != null || a.heavyRainNow;

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.note});
  final String label;
  final String value;

  final String? note;
  @override
  Widget build(BuildContext context) {
    final v = Text(
      value,
      style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular),
    );
    final l = note == null
        ? Text(label, style: context.text.bodyLarge)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.bodyLarge),
              Text(
                note!,
                key: const ValueKey('why-range-note'),
                style: context.text.bodySmall!.copyWith(color: context.colors.textMuted),
              ),
            ],
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      // Large text puts the value under its label
      child: MergeSemantics(
        child: largeText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [l, v])
            : Row(
                children: [
                  Expanded(child: l),
                  v,
                ],
              ),
      ),
    );
  }
}

// Tiny leftovers are not worth a row
bool _showOther(StationForecast f) => f.otherImpactM.abs() >= 0.01;

double _scale(StationForecast f) => [
      for (final x in f.factors) x.impactM.abs(),
      if (_showOther(f)) f.otherImpactM.abs(),
    ].fold(0.0, (a, b) => b > a ? b : a);

/// Section title with a help icon that explains the list in a pop-up.
class _HelpHeader extends StatelessWidget {
  const _HelpHeader({required this.practice});
  final bool practice;

  @override
  Widget build(BuildContext context) {
    final title = context.tr('Readings that mattered most', 'Bacaan paling mempengaruhi');
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin + 16, 12, kMargin, 0),
      child: Row(children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: context.text.labelMedium))),
        IconButton(
          key: const ValueKey('why-help'),
          tooltip: context.tr('About these readings', 'Tentang bacaan ini', '关于这些读数'),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(Icons.help_outline, color: context.colors.primary),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (d) => PopupFrame(
              icon: Icons.help_outline,
              title: title,
              body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    d.tr(
                      'The AI learned from past rainfall and river readings. It says which readings pushed this forecast up or down the most. '
                          'Each amount is how many metres that reading added to or took off the forecast, so together they add up to the expected change.',
                      'AI belajar daripada bacaan hujan dan sungai yang lalu. Ia menunjukkan bacaan yang paling menaikkan atau menurunkan ramalan ini. '
                          'Setiap jumlah ialah berapa meter bacaan itu menambah atau mengurangkan ramalan, jadi semuanya dicampur menjadi perubahan yang dijangka.',
                    ),
                    key: const ValueKey('why-help-text'),
                    style: d.text.bodyLarge,
                  ),
                  if (practice) ...[
                    const SizedBox(height: 12),
                    Text(
                      d.tr('This model is still trained on practice data, so these are not real predictions yet.',
                          'Model ini masih dilatih dengan data latihan, jadi ini belum ramalan sebenar.'),
                      style: d.text.bodyLarge,
                    ),
                  ],
                ]),
              primary: PopupAction(d.tr('Close', 'Tutup', '关闭'), () => Navigator.of(d).pop(), key: const ValueKey('why-help-close')),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Reason extends StatelessWidget {
  const _Reason({super.key, required this.text, required this.impactM, required this.scale, required this.last, this.other = false, this.onTap});
  final String text;
  final VoidCallback? onTap;
  final double impactM;

  /// The largest amount in the list, which fills the bar
  final double scale;
  final bool last;
  final bool other;

  @override
  Widget build(BuildContext context) {
    final raises = impactM > 0;
    final color = other ? context.colors.textMuted : (raises ? impactUpColor : impactDownColor);
    final amount = '${raises ? '+' : '−'}${metres(impactM.abs())}';
    final row = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: context.colors.divider)),
      ),
      child: MergeSemantics(
        child: Row(
          children: [
            Icon(other ? Icons.more_horiz : (raises ? Icons.arrow_upward : Icons.arrow_downward), color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: context.text.bodyLarge),
                  Wrap(
                    spacing: 8,
                    children: [
                      Text(
                        raises ? context.tr('Pushes the level up', 'Menaikkan paras') : context.tr('Pulls the level down', 'Menurunkan paras'),
                        style: context.text.bodyMedium!.copyWith(color: color, fontWeight: FontWeight.w600),
                      ),
                      Text(amount, style: context.text.bodyMedium!.copyWith(color: color, fontFeatures: AppText.tabular)),
                    ],
                  ),
                  ImpactBar(share: scale <= 0 ? 0 : impactM.abs() / scale, color: color),
                ],
              ),
            ),
            if (onTap != null) const Chevron(),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(button: true, child: InkWell(onTap: onTap, child: row));
  }
}
