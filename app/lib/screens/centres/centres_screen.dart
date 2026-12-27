import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../choose_location_screen.dart';
import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../app/platform.dart';
import '../../widgets/app_map.dart';
import '../../widgets/choices.dart';
import '../home/station_detail_screen.dart';
import '../family/family_screen.dart';
import 'all_centres_screen.dart';
import 'headcount_screen.dart';
import 'route_screen.dart';
import '../../widgets/result_dialog.dart';

enum MapLayer { centres, rain, river }

enum ListSort { nearMe, highestRisk }

class CentresScreen extends StatefulWidget {
  const CentresScreen({super.key});

  @override
  State<CentresScreen> createState() => _CentresScreenState();
}

class _CentresScreenState extends State<CentresScreen> {
  static const radii = [5.0, 10.0, 30.0];
  double _radiusKm = 10;
  ListSort? _sort; // null until chosen
  MapLayer _layer = MapLayer.centres;
  String? _selected;

  String? _routeAskedFor;
  RoutePlan? _road;

  void _loadRoad(AppController app, EvacuationPoint p) {
    if (!p.locationChecked) return;
    final key = '${p.id}:${p.location.lat},${p.location.lon}@${app.userLocation.lat},${app.userLocation.lon}';
    if (_routeAskedFor == key) return;
    _routeAskedFor = key;
    _road = app.knownRoute(p);
    if (_road != null || app.deps.routes == null) return;
    app.routeTo(p).then((r) {
      if (mounted && _routeAskedFor == key) setState(() => _road = r.plan);
    });
  }

  static (String, Color, Color, IconData) centreStatus(BuildContext context, EvacuationPoint p) {
    if (!p.isOpen) return (context.tr('Not open', 'Belum dibuka'), const Color(0xFF4F5966), const Color(0xFFEEF0F2), Icons.block);
    if (p.isFull) return (context.tr('Full', 'Penuh'), const Color(0xFFA8221A), const Color(0xFFFBE3DF), Icons.group_off);
    return (context.tr('Open', 'Dibuka'), const Color(0xFF176B3A), const Color(0xFFE3F2E8), Icons.check_circle);
  }

