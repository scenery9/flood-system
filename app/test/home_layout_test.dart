// Home's first view: the whole app grid clears the bottom menu, and every card's update line sits at its bottom.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flood_app/screens/home/feature_grid.dart';
import 'package:flood_app/widgets/common.dart';
import 'package:flood_app/widgets/level_bar.dart';
import 'package:flood_app/widgets/pill_nav.dart';
import 'helpers.dart';

void main() {
  testWidgets('the app grid is fully visible at 411 x 931', (tester) async {
    final app = TestApp();
    await app.start(tester);
    tester.view.physicalSize = const Size(411, 931) * 3;
    tester.view.padding = const FakeViewPadding(top: 72);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(FeatureGrid)).bottom, lessThanOrEqualTo(tester.getRect(find.byType(PillNav)).top));
  });

  testWidgets('the update line is at the bottom of every area card', (tester) async {
    final app = TestApp();
    await app.start(tester);
    for (final (i, id) in const ['JHR-AWAT', 'JHR-BULOH', 'SGR-KAJANG'].indexed) {
      app.controller.selectArea(i);
    await tester.pumpAndSettle();
      final card = find.byKey(ValueKey('area-card-$id')).hitTestable().first;
      final line = find.descendant(of: card, matching: find.byType(SourceLine));
      expect(tester.getRect(card).bottom - tester.getRect(line).bottom, closeTo(16, 0.5), reason: id);
    }
  });
  testWidgets('the level bar and the name line sit at the same height on every card, long names included', (tester) async {
    for (final size in ['medium', 'large']) {
      // Kajang is Normal, Awat is at Danger with a trend note
      final app = TestApp(followed: const ['JHR-AWAT', 'JHR-BULOH', 'SGR-KAJANG'], settings: {'textSize': size});
      await app.start(tester);
      final bars = <double>[], names = <double>[];
      for (final (i, id) in const ['JHR-AWAT', 'JHR-BULOH', 'SGR-KAJANG'].indexed) {
        app.controller.selectArea(i);
        await tester.pumpAndSettle();
        final card = find.byKey(ValueKey('area-card-$id')).hitTestable().first;
        bars.add(tester.getRect(find.descendant(of: card, matching: find.byType(LevelBar))).top);
        names.add(tester.getRect(find.descendant(of: card, matching: find.byKey(const ValueKey('tile-river')))).top);
      }
      expect(bars.toSet().length, 1, reason: '$size $bars');
      expect(names.toSet().length, 1, reason: '$size $names');
    }
  });
}
