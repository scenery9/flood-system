import 'dart:math' as math;

import 'package:flood_core/flood_core.dart';
import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/level_bar.dart';
import '../../widgets/no_forecast_note.dart';
import '../../widgets/read_aloud_button.dart';
import '../choose_location_screen.dart';
import '../more/saved_areas_screen.dart';
import '../prepare/checklist_steps_screen.dart';
import 'area_chance.dart';
import 'feature_grid.dart';
import 'forecast_why_screen.dart';
import 'station_detail_screen.dart';
import 'warning_card_screen.dart';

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
                    child: _LoadError(noData: app.homeData == null)),
          ),
          // Pages carry their own side margin, so cards slide out to the screen edge
          if (app.savedWarnings.isNotEmpty) ...[
            SectionHeader(context.tr('Last warnings on this phone', 'Amaran terakhir pada telefon ini', '此手机上的最近警报')),
            GroupCard(children: [
              for (final (i, w) in app.savedWarnings.indexed)
                LinkRow(
                  key: ValueKey('saved-warning-${w.stationId}'),
                  icon: RiskStyle.of(w.worst).icon,
                  label: '${context.levelName(w.worst)}: ${w.stationName}',
                  subtitle: context.tr('Measured at ${clock24(w.measuredAt)}', 'Diukur pada ${clock24(w.measuredAt)}', '测量于 ${clock24(w.measuredAt)}'),
                  last: i == app.savedWarnings.length - 1,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WarningCardScreen(card: w.text))),
                ),
            ]),
            const SizedBox(height: kGap),
          ],
          if (app.homeData != null) const AreaCarousel(),
          AppearSwitcher(
            child: app.dangerRain == null
                ? null
                : Padding(
                    key: const ValueKey('danger-rain-slot'),
                    padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
                    child: DangerRainCard(app.dangerRain!)),
          ),
          // The one main action on Home. SOS is in the Danger checklist on Prepare.
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, kGap),
            child: FilledButton.icon(
              key: const ValueKey('go-centre'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: () => app.selectTab(AppTab.centres),
              icon: const Icon(Icons.directions),
              label: Text(context.tr('Go to relief centre', 'Pergi ke pusat pemindahan')),
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: FeatureGrid()),
          // Forecast for the river shown on the area card
          if (area != null) ForecastCard(area: app.riverStatusFor(area)),
          if (area != null && kShowChecklistOnHome) ...[
            const SizedBox(height: kGroupGap),
            const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: ChecklistSummaryCard()),
          ],
          const HighRiskCard(),
          NoteText(context.tr('AI forecast is only a guide. Follow JPS and NADMA.', 'Ramalan AI hanya panduan. Ikut JPS dan NADMA.',
              'AI预测仅供参考。请听从JPS和NADMA。')),
        ],
      ),
    );
  }
}

