import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../more/info_screens.dart';
import '../prepare/household_screen.dart';
import 'alerts_screen.dart';
import 'flood_events_screen.dart';
import 'weather_screen.dart';

class FeatureGrid extends StatelessWidget {
  const FeatureGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    final items = <(String, IconData, String, VoidCallback)>[
      ('alerts', Icons.notifications_active_outlined, context.tr('Alerts', 'Amaran', '警报'), () => push(const AlertsScreen())),
      ('floods', Icons.flood_outlined, context.tr('Ongoing floods', 'Banjir semasa', '正在发生的水灾'), () => push(const FloodEventsScreen())),
      ('household', Icons.family_restroom, context.tr('Household', 'Isi rumah', '家庭'), () => push(const HouseholdScreen())),
      ('emergency', Icons.phone_in_talk_outlined, context.tr('Emergency numbers', 'Nombor kecemasan', '紧急电话'),
          () => push(const EmergencyNumbersScreen())),
      ('weather', Icons.cloud_outlined, context.tr('Weather', 'Cuaca', '天气'), () => push(const WeatherScreen())),
      ('see-all', Icons.grid_view, context.tr('See all', 'Lihat semua', '查看全部'), () => app.selectTab(AppTab.more)),
    ];
    return AppCard(
      padding: EdgeInsets.zero,
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(children: [
            for (var r = 0; r < items.length; r += 3)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final it in items.skip(r).take(3)) Expanded(child: _Feature(id: it.$1, icon: it.$2, label: it.$3, onTap: it.$4)),
              ]),
          ]),
        ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.id, required this.icon, required this.label, required this.onTap});
  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: PressScale(
        // Small tiles need a bigger change to show
        scale: 0.97,
        builder: (onPress) => InkWell(
          key: ValueKey('feature-$id'),
          onTap: onTap,
          onHighlightChanged: onPress,
          borderRadius: BorderRadius.circular(kButtonRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: c.primaryTint, borderRadius: BorderRadius.circular(kButtonRadius)),
                child: Icon(icon, size: 28, color: c.primary),
              ),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w500, color: c.text)),
            ]),
          ),
        ),
      ),
    );
  }
}