  static List<String> _calloutLines(BuildContext context, AppController app, NearbyEvacuation c) {
    final p = c.point;
    final km = (app.knownRoute(p)?.distanceKm ?? c.distanceKm).toStringAsFixed(1);
    return [
      !p.isOpen
          ? context.tr('Not open · ${p.capacity} places', 'Belum dibuka · ${p.capacity} tempat', '未开放 · ${p.capacity} 个位置')
          : p.isFull
              ? context.tr('Full · ${p.capacity} places', 'Penuh · ${p.capacity} tempat', '已满 · ${p.capacity} 个位置')
              : context.tr('${p.spacesLeft} of ${p.capacity} places left', '${p.spacesLeft}/${p.capacity} tempat lagi', '剩 ${p.spacesLeft}/${p.capacity} 个位置'),
      context.tr('$km km away', '$km km', '$km 公里'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final hasLocation = app.locationIssue == null;
    final n = app.partySize;
    final sort = _sort ?? (hasLocation ? ListSort.nearMe : ListSort.highestRisk);
    final nearbyKm = hasLocation ? _radiusKm : double.infinity;
    final shortlist = app.centreShortlist;
    NearbyEvacuation? sel;
    for (final c in app.centres) {
      if (c.point.id == _selected) sel = c;
    }
    sel ??= shortlist.isEmpty ? null : shortlist.first.$1;
    final selectedId = sel?.point.id;
    // A centre picked from "See all" joins the map
    final onMap = [for (final p in shortlist) p.$1, if (sel != null && !shortlist.any((p) => p.$1.point.id == selectedId)) sel];

    if (sel != null) _loadRoad(app, sel.point);
    final road = sel != null && (_routeAskedFor?.startsWith('${sel.point.id}@') ?? false) ? _road : null;

    final pins = <MapPin>[];
    Widget? legend;
    switch (_layer) {
      case MapLayer.centres:
        for (final c in onMap) {
          if (!c.point.locationChecked) continue; // listed below, but no pin
          final st = centreStatus(context, c.point);
          final picked = c.point.id == selectedId;
          final callout = picked ? _calloutLines(context, app, c) : null;
          pins.add(MapPin(
            id: c.point.id,
            at: c.point.location,
            color: st.$2,
            icon: Icons.local_hospital,
            selected: picked,
            callout: callout,
            semantics: [c.point.name, st.$1, ...callout ?? ['${c.distanceKm.toStringAsFixed(1)} km']].join(', '),
          ));
        }
        legend = _Legend(title: context.tr('Relief centres', 'Pusat pemindahan'), rows: [
          (context.tr('Open', 'Dibuka'), const Color(0xFF176B3A), false),
          (context.tr('Full', 'Penuh'), const Color(0xFFA8221A), false),
          (context.tr('Not open', 'Belum dibuka'), const Color(0xFF4F5966), false),
        ]);
      case MapLayer.rain:
        for (final s in app.statuses) {
          if (s.station.location == null || s.rainfall == null || s.isStale) continue;
          if (distanceKm(app.userLocation, s.station.location!) > nearbyKm) continue;
          final heavy = (s.rainIntensity?.index ?? 0) >= RainIntensity.heavy.index;
          pins.add(MapPin(
            id: s.station.id,
            at: s.station.location!,
            color: _rainColor(s.rainIntensity),
            icon: Icons.water_drop,
            text: '${s.rainfall!.toStringAsFixed(1)} mm/h',
            selected: heavy,
            semantics: '${s.station.name}, ${s.rainfall!.toStringAsFixed(1)} mm/h, ${_rainName(context, s.rainIntensity)}',
          ));
        }
        legend = _Legend(title: context.tr('Rain now', 'Hujan kini'), rows: [
          (_rainName(context, RainIntensity.light), _rainColor(RainIntensity.light), true),
          (_rainName(context, RainIntensity.moderate), _rainColor(RainIntensity.moderate), true),
          (_rainName(context, RainIntensity.heavy), _rainColor(RainIntensity.heavy), true),
        ]);
      case MapLayer.river:
        for (final s in app.statuses) {
          if (s.station.location == null || s.station.thresholds == null) continue;
          if (distanceKm(app.userLocation, s.station.location!) > nearbyKm) continue;
          final f = app.forecastFor(s.station.id);
          final level = f?.predictedRisk ?? (s.isActionable ? s.level : null);
          pins.add(MapPin(
            id: s.station.id,
            at: s.station.location!,
            color: RiskStyle.of(level).color,
            icon: RiskStyle.of(level).icon,
            semantics: '${s.station.name}, ${context.levelName(level)} ${context.tr('in 3 hours', 'dalam 3 jam')}',
          ));
        }
        legend = _Legend(title: context.tr('In 3 hours', 'Dalam 3 jam'), rows: [
          for (final l in RiskLevel.values.reversed) (context.levelName(l), RiskStyle.of(l).color, false),
        ]);
    }

    return ListView(
      primary: false,
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        ScreenTitle(context.tr('Centres', 'Pusat')),
        if (app.locationIssue != null) ...[
          const SizedBox(height: kGap),
          const Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: LocationNotice()),
        ],
        const SizedBox(height: kGap),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: PillSegments<MapLayer>(
            semanticsLabel: context.tr('Map layer', 'Lapisan peta'),
            values: MapLayer.values,
            selected: _layer,
            label: (l) => switch (l) {
              MapLayer.centres => context.tr('Centres', 'Pusat'),
              MapLayer.rain => context.tr('Rain', 'Hujan'),
              MapLayer.river => context.tr('River', 'Sungai'),
            },
            onChanged: (l) => setState(() => _layer = l),
          ),
        ),
        const SizedBox(height: kGap),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppMap(
            // Refit the view when a "See all" centre is added
            key: ValueKey('$_layer-${onMap.length > shortlist.length ? selectedId : ''}'),
            you: app.userLocation,
            pins: pins,
            // Solid route when found, dotted until then. No line past the route limit.
            route: _layer == MapLayer.centres && sel != null && sel.point.locationChecked
                ? (road?.path ?? (sel.distanceKm > maxRouteKm ? null : [app.userLocation, sel.point.location]))
                : null,
            straightLine: road == null,
            youLabel: app.usingChosenPlace ? context.tr('Your chosen place', 'Tempat pilihan anda', '您选的地点') : context.tr('You are here', 'Anda di sini'),
            legend: legend,
            locationButton: true,
            onPinTap: (id) {
              if (_layer == MapLayer.centres) {
                setState(() => _selected = id);
              } else {
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: id)));
              }
            },
          ),
        ),
        if (_layer != MapLayer.centres) ...[
          const SizedBox(height: kGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: PillSegments<ListSort>(
              semanticsLabel: context.tr('Sort the list', 'Susun senarai', '列表排序'),
              values: ListSort.values,
              selected: sort,
              label: (v) => switch (v) {
                ListSort.nearMe => context.tr('Near me', 'Dekat saya', '离我最近'),
                ListSort.highestRisk => context.tr('Highest risk', 'Risiko tertinggi', '风险最高'),
              },
              onChanged: (v) => setState(() => _sort = v),
            ),
          ),
          if (hasLocation) ...[
            const SizedBox(height: kGap),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: Row(children: [
                Text(context.tr('Within', 'Dalam', '范围'), style: context.text.bodyLarge),
                const SizedBox(width: 12),
                Expanded(
                  child: ChoiceBoxes<double>(
                    keyPrefix: 'radius',
                    values: radii,
                    selected: {_radiusKm},
                    label: (v) => '${v.toStringAsFixed(0)} km',
                    onTap: (v) => setState(() => _radiusKm = v),
                  ),
                ),
              ]),
            ),
          ],
        ],
        if (_layer == MapLayer.centres) ...[
          if (sel != null) ...[
            const SizedBox(height: kGap),
            Padding(padding: const EdgeInsets.symmetric(horizontal: kMargin), child: _SelectedCentre(item: sel)),
          ],
          _Shortlist(
            picks: shortlist,
            selectedId: selectedId,
            onPick: (id) => setState(() => _selected = id),
            onSeeAll: () async {
              final id = await Navigator.of(context)
                  .push<String>(MaterialPageRoute(builder: (_) => AllCentresScreen(selectedId: selectedId)));
              if (id != null && mounted) setState(() => _selected = id);
            },
          ),
          const SizedBox(height: kGroupGap),
          GroupCard(children: [
            LinkRow(
              key: const ValueKey('open-family'),
              icon: Icons.family_restroom,
              label: context.tr('My family', 'Keluarga saya', '我的家人'),
              value: app.family == null ? null : '${app.family!.members.length}',
              last: true,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FamilyScreen())),
            ),
          ]),
        ],
        if (_layer == MapLayer.rain) ...[
          const SizedBox(height: kGap),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: _RainList(statuses: app.statuses, sort: sort, withinKm: hasLocation ? _radiusKm : null)),
        ],
        if (_layer == MapLayer.river) ...[
          const SizedBox(height: kGap),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: _RiverList(statuses: app.statuses, sort: sort, withinKm: hasLocation ? _radiusKm : null)),
        ],
        // One link for the whole page
        MoreInfo(switch (_layer) {
          MapLayer.centres => [
              context.tr(
                  'The list shows open centres within 30 km with room for all $n of you, so your family stays together. If none is that close, it looks up to 150 km. "Less crowded, safer" also weighs how full each centre is and the river near it. Places are held only after you tell the centre you are coming.',
                  'Senarai menunjukkan pusat dibuka dalam 30 km yang muat kesemua $n orang, supaya keluarga anda bersama. Jika tiada yang sedekat itu, ia mencari sehingga 150 km. "Kurang sesak, lebih selamat" juga mengambil kira kepadatan pusat dan sungai berhampiran. Tempat hanya ditahan selepas anda memberitahu pusat anda akan datang.',
                  '列表显示30公里内开放且能容纳您全部 $n 人的中心，让家人在一起。若附近没有，会搜索到150公里。“较不拥挤，更安全”还会考虑中心的拥挤程度和附近河流。告知中心您将前往后，位置才会保留。'),
              app.deps.liveData
                  ? context.tr('Relief centres come from the FloodReady list. A centre opens only when the district calls for it.',
                      'Pusat pemindahan daripada senarai FloodReady. Pusat dibuka hanya apabila diarahkan oleh daerah.', '疏散中心来自FloodReady名单。中心只在县府宣布时开放。')
                  : context.tr('These are sample relief centres.', 'Ini ialah pusat pemindahan contoh.', '这些是示例疏散中心。'),
              context.tr(
                  'A dotted line on the map is the straight distance. Show route gives the road route and steps. Centres over ${maxRouteKm.toStringAsFixed(0)} km away are too far for a route in the app.',
                  'Garis bertitik pada peta ialah jarak lurus. Tunjuk laluan memberi laluan jalan dan langkah. Pusat lebih ${maxRouteKm.toStringAsFixed(0)} km terlalu jauh untuk laluan dalam aplikasi.',
                  '地图上的虚线表示直线距离。“显示路线”会给出道路路线和步骤。超过 ${maxRouteKm.toStringAsFixed(0)} 公里的中心太远，应用不提供路线。'),
            ].join('\n\n'),
          MapLayer.rain => context.tr('Latest gauge readings. Tap a gauge for more, or drag a card right to save it.',
              'Bacaan tolok terkini. Ketik tolok untuk maklumat lanjut, atau seret kad ke kanan untuk menyimpannya.', '最新雨量读数。点击测站查看更多，或向右拖动卡片以保存。'),
          MapLayer.river => context.tr(
              '↑ the river rose, ↓ it fell by 5 cm or more in the last 3 hours (or the last hour if that is all we have). Tap a station for its JPS levels and forecast, or drag a card right to save it.',
              '↑ sungai naik, ↓ sungai turun 5 cm atau lebih dalam 3 jam lalu (atau sejam lalu jika itu sahaja yang ada). Ketik stesen untuk paras JPS dan ramalan, atau seret kad ke kanan untuk menyimpannya.',
              '↑ 河水上涨，↓ 河水下降，指过去3小时内变化5厘米或以上（若无3小时读数则用过去1小时）。点击测站查看 JPS 警戒线和预测，或向右拖动卡片以保存。'),
        }),
      ],
    );
  }

  static Color _rainColor(RainIntensity? r) => switch (r) {
        RainIntensity.veryHeavy => const Color(0xFF0B2E66),
        RainIntensity.heavy => const Color(0xFF1F4E9A),
        RainIntensity.moderate => const Color(0xFF3B7DD8),
        _ => const Color(0xFF5B8FC9),
      };

  static String _rainName(BuildContext context, RainIntensity? r) => switch (r) {
        RainIntensity.none => context.tr('No rain', 'Tiada hujan'),
        RainIntensity.light => context.tr('Light', 'Renyai'),
        RainIntensity.moderate => context.tr('Moderate', 'Sederhana'),
        RainIntensity.heavy => context.tr('Heavy', 'Lebat'),
        RainIntensity.veryHeavy => context.tr('Very heavy', 'Sangat lebat'),
        null => context.tr('No data', 'Tiada data'),
      };
}

