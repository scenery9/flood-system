import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart' show largeText, metres;

/// The four JPS levels with their heights. The level now is coloured and bold, so colour is never the only sign.
class LevelBar extends StatelessWidget {
  const LevelBar(this.level, {super.key, this.thresholds});
  final RiskLevel level;
  final Thresholds? thresholds;

  @override
  Widget build(BuildContext context) {
    final t = thresholds;
    String height(RiskLevel l) => t == null
        ? ''
        : metres(switch (l) {
            RiskLevel.normal => t.normal,
            RiskLevel.alert => t.alert,
            RiskLevel.warning => t.warning,
            RiskLevel.danger => t.danger,
          });
    final big = largeText(context);
    return Semantics(
      label: context.levelName(level),
      excludeSemantics: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final l in RiskLevel.values) ...[
          if (l.index > 0) const SizedBox(width: 4),
          Expanded(
            // Large text gives the level now more room and drops the other words
            flex: big && l == level ? 4 : 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                height: 10,
                decoration: BoxDecoration(
                    color: l == level ? RiskStyle.of(l).color : const Color(0xFFD5DAE0), borderRadius: BorderRadius.circular(5)),
              ),
              if (!big || l == level) ...[
                const SizedBox(height: 4),
                Text(context.levelName(l),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: TextStyle(
                        fontSize: l == level ? 15 : 13,
                        // Same line height for both sizes, so the bar is equally tall at every level
                        height: l == level ? 1.3 : 1.5,
                        fontWeight: l == level ? FontWeight.w700 : FontWeight.w500,
                        color: l == level ? RiskStyle.of(l).onTint : context.colors.textMuted)),
                if (t != null)
                  Text(l == RiskLevel.normal ? '' : height(l),
                      maxLines: 1, style: TextStyle(fontSize: 13, height: 1.3, color: context.colors.textMuted, fontFeatures: AppText.tabular)),
              ],
            ]),
          ),
        ],
      ]),
    );
  }
}
