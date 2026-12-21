// TP115: equal-height area cards with an Edit icon, and river level alerts on the Alerts page.
import 'package:flood_app/screens/home/alerts_screen.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  group('TP115 Home cards and river level alerts', () {
    testWidgets('every saved area card has the same height; Edit icon beside the name; no tag', (tester) async {
      final app = TestApp();
      await app.start(tester);
      final heights = <double>{};
      for (var k = 0; k < app.controller.areas.length; k++) {
        app.controller.selectArea(k);
        await tester.pumpAndSettle();
        heights.add(tester.getSize(find.byKey(ValueKey('area-card-${app.controller.areas[k].station.id}'))).height);
      }
      expect(heights, hasLength(1));
      expect(find.text('Saved area'), findsNothing);
      await tapIt(tester, editAreaButton());
      expect(find.text('Saved areas'), findsWidgets);
    });

    testWidgets('a river level alert on an unsaved station shows on the Alerts page once reached', (tester) async {
      final app = TestApp();
      await app.start(tester);
      final c = app.controller;
      bool listed(String id) => c.alerts.now.any((a) => a.status.station.id == id);
      // Any unsaved station the Alerts page does not list yet
      final far = c.statuses.firstWhere((s) => s.riverLevel != null && !s.isStale && !c.isSaved(s.station.id) && !listed(s.station.id));
      expect(await c.setHeightAlert(far.station.id, far.riverLevel!), isNull);
      final hit = c.alerts.now.singleWhere((a) => a.status.station.id == far.station.id);
      expect(hit.why, AlertWhy.myLevel);
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => const AlertsScreen()));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(ValueKey('alert-${far.station.id}')));
      expect(find.textContaining('Your river level alert'), findsOneWidget);
      await c.setHeightAlert(far.station.id, far.riverLevel! + 0.5);
      expect(listed(far.station.id), isFalse, reason: 'not reached yet');
    });
  });
}