class _Legend extends StatelessWidget {
  const _Legend({required this.title, required this.rows});
  final String title;
  final List<(String, Color, bool)> rows; // label, colour, round dot

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.95), borderRadius: BorderRadius.circular(kCardRadius)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF111418))),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: r.$2, borderRadius: BorderRadius.circular(r.$3 ? 6 : 3))),
                    const SizedBox(width: 8),
                    Text(r.$1, style: const TextStyle(fontSize: 14, color: Color(0xFF111418))),
                  ]),
                ),
            ]),
          ),
        ),
      );
}

class _Shortlist extends StatelessWidget {
  const _Shortlist({required this.picks, required this.selectedId, required this.onPick, required this.onSeeAll});
  final List<(NearbyEvacuation, CentrePick)> picks;
  final String? selectedId;
  final ValueChanged<String> onPick;
  final VoidCallback onSeeAll;

  String? _why(BuildContext context, CentrePick why) => switch (why) {
        CentrePick.nearestSafest => context.tr('Nearest and safest', 'Terdekat dan paling selamat', '最近也最安全'),
        CentrePick.nearest => context.tr('Nearest', 'Terdekat', '最近'),
        CentrePick.safer => context.tr('Less crowded, safer', 'Kurang sesak, lebih selamat', '较不拥挤，更安全'),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final n = app.partySize;
    final fits = picks.any((p) => p.$2 != CentrePick.filler);
    final all = app.centresInReach.length;
    return Column(key: const ValueKey('centre-shortlist'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        liveRegion: true,
        child: SectionHeader(
            key: const ValueKey('party-size'), context.tr('Room for $n ${n == 1 ? 'person' : 'people'}', 'Muat $n orang', '可容纳 $n 人')),
      ),
      GroupCard(children: [
        Container(
          constraints: const BoxConstraints(minHeight: 56),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.divider))),
          child: Row(children: [
            Expanded(child: Text(context.tr('People', 'Orang', '人数'), style: context.text.bodyLarge)),
            IconButton(
              key: const ValueKey('party-minus'),
              tooltip: context.tr('Fewer people', 'Kurang orang', '减少人数'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: n <= 1 ? null : () => app.setPartySize(n - 1),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 32),
              child: Text('$n', textAlign: TextAlign.center, style: context.text.titleLarge!.copyWith(fontFeatures: AppText.tabular)),
            ),
            IconButton(
              key: const ValueKey('party-plus'),
              tooltip: context.tr('More people', 'Lebih orang', '增加人数'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: n >= PublicReportsService.maxPeople ? null : () => app.setPartySize(n + 1),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ]),
        ),
        if (picks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(context.tr('No relief centres within 150 km.', 'Tiada pusat pemindahan dalam 150 km.', '150 公里内没有疏散中心。'),
                key: const ValueKey('shortlist-none'), style: context.text.bodyLarge),
          )
        else if (!fits)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
                context.tr('No open centre nearby has room for $n people together. Call the district office or 999.',
                    'Tiada pusat dibuka berdekatan yang muat $n orang bersama. Hubungi pejabat daerah atau 999.',
                    '附近没有开放的中心能同时容纳 $n 人。请联系县署或拨打999。'),
                key: const ValueKey('fit-none'),
                style: context.text.bodyLarge),
          ),
        for (final (item, why) in picks)
          CentreRow(
            item: item,
            selected: item.point.id == selectedId,
            last: false,
            why: _why(context, why),
            onTap: () => onPick(item.point.id),
          ),
        LinkRow(
          key: const ValueKey('centres-see-all'),
          label: context.tr('See all ($all)', 'Lihat semua ($all)', '查看全部（$all）'),
          last: true,
          onTap: onSeeAll,
        ),
      ]),
    ]);
  }
}

