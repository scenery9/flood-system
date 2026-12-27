import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choices.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import 'centres_screen.dart';

/// "See all" from the Centres tab: every centre within 150 km, nearest
/// first. Tapping one goes back with its id, so the map highlights it.
class AllCentresScreen extends StatefulWidget {
  const AllCentresScreen({super.key, this.selectedId});
  final String? selectedId;

  @override
  State<AllCentresScreen> createState() => _AllCentresScreenState();
}

class _AllCentresScreenState extends State<AllCentresScreen> {
  bool _openOnly = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = [for (final c in app.centresInReach) if (!_openOnly || c.point.isAvailable) c];
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('All relief centres', 'Semua pusat pemindahan', '所有疏散中心')), actions: [
        HelpButton(context.tr('Within 150 km, nearest first. Tap one to see it on the map.',
            'Dalam 150 km, paling dekat dahulu. Ketik untuk lihat pada peta.', '150 公里内，由近到远。点击可在地图上查看。')),
        const SizedBox(width: 4),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 24),
        children: [
          ChoiceBoxes<bool>(
            keyPrefix: 'open-only',
            multiple: true,
            values: const [true],
            selected: {if (_openOnly) true},
            label: (_) => context.tr('Open with space only', 'Dibuka dan ada ruang sahaja', '仅显示开放且有空位'),
            onTap: (_) => setState(() => _openOnly = !_openOnly),
          ),
          const SizedBox(height: kGap),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(context.tr('No relief centres within 150 km.', 'Tiada pusat pemindahan dalam 150 km.', '150 公里内没有疏散中心。'),
                      style: context.text.bodyLarge),
                ),
              for (var i = 0; i < list.length; i++)
                CentreRow(
                  item: list[i],
                  selected: list[i].point.id == widget.selectedId,
                  last: i == list.length - 1,
                  onTap: () => Navigator.of(context).pop(list[i].point.id),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
