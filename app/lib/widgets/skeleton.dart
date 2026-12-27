import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Grey shape in place of text that is still loading. Still, so it never distracts.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width = double.infinity, this.height = 16});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(6)),
      );
}

/// Reads out "Loading" once for the grey shapes inside
class SkeletonGroup extends StatelessWidget {
  const SkeletonGroup({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(label: context.tr('Loading', 'Memuatkan', '正在载入'), liveRegion: true, child: ExcludeSemantics(child: child));
}

/// A card of list rows, the same height as the real rows
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 3, this.dot = false});
  final int rows;
  final bool dot;

  @override
  Widget build(BuildContext context) => SkeletonGroup(
        child: GroupCard(children: [
          for (var i = 0; i < rows; i++)
            Container(
              constraints: const BoxConstraints(minHeight: 72),
              decoration: BoxDecoration(border: i == rows - 1 ? null : Border(bottom: BorderSide(color: context.colors.divider))),
              child: Row(children: [
                if (dot) ...[const CircleAvatar(radius: 20, backgroundColor: Color(0xFFDDE3EA)), const SizedBox(width: 14)],
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    FractionallySizedBox(widthFactor: 0.7, child: SkeletonBox(height: 18)),
                    SizedBox(height: 8),
                    FractionallySizedBox(widthFactor: 0.5, child: SkeletonBox(height: 14)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}

/// Home's shape while the app starts
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(physics: const NeverScrollableScrollPhysics(), children: const [
            ScreenTitle('FloodReady', small: true),
            SizedBox(height: 16),
            SkeletonGroup(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: kMargin),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AppCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SkeletonBox(width: 200, height: 24),
                      SizedBox(height: 8),
                      SkeletonBox(width: 140),
                      SizedBox(height: 16),
                      Row(children: [
                        Expanded(child: SkeletonBox(height: 48)),
                        SizedBox(width: 32),
                        Expanded(child: SkeletonBox(height: 48)),
                      ]),
                      SizedBox(height: 16),
                      SkeletonBox(height: 32),
                      SizedBox(height: 16),
                      SkeletonBox(width: 150, height: 12),
                    ]),
                  ),
                  SizedBox(height: kGroupGap),
                  SkeletonBox(height: 56),
                  SizedBox(height: kGroupGap),
                  AppCard(child: SkeletonBox(height: 168)),
                  SizedBox(height: kGroupGap),
                  AppCard(child: SkeletonBox(height: 72)),
                ]),
              ),
            ),
          ]),
        ),
      );
}
