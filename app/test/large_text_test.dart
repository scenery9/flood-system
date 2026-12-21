// Key screens at 2x text on a 360 x 640 phone in both themes. Any overflow fails.
import 'package:flood_app/screens/home/station_detail_screen.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  for (final highContrast in [false, true]) {
    testWidgets('2x text on a small phone, high contrast: $highContrast', (tester) async {
      final app = TestApp(followed: const ['JHR-BULOH', 'MLK-HAMPAR']);
      await app.start(tester);
      tester.view.physicalSize = const Size(1080, 1920); // 360 x 640 at 3x
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.controller.updateSettings(app.controller.settings.copyWith(textSize: TextSize.large, highContrast: highContrast));
      await tester.pumpAndSettle();

      // Home: saved-area card, then every part of the forecast card.
      await reveal(tester, find.byKey(const ValueKey('tile-river')).first);
      // Rainfall sits in the same row, so revealing it would slide the strip to the next area.
      expect(find.byKey(const ValueKey('tile-rain')), findsWidgets);
      for (final key in ['practice-forecast', 'forecast-chance', 'area-chance']) {
        await reveal(tester, find.byKey(ValueKey(key)).first);
        expect(find.byKey(ValueKey(key)), findsWidgets, reason: key);
      }

      // The gauge moved from the Home card to the "Why" screen.
      await tapIt(tester, find.text('Why does the AI say this?').first);
      for (final key in ['gauge-change', 'gauge-range', 'gauge-range-note', 'why-range-note']) {
        await reveal(tester, find.byKey(ValueKey(key)));
        expect(find.byKey(ValueKey(key)), findsWidgets, reason: key);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Station page with its 24-hour block.
      tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => const StationDetailScreen(stationId: 'JHR-BULOH')));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const ValueKey('area-chance')));
      expect(find.byKey(const ValueKey('area-chance')), findsOneWidget);
    });
  }
}
