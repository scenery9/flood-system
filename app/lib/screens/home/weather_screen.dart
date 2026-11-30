import 'dart:math' as math;

import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/platform.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// MET Malaysia's rain radar pictures (flat images: map, colour key and time are in the picture).
///
/// Where a place falls on each picture was measured by hand from known places (Kuala Lumpur, Johor's
/// tip, Kudat, Singapore, Kota Kinabalu, Tawau), so it is only about 10-25 km right: good enough
/// to centre the view, not to pin a spot.
enum RadarRegion {
  malaysia(
    'radar_malaysia',
    'pencerapan/radar-malaysia/',
    Size(1352, 570),
    Rect.fromLTRB(0, 0, 1100, 570),
    Offset(337, 413),
    1.37,
    104.28,
    45.7,
    52.3,
  ),
  peninsular(
    'radar_peninsular',
    'pencerapan/radar-semenanjung/',
    Size(826, 640),
    Rect.fromLTRB(0, 0, 570, 640),
    Offset(288, 360),
    3.14,
    101.69,
    61.4,
    57.6,
  ),
  east(
    'radar_east',
    'pencerapan/radar-sabah-and-sarawak/',
    Size(1113, 650),
    Rect.fromLTRB(0, 0, 830, 650),
    Offset(577, 129),
    7.03,
    116.74,
    60.2,
    62.8,
  ),

  /// All of Malaysia: radar now, then MET's forecast (SWIRLS nowcast) for the next ~3 hours, 24 frames.
  // shortcut: plays as MET made it (about 8 MB, no pause); add frame controls if users need to study it.
  nowcast(
    'swirl-latest',
    'pencerapan/nowcasting/',
    Size(1801, 783),
    Rect.fromLTRB(0, 40, 1801, 655),
    Offset(395, 580),
    1.29,
    103.85,
    90,
    93,
  );

  const RadarRegion(this.file, this.page, this.size, this.map, this.anchor, this.lat0, this.lon0, this.pxPerLon, this.pxPerLat);
  final String file;
  final String page;

  /// Picture size in pixels, and the part that is map (not the title or colour key).
  final Size size;
  final Rect map;

  /// [anchor] is where ([lat0], [lon0]) is on the picture; pixels per degree around it.
  final Offset anchor;
  final double lat0, lon0, pxPerLon, pxPerLat;

  /// Where [p] is on the picture; null when it is off the map.
  Offset? pixelOf(GeoPoint p) {
    final o = anchor + Offset((p.lon - lon0) * pxPerLon, -(p.lat - lat0) * pxPerLat);
    return map.contains(o) ? o : null;
  }
}

/// Opens on the user's side of Malaysia; all of Malaysia when the real location is unknown.
RadarRegion radarRegionFor(LocationFix? fix) {
  if (fix == null || fix.issue != null) return RadarRegion.malaysia;
  // Peninsula ends near 104.6°E, Sarawak starts near 109.6°E.
  return fix.point.lon > 107 ? RadarRegion.east : RadarRegion.peninsular;
}

