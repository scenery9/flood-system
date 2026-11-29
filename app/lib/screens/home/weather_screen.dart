import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/platform.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// MET Malaysia's three rain radar pictures (flat images: map, colour key and time are in the picture).
enum RadarRegion {
  malaysia('radar_malaysia', 'pencerapan/radar-malaysia/'),
  peninsular('radar_peninsular', 'pencerapan/radar-semenanjung/'),
  east('radar_east', 'pencerapan/radar-sabah-and-sarawak/');

  const RadarRegion(this.file, this.page);
  final String file;
  final String page;
}

/// Opens on the user's side of Malaysia; all of Malaysia when the real location is unknown.
RadarRegion radarRegionFor(LocationFix? fix) {
  if (fix == null || fix.issue != null) return RadarRegion.malaysia;
  // Peninsula ends near 104.6°E, Sarawak starts near 109.6°E.
  return fix.point.lon > 107 ? RadarRegion.east : RadarRegion.peninsular;
}

/// Weather: MET Malaysia's latest rain radar, pinch to zoom, switch region.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  RadarRegion? _region;
  // MET overwrites the same file; a new query string skips the image cache on refresh.
  int _stamp = DateTime.now().millisecondsSinceEpoch;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    final region = _region ??= radarRegionFor(app.location);
    final name = switch (region) {
      RadarRegion.malaysia => context.tr('Malaysia', 'Malaysia', '马来西亚'),
      RadarRegion.peninsular => context.tr('Peninsular', 'Semenanjung', '半岛'),
      RadarRegion.east => context.tr('Sabah & Sarawak', 'Sabah & Sarawak', '沙巴和砂拉越'),
    };
    void openMet() => app.deps.opener.open(Uri.parse('https://www.met.gov.my/${region.page}'));
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Weather', 'Cuaca', '天气')), actions: [
        IconButton(
          key: const ValueKey('radar-refresh'),
          tooltip: context.tr('Refresh', 'Muat semula', '刷新'),
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(() => _stamp = DateTime.now().millisecondsSinceEpoch),
        ),
      ]),
      body: SafeArea(
        top: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 8),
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
          Expanded(
            child: ClipRect(
              child: InteractiveViewer(
                key: ValueKey(region), // fresh zoom for each region
                maxScale: 6,
                child: Center(
                  child: Semantics(
                    image: true,
                    label: context.tr('Rain radar map, $name, from MET Malaysia', 'Peta radar hujan, $name, daripada MET Malaysia',
                        '雨量雷达图，$name，来自马来西亚气象局'),
                    child: Image.network(
                      'https://www.met.gov.my/data/${region.file}.gif?t=$_stamp',
                      key: ValueKey('radar-${region.name}'),
                      fit: BoxFit.contain,
                      gaplessPlayback: true, // keep the old picture on screen while refreshing
                      loadingBuilder: (_, child, p) => p == null ? child : const CircularProgressIndicator(),
                      errorBuilder: (_, _, _) => Padding(
                        key: const ValueKey('radar-error'),
                        padding: const EdgeInsets.all(kMargin),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.cloud_off_outlined, size: 40, color: c.textMuted),
                          const SizedBox(height: 8),
                          Text(
                              context.tr('Radar not available. Check your internet, or open the MET Malaysia website.',
                                  'Radar tidak tersedia. Semak internet anda, atau buka laman web MET Malaysia.',
                                  '雷达图无法显示。请检查网络，或打开马来西亚气象局网站。'),
                              textAlign: TextAlign.center,
                              style: context.text.bodyMedium),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            key: const ValueKey('radar-open-met'),
                            onPressed: openMet,
                            child: Text(context.tr('Open MET Malaysia', 'Buka MET Malaysia', '打开马来西亚气象局')),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 12),
            child: Text(
                context.tr(
                    'Rain radar from MET Malaysia. The time and colour key are on the picture (green = light rain, red = heavy). Pinch to zoom.',
                    'Radar hujan daripada MET Malaysia. Masa dan petunjuk warna ada pada gambar (hijau = hujan renyai, merah = lebat). Cubit untuk zum.',
                    '雨量雷达图来自马来西亚气象局。时间和颜色说明在图上（绿色=小雨，红色=大雨）。双指缩放。'),
                style: context.text.bodyMedium),
          ),
        ]),
      ),
    );
  }
}
