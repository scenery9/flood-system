import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../more/info_screens.dart';
import '../more/saved_areas_screen.dart';
import '../prepare/household_screen.dart';
import 'alerts_screen.dart';

/// Home's shortcut grid: the app's main functions as icon buttons, three a
/// row, with "See all" opening More. Report flooding is left out while locked.
class FeatureGrid extends StatelessWidget {
  const FeatureGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    final items = <(String, IconData, String, VoidCallback)>[
      ('centres', Icons.night_shelter_outlined, context.tr('Relief centres', 'Pusat pemindahan', '救济中心'),
          () => app.selectTab(AppTab.centres)),
      ('alerts', Icons.notifications_active_outlined, context.tr('Alerts', 'Amaran', '警报'), () => push(const AlertsScreen())),
      ('areas', Icons.place_outlined, context.tr('My areas', 'Kawasan saya', '我的地区'), () => push(const SavedAreasScreen())),
      ('household', Icons.family_restroom, context.tr('Household', 'Isi rumah', '家庭'), () => push(const HouseholdScreen())),
      ('emergency', Icons.phone_in_talk_outlined, context.tr('Emergency numbers', 'Nombor kecemasan', '紧急电话'),
          () => push(const EmergencyNumbersScreen())),
      ('how-ai', Icons.insights_outlined, context.tr('How the AI works', 'Cara AI berfungsi', 'AI如何运作'),
          () => push(const HowAiWorksScreen())),
    ];
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Column(children: [
            for (var r = 0; r < items.length; r += 3)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final it in items.skip(r).take(3)) Expanded(child: _Feature(id: it.$1, icon: it.$2, label: it.$3, onTap: it.$4)),
              ]),
          ]),
        ),
        Divider(height: 1, color: context.colors.divider),
        TextButton(
          key: const ValueKey('feature-see-all'),
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => app.selectTab(AppTab.more),
          child: Text(context.tr('See all', 'Lihat semua', '查看全部'), style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ]),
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
      child: InkWell(
        key: ValueKey('feature-$id'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: c.primaryTint, borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, size: 28, color: c.primary),
            ),
            const SizedBox(height: 8),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w500, color: c.text)),
          ]),
        ),
      ),
    );
  }
}