/// Weather: MET Malaysia's rain radar now (by region) or for the next 3 hours; pinch to zoom.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  RadarRegion? _region;
  bool _nowcast = false;
  // MET overwrites the same file; a new query string skips the image cache on refresh.
  int _stamp = DateTime.now().millisecondsSinceEpoch;
  TransformationController? _view;
  Object? _viewFor;

  @override
  void dispose() {
    _view?.dispose();
    super.dispose();
  }

  /// Opening view: the picture fills the (tall) frame, zoomed so its height fits, centred on the
  /// user (or the map's middle when the user is unknown or off this picture). Kept on Refresh.
  TransformationController _openingView(RadarRegion r, Size box, Offset centre, double scale) {
    if (_viewFor == (r, box)) return _view!;
    final t = Offset(
      (box.width / 2 - centre.dx * scale).clamp(box.width - r.size.width * scale, 0.0),
      (box.height / 2 - centre.dy * scale).clamp(box.height - r.size.height * scale, 0.0),
    );
    _view?.dispose();
    _viewFor = (r, box);
    return _view = TransformationController(Matrix4.translationValues(t.dx, t.dy, 0));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    final region = _region ??= radarRegionFor(app.location);
    final shown = _nowcast ? RadarRegion.nowcast : region;
    final name = switch (shown) {
      RadarRegion.malaysia || RadarRegion.nowcast => context.tr('Malaysia', 'Malaysia', '马来西亚'),
      RadarRegion.peninsular => context.tr('Peninsular', 'Semenanjung', '半岛'),
      RadarRegion.east => context.tr('Sabah & Sarawak', 'Sabah & Sarawak', '沙巴和砂拉越'),
    };
    void openMet() => app.deps.opener.open(Uri.parse('https://www.met.gov.my/${shown.page}'));
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Weather', 'Cuaca', '天气')),
        actions: [
          IconButton(
            key: const ValueKey('radar-refresh'),
            tooltip: context.tr('Refresh', 'Muat semula', '刷新'),
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _stamp = DateTime.now().millisecondsSinceEpoch),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
              child: SegmentedButton<bool>(
                key: const ValueKey('radar-mode'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(context.tr('Now', 'Sekarang', '现在'))),
                  ButtonSegment(value: true, label: Text(context.tr('Next 3 hours', '3 jam akan datang', '未来3小时'))),
                ],
                selected: {_nowcast},
                onSelectionChanged: (s) => setState(() => _nowcast = s.first),
              ),
            ),
            if (!_nowcast)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
                child: SegmentedButton<RadarRegion>(
                  key: const ValueKey('radar-region'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: RadarRegion.malaysia, label: Text(context.tr('All', 'Semua', '全部'))),
                    ButtonSegment(value: RadarRegion.peninsular, label: Text(context.tr('Peninsular', 'Semenanjung', '半岛'))),
                    ButtonSegment(value: RadarRegion.east, label: Text(context.tr('Sabah & Sarawak', 'Sabah & Sarawak', '沙巴和砂拉越'))),
                  ],
                  selected: {region},
                  onSelectionChanged: (s) => setState(() => _region = s.first),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final size = box.biggest;
                    // Cover: the landscape picture fills the tall frame (its full height shows).
                    final scale = math.max(size.width / shown.size.width, size.height / shown.size.height);
                    final fix = app.location;
                    final centre = (fix == null || fix.issue != null ? null : shown.pixelOf(fix.point)) ?? shown.map.center;
                    // Spinner and error sit at the opening view's centre, not the picture's.
                    Widget atView(Widget w) => Align(
                          alignment: FractionalOffset(centre.dx / shown.size.width, centre.dy / shown.size.height),
                          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: size.width), child: w),
                        );
                    return InteractiveViewer(
                      key: ValueKey(shown),
                      transformationController: _openingView(shown, size, centre, scale),
                      constrained: false,
                      minScale: math.min(size.width / shown.size.width, size.height / shown.size.height) / scale, // whole picture
                      maxScale: 6,
                      child: SizedBox(
                        width: shown.size.width * scale,
                        height: shown.size.height * scale,
                        child: Semantics(
                          image: true,
                          label: _nowcast
                              ? context.tr(
                                  'Rain radar now and forecast for the next 3 hours, Malaysia, from MET Malaysia',
                                  'Radar hujan sekarang dan ramalan 3 jam akan datang, Malaysia, daripada MET Malaysia',
                                  '雨量雷达现况及未来3小时预报，马来西亚，来自马来西亚气象局',
                                )
                              : context.tr(
                                  'Rain radar map, $name, from MET Malaysia',
                                  'Peta radar hujan, $name, daripada MET Malaysia',
                                  '雨量雷达图，$name，来自马来西亚气象局',
                                ),
                          child: Image.network(
                            'https://www.met.gov.my/data/${shown.file}.gif?t=$_stamp',
                            key: ValueKey('radar-${shown.name}'),
                            fit: BoxFit.fill,
                            gaplessPlayback: true, // keep the old picture on screen while refreshing
                            loadingBuilder: (_, child, p) => p == null ? child : atView(const CircularProgressIndicator()),
                            errorBuilder: (_, _, _) => atView(
                              Padding(
                                key: const ValueKey('radar-error'),
                                padding: const EdgeInsets.all(kMargin),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.cloud_off_outlined, size: 40, color: c.textMuted),
                                    const SizedBox(height: 8),
                                    Text(
                                      context.tr(
                                        'Radar not available. Check your internet, or open the MET Malaysia website.',
                                        'Radar tidak tersedia. Semak internet anda, atau buka laman web MET Malaysia.',
                                        '雷达图无法显示。请检查网络，或打开马来西亚气象局网站。',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: context.text.bodyMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    OutlinedButton(
                                      key: const ValueKey('radar-open-met'),
                                      onPressed: openMet,
                                      child: Text(context.tr('Open MET Malaysia', 'Buka MET Malaysia', '打开马来西亚气象局')),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 12),
              child: Text(
                _nowcast
                    ? context.tr(
                        'MET Malaysia radar now ("Observed"), then its forecast of where rain moves in the next 3 hours ("Nowcast"). The time is at the top. Uses about 8 MB of data. Pinch to zoom.',
                        'Radar MET Malaysia sekarang ("Observed"), kemudian ramalan pergerakan hujan 3 jam akan datang ("Nowcast"). Masa di bahagian atas. Guna kira-kira 8 MB data. Cubit untuk zum.',
                        '马来西亚气象局雷达现况（"Observed"），然后是未来3小时降雨移动预报（"Nowcast"）。时间在图片上方。约使用 8 MB 流量。双指缩放。',
                      )
                    : context.tr(
                        'Rain radar from MET Malaysia. The time and colour key are on the picture (green = light rain, red = heavy). Pinch out to see the whole picture and key.',
                        'Radar hujan daripada MET Malaysia. Masa dan petunjuk warna ada pada gambar (hijau = hujan renyai, merah = lebat). Cubit keluar untuk lihat seluruh gambar dan petunjuk.',
                        '雨量雷达图来自马来西亚气象局。时间和颜色说明在图上（绿色=小雨，红色=大雨）。双指缩小可查看整张图和颜色说明。',
                      ),
                style: context.text.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
