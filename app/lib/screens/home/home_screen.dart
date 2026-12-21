import 'package:flood_core/flood_core.dart';
import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/read_aloud_button.dart';
import '../choose_location_screen.dart';
import '../more/saved_areas_screen.dart';
import '../prepare/checklist_steps_screen.dart';
import 'area_chance.dart';
import 'feature_grid.dart';
import 'forecast_why_screen.dart';
import 'station_detail_screen.dart';

/// Hidden for now, the Prepare tab still has it.
const bool kShowChecklistOnHome = false;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final area = app.currentArea;
    return RefreshIndicator(
      onRefresh: app.refresh,
      child: ListView(
        primary: false,
        padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const ScreenTitle('FloodReady', small: true, trailing: LocationButton()),
          const SizedBox(height: 4),
          AppearSwitcher(
            child: app.loadError == null
                ? null
                : Padding(
                    key: const ValueKey('load-error'),
                    padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
                    child: AppCard(child: Text(app.loadError!, style: context.text.bodyLarge)),
                  ),
          ),
          // Order chosen by the owner on 29 Nov 2026
          // Pages carry their own side margin, so cards slide out to the screen edge
          const AreaCarousel(),
          AppearSwitcher(
            child: app.dangerRain == null
                ? null
                : Padding(
                    key: const ValueKey('danger-rain-slot'),
                    padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
                    child: DangerRainCard(app.dangerRain!)),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: FeatureGrid()),
          const SizedBox(height: kGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const ValueKey('go-centre'),
                  onPressed: () => app.selectTab(AppTab.centres),
                  icon: const Icon(Icons.directions),
                  label: Text(context.tr('Go to relief centre', 'Pergi ke pusat pemindahan')),
                ),
                const SizedBox(height: kGap),
                // SOS is in the Danger checklist on Prepare, not on Home
                OutlinedButton.icon(
                  key: const ValueKey('go-prepare'),
                  onPressed: () => app.selectTab(AppTab.prepare),
                  icon: const Icon(Icons.checklist),
                  label: Text(context.tr('Preparation', 'Persediaan', '防灾准备')),
                ),
              ],
            ),
          ),
          if (area != null) ...[
            const SizedBox(height: kGap),
            // Forecast for the river shown on the area card
            Padding(padding: const EdgeInsets.symmetric(horizontal: kMargin), child: ForecastCard(area: app.riverStatusFor(area))),
          ],
          if (area != null && kShowChecklistOnHome) ...[
            const SizedBox(height: kGap),
            const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: ChecklistSummaryCard()),
          ],
          const SizedBox(height: kGap),
          const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: HighRiskCard()),
          NoteText(context.tr('AI forecast is a guide, not an official warning. Follow JPS and NADMA instructions.',
              'Ramalan AI hanya panduan, bukan amaran rasmi. Ikut arahan JPS dan NADMA.')),
        ],
      ),
    );
  }
}

class AreaCarousel extends StatefulWidget {
  const AreaCarousel({super.key});

  /// Below this, looping would feel like the list repeats
  static const loopFrom = 3;

  @override
  State<AreaCarousel> createState() => _AreaCarouselState();
}

class _AreaCarouselState extends State<AreaCarousel> {
  PageController? _pages;
  int _count = 0;
  /// True while the app itself slides the cards, so that slide does not pick an area
  bool _syncing = false;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  /// Loops get a far-off start page, so they can be dragged either way
  PageController _controllerFor(int n, int i) {
    if (n != _count || _pages == null) {
      final old = _pages;
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _count = n;
      _pages = PageController(initialPage: n >= AreaCarousel.loopFrom ? n * 1000 + i : i);
    }
    return _pages!;
  }

