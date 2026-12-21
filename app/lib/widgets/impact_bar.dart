import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

const impactUpColor = Color(0xFFA8221A);
const impactDownColor = Color(0xFF176B3A);

/// How strongly one reason pushed the forecast, as a share of the strongest reason shown.
class ImpactBar extends StatelessWidget {
  const ImpactBar({super.key, required this.share, required this.color});

  /// 0 to 1
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // The row's text already says the amount, so screen readers skip the bar
    return ExcludeSemantics(
      child: Container(
        height: 6,
        margin: const EdgeInsets.only(top: 6),
        decoration: BoxDecoration(color: context.colors.divider, borderRadius: BorderRadius.circular(3)),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          // A sliver stays visible for a reason that only just made the list
          widthFactor: share.clamp(0.04, 1.0),
          child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        ),
      ),
    );
  }
}
