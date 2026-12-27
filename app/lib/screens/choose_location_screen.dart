import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/platform.dart';
import '../theme/app_theme.dart';
import '../widgets/app_map.dart';
import '../widgets/common.dart';
import '../widgets/result_dialog.dart';

/// Lets the user pick a place on the map to use instead of GPS, or switch back to GPS.
class ChooseLocationScreen extends StatefulWidget {
  const ChooseLocationScreen({super.key});

  @override
  State<ChooseLocationScreen> createState() => _ChooseLocationScreenState();
}

class _ChooseLocationScreenState extends State<ChooseLocationScreen> {
  GeoPoint? _pin;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    _pin = app.usingChosenPlace ? app.userLocation : null;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    await action();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final near = _pin == null ? null : app.placeNear(_pin!);
    final saved = app.locationChoice.chosen;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Your location', 'Lokasi anda', '您的位置'))),
      body: SafeArea(
        top: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: AppMap(
              you: app.userLocation,
              showYou: app.usingGps,
              youLabel: context.tr('You are here', 'Anda di sini'),
              height: double.infinity,
              pins: [
                if (_pin != null)
                  MapPin(
                    id: 'chosen-pin',
                    at: _pin!,
                    color: context.colors.primary,
                    icon: Icons.place,
                    selected: true,
                    semantics: context.tr('Chosen place', 'Tempat dipilih', '已选地点'),
                  ),
              ],
              onMapTap: _busy ? null : (p) => setState(() => _pin = p),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, kGap),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(locationSourceText(context, app), key: const ValueKey('choose-now'), style: context.text.bodyMedium),
              const SizedBox(height: 4),
              Text(
                  _pin == null
                      ? context.tr('Tap the map to choose a place.', 'Tekan pada peta untuk memilih tempat.', '在地图上点选一个地点。')
                      : near == null
                          ? context.tr('Place chosen.', 'Tempat dipilih.', '已选择地点。')
                          : context.tr('Near $near', 'Berhampiran $near', '靠近$near'),
                  key: const ValueKey('choose-place'),
                  style: context.text.bodyLarge),
              const SizedBox(height: kGap),
              FilledButton(
                key: const ValueKey('choose-use'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _pin == null || _busy ? null : () => _run(() => app.choosePlace(_pin!)),
                child: Text(context.tr('Use this place', 'Guna tempat ini', '使用此地点')),
              ),
              if (!app.usingGps) ...[
                const SizedBox(height: kGap),
                OutlinedButton.icon(
                  key: const ValueKey('choose-gps'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _busy ? null : () => _run(() => app.setLocationAutomatic(true)),
                  icon: const Icon(Icons.my_location),
                  label: Text(context.tr("Use my phone's location", 'Guna lokasi telefon saya', '使用手机定位')),
                ),
              ],
              if (!app.usingChosenPlace && saved != null && _pin == null) ...[
                const SizedBox(height: kGap),
                TextButton(
                  key: const ValueKey('choose-last'),
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => setState(() => _pin = saved),
                  child: Text(context.tr('Show the place I chose before', 'Tunjuk tempat yang saya pilih dahulu', '显示我之前选的地点')),
                ),
              ],
              MoreInfo(context.tr(
                  'A chosen place is used for the forecast, nearby stations, alerts and as the start of routes. Headcounts, family check-ins and SOS texts still use your phone\'s real location.',
                  'Tempat dipilih digunakan untuk ramalan, stesen berdekatan, amaran dan sebagai permulaan laluan. Kiraan, daftar keluarga dan SMS SOS masih menggunakan lokasi sebenar telefon anda.',
                  '所选地点用于预测、附近测站、警报以及路线起点。人数登记、家人报到和 SOS 短信仍使用手机的真实位置。')),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Which location the app is using right now, in plain words.
String locationSourceText(BuildContext context, AppController app) {
  final near = app.location == null ? null : app.placeNear(app.userLocation);
  final at = near == null ? '' : context.tr(', near $near', ', berhampiran $near', '，靠近$near');
  if (app.usingGps) return context.tr("Using your phone's location$at", 'Menggunakan lokasi telefon anda$at', '正在使用手机定位$at');
  if (app.usingChosenPlace) return context.tr('Using the place you chose$at', 'Menggunakan tempat yang anda pilih$at', '正在使用您选的地点$at');
  final where = app.areas.isEmpty
      ? context.tr('a default area', 'kawasan lalai', '默认地区')
      : context.tr('your first saved area', 'kawasan simpanan pertama anda', '您的第一个已存地区');
  if (app.locationIssue == LocationIssue.off) {
    return context.tr('Location is off. Using $where$at', 'Lokasi dimatikan. Menggunakan $where$at', '定位已关闭，正在使用$where$at');
  }
  return context.tr('Phone location not available. Using $where$at', 'Lokasi telefon tidak tersedia. Menggunakan $where$at',
      '无法取得手机定位，正在使用$where$at');
}

/// Location icon that opens a pop-up with the location in use and a way to change it.
class LocationButton extends StatelessWidget {
  const LocationButton({super.key, this.onMap = false});

  /// Draws a white round backing so the icon stands out on map tiles
  final bool onMap;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.location == null) return const SizedBox.shrink();
    final c = context.colors;
    final icon = app.usingGps ? Icons.my_location : (app.usingChosenPlace ? Icons.place : Icons.location_off_outlined);
    return IconButton(
      key: ValueKey(onMap ? 'map-location' : 'home-location'),
      tooltip: context.tr('Your location', 'Lokasi anda', '您的位置'),
      style: onMap
          ? IconButton.styleFrom(backgroundColor: Colors.white, elevation: 2, shadowColor: const Color(0x40111418))
          : null,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(icon, color: c.primary),
      onPressed: () => showLocationPopup(context),
    );
  }
}

/// Says which location the app is using, with a button to the location page.
Future<void> showLocationPopup(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialog) {
      final app = AppScope.of(dialog);
      return AlertDialog(
        title: Text(dialog.tr('Your location', 'Lokasi anda', '您的位置')),
        content: Text(locationSourceText(dialog, app), key: const ValueKey('location-popup-text'), style: dialog.text.bodyLarge),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(dialog.tr('Close', 'Tutup', '关闭'))),
          FilledButton(
            key: const ValueKey('location-popup-change'),
            onPressed: () {
              Navigator.of(dialog).pop();
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChooseLocationScreen()));
            },
            child: Text(dialog.tr('Change location', 'Tukar lokasi', '更改位置')),
          ),
        ],
      );
    },
  );
}
