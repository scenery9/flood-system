// TP75-TP79: alerts page, saved route and headcount.
import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/app/platform.dart';
import 'package:flood_app/screens/home/station_detail_screen.dart';
import 'package:flood_app/screens/home/weather_screen.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flood_app/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const awat = 'Sg. Muar di Kg. Awat';

void main() {
  group('TP75 Alerts without setup', () {
    testWidgets('Home shows the app name, no banner; Alerts page (from More) lists now and expected', (tester) async {
      await TestApp().start(tester);
      expect(find.text('FloodReady'), findsOneWidget);
      expect(find.text('Danger at $awat'), findsNothing);
      await openTab(tester, 'More');
      await tapIt(tester, find.byKey(const ValueKey('more-alerts')));
      // Now: Kg. Awat (Danger, saved) and Segamat Kecil (Warning, about 6 km away).
      expect(find.byKey(const ValueKey('alert-JHR-AWAT')), findsOneWidget);
      expect(find.byKey(const ValueKey('alert-JHR-SEGKECIL')), findsOneWidget);
      // Buloh Kasap is at Alert (below Warning) but the AI expects Warning.
      // Shown as a colour icon; the words are read out by screen readers
      await reveal(tester, find.byKey(const ValueKey('alert-JHR-BULOH')));
      expect(find.byWidgetPredicate((w) => w is RiskDot && w.label == 'Warning expected'), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('alert-JHR-SEGKECIL')));
      expect(find.byKey(const ValueKey('share-status')), findsOneWidget);
    });

    testWidgets('"Notify me from Danger": only Danger is listed', (tester) async {
      final app = TestApp(settings: const {'notificationThreshold': 'danger'});
      await app.start(tester);
      expect(app.controller.alerts.now.map((a) => a.status.station.id), ['JHR-AWAT']);
      expect(app.controller.alerts.expected, isEmpty);
    });

    testWidgets('More shows how many alerts there are now', (tester) async {
      await TestApp().start(tester);
      await openTab(tester, 'More');
      await tapIt(tester, find.byKey(const ValueKey('more-alerts')));
      expect(find.text('Now'), findsOneWidget);
    });
  });

  group('TP76 Route kept on the phone', () {
    testWidgets('the nearest open centre\'s route is saved in the background and used without internet', (tester) async {
      final app = TestApp();
      await app.start(tester);
      expect((await app.routeStore.load()).keys, ['PPS-BULOH'], reason: 'saved after Home loaded');
      app.routes.fail = true;
      await openTab(tester, 'Centres');
      await tapIt(tester, find.byKey(const ValueKey('centre-route')));
      await tapIt(tester, find.byKey(const ValueKey('route-update')));
      expect(find.textContaining('No internet: showing the route saved'), findsOneWidget);
      expect(find.text('6.2 km · about 12 min by car'), findsOneWidget);
    });

    testWidgets('steps are worded in the app language; next step in large print with Read aloud', (tester) async {
      final app = TestApp(settings: const {'language': 'ms'});
      app.routes.typed = true;
      await app.start(tester);
      await openTab(tester, 'Pusat'); // tab keys use the shown (Malay) label
      await tapIt(tester, find.byKey(const ValueKey('centre-route')));
      expect(tester.widget<Text>(find.byKey(const ValueKey('next-step'))).data, 'Mula di Jalan Awat');
      await reveal(tester, find.text('Belok kiri ke Jalan Buloh Kasap'));
      expect(find.text('Tiba di pusat pemindahan'), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('read-route-PPS-BULOH')));
      expect(app.speaker.spoken.last.$1, startsWith('Mula di Jalan Awat. Belok kiri'));
    });

    testWidgets('Centres list shows the drive time once the road route is known', (tester) async {
      await TestApp().start(tester);
      await openTab(tester, 'Centres');
      await reveal(tester, find.textContaining('6.2 km, 12 min drive').first); // in the short list
      expect(find.textContaining('6.2 km, 12 min drive'), findsWidgets);
    });

    testWidgets('"Open with space only" on See all hides full and closed centres', (tester) async {
      await TestApp().start(tester);
      await openTab(tester, 'Centres');
      await tapIt(tester, find.byKey(const ValueKey('centres-see-all')));
      expect(find.text('Dewan Jementah'), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('open-only-true')));
      expect(find.text('Dewan Jementah'), findsNothing);
      expect(find.text('Dewan Kg. Awat'), findsNothing);
    });
  });

  group('TP105 Home shortcuts', () {
    testWidgets('grid of 6 opens screens; See all opens More', (tester) async {
      final app = TestApp();
      await app.start(tester);
      for (final id in const ['alerts', 'floods', 'household', 'emergency', 'weather']) {
        await reveal(tester, find.byKey(ValueKey('feature-$id')));
      }
      await tapIt(tester, find.byKey(const ValueKey('feature-emergency')));
      expect(find.text('Emergency numbers'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapIt(tester, find.byKey(const ValueKey('feature-see-all')));
      expect(app.controller.tab, AppTab.more);
    });

    testWidgets('Weather opens MET rain radar on the user region; region can be switched; Next 3 hours plays the nowcast', (tester) async {
      await TestApp().start(tester);
      await reveal(tester, find.byKey(const ValueKey('feature-weather')));
      await tapIt(tester, find.byKey(const ValueKey('feature-weather')));
      expect(find.byKey(const ValueKey('radar-peninsular')), findsOneWidget);
      await tapIt(tester, find.text('Sabah & Sarawak'));
      expect(find.byKey(const ValueKey('radar-east')), findsOneWidget);
      // Tests have no internet: the fallback offers MET's own page.
      expect(find.byKey(const ValueKey('radar-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('radar-open-met')), findsOneWidget);
      await tapIt(tester, find.text('Next 3 hours'));
      expect(find.byKey(const ValueKey('radar-nowcast')), findsOneWidget);
      expect(find.text('Sabah & Sarawak'), findsNothing); // region switch only for Now
    });

    testWidgets('Weather opens zoomed to fill the tall frame, centred on the user', (tester) async {
      final app = TestApp();
      await app.start(tester);
      await reveal(tester, find.byKey(const ValueKey('feature-weather')));
      await tapIt(tester, find.byKey(const ValueKey('feature-weather')));
      for (final mode in ['Now', 'Next 3 hours']) {
        await tapIt(tester, find.text(mode));
        final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
        final frame = tester.getSize(find.byType(InteractiveViewer));
        final r = mode == 'Now' ? RadarRegion.peninsular : RadarRegion.nowcast;
        final scale = frame.height / r.size.height;
        expect(frame.width / r.size.width, lessThan(scale)); // tall frame: full height shows, sides cut
        final t = viewer.transformationController!.value.getTranslation();
        final you = r.pixelOf(app.controller.userLocation)!;
        expect(you.dx * scale + t.x, closeTo(frame.width / 2, 1), reason: mode);
      }
    });

    test('where places fall on the MET pictures', () {
      final kl = GeoPoint(3.14, 101.69), kuching = GeoPoint(1.55, 110.35), kk = GeoPoint(5.98, 116.07);
      expect(RadarRegion.peninsular.pixelOf(kl), const Offset(288, 360));
      expect(RadarRegion.east.pixelOf(kl), isNull); // off this picture: view starts in the middle
      for (final r in RadarRegion.values) {
        expect(Offset.zero & r.size, predicate<Rect>((s) => s.intersect(r.map) == r.map), reason: r.name);
      }
      for (final p in [kl, kuching, kk]) {
        expect(RadarRegion.malaysia.pixelOf(p), isNotNull);
        expect(RadarRegion.nowcast.pixelOf(p), isNotNull);
      }
      expect(RadarRegion.east.pixelOf(kuching), isNotNull);
      expect(RadarRegion.east.pixelOf(kk), isNotNull);
    });

    test('radar region from location', () {
      expect(radarRegionFor(null), RadarRegion.malaysia);
      expect(radarRegionFor(LocationFix(GeoPoint(3.14, 101.69))), RadarRegion.peninsular);
      expect(radarRegionFor(LocationFix(GeoPoint(1.55, 110.35))), RadarRegion.east); // Kuching
      expect(radarRegionFor(LocationFix(GeoPoint(5.98, 116.07))), RadarRegion.east); // Kota Kinabalu
      expect(radarRegionFor(LocationFix(GeoPoint(3.14, 101.69), issue: LocationIssue.denied)), RadarRegion.malaysia);
    });

    testWidgets('TP106 3-hour flood chance near the area, on Home and in full on the Why screen', (tester) async {
      final app = TestApp(followed: const ['JHR-BULOH']);
      await app.start(tester);
      await reveal(tester, find.byKey(const ValueKey('forecast-chance')));
      final a = app.controller.areaChanceFor(app.controller.currentArea!)!;
      final n = a.nearest;
      final shown = n.atDanger ? 'Danger' : percentText(n.chance!);
      expect(find.descendant(of: find.byKey(const ValueKey('forecast-chance')), matching: find.text(shown)), findsOneWidget);
      await reveal(tester, find.byKey(const ValueKey('area-chance')));
      // Main alert: the AI's 3-hour Danger chance (the sample forecast has one for JHR-BULOH).
      expect(n.hoursAhead, 3);
      expect(find.textContaining(n.atDanger ? 'is at the JPS Danger level now' : 'Chance of flood near ${n.gauge.station.name} in the next 3 hours'),
          findsWidgets);
      expect(find.byKey(const ValueKey('flood-meaning')), n.atDanger ? findsNothing : findsOneWidget);
      // Home is the short version: a higher river only when it is at Danger, no source line.
      expect(find.byKey(const ValueKey('higher-river')), a.higher?.atDanger == true ? findsWidgets : findsNothing);
      expect(find.textContaining('2026-11-17 to 2026-11-27'), findsNothing);
      // The 24-hour history chance is hidden for now
      expect(app.controller.areaChanceFor(app.controller.currentArea!, model: false), isNull);
      await tapIt(tester, find.text('Why does the AI say this?').first);
      expect(find.text('Next 24 hours'), findsNothing);
      await reveal(tester, find.byKey(const ValueKey('area-chance')));
      expect(find.byKey(const ValueKey('higher-river')), a.higher == null ? findsNothing : findsWidgets);
      if (!n.atDanger) expect(find.textContaining('From the AI forecast'), findsWidgets); // where the number comes from
    });
  });

  group('TP78 Headcount for a relief centre', () {
    testWidgets('filled from the household; send, arrive, remove', (tester) async {
      final app = TestApp();
      await app.start(tester);
      await openTab(tester, 'Centres');
      await tapIt(tester, find.byKey(const ValueKey('centre-headcount')));
      await tapIt(tester, find.text('Not now')); // household lock question
      // testProfile: 4 people, one aged 60+; medicine and machine start off.
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Who is coming? (1 of 4 counted)'), findsOneWidget);
      // Send waits until the groups add up to the 4 coming.
      await reveal(tester, find.byKey(const ValueKey('headcount-send')));
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('headcount-send'))).onPressed, isNull);
      for (var i = 0; i < 3; i++) {
        await tapIt(tester, find.byKey(const ValueKey('hc-adults-plus')));
      }
      // Sanitary pads: at most the adults and 60+ (3 + 1).
      for (var i = 0; i < 5; i++) {
        await tapIt(tester, find.byKey(const ValueKey('hc-pads-plus')));
      }
      // No oxygen or daily-medicine questions any more (same as the household form).
      expect(find.byKey(const ValueKey('hc-machine')), findsNothing);
      expect(find.byKey(const ValueKey('hc-medicine')), findsNothing);
      await tapIt(tester, find.byKey(const ValueKey('need-paracetamol')));
      await tapIt(tester, find.byKey(const ValueKey('headcount-send')));
      final h = app.controller.headcount!;
      expect([h.total, h.elderly, h.adults, h.padUsers], [4, 1, 3, 4]);
      expect(h.needs, {SpecialNeed.paracetamol}, reason: 'no wheelchair users or pets in the test household');
      await waitForSnackBar(tester);

      // Places are held; only centre staff can check the family in.
      expect(find.byKey(const ValueKey('headcount-status-arrived')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('headcount-status'))).data, 'SK Buloh Kasap expects you');
      final hall = app.controller.centres.firstWhere((n) => n.point.name == 'SK Buloh Kasap').point;
      expect([hall.occupancy, hall.expected, hall.taken], [120, 4, 124], reason: '120/400 becomes 124/400');
      await tapIt(tester, find.byKey(const ValueKey('headcount-not-coming')));
      await closeResult(tester);
      expect(app.controller.headcount!.status, HeadcountStatus.left);
      expect(app.controller.centres.firstWhere((n) => n.point.name == 'SK Buloh Kasap').point.taken, 120,
          reason: 'not coming: places given back');

      await tapIt(tester, find.byKey(const ValueKey('headcount-remove')));
      await closeResult(tester);
      expect(app.controller.headcount, isNull);
      await reveal(tester, find.byKey(const ValueKey('headcount-send')));
      expect(find.byKey(const ValueKey('headcount-send')), findsOneWidget);
    });

    testWidgets('steppers keep the four groups within the total', (tester) async {
      final app = TestApp(profile: const HouseholdProfile(people: 2));
      await app.start(tester);
      await openTab(tester, 'Centres');
      await tapIt(tester, find.byKey(const ValueKey('centre-headcount')));
      await tapIt(tester, find.text('Not now'));
      await tapIt(tester, find.byKey(const ValueKey('hc-elderly-plus')));
      await tapIt(tester, find.byKey(const ValueKey('hc-babies-plus')));
      for (final g in ['babies', 'children', 'adults', 'elderly']) {
        final plus = tester.widget<IconButton>(find.byKey(ValueKey('hc-$g-plus')));
        expect(plus.onPressed, isNull, reason: '1 older person + 1 baby = the total of 2');
      }
      // Lowering the total takes people off the groups too.
      await tapIt(tester, find.byKey(const ValueKey('hc-total-minus')));
      expect(find.text('Who is coming? (1 of 1 counted)'), findsOneWidget);
      // 1 of 1 counted: Send works.
      await reveal(tester, find.byKey(const ValueKey('headcount-send')));
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('headcount-send'))).onPressed, isNotNull);
    });
  });

  group('TP79 Fewer things to type', () {
    testWidgets('household form: − / + for each group, never more than the people at home', (tester) async {
      final app = TestApp(profile: null);
      await app.start(tester);
      await tapIt(tester, find.byKey(const ValueKey('people-plus'))); // 2 people
      await tapIt(tester, find.byKey(const ValueKey('grp-adults-plus')));
      expect(tester.widget<Text>(find.byKey(const ValueKey('groups-counted'))).data, '1 of 2 counted: must add up to 2');
      await tapIt(tester, find.byKey(const ValueKey('grp-babies-plus')));
      expect(tester.widget<Text>(find.byKey(const ValueKey('groups-counted'))).data, '2 of 2 counted');
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('grp-children-plus'))).onPressed, isNull);
      await tapIt(tester, find.byKey(const ValueKey('pets-plus')));
      expect(find.byKey(const ValueKey('hh-machine')), findsNothing); // health is not asked
      expect(find.byKey(const ValueKey('hh-medicine')), findsNothing);
      // Sanitary pads: at most the adults and 60+ (1 adult here).
      await tapIt(tester, find.byKey(const ValueKey('grp-pads-plus')));
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('grp-pads-plus'))).onPressed, isNull);
      await tapIt(tester, find.byKey(const ValueKey('household-save')));
      final p = (await app.controller.household.loadProfile())!;
      expect([p.people, p.babies, p.adults, p.pets, p.padUsers], [2, 1, 1, 1, 1]);
    });

    testWidgets('Danger: one safety card (cautions in its text), not ticks; SOS is the only call button', (tester) async {
      final app = TestApp();
      await app.start(tester);
      await openTab(tester, 'Prepare');
      await reveal(tester, find.byKey(const ValueKey('advice-danger.call')));
      expect(find.byKey(const ValueKey('tick-danger.call')), findsNothing);
      expect(find.byKey(const ValueKey('advice-danger.water')), findsNothing);
      expect(find.byKey(const ValueKey('advice-danger.high')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('advice-danger.call')), matching: find.textContaining('Do not walk or drive through flood water')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('sos')), findsOneWidget);
    });

    testWidgets('Normal: the go-bag item uses the same "What to bring" list', (tester) async {
      await TestApp().start(tester);
      await openTab(tester, 'Prepare');
      await tapIt(tester, find.text('Normal').last);
      await tapIt(tester, find.byKey(const ValueKey('start-steps')));
      await reveal(tester, find.byKey(const ValueKey('bring-normal.gobag')));
      expect(find.text('What to bring'), findsOneWidget);
    });

    testWidgets('Warning: the go-bag item lists what to bring', (tester) async {
      await TestApp().start(tester);
      await openTab(tester, 'Prepare');
      await tapIt(tester, find.text('Warning').last);
      await tapIt(tester, find.byKey(const ValueKey('start-steps')));
      while (find.byKey(const ValueKey('bring-warning.bag')).evaluate().isEmpty) {
        await tapIt(tester, find.byKey(const ValueKey('step-next')));
      }
      await reveal(tester, find.byKey(const ValueKey('bring-warning.bag')));
      expect(find.text('What to bring'), findsOneWidget);
      expect(find.text('Daily medicine for 7 days and a copy of the prescription, if anyone takes it'), findsOneWidget);
    });

    testWidgets('emergency contact from the phone\'s contacts', (tester) async {
      final app = TestApp();
      await app.start(tester);
      await openTab(tester, 'More');
      await tapIt(tester, find.text('Emergency numbers'));
      await tapIt(tester, find.byKey(const ValueKey('contact-pick')));
      expect(app.contacts.asked, 1);
      expect(app.controller.emergencyContact, '019-876 5432');
      await waitForSnackBar(tester);
    });

    testWidgets('add an area: nearest stations first, star to save from the river list', (tester) async {
      final app = TestApp(followed: const ['JHR-AWAT']);
      await app.start(tester);
      await tapIt(tester, editAreaButton());
      await tapIt(tester, find.byKey(const ValueKey('add-area')));
      expect(find.textContaining('Segamat, Johor · '), findsWidgets); // distance shown
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openTab(tester, 'Centres');
      await tapIt(tester, find.text('River'));
      await tapIt(tester, find.byKey(const ValueKey('star-JHR-BULOH')));
      expect(await app.followedStore.load(), ['JHR-AWAT', 'JHR-BULOH']);
    });

    testWidgets('drag a station card right: Save / Remove on the left edge', (tester) async {
      final app = TestApp(followed: const ['JHR-AWAT']);
      await app.start(tester);
      await openTab(tester, 'Centres');
      await tapIt(tester, find.text('River'));
      final card = find.byKey(const ValueKey('station-card-JHR-BULOH'));
      await reveal(tester, card);
      final width = tester.getSize(card).width;

      // Past 45% of the width: saved at once, and the card slides back.
      await tester.drag(card, Offset(width * 0.6, 0));
      await tester.pumpAndSettle();
      expect(await app.followedStore.load(), ['JHR-AWAT', 'JHR-BULOH']);
      expect(find.byKey(const ValueKey('swipe-action-JHR-BULOH')), findsNothing);

      // A short drag leaves the drawer open: "Remove" (white text, no icon), star hidden.
      await tester.drag(card, const Offset(80, 0));
      await tester.pumpAndSettle();
      final drawer = find.byKey(const ValueKey('swipe-action-JHR-BULOH'));
      expect(find.descendant(of: drawer, matching: find.text('Remove')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.byType(Icon)), findsNothing);
      expect(tester.widget<Text>(find.descendant(of: drawer, matching: find.text('Remove'))).style!.color, Colors.white);
      expect(tester.widget<IgnorePointer>(find.ancestor(of: find.byKey(const ValueKey('star-JHR-BULOH')), matching: find.byType(IgnorePointer)).first).ignoring,
          isTrue);
      // Tapping the card body only closes the drawer (does not open the station).
      await tester.tap(find.descendant(of: card, matching: find.text('Sg. Muar di Buloh Kasap')));
      await tester.pumpAndSettle();
      expect(drawer, findsNothing);
      expect(find.text('River levels now'), findsOneWidget); // still on Centres

      // Open again and tap Remove.
      await tester.drag(card, const Offset(80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: drawer, matching: find.text('Remove')));
      await tester.pumpAndSettle();
      expect(await app.followedStore.load(), ['JHR-AWAT']);
    });
  });

  group('TP89 Forecast as now and later', () {
    testWidgets('Now and By-time boxes and the change in words; read aloud includes them', (tester) async {
      final app = TestApp();
      await app.start(tester);
      // Home reads the full forecast aloud; the boxes themselves are on the "Why" screen.
      await tapIt(tester, find.byKey(const ValueKey('read-forecast-JHR-AWAT')));
      expect(app.speaker.spoken.single.$1, contains('Now 19.97 metres. By '));
      expect(app.speaker.spoken.single.$1, contains('2 cm above the Danger line'));
      await tapIt(tester, find.text('Why does the AI say this?').first);
      await reveal(tester, find.byKey(const ValueKey('now-later-JHR-AWAT')));
      expect(find.byKey(const ValueKey('gauge-now')), findsOneWidget);
      expect(find.byKey(const ValueKey('gauge-later')), findsOneWidget);
      // 19.97 -> 20.04 m; Danger starts at 19.95 m.
      expect(tester.widget<Text>(find.byKey(const ValueKey('gauge-change'))).data, 'Rising slowly (+7 cm)');
      expect(tester.widget<Text>(find.byKey(const ValueKey('gauge-line'))).data, '2 cm above the Danger line');
    });
    testWidgets('the next-hour forecast (t+1) is shown under the boxes and read aloud', (tester) async {
      final app = TestApp();
      await app.start(tester);
      await tapIt(tester, find.byKey(const ValueKey('read-forecast-JHR-AWAT')));
      final said = app.speaker.spoken.single.$1;
      expect(said, contains('In one hour, about 19.99 metres, likely between 19.93 metres and 20.05 metres. Right about 8 in 10 times.'));
      expect(said, contains('likely between 19.90 metres and 20.18 metres. Right about 8 in 10 times.')); // the 3-hour range
      await tapIt(tester, find.text('Why does the AI say this?').first);
      await reveal(tester, find.byKey(const ValueKey('now-later-JHR-AWAT')));
      expect(tester.widget<Text>(find.byKey(const ValueKey('gauge-next-hour'))).data, 'about 19.99 m');
      expect(tester.widget<Text>(find.byKey(const ValueKey('gauge-next-hour-note'))).data, '19.93 – 20.05 m');
      expect(tester.widget<Text>(find.byKey(const ValueKey('gauge-next-hour-note1'))).data, 'Right about 8 in 10 times');
      expect(find.textContaining('In 1 hour ('), findsOneWidget);
    });
    testWidgets('the station page shows the next-hour level, and nothing when there is none', (tester) async {
      await TestApp().start(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      Future<void> open(String id) async {
        nav.push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: id)));
        await tester.pumpAndSettle();
      }

      await open('JHR-AWAT');
      await reveal(tester, find.byKey(const ValueKey('station-next-hour')));
      expect(tester.widget<Text>(find.byKey(const ValueKey('station-next-hour'))).data, allOf(startsWith('In 1 hour ('), endsWith('about 19.99 m')));
      nav.pop();
      await tester.pumpAndSettle();
      await open('JHR-BULOH'); // no next_1h in the sample forecast
      await reveal(tester, find.byKey(const ValueKey('area-chance')));
      expect(find.byKey(const ValueKey('station-next-hour')), findsNothing);
    });
  });
}