class _SelectedCentre extends StatelessWidget {
  const _SelectedCentre({required this.item});
  final NearbyEvacuation item;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = item.point;
    final muted = context.text.bodyLarge!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: context.text.titleLarge),
              Text(centreDistance(context, app, item, long: true), style: muted),
            ]),
          ),
          if (p.phone != null)
            IconButton(
              key: const ValueKey('centre-call'),
              tooltip: context.tr('Call the centre', 'Hubungi pusat', '致电中心'),
              color: context.colors.primary,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => app.deps.opener.open(phoneUri(p.phone!)),
              icon: const Icon(Icons.call),
            ),
        ]),
        const SizedBox(height: 12),
        if (p.isAvailable) ...[
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: p.capacity <= 0 ? 0 : (p.taken / p.capacity).clamp(0.0, 1.0),
                  minHeight: 8,
                  color: context.colors.primary,
                  backgroundColor: const Color(0xFFD5DAE0)),
            ),
          ),
          const SizedBox(height: 8),
          Text(
              [
                context.tr('${p.taken} of ${p.capacity} places taken', '${p.taken} daripada ${p.capacity} tempat diisi', '已占用 ${p.taken} / ${p.capacity} 个位置'),
                if (p.expected > 0) context.tr('${p.expected} on the way', '${p.expected} dalam perjalanan', '${p.expected} 人在路上'),
              ].join(', '),
              style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
        ] else ...[
          Align(alignment: Alignment.centerLeft, child: centreIssueBadge(context, p)),
          const SizedBox(height: 8),
          Text(
              p.isOpen
                  ? context.tr('No space left. Choose another centre.', 'Tiada ruang. Pilih pusat lain.')
                  : context.tr('Opens only if the district calls for it', 'Dibuka hanya jika diarahkan oleh daerah'),
              style: muted),
        ],
        if (!p.locationChecked) ...[
          const SizedBox(height: 8),
          Text(
            context.tr(
                'Location not checked yet, so it is not on the map and the app gives no route. Google Maps searches for it by name.',
                'Lokasi belum disemak, jadi ia tiada pada peta dan aplikasi tidak memberi laluan. Google Maps mencarinya mengikut nama.',
                '位置尚未核实，因此不在地图上，应用也不提供路线。Google地图会按名称搜索。'),
            key: const ValueKey('centre-unchecked'),
            style: context.text.bodyLarge,
          ),
        ],
        const SizedBox(height: 16),
        // Google Maps is on the route page, so it shows here only when there is no route
        if (p.locationChecked)
          FilledButton.icon(
            key: const ValueKey('centre-route'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: p))),
            icon: const Icon(Icons.directions),
            label: Text(context.tr('Show route', 'Tunjuk laluan', '显示路线')),
          )
        else
          FilledButton.icon(
            key: const ValueKey('centre-directions'),
            onPressed: () async {
              final host = dialogHost(context);
              final msg = context.tr('Could not open maps.', 'Peta tidak dapat dibuka.', '无法打开地图。');
              final ok = await app.deps.opener.open(app.directionsTo(p));
              if (!ok && host.mounted) await showProblem(host, msg);
            },
            icon: const Icon(Icons.open_in_new),
            label: Text(context.tr('Open in Google Maps', 'Buka dalam Google Maps', '在Google地图中打开')),
          ),
        const SizedBox(height: kGap),
        OutlinedButton(
          key: const ValueKey('centre-headcount'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HeadcountScreen(centre: p))),
          child: Text(app.headcount?.centreId == p.id && app.headcount!.isCurrent(DateTime.now())
              ? context.tr('Your headcount: ${app.headcount!.total} people', 'Kiraan anda: ${app.headcount!.total} orang', '您的登记：${app.headcount!.total} 人')
              : context.tr("Tell this centre we're coming", 'Beritahu pusat ini kami akan datang', '告知此中心我们正前往'), textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

/// Only "Full" and "Not open" get a label; an open centre is the normal case
Widget? centreIssueBadge(BuildContext context, EvacuationPoint p) {
  if (p.isAvailable) return null;
  final st = _CentresScreenState.centreStatus(context, p);
  return TagBadge(text: st.$1, color: st.$2, tint: st.$3, icon: st.$4);
}

/// Road distance and time once known, else straight distance or "too far".
String centreDistance(BuildContext context, AppController app, NearbyEvacuation item, {bool long = false}) {
  if (!item.point.locationChecked) {
    return context.tr('Location not checked yet', 'Lokasi belum disemak', '位置尚未核实');
  }
  final road = app.knownRoute(item.point);
  if (road != null) {
    return context.tr('${road.distanceKm.toStringAsFixed(1)} km, ${road.durationMin} min drive',
        '${road.distanceKm.toStringAsFixed(1)} km, ${road.durationMin} min memandu', '${road.distanceKm.toStringAsFixed(1)} 公里，车程 ${road.durationMin} 分钟');
  }
  return distanceWithoutRoute(context, item.distanceKm, long: long);
}

String distanceWithoutRoute(BuildContext context, double distance, {bool long = false}) {
  final km = distance.toStringAsFixed(1);
  if (distance > maxRouteKm) {
    return long
        ? context.tr('$km km away, too far for a route', '$km km, terlalu jauh untuk laluan', '距离 $km 公里，太远，无法提供路线')
        : context.tr('$km km, too far', '$km km, terlalu jauh', '$km 公里，太远');
  }
  return context.tr('$km km away', '$km km dari anda', '距离 $km 公里');
}

class CentreRow extends StatelessWidget {
  const CentreRow({super.key, required this.item, required this.selected, required this.last, required this.onTap, this.why});
  final NearbyEvacuation item;
  final bool selected;
  final bool last;
  final VoidCallback onTap;

  /// Why it is suggested, such as "Nearest"
  final String? why;

  @override
  Widget build(BuildContext context) {
    final issue = centreIssueBadge(context, item.point);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('centre-${item.point.id}'),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: context.colors.divider))),
          child: Row(children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: selected ? context.colors.primary : const Color(0xFF6B7683)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.point.name, style: context.text.bodyLarge!.copyWith(fontWeight: selected ? FontWeight.w600 : null)),
                Text([centreDistance(context, AppScope.of(context), item), ?why].join('\n'),
                    style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
                // Under the name, so large text never pushes it off
                if (issue != null) Padding(padding: const EdgeInsets.only(top: 4), child: issue),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Stations with no distance are all shown.
List<StationStatus> _pick(List<StationStatus> all, ListSort sort, double? withinKm, ListMode mode) =>
    const StationListService().apply(all,
        mode: mode, sortBy: sort == ListSort.nearMe ? SortBy.nearest : SortBy.highestRisk, withinKm: withinKm);

Future<void> toggleSaved(BuildContext context, String stationId) async {
  final app = AppScope.of(context);
  final host = dialogHost(context);
  final limit = context.tr('You can save up to ${FollowedAreasService.maxAreas} areas. Remove one first.',
      'Anda boleh simpan sehingga ${FollowedAreasService.maxAreas} kawasan. Buang satu dahulu.',
      '最多只能保存 ${FollowedAreasService.maxAreas} 个地区，请先移除一个。');
  final gone = context.tr('This station no longer exists.', 'Stesen ini tiada lagi.', '此测站已不存在。');
  // The star fills or empties, so success needs no pop-up
  if (app.isSaved(stationId)) {
    await app.unfollow(stationId);
    return;
  }
  final error = await app.follow(stationId);
  if (error != null && host.mounted) await showProblem(host, error == FollowError.limit ? limit : gone);
}

class _ListHeader extends StatelessWidget {
  const _ListHeader({required this.title, required this.order});
  final String title;
  final String order;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
            ),
          ),
          const SizedBox(width: 8),
          Text(order, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
        ]),
      );
}

