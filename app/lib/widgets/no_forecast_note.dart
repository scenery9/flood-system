import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/forecast_text.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Says why there is no AI forecast. A grey badge when the AI leaves out a station that does send readings.
class NoForecastNote extends StatelessWidget {
  const NoForecastNote(this.stationId, {super.key, this.canPull = false, this.showReason = true, this.style});
  final String stationId;
  final bool canPull;
  final bool showReason;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    if (!app.leftOutByAi(stationId)) {
      return Text(noForecastText(context, app, stationId, canPull: canPull), style: style ?? context.text.bodyLarge);
    }
    final reason = showReason ? leftOutReason(context, app.forecast?.leftOut[stationId]) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TagBadge(
        key: const ValueKey('no-ai-badge'),
        text: context.tr('No AI forecast here', 'Tiada ramalan AI di sini', '此处没有AI预测'),
        color: c.textMuted,
        tint: c.divider.withValues(alpha: 0.35),
        icon: Icons.remove_circle_outline,
      ),
      if (reason != null) ...[
        const SizedBox(height: 8),
        Text(reason, key: const ValueKey('no-ai-reason'), style: context.text.bodyMedium),
      ],
    ]);
  }
}
