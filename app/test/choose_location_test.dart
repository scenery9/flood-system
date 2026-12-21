// TP114: choosing a place on the map instead of GPS, and the stand-in point when GPS is unavailable.
import 'package:flood_app/app/platform.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  group('TP114 Choose location', () {
    testWidgets('no phone location: the first saved area stands in, and Home says so', (tester) async {
      final app = TestApp(location: LocationFix(GeoPoint(2.566, 102.810), issue: LocationIssue.denied));
      await app.start(tester);
      final first = app.controller.statuses.firstWhere((s) => s.station.id == 'JHR-AWAT').station.location!;
      expect([app.controller.userLocation.lat, app.controller.userLocation.lon], [first.lat, first.lon]);
      await tapIt(tester, find.byKey(const ValueKey('home-location')));
      expect(find.textContaining('Using your first saved area'), findsOneWidget);
    });

    testWidgets('Home location icon opens a pop-up, then the map; a tapped place is used instead of GPS', (tester) async {
      final app = TestApp(location: LocationFix(GeoPoint(2.57, 102.80)));
      await app.start(tester);
      await tapIt(tester, find.byKey(const ValueKey('home-location')));
      expect(find.textContaining("Using your phone's location"), findsOneWidget);
      expect(find.byKey(const ValueKey('location-popup-text')), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('location-popup-change')));
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('choose-use'))).onPressed, isNull);
      await tester.tap(find.byType(FlutterMap));
      // The map waits briefly to rule out a double tap
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('choose-use'))).onPressed, isNotNull);
      await tapIt(tester, find.byKey(const ValueKey('choose-use')));
      expect(app.controller.usingChosenPlace, isTrue);
      expect(app.controller.usingGps, isFalse);
      await tapIt(tester, find.byKey(const ValueKey('home-location')));
      expect(find.textContaining('Using the place you chose'), findsOneWidget);
    });

    testWidgets('Centres map has the same location icon in its corner', (tester) async {
      final app = TestApp(location: LocationFix(GeoPoint(2.57, 102.80)));
      await app.start(tester);
      await openTab(tester, 'Centres');
      await tapIt(tester, find.byKey(const ValueKey('map-location')));
      expect(find.textContaining("Using your phone's location"), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('location-popup-change')));
      expect(find.byKey(const ValueKey('choose-use')), findsOneWidget);
    });

    testWidgets('a chosen place drives the forecast but is never sent as the real position', (tester) async {
      final app = TestApp(location: LocationFix(GeoPoint(2.57, 102.80)));
      await app.start(tester);
      await app.controller.choosePlace(GeoPoint(2.50, 102.90));
      await tester.pumpAndSettle();
      expect(app.controller.userLocation.lat, 2.50);
      expect(app.controller.locationIssue, isNull, reason: 'counts as a known place for nearby stations and alerts');
      expect((await app.controller.gpsPoint())!.lat, 2.57, reason: 'headcount, family and SOS use the phone');
      app.location.fix = LocationFix(GeoPoint(2.566, 102.810), issue: LocationIssue.denied);
      expect(await app.controller.gpsPoint(), isNull, reason: 'no GPS means nothing is sent, not the chosen place');
    });

    testWidgets('the chosen place is kept after a restart until GPS is switched back on in More', (tester) async {
      final app = TestApp(location: LocationFix(GeoPoint(2.57, 102.80)));
      await app.start(tester);
      await app.controller.choosePlace(GeoPoint(2.50, 102.90));
      await app.controller.refresh();
      expect(app.controller.userLocation.lat, 2.50);
      await openTab(tester, 'More');
      await tapIt(tester, find.byKey(const ValueKey('location-switch')));
      expect(app.controller.usingGps, isTrue);
      expect(app.controller.userLocation.lat, 2.57);
      expect(app.controller.locationChoice.chosen!.lat, 2.50, reason: 'kept for one-tap reuse');
    });
  });
}