class _RainList extends StatelessWidget {
  const _RainList({required this.statuses, required this.sort, required this.withinKm});
  final List<StationStatus> statuses;
  final ListSort sort;
  final double? withinKm;

  @override
  Widget build(BuildContext context) {
    final list = _pick([for (final s in statuses) if (s.rainfall != null) s], sort, withinKm, ListMode.rainfall);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ListHeader(
        title: context.tr('Rainfall now', 'Hujan kini', '当前雨量'),
        order: sort == ListSort.nearMe
            ? context.tr('Nearest first', 'Paling dekat dahulu', '由近到远')
            : context.tr('Heaviest first', 'Paling lebat dahulu', '雨量最大优先'),
      ),
      if (list.isEmpty) AppCard(child: _NoneNear(withinKm: withinKm)),
      for (var i = 0; i < list.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        StationTelemetryCard(
          status: list[i],
          value: '${list[i].rainfall!.toStringAsFixed(1)} mm/h',
          pill: StatusPill(
            text: _CentresScreenState._rainName(context, list[i].rainIntensity),
            color: const Color(0xFF1F4E9A),
            tint: const Color(0xFFE6EFFB),
            icon: Icons.water_drop,
            iconColor: _CentresScreenState._rainColor(list[i].rainIntensity),
            fontSize: 13,
          ),
        ),
      ],
    ]);
  }
}