/// Without any data it says so plainly, so an empty Home never looks like "all clear"
class _LoadError extends StatelessWidget {
  const _LoadError({required this.noData});
  final bool noData;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              noData
                  ? context.tr('We could not get the river data', 'Data sungai tidak dapat diperoleh', '无法取得河流数据')
                  : context.tr('We could not get new readings', 'Bacaan baharu tidak dapat diperoleh', '无法取得最新读数'),
              style: context.text.titleLarge),
          const SizedBox(height: 8),
          Text(
              noData
                  ? context.tr('Check your internet, then try again. This does not mean the rivers are safe.',
                      'Semak internet anda, kemudian cuba lagi. Ini tidak bermaksud sungai selamat.', '请检查网络后重试。这不代表河流安全。')
                  : context.tr('You are seeing older readings. Check your internet, then try again.',
                      'Anda melihat bacaan lama. Semak internet anda, kemudian cuba lagi.', '您看到的是较早的读数。请检查网络后重试。'),
              style: context.text.bodyLarge),
          const SizedBox(height: kGap),
          OutlinedButton.icon(
            key: const ValueKey('load-retry'),
            onPressed: AppScope.of(context).refresh,
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Try again', 'Cuba lagi', '重试')),
          ),
        ]),
      );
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
                    child: AreaCard(key: ValueKey('${areas[p % n].station.id}-$p'), status: areas[p % n], fill: true),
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
  const AreaCard({super.key, required this.status, this.nearestMode = false, this.fill = false});

  /// Stretches to the given height, with the level bar and update line at the bottom
  final bool fill;
  final StationStatus status;

  final bool nearestMode;

  Widget _grow(Widget w) => fill ? Expanded(child: w) : w;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = status;
    final c = context.colors;
    // A rain gauge borrows the nearest reporting river gauge
    final river = app.riverFor(s);
    final g = river?.gauge ?? s;
    final borrowed = river != null && !river.isOwnGauge;
    // No distance when the gauge is at the same spot
    final away = !borrowed || river.distanceKm! < 0.05 ? '' : ' ${river.distanceKm!.toStringAsFixed(1)} km';
    final known = g.level != null && !g.isStale;
    final stale = g.freshness == Freshness.stale;
    final t = g.station.thresholds;
    final noRiverGauge = river == null && s.station.thresholds == null && s.riverLevel == null;

    String? riverFoot;
    if (noRiverGauge) {
      riverFoot = context.tr('No river gauge nearby', 'Tiada tolok sungai berdekatan', '附近没有河水位站');
    } else if (t == null) {
      riverFoot = context.tr('No risk level given', 'Tiada tahap risiko', '无风险级别');
    } else if (!known) {
      final next = g.level == RiskLevel.danger || g.targetLevel == null ? RiskLevel.danger : g.targetLevel!;
      riverFoot = context.tr('${context.levelName(next)} at ${lineHeight(g, next)}', '${context.levelName(next)} pada ${lineHeight(g, next)}',
          '${lineHeight(g, next)} 为${context.levelName(next)}');
    }
    final riverValue = noRiverGauge
        ? context.tr('No gauge', 'Tiada tolok', '无测站')
        : (g.riverLevel != null ? metres(g.riverLevel!) : '—');

    final rain = app.rainFor(s);
    // The bottom line gives the river time, so the rain time shows only when it is clearly older
    final rainLate =
        rain != null && rain.age >= StationStatus.delayedAfter && (g.age == null || rain.age - g.age! > const Duration(minutes: 30));
    final rainKm = rain?.distanceKm?.toStringAsFixed(1);
    final rainFoot = rain == null
        ? context.tr('None within 10 km', 'Tiada dalam 10 km', '10 公里内没有')
        : [
            if (!rain.isOwnGauge) context.tr('$rainKm km away', '$rainKm km dari sini', '距离 $rainKm 公里'),
            if (rainLate) formatAge(context, rain.age),
          ].join(', ');
    final rainHeavy = rain != null && rain.intensity.index >= RainIntensity.heavy.index;
    final now = DateTime.now();
    final change = app.riverChangeFor(g);
    final riverSpell = known ? levelSpellText(context, g, now) : null;
    final rainSpell = rain == null ? null : rainSpellText(context, rain.gauge, now);
    final rainShortSpell = rain == null ? null : rainSpellText(context, rain.gauge, now, short: true);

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
      if (change != null) RiverTrend.word(context, change),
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

    return AppCard(
      key: ValueKey('area-card-${s.station.id}'),
      // The corner button's own touch space makes up the top gap, so name and bottom line sit 16 from the edges
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: g.station.id))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            // The card's own label below already reads the name
            child: ExcludeSemantics(
              child: _NameLine(s.station.name, distance),
            ),
          ),
          if (nearestMode)
            IconButton(
              key: const ValueKey('save-nearest'),
              tooltip: context.tr('Save area', 'Simpan kawasan', '保存地区'),
              color: c.primary,
              onPressed: () => app.follow(s.station.id),
              icon: const Icon(Icons.star_border),
            )
          else
            IconButton(
              key: const ValueKey('change-area'),
              tooltip: context.tr('Edit saved areas', 'Edit kawasan disimpan', '编辑已保存地区'),
              color: c.primary,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedAreasScreen())),
              icon: const Icon(Icons.edit_outlined),
            ),
        ]),
        if (nearestMode) Text(context.tr('Nearest to you', 'Paling dekat dengan anda', '离您最近'), style: context.text.bodyMedium),
        _grow(Semantics(
          container: true,
          label: label,
          hint: context.tr('Open station details', 'Buka butiran stesen', '打开测站详情'),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${s.station.district}, ${s.station.state}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
              if (borrowed) ...[
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.tr('River gauge$away: ${g.station.name}',
                        'Tolok sungai$away: ${g.station.name}',
                        '河水位站$away：${g.station.name}'),
                    maxLines: 1,
                    style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular),
                  ),
                ),
              ],
              if (notice != null) ...[const SizedBox(height: 12), AmberBanner(notice)],
              const SizedBox(height: 16),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: MetricTile(
                      key: const ValueKey('tile-river'),
                      title: context.tr('River level', 'Paras sungai', '河水位'),
                      // The level itself is on the bar below
                      pill: issuePill == null ? null : StatusPill(text: issuePill, color: RiskStyle.of(null).onTint, tint: RiskStyle.of(null).tint),
                      value: riverValue,
                      trend: change == null ? null : RiverTrend(change, small: true),
                      valueMuted: noRiverGauge || stale || g.riverLevel == null,
                      footer: [?riverSpell, ?riverFoot].join('\n'),
                    ),
                  ),
                  VerticalDivider(width: 33, thickness: 1, color: c.divider),
                  Expanded(
                    child: MetricTile(
                      key: const ValueKey('tile-rain'),
                      title: context.tr('Rain now', 'Hujan kini', '目前降雨'),
                      // Only heavy rain is worth a label
                      pill: !rainHeavy
                          ? null
                          : StatusPill(
                              text: rainShort(context, rain.intensity),
                              color: RiskStyle.of(RiskLevel.warning).onTint,
                              tint: RiskStyle.of(RiskLevel.warning).tint),
                      value: rain == null
                          ? context.tr('No gauge', 'Tiada tolok', '无测站')
                          : context.tr('${rain.mmPerHr.toStringAsFixed(1)} mm/h', '${rain.mmPerHr.toStringAsFixed(1)} mm/j',
                              '${rain.mmPerHr.toStringAsFixed(1)} 毫米/时'),
                      valueMuted: rain == null,
                      footer: [?rainShortSpell, if (rainFoot.isNotEmpty) rainFoot].join('\n'),
                    ),
                  ),
                ]),
              ),
              // Spare height goes to the notes above, so the level bar sits at the same place on every card
              if (fill) const Spacer(),
              if (known) ...[const SizedBox(height: 16), LevelBar(g.level!, thresholds: t)],
              const SizedBox(height: 12),
              SourceLine(g, oneLine: true),
            ]),
          ),
        )),
      ]),
    );
  }
}