  /// Arrows, dots and reordering move the pages the shortest way
  void _follow(int i, int n, bool loop) {
    final pages = _pages;
    if (pages == null || !pages.hasClients || pages.position.isScrollingNotifier.value) return;
    final at = pages.page!.round();
    if (at % n == i) return;
    var delta = i - at % n;
    if (loop && delta.abs() > n / 2) delta -= delta.sign * n;
    _syncing = true;
    final done = MediaQuery.of(context).disableAnimations
        ? Future(() => pages.jumpToPage(at + delta))
        : pages.animateToPage(at + delta, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    done.whenComplete(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final areas = app.areas;
    final nearest = app.nearest;
    if (areas.isEmpty && nearest != null) {
      // No saved areas, so show the nearest river station
      return Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
        child: AreaCard(status: nearest, nearestMode: true),
      );
    }
    if (areas.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('No saved areas yet', 'Tiada kawasan disimpan'), style: context.text.titleLarge),
            const SizedBox(height: 8),
            Text(context.tr('Add the river station nearest your home to see its level here.',
                'Tambah stesen sungai paling dekat dengan rumah anda untuk melihat parasnya di sini.'), style: context.text.bodyLarge),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedAreasScreen())),
              child: Text(context.tr('Add an area', 'Tambah kawasan')),
            ),
          ]),
        ),
      );
    }
    final i = app.areaIndex;
    final n = areas.length;
    final loop = n >= AreaCarousel.loopFrom;
    final pages = _controllerFor(n, i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(i, n, loop);
    });
    return Column(
      children: [
        LayoutBuilder(builder: (context, box) {
          return Stack(children: [
            // Hidden copy of every card: the strip takes the tallest one's height in the same layout pass
            _HiddenSizer(
              child: SizedBox(
                width: box.maxWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: kMargin),
                  child: IndexedStack(
                    sizing: StackFit.passthrough,
                    children: [for (final a in areas) AreaCard(status: a)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              // Picks the area once the slide stops, so the whole screen does not redraw mid-slide
              child: NotificationListener<ScrollEndNotification>(
                onNotification: (_) {
                  final p = pages.hasClients ? pages.page?.round() : null;
                  if (!_syncing && p != null) app.selectArea(p % n);
                  return false;
                },
                child: PageView.builder(
                  controller: pages,
                  itemCount: loop ? null : n,
                  onPageChanged: (_) {
                    if (!_syncing) HapticFeedback.selectionClick();
                  },
                  itemBuilder: (context, p) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kMargin),
                    child: AreaCard(key: ValueKey('${areas[p % n].station.id}-$p'), status: areas[p % n]),
                  ),
                ),
              ),
            ),
          ]);
        }),
        // Arrows sit under the card, so its text lines up with the other cards
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (i > 0 || loop)
              _Arrow(icon: Icons.chevron_left, label: context.tr('Previous area', 'Kawasan sebelumnya'), onTap: () => app.selectArea((i - 1) % n))
            else
              const SizedBox(width: _Arrow.width),
            for (var k = 0; k < areas.length; k++)
              Semantics(
                // Own node, so screen readers announce each dot
                container: true,
                button: true,
                selected: k == i,
                label: context.tr('Show ${areas[k].station.name}, ${k + 1} of ${areas.length}',
                    'Papar ${areas[k].station.name}, ${k + 1} daripada ${areas.length}', '显示 ${areas[k].station.name}，第 ${k + 1} 个，共 ${areas.length} 个'),
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => app.selectArea(k),
                  child: SizedBox(
                    width: 32,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: k == i ? context.colors.primary : const Color(0xFF8A94A0),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (i < n - 1 || loop)
              _Arrow(icon: Icons.chevron_right, label: context.tr('Next area', 'Kawasan seterusnya'), onTap: () => app.selectArea((i + 1) % n))
            else
              const SizedBox(width: _Arrow.width),
          ],
        ),
      ],
    );
  }
}

/// Like [Offstage], but takes its child's size, so a parent can be as tall as something it never shows.
class _HiddenSizer extends Offstage {
  const _HiddenSizer({required Widget super.child});

  @override
  RenderOffstage createRenderObject(BuildContext context) => _RenderHiddenSizer();
}

class _RenderHiddenSizer extends RenderOffstage {
  @override
  bool get sizedByParent => false;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child == null ? constraints.smallest : constraints.constrain(child!.getDryLayout(constraints));

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(c.size);
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.label, required this.onTap});

  /// 48 dp touch target
  static const double width = 48;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        // Own node, so the arrow label is not merged into the card
        container: true,
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(width: width, height: 48, child: Icon(icon, color: AppColors.chevron, size: 28)),
        ),
      );
}