class _RiverList extends StatelessWidget {
  const _RiverList({required this.statuses, required this.sort, required this.withinKm});
  final List<StationStatus> statuses;
  final ListSort sort;
  final double? withinKm;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = _pick([for (final s in statuses) if (s.station.thresholds != null) s], sort, withinKm, ListMode.riverLevel);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ListHeader(
        title: context.tr('River levels now', 'Paras sungai kini', '当前河流水位'),
        order: sort == ListSort.nearMe
            ? context.tr('Nearest first', 'Paling dekat dahulu', '由近到远')
            : context.tr('Highest risk first', 'Risiko tertinggi dahulu', '风险最高优先'),
      ),
      if (list.isEmpty) AppCard(child: _NoneNear(withinKm: withinKm)),
      for (var i = 0; i < list.length; i++)
        Builder(builder: (context) {
          final s = list[i];
          final change = app.riverChangeFor(s);
          final arrow = change == null ? '' : (change > 0 ? ' ↑' : ' ↓');
          final st = RiskStyle.of(s.isActionable ? s.level : null);
          return Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: StationTelemetryCard(
              status: s,
              value: s.riverLevel == null ? '—' : '${metres(s.riverLevel!).replaceAll(' ', ' ')}$arrow',
              pill: StatusPill(
                text: s.isActionable ? context.levelName(s.level) : (dataIssueLabel(context, s) ?? context.levelName(null)),
                color: st.onTint,
                tint: st.tint,
                icon: st.icon,
                fontSize: 13,
              ),
            ),
          );
        }),
    ]);
  }
}

