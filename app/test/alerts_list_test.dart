// TP116: Alerts page "Now" list. Swipe to remove with a confirm pop-up, your own order, top 5 then View all.
import 'package:flood_app/screens/home/alerts_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

Future<TestApp> openAlerts(WidgetTester tester) async {
  final app = TestApp();
  await app.start(tester);
  Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => const AlertsScreen()));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  group('TP116 Alerts list', () {
    testWidgets('swipe left asks first; Cancel keeps it, Remove hides it, and it can be brought back', (tester) async {
      final app = await openAlerts(tester);
      final row = find.byKey(const ValueKey('alert-JHR-SEGKECIL'));
      await tester.drag(row, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Remove this alert?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);

      await tester.drag(row, const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alert-remove-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Alert removed.'), findsOneWidget);
      await closeResult(tester);
      expect(row, findsNothing);
      expect(app.controller.alerts.now.any((a) => a.status.station.id == 'JHR-SEGKECIL'), isTrue, reason: 'only hidden on this page');

      await tapIt(tester, find.byKey(const ValueKey('alerts-restore')));
      expect(row, findsOneWidget);
    });

    testWidgets('your order is kept after a refresh; View all only past 5', (tester) async {
      final app = await openAlerts(tester);
      final before = [for (final a in app.controller.alertsNow) a.status.station.id];
      expect(before.length, greaterThan(1));
      await app.controller.reorderAlerts(before.reversed.toList());
      await app.controller.refresh();
      await tester.pumpAndSettle();
      expect([for (final a in app.controller.alertsNow) a.status.station.id], before.reversed.toList());
      final top = tester.getTopLeft(find.byKey(ValueKey('alert-${before.last}'))).dy;
      expect(top, lessThan(tester.getTopLeft(find.byKey(ValueKey('alert-${before.first}'))).dy));
      expect(find.byKey(const ValueKey('alerts-view-all')), before.length > AlertsScreen.shortList ? findsOneWidget : findsNothing);
    });
  });
}