String rainWord(BuildContext context, RainIntensity? i) => switch (i) {
      RainIntensity.light => context.tr('Light rain', 'Hujan renyai', '小雨'),
      RainIntensity.moderate => context.tr('Moderate rain', 'Hujan sederhana', '中雨'),
      RainIntensity.heavy => context.tr('Heavy rain', 'Hujan lebat', '大雨'),
      RainIntensity.veryHeavy => context.tr('Very heavy rain', 'Hujan sangat lebat', '暴雨'),
      _ => context.tr('No rain now', 'Tiada hujan sekarang', '目前无雨'),
    };

String rainShort(BuildContext context, RainIntensity? i) => switch (i) {
      RainIntensity.light => context.tr('Light', 'Renyai', '小雨'),
      RainIntensity.moderate => context.tr('Moderate', 'Sederhana', '中雨'),
      RainIntensity.heavy => context.tr('Heavy', 'Lebat', '大雨'),
      RainIntensity.veryHeavy => context.tr('Very heavy', 'Sangat lebat', '暴雨'),
      _ => context.tr('No rain', 'Tiada hujan', '无雨'),
    };

/// The amber notice shows only when the reading is late.
class AreaCard extends StatelessWidget {
  const AreaCard({super.key, required this.status, this.nearestMode = false});
  final StationStatus status;

  final bool nearestMode;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = status;
    final c = context.colors;
    // A rain gauge borrows the nearest reporting river gauge
    final river = app.riverFor(s);
    final g = river?.gauge ?? s;
    final borrowed = river != null && !river.isOwnGauge;
    final known = g.level != null && !g.isStale;
    final stale = g.freshness == Freshness.stale;
    final t = g.station.thresholds;
    final noRiverGauge = river == null && s.station.thresholds == null && s.riverLevel == null;

    String riverFoot;
    if (noRiverGauge) {
      riverFoot = context.tr('No river gauge nearby', 'Tiada tolok sungai berdekatan', '附近没有河水位站');
    } else if (t == null) {
      riverFoot = context.tr('No risk level given', 'Tiada tahap risiko', '无风险级别');
    } else {
      final next = g.level == RiskLevel.danger || g.targetLevel == null ? RiskLevel.danger : g.targetLevel!;
      riverFoot = context.tr('${context.levelName(next)} at ${lineHeight(g, next)}', '${context.levelName(next)} pada ${lineHeight(g, next)}',
          '${lineHeight(g, next)} 为${context.levelName(next)}');
    }
    final riverValue = noRiverGauge
        ? context.tr('No gauge', 'Tiada tolok', '无测站')
        : (g.riverLevel != null ? metres(g.riverLevel!) : '—');

    final rain = app.rainFor(s);
    final rainAgo = rain != null && rain.age >= StationStatus.delayedAfter ? ' (${formatAge(context, rain.age)})' : '';
    final rainFoot = rain == null
        ? context.tr('None within 10 km', 'Tiada dalam 10 km', '10 公里内没有')
        : rain.isOwnGauge
            ? context.tr('At this station$rainAgo', 'Di stesen ini$rainAgo', '本站$rainAgo')
            : context.tr('Gauge ${rain.distanceKm!.toStringAsFixed(1)} km away$rainAgo', 'Tolok ${rain.distanceKm!.toStringAsFixed(1)} km$rainAgo',
                '雨量站 ${rain.distanceKm!.toStringAsFixed(1)} 公里$rainAgo');
    final rainHeavy = rain != null && rain.intensity.index >= RainIntensity.heavy.index;
    final now = DateTime.now();
    final riverSpell = known ? levelSpellText(context, g, now) : null;
    final rainSpell = rain == null ? null : rainSpellText(context, rain.gauge, now);

    // One amber line, JPS problem first, then outdated, then late
    final notice = noRiverGauge
        ? null
        : switch (g.dataIssue) {
            DataIssue.stale => freshnessNotice(context, g),
            DataIssue.none || DataIssue.rainOnly => freshnessNotice(context, g),
            _ => dataIssueText(context, g),
          };
    final issuePill = known || noRiverGauge || g.dataIssue == DataIssue.stale ? null : dataIssueLabel(context, g);