class _NoneNear extends StatelessWidget {
  const _NoneNear({required this.withinKm});
  final double? withinKm;
  @override
  Widget build(BuildContext context) => Text(
      withinKm == null
          ? context.tr('No stations.', 'Tiada stesen.', '没有测站。')
          : context.tr('No stations within ${withinKm!.toStringAsFixed(0)} km. Choose a bigger distance.',
              'Tiada stesen dalam ${withinKm!.toStringAsFixed(0)} km. Pilih jarak yang lebih jauh.',
              '${withinKm!.toStringAsFixed(0)} 公里内没有测站，请选择更大的范围。'),
      style: context.text.bodyLarge);
}

/// Drag right past 45% or tap Save to save the station.
class StationTelemetryCard extends StatefulWidget {
  const StationTelemetryCard({super.key, required this.status, required this.value, required this.pill});
  final StationStatus status;

  final String value;
  final Widget pill;

  @override
  State<StationTelemetryCard> createState() => _StationTelemetryCardState();
}

class _StationTelemetryCardState extends State<StationTelemetryCard> with SingleTickerProviderStateMixin {
  static const double _drawer = 96;

  late final AnimationController _offset = AnimationController(vsync: this, lowerBound: 0, upperBound: 10000, value: 0);
  double _width = 1;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _moveTo(double px) {
    if (MediaQuery.of(context).disableAnimations) {
      _offset.value = px;
    } else {
      _offset.animateTo(px, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  Future<void> _toggle() async {
    _moveTo(0);
    await toggleSaved(context, widget.status.station.id);
  }

  void _dragUpdate(DragUpdateDetails d) {
    // Only a drag to the right opens it
    if (_offset.value == 0 && d.delta.dx <= 0) return;
    _offset.value = (_offset.value + d.delta.dx).clamp(0.0, _width);
  }

  void _dragEnd(DragEndDetails d) {
    final x = _offset.value;
    if (x >= _width * 0.45) {
      _toggle();
    } else if (x >= _drawer / 2 && (d.primaryVelocity ?? 0) >= 0) {
      _moveTo(_drawer);
    } else {
      _moveTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    final s = widget.status;
    final saved = app.isSaved(s.station.id);
    final distance = s.distanceKm == null ? null : '${s.distanceKm!.toStringAsFixed(1)} km';
    final action = saved ? context.tr('Remove', 'Buang', '移除') : context.tr('Save', 'Simpan', '保存');
    final actionColor = saved ? const Color(0xFFDC2626) : const Color(0xFFD97706);
    void open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: s.station.id)));

    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth;
      return ClipRRect(
        borderRadius: BorderRadius.circular(kCardRadius),
        child: AnimatedBuilder(
          animation: _offset,
          builder: (context, _) {
            final x = _offset.value;
            final isOpen = x > 0;
            return Stack(children: [
              if (isOpen)
                Positioned.fill(
                  child: Container(
                    color: actionColor,
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      key: ValueKey('swipe-action-${s.station.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggle,
                      child: SizedBox(
                        width: x < _drawer ? _drawer : x,
                        height: double.infinity,
                        child: Center(
                          child: Text(action,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(x, 0),
                child: GestureDetector(
                  key: ValueKey('station-card-${s.station.id}'),
                  onHorizontalDragUpdate: _dragUpdate,
                  onHorizontalDragEnd: _dragEnd,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: [
                      s.station.name,
                      ?distance,
                      widget.value.replaceAll(' ', ' '),
                      updatedSince(context, s),
                    ].join(', '),
                    hint: context.tr('Open station details', 'Buka butiran stesen', '打开测站详情'),
                    child: Material(
                      color: c.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(kCardRadius),
                        side: c.cardBorder == null ? BorderSide.none : BorderSide(color: c.cardBorder!, width: 1.5),
                      ),
                      child: InkWell(
                        // A tap closes the open drawer instead of opening the page
                        onTap: isOpen ? () => _moveTo(0) : open,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            ExcludeSemantics(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Expanded(
                                    child: Text(s.station.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: c.text)),
                                  ),
                                  if (distance != null) ...[
                                    const SizedBox(width: 8),
                                    Text(distance,
                                        style: TextStyle(
                                            fontSize: 12, fontWeight: FontWeight.w500, color: c.textMuted, fontFeatures: AppText.tabular)),
                                  ],
                                ]),
                              ),
                            ),
                            Row(children: [
                              Expanded(
                                child: ExcludeSemantics(
                                  child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                                    Text(widget.value,
                                        style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: AppText.tabular,
                                          color: s.freshness == Freshness.stale ? const Color(0xFF475569) : c.text,
                                        )),
                                    widget.pill,
                                  ]),
                                ),
                              ),
                              IgnorePointer(
                                ignoring: isOpen,
                                child: Opacity(
                                  opacity: isOpen ? 0 : 1,
                                  child: Semantics(
                                    button: true,
                                    selected: saved,
                                    label: saved
                                        ? context.tr('Remove ${s.station.name} from my areas', 'Buang ${s.station.name} dari kawasan saya',
                                            '从我的地区移除${s.station.name}')
                                        : context.tr('Save ${s.station.name} to my areas', 'Simpan ${s.station.name} ke kawasan saya',
                                            '将${s.station.name}保存到我的地区'),
                                    excludeSemantics: true,
                                    child: IconButton(
                                      key: ValueKey('star-${s.station.id}'),
                                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                      onPressed: () => toggleSaved(context, s.station.id),
                                      icon: Icon(saved ? Icons.star : Icons.star_border,
                                          color: saved ? const Color(0xFFB07A00) : c.textMuted),
                                    ),
                                  ),
                                ),
                              ),
                              const ExcludeSemantics(child: Icon(Icons.chevron_right, color: AppColors.chevron, size: 22)),
                            ]),
                            ExcludeSemantics(child: SourceLine(s, maxLines: 1)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
    });
  }
}

/// Says what distances are measured from when the phone's location is unavailable.
class LocationNotice extends StatelessWidget {
  const LocationNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final why = switch (app.locationIssue) {
      LocationIssue.serviceOff => context.tr('Location is turned off on this phone.', 'Lokasi dimatikan pada telefon ini.', '此手机的定位已关闭。'),
      LocationIssue.denied => context.tr('Location permission was not given.', 'Kebenaran lokasi tidak diberi.', '未授予定位权限。'),
      LocationIssue.deniedForever => context.tr('Location is blocked for this app.', 'Lokasi disekat untuk aplikasi ini.', '此应用的定位已被阻止。'),
      LocationIssue.off => context.tr('You chose not to use your location.', 'Anda memilih untuk tidak menggunakan lokasi.', '您选择不使用位置。'),
      _ => context.tr('Your location could not be found.', 'Lokasi anda tidak dapat dikesan.', '无法取得您的位置。'),
    };
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.location_off, color: context.colors.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$why ${app.areas.isEmpty ? context.tr('Distances use a default point.', 'Jarak menggunakan titik lalai.', '距离以默认地点计算。') : context.tr('Distances use your first saved area.', 'Jarak menggunakan kawasan simpanan pertama anda.', '距离以您的第一个已存地区计算。')}',
              style: context.text.bodyLarge,
            ),
          ),
        ]),
        const SizedBox(height: 12),
        FilledButton.tonal(
          key: const ValueKey('location-retry'),
          // Opens app permissions or the phone's Location page, then checks again on return
          onPressed: switch (app.locationIssue) {
            LocationIssue.deniedForever || LocationIssue.serviceOff => app.deps.location.openSettings,
            _ => app.retryLocation,
          },
          child: Text(switch (app.locationIssue) {
            LocationIssue.deniedForever => context.tr('Open settings', 'Buka tetapan', '打开设置'),
            LocationIssue.serviceOff => context.tr('Turn on location', 'Hidupkan lokasi', '开启定位'),
            _ => context.tr('Use my location', 'Guna lokasi saya', '使用我的位置'),
          }),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('location-choose-map'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChooseLocationScreen())),
          icon: const Icon(Icons.place_outlined),
          label: Text(context.tr('Choose a place on the map', 'Pilih tempat pada peta', '在地图上选择地点')),
        ),
      ]),
    );
  }
}
