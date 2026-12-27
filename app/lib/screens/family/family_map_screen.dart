import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flood_core/flood_core.dart';
import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_map.dart';
import '../../widgets/common.dart';
import '../../widgets/skeleton.dart';

/// Reloads every minute while open.
class FamilyMapScreen extends StatefulWidget {
  const FamilyMapScreen({super.key});

  @override
  State<FamilyMapScreen> createState() => _FamilyMapScreenState();
}

class _FamilyMapScreenState extends State<FamilyMapScreen> {
  Timer? _timer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    unawaited(app.loadFamilyPins().whenComplete(() {
      if (mounted) setState(() => _loading = false);
    }));
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => app.loadFamilyPins());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final pins = app.familyPins;
    final now = DateTime.now();
    return SubPage(title: context.tr('Family map', 'Peta keluarga', '家人地图'), children: [
      const SizedBox(height: kGap),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppMap(
          you: app.userLocation,
          youLabel: context.tr('You', 'Anda', '您'),
          pins: [
            for (final p in pins)
              MapPin(
                id: p.member.id,
                at: GeoPoint(p.location.lat, p.location.lon),
                color: const Color(0xFF1F4E9A),
                icon: Icons.person_pin_circle,
                text: p.member.name,
                semantics: '${p.member.name}, ${formatAge(context, now.difference(p.updatedAt))}',
              ),
          ],
        ),
      ),
      const SizedBox(height: kGap),
      if (_loading && pins.isEmpty) const SkeletonList(rows: 1, dot: true) else GroupCard(children: [
        if (pins.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
                context.tr('Nobody is sharing with you right now. Locations show here while a family member has the app open and sharing on.',
                    'Tiada sesiapa berkongsi dengan anda sekarang. Lokasi dipaparkan di sini semasa ahli keluarga membuka aplikasi dan berkongsi.',
                    '目前没有人与您分享位置。家人开启应用并分享时，位置会显示在这里。'),
                key: const ValueKey('map-nobody'),
                style: context.text.bodyLarge),
          ),
        for (var i = 0; i < pins.length; i++)
          ListTile(
            key: ValueKey('pin-${pins[i].member.id}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_pin_circle, color: Color(0xFF1F4E9A)),
            title: Text(pins[i].member.name),
            subtitle: Text(context.tr('Last seen ${formatAge(context, now.difference(pins[i].updatedAt))}',
                'Kali terakhir ${formatAge(context, now.difference(pins[i].updatedAt))}',
                '最后更新 ${formatAge(context, now.difference(pins[i].updatedAt))}')),
          ),
      ]),
      NoteText(context.tr('A location older than 10 minutes is not shown.', 'Lokasi lebih 10 minit tidak dipaparkan.', '超过10分钟的位置不会显示。')),
    ]);
  }
}