/// Name and distance on one line. A long name gets smaller, down to 13, then ends with "…".
class _NameLine extends StatelessWidget {
  const _NameLine(this.name, this.distance);
  final String name;
  final String distance;

  @override
  Widget build(BuildContext context) {
    final style = context.text.titleLarge!.copyWith(fontWeight: FontWeight.w700);
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return SizedBox(
      // Fixed height, so a smaller name does not move the rest of the card
      height: math.max(48, size * 1.4),
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * math.max(1, size / 13)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                if (distance.isNotEmpty)
                  Text(distance, maxLines: 1, style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w500, fontFeatures: AppText.tabular)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One number with its title above and where it comes from below
class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.title, required this.value, required this.footer, this.pill, this.trend, this.valueMuted = false});
  final Widget? trend;
  final String title;
  final Widget? pill;
  final String value;
  final bool valueMuted;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final noValue = valueMuted && !RegExp(r'\d').hasMatch(value); // "No gauge", "—"
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: context.text.bodyMedium),
      if (pill != null) Padding(padding: const EdgeInsets.only(top: 4), child: pill),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          maxLines: 1,
          style: noValue
              ? context.text.titleMedium!.copyWith(color: c.textMuted)
              : context.text.headlineSmall!.copyWith(fontFeatures: AppText.tabular, color: valueMuted ? const Color(0xFF475569) : null),
        ),
      ),
      const SizedBox(height: 2),
      ?trend,
      if (footer.isNotEmpty) Text(footer, style: TextStyle(fontSize: 12, height: 1.3, color: c.textMuted, fontFeatures: AppText.tabular)),
    ]);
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
    // With no forecast here, read aloud and Why use the named nearby river
    final source = f != null ? area : chance?.nearest.gauge;
    final sf = f ?? (source == null ? null : app.cardForecastFor(source.station.id));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(context.tr('AI flood forecast, next $hours hours', 'Ramalan banjir AI, $hours jam akan datang', 'AI洪水预测，未来 $hours 小时')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(short, key: const ValueKey('forecast-place'), style: context.text.bodyMedium),
            if (f != null && f.isPracticeData) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TagBadge(
                  key: const ValueKey('practice-forecast'),
                  text: context.tr('Practice forecast, not real yet', 'Ramalan latihan, belum sebenar', '练习预测，尚非真实'),
                  color: const Color(0xFF7A4A00),
                  tint: const Color(0xFFFFF1D6),
                  icon: Icons.science_outlined,
                ),
              ),
              if (app.forecast?.replacedBecause case final why?) ...[
                const SizedBox(height: 8),
                Text(forecastFailedText(context, why, canPull: true), key: const ValueKey('forecast-failed'), style: context.text.bodyMedium),
              ],
            ],
            const SizedBox(height: 8),
            if (f != null) ...[
              // Gauge, range and reasons are on the Why screen
              Text(forecastSummary(context, f, short: true), style: context.text.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(forecastForTime(context, f), key: const ValueKey('forecast-time'), style: context.text.bodySmall!.copyWith(color: c.textMuted)),
              if (chance != null) const SizedBox(height: 16),
            ],
            if (chance != null) AreaChanceBlock(chance, compact: true),
            if (f == null) ...[
              if (chance != null) const SizedBox(height: 12),
              NoForecastNote(area.station.id,
                  key: const ValueKey('no-forecast'),
                  canPull: true,
                  showReason: false,
                  style: chance == null ? context.text.bodyLarge : context.text.bodyMedium),
              if (chance != null && !chance.nearest.atDanger && !chance.nearest.fromModel)
                Text(context.tr('This chance comes from past river records.', 'Peluang ini daripada rekod sungai yang lalu.', '此概率来自过去的河流记录。'),
                    style: context.text.bodyMedium),
            ],
            if (source != null && sf != null) ...[
              const SizedBox(height: 16),
              Divider(height: 1, color: c.divider),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ReadAloudButton(id: 'forecast-${source.station.id}', text: () => forecastSpeech(context, source, sf)),
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ForecastWhyScreen(stationId: source.station.id))),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right),
                    label: Text(context.tr('Why does the AI say this?', 'Kenapa AI kata begini?')),
                  ),
                ],
              ),
            ],
          ]),
        ),
      ),
    ]);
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

