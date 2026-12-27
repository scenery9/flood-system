import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Warns on pages about one centre when staff close it or it fills up. Shows nothing while it can take people.
class CentreChangedNotice extends StatelessWidget {
  const CentreChangedNotice(this.centre, {super.key});
  final EvacuationPoint centre;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // A family with places there is not turned away by a full centre
    if (centre.isOpen && (!centre.isFull || app.hasPlaceAt(centre.id))) return const SizedBox.shrink();
    final s = RiskStyle.of(RiskLevel.danger);
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
      child: Semantics(
        liveRegion: true,
        child: Container(
          key: const ValueKey('centre-changed'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: s.tint, borderRadius: BorderRadius.circular(kCardRadius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ExcludeSemantics(child: Icon(centre.isOpen ? Icons.group_off : Icons.block, color: s.onTint)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                    centre.isOpen
                        ? context.tr('This centre is full now. Please choose another one.',
                            'Pusat ini sudah penuh. Sila pilih pusat lain.', '此中心现已满，请选择其他中心。')
                        : context.tr('This centre is not open now. Please choose another one.',
                            'Pusat ini tidak dibuka sekarang. Sila pilih pusat lain.', '此中心现在未开放，请选择其他中心。'),
                    style: context.text.titleMedium!.copyWith(color: s.onTint)),
              ),
            ]),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const ValueKey('other-centres'),
              onPressed: () {
                app.selectTab(AppTab.centres);
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
              child: Text(context.tr('See other centres', 'Lihat pusat lain', '查看其他中心')),
            ),
          ]),
        ),
      ),
    );
  }
}