    final distance = s.distanceKm == null ? '' : ' (${s.distanceKm!.toStringAsFixed(1)} km)';
    final riverWord = known ? context.levelName(g.level) : (dataIssueLabel(context, g) ?? '');
    final label = [
      '${s.station.name}$distance',
      context.tr('River level $riverValue', 'Paras sungai $riverValue', '河水位 $riverValue'),
      if (riverWord.isNotEmpty) riverWord,
      ?riverSpell,
      if (borrowed) context.tr('from ${g.station.name}', 'dari ${g.station.name}', '来自${g.station.name}'),
      rain == null
          ? context.tr('No rain gauge within 10 km', 'Tiada tolok hujan dalam 10 km', '10 公里内无雨量站')
          : context.tr('Rainfall ${rain.mmPerHr.toStringAsFixed(1)} mm/h, ${rainShort(context, rain.intensity)}',
              'Hujan ${rain.mmPerHr.toStringAsFixed(1)} mm/j, ${rainShort(context, rain.intensity)}',
              '雨量 ${rain.mmPerHr.toStringAsFixed(1)} 毫米/时，${rainShort(context, rain.intensity)}'),
      ?rainSpell,
      ?notice,
      updatedSince(context, g),
    ].join('. ');

    final pillStyle = FilledButton.styleFrom(
      minimumSize: const Size(48, 44),
      shape: const StadiumBorder(),
      backgroundColor: c.primaryTint,
      foregroundColor: c.primary,
      padding: const EdgeInsets.symmetric(horizontal: 18),
    );

    return AppCard(
      key: ValueKey('area-card-${s.station.id}'),
      // The edit button's own touch space makes up the top gap, so name and bottom line sit 16 from the edges
      padding: EdgeInsets.fromLTRB(16, nearestMode ? 16 : 4, 16, 16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: g.station.id))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (nearestMode) ...[
          Row(children: [
            // Expanded keeps the button at the right edge
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: c.primaryTint, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    context.tr('Nearest to you', 'Paling dekat dengan anda', '离您最近'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              key: const ValueKey('save-nearest'),
              style: pillStyle,
              onPressed: () => app.follow(s.station.id),
              child: Text(context.tr('Save area', 'Simpan kawasan', '保存地区')),
            ),
          ]),
          const SizedBox(height: 8),
        ],
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            // The card's own label below already reads the name
            child: ExcludeSemantics(
              child: Padding(
                // Lines the name up with the edit icon, 16 from the card top
                padding: EdgeInsets.only(top: nearestMode ? 0 : 12),
                child: Text('${s.station.name}$distance',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, height: 1.25, fontWeight: FontWeight.w700, color: c.text, fontFeatures: AppText.tabular)),
              ),
            ),
          ),
          if (!nearestMode)
            IconButton(
              key: const ValueKey('change-area'),
              tooltip: context.tr('Edit saved areas', 'Edit kawasan disimpan', '编辑已保存地区'),
              color: c.primary,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedAreasScreen())),
              icon: const Icon(Icons.edit_outlined),
            ),
        ]),
        Semantics(
          container: true,
          label: label,
          hint: context.tr('Open station details', 'Buka butiran stesen', '打开测站详情'),
          excludeSemantics: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${s.station.district}, ${s.station.state}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted)),
            if (borrowed) ...[
              const SizedBox(height: 2),
              Text(
                context.tr('River gauge ${river.distanceKm!.toStringAsFixed(1)} km: ${g.station.name}',
                    'Tolok sungai ${river.distanceKm!.toStringAsFixed(1)} km: ${g.station.name}',
                    '河水位站（${river.distanceKm!.toStringAsFixed(1)} 公里）：${g.station.name}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.textMuted, fontFeatures: AppText.tabular),
              ),
            ],
            if (notice != null) ...[const SizedBox(height: 12), AmberBanner(notice)],
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: MetricTile(
                    key: const ValueKey('tile-river'),
                    title: context.tr('River level', 'Paras sungai', '河水位'),
                    // No icon, so it fits beside the title
                    pill: known
                        ? StatusPill(text: context.levelName(g.level), color: RiskStyle.of(g.level).onTint, tint: RiskStyle.of(g.level).tint)
                        : (issuePill == null ? null : StatusPill(text: issuePill, color: RiskStyle.of(null).onTint, tint: RiskStyle.of(null).tint)),
                    value: riverValue,
                    valueMuted: noRiverGauge || stale || g.riverLevel == null,
                    footer: riverSpell == null ? riverFoot : '$riverSpell\n$riverFoot',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MetricTile(
                    key: const ValueKey('tile-rain'),
                    title: context.tr('Rainfall', 'Hujan', '雨量'),
                    pill: rain == null
                        ? null
                        : StatusPill(
                            text: rainShort(context, rain.intensity),
                            color: rainHeavy ? RiskStyle.of(RiskLevel.warning).onTint : c.primary,
                            tint: rainHeavy ? RiskStyle.of(RiskLevel.warning).tint : c.primaryTint,
                          ),
                    value: rain == null
                        ? context.tr('No gauge', 'Tiada tolok', '无测站')
                        : context.tr('${rain.mmPerHr.toStringAsFixed(1)} mm/h', '${rain.mmPerHr.toStringAsFixed(1)} mm/j',
                            '${rain.mmPerHr.toStringAsFixed(1)} 毫米/时'),
                    valueMuted: rain == null,
                    footer: rainSpell == null ? rainFoot : '$rainSpell\n$rainFoot',
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            SourceLine(g),
          ]),
        ),
      ]),
    );
  }
}