/// Stations at Alert or above under one heading per level, so long names get the full width
class HighRiskCard extends StatelessWidget {
  const HighRiskCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final data = app.homeData;
    final list = data?.highRisk ?? const <StationStatus>[];
    RiskLevel? levelOf(StationStatus s) => data!.isForecastOnly(s.station.id) ? app.jointFor(s.station.id)!.outlook : s.level;
    final groups = [
      for (final l in RiskLevel.values.reversed)
        if ([for (final s in list) if (levelOf(s) == l) s] case final rows when rows.isNotEmpty) (l, rows),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(context.tr('High risk now', 'Risiko tinggi sekarang')),
      GroupCard(children: [
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                  data == null
                      ? context.tr('Not known. The river data did not load.', 'Tidak diketahui. Data sungai tidak dimuatkan.', '未知。河流数据未能载入。')
                      : context.tr('No stations at Alert or above.', 'Tiada stesen pada tahap Waspada atau lebih.'),
                  style: context.text.bodyLarge),
            ),
          ),
        for (final (g, (level, rows)) in groups.indexed) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Align(alignment: Alignment.centerLeft, child: Semantics(header: true, child: RiskBadge(level))),
          ),
          for (final (i, s) in rows.indexed)
            LinkRow(
              label: s.station.name,
              subtitle: data!.isForecastOnly(s.station.id) ? context.tr('Forecast', 'Ramalan', '预报') : null,
              last: i == rows.length - 1,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: s.station.id))),
            ),
          if (g < groups.length - 1) Divider(height: 1, color: context.colors.divider),
        ],
      ]),
    ]);
  }
}
