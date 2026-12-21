// TP109: at Danger, a long rain spell with more rain coming says "Leave now".
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class _FakeRain implements RainHistorySource {
  _FakeRain(this.mmPerHour, this.hours);
  final double mmPerHour;
  final int hours;
  @override
  Future<Map<DateTime, double>> hourly(String stationId, {int hours = 72}) async {
    final now = DateTime.now().toUtc();
    return {for (var i = 1; i <= this.hours; i++) now.subtract(Duration(hours: i)): mmPerHour};
  }
}

RainOutlookSource _outlook(double tomorrowMm) => FixedRainOutlookSource({
      for (final id in ['JHR-AWAT', 'JHR-BULOH', 'SGR-KAJANG'])
        id: RainOutlook(stationId: id, days: [DayRain(day: 1, mm: tomorrowMm)]),
    });

void main() {
  testWidgets('TP109.1 heavy rain for half a day and more forecast: Leave now on Home and Prepare', (tester) async {
    final app = TestApp(rainHistory: _FakeRain(3, 12), rainOutlook: _outlook(15));
    await app.start(tester);
    expect(app.controller.dangerRain?.kind, RainSpellKind.heavyHalfDay);
    expect(find.text('Leave now, do not wait 30 minutes'), findsOneWidget);
    // The reason is behind the arrow, the instruction always shows
    expect(find.textContaining('Heavy rain for half a day (36 mm in 12 hours)'), findsNothing);
    final arrow = find.descendant(of: find.byKey(const ValueKey('danger-rain')), matching: find.byKey(const ValueKey('expand-toggle')));
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(find.textContaining('Heavy rain for half a day (36 mm in 12 hours)'), findsOneWidget);
    await tester.longPress(find.text('Leave now, do not wait 30 minutes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Heavy rain for half a day (36 mm in 12 hours)'), findsNothing);
    await openTab(tester, 'Prepare');
    expect(find.byKey(const ValueKey('danger-rain')), findsOneWidget);
  });

  testWidgets('TP109.2 same rain but a dry forecast: the 30-minute rule stands', (tester) async {
    final app = TestApp(rainHistory: _FakeRain(3, 12), rainOutlook: _outlook(0));
    await app.start(tester);
    expect(app.controller.dangerRain, isNull);
    expect(find.byKey(const ValueKey('danger-rain')), findsNothing);
  });

  testWidgets('TP109.3 little rain: no card', (tester) async {
    final app = TestApp(rainHistory: _FakeRain(0.2, 3), rainOutlook: _outlook(15));
    await app.start(tester);
    expect(app.controller.dangerRain, isNull);
  });
}