class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.title, required this.value, required this.footer, this.pill, this.valueMuted = false});
  final String title;
  final Widget? pill;
  final String value;
  final bool valueMuted;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final noValue = valueMuted && !RegExp(r'\d').hasMatch(value); // "No gauge", "—"
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: c.cardBorder == null ? null : Border.all(color: c.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.textMuted)),
          ?pill,
        ]),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: noValue
                ? TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.textMuted)
                : TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppText.tabular,
                    color: valueMuted ? const Color(0xFF475569) : c.text,
                  ),
          ),
        ),
        const SizedBox(height: 4),
        Text(footer,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textMuted, fontFeatures: AppText.tabular)),
      ]),
    );
  }
}

class ForecastCard extends StatelessWidget {
  const ForecastCard({super.key, required this.area});
  final StationStatus area;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final f = app.cardForecastFor(area.station.id);
    final short = area.station.name.contains(' di ') ? area.station.name.split(' di ').last : area.station.name;
    final c = context.colors;
    // The chance is for the place, not only its river
    final chance = app.areaChanceFor(app.currentArea ?? area);
    final hours = f?.horizonHours ?? 3;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: c.primaryTint, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.auto_graph, color: c.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('AI flood forecast', 'Ramalan banjir AI', 'AI洪水预测'),
                    style: context.text.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                Text(short, key: const ValueKey('forecast-place'), style: context.text.bodyMedium!.copyWith(color: c.textMuted)),
              ]),
            ),
          ]),
          if (f != null && f.isPracticeData) ...[
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final tag = TagBadge(
                key: const ValueKey('practice-forecast'),
                text: context.tr('Practice forecast', 'Ramalan latihan', '练习预测'),
                color: const Color(0xFF7A4A00),
                tint: const Color(0xFFFFF1D6),
                icon: Icons.science_outlined,
              );
              final note = Text(context.tr('Not real predictions yet', 'Belum ramalan sebenar', '尚非真实预测'),
                  style: context.text.bodyMedium!.copyWith(color: c.textMuted));
                // Large text puts the tag above the note
              return largeText(context)
                  ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [tag, const SizedBox(height: 4), note])
                  : Row(children: [IntrinsicWidth(child: tag), const SizedBox(width: 8), Expanded(child: note)]);
            }),
          ],
          const SizedBox(height: 20),
          Semantics(header: true, child: CardLabel(context.tr('Next $hours hours', '$hours jam akan datang', '未来 $hours 小时'))),
          const SizedBox(height: 4),
          if (f == null) ...[
            Text(context.tr('No forecast for this area right now', 'Tiada ramalan untuk kawasan ini sekarang'), style: context.text.titleLarge),
            const SizedBox(height: 4),
            Text(
                app.forecast == null
                    ? context.tr('Forecast not loaded', 'Ramalan belum dimuatkan')
                    : (app.forecast!.unavailableReason ?? context.tr('The AI has no forecast for this station.', 'AI tiada ramalan untuk stesen ini.')),
                style: context.text.bodyMedium),
          ] else ...[
            // Gauge, range and reasons are on the Why screen
            Text(forecastSummary(context, f), style: context.text.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
          ],
          if (chance != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: c.divider),
            const SizedBox(height: 16),
            AreaChanceBlock(chance, compact: true),
          ],
          if (f != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: c.divider),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                ReadAloudButton(id: 'forecast-${area.station.id}', text: () => forecastSpeech(context, area, f)),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ForecastWhyScreen(stationId: area.station.id))),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right),
                  label: Text(context.tr('Why does the AI say this?', 'Kenapa AI kata begini?')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class ChecklistSummaryCard extends StatelessWidget {
  const ChecklistSummaryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final level = app.checklistLevel;
    final items = app.checklist(level);
    final done = items.where((i) => app.done.contains(i.id)).length;
    final head = switch (level) {
      RiskLevel.normal => context.tr('Keep your go-bag ready', 'Pastikan beg kecemasan sedia'),
      RiskLevel.alert => context.tr('Get ready to leave', 'Bersedia untuk keluar'),
      RiskLevel.warning => context.tr('Be ready to leave now', 'Bersedia untuk keluar sekarang'),
      RiskLevel.danger => app.dangerRain != null
          ? context.tr('Leave now: long rain and more on the way', 'Keluar sekarang: hujan berpanjangan dan akan berterusan')
          : context.tr('Check official orders; leave if Danger lasts 30 minutes', 'Semak arahan rasmi; keluar jika Bahaya berterusan 30 minit'),
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardLabel(context.tr('Your checklist · ${context.levelName(level)}', 'Senarai semak anda · ${context.levelName(level)}', '您的清单 · ${context.levelName(level)}')),
          const SizedBox(height: 4),
          Text(head, key: const ValueKey('checklist-head'), style: context.text.titleLarge),
          Text(
            context.tr('$done of ${items.length} done${app.profile != null ? ' · made for your household' : ''}',
                '$done daripada ${items.length} selesai${app.profile != null ? ' · untuk isi rumah anda' : ''}',
                '已完成 $done / ${items.length}${app.profile != null ? ' · 为您的家庭定制' : ''}'),
            style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular),
          ),
          const SizedBox(height: 12),
          ProgressSegments(done: done, total: items.length),
          const SizedBox(height: 12),
          Divider(height: 1, color: context.colors.divider),
          LinkRow(
            label: context.tr('Open checklist', 'Buka senarai semak'),
            onTap: () => app.selectTab(AppTab.prepare),
          ),
          LinkRow(
            label: context.tr('Go step by step', 'Ikut langkah demi langkah'),
            last: true,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChecklistStepsScreen(level: level))),
          ),
        ],
      ),
    );
  }
}

class HighRiskCard extends StatelessWidget {
  const HighRiskCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.homeData?.highRisk ?? const <StationStatus>[];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardLabel(context.tr('High risk now', 'Risiko tinggi sekarang')),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(context.tr('No stations at Alert or above.', 'Tiada stesen pada tahap Waspada atau lebih.'), style: context.text.bodyLarge),
            ),
          for (var k = 0; k < list.length; k++)
            Semantics(
              button: true,
              child: InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: list[k].station.id))),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  decoration: BoxDecoration(
                      border: k == list.length - 1 ? null : Border(bottom: BorderSide(color: context.colors.divider))),
                  child: Row(children: [
                    Expanded(child: Text(list[k].station.name, style: context.text.bodyLarge)),
                    if (app.homeData!.isForecastOnly(list[k].station.id)) ...[
                      Text(context.tr('Forecast', 'Ramalan', '预报'),
                          style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(width: 6),
                      RiskBadge(app.jointFor(list[k].station.id)!.outlook),
                    ] else
                      RiskBadge(list[k].level),
                    const SizedBox(width: 4),
                    const Chevron(),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
