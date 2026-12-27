// Staff changes reach another open phone without a refresh. One fake Supabase is shared by both phones.
import 'dart:async';
import 'dart:convert';

import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/app/sample_data.dart';
import 'package:flood_app/screens/centres/route_screen.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

/// Tables with the same filters the app uses, plus the change signal of live_updates.sql
class FakeSupabase {
  final _signal = StreamController<void>.broadcast();
  Stream<void> get changes => _signal.stream;
  bool down = false;
  bool tokenEnded = false;
  String role = 'super_admin';
  final writes = <String>[];

  static final _at = SampleData.userLocation;
  final tables = <String, List<Map<String, dynamic>>>{
    'evacuation_points': [
      {'id': 'c1', 'name': 'Dewan A', 'lat': _at.lat, 'lon': _at.lon + 0.01, 'capacity': 200, 'occupancy': 50, 'is_open': true,
       'district': 'KLANG', 'resource_point_id': 'p1', 'location_checked': true, 'capacity_estimated': true},
    ],
    'resource_points': [{'id': 'p1', 'name': 'Depot Klang', 'lat': _at.lat, 'lon': _at.lon, 'district': 'KLANG'}],
    'inventory_items': [
      {'id': 'i1', 'resource_point_id': 'p1', 'name': 'Rice', 'quantity': 10.0, 'catalogue_unit_id': null, 'expiry_date': null, 'supply_kind': 'rice'},
    ],
    'headcounts': [],
    'centre_expected': [],
  };
  Map<String, dynamic> get centre => tables['evacuation_points']!.first;

  void change(Map<String, dynamic> to) {
    centre.addAll(to);
    _signal.add(null);
  }

  Future<HttpReply> send(String method, Uri uri, {Map<String, String> headers = const {}, String? body}) async {
    if (down) throw StateError('no internet');
    final sent = body == null ? const <String, dynamic>{} : jsonDecode(body) as Map<String, dynamic>;
    if (uri.path == '/auth/v1/token') {
      return sent['password'] == 'Admin1@123'
          ? const HttpReply(200, '{"access_token":"t","refresh_token":"r","expires_in":3600,"user":{"id":"u1"}}')
          : const HttpReply(400, '{"error":"invalid_grant"}');
    }
    final name = uri.pathSegments.last;
    final staff = headers['Authorization'] == 'Bearer t';
    if (staff && tokenEnded) return const HttpReply(401, '{"message":"JWT expired"}');
    if (name == 'staff_profiles') {
      return HttpReply(200, jsonEncode([
        {'id': 'u1', 'full_name': 'Admin', 'username': 'admin1', 'role': role, 'active': true, 'assigned_district': 'KLANG', 'assigned_resource_point_id': 'p1'},
      ]));
    }
    final rows = tables[name]!;
    if (method == 'GET') return HttpReply(200, jsonEncode(rows));
    if (!staff) return const HttpReply(403, '{"message":"not allowed"}');
    writes.add('$method $name ${body ?? ''}');
    final hit = method == 'POST'
        ? [sent]
        : [
            for (final r in rows)
              if (uri.queryParameters.entries.every((q) => q.key == 'select' || q.value == (r[q.key] == null ? 'is.null' : 'eq.${r[q.key]}'))) r,
          ];
    if (method == 'POST') rows.add(sent);
    if (method == 'DELETE') rows.removeWhere(hit.contains);
    for (final r in hit) {
      r.addAll(sent);
    }
    if (hit.isNotEmpty && name != 'inventory_items') _signal.add(null);
    return HttpReply(200, jsonEncode(hit));
  }

  static const config = SupabaseConfig(url: 'https://demo.supabase.co', publishableKey: 'sb_publishable_test');
  TestApp phone({bool staff = false}) => TestApp(
      liveData: true,
      centres: LiveCentreTable(SupabaseApi(config: config, send: send), store: InMemorySettingsStore()),
      centreChanges: changes,
      staff: staff ? LiveStaff(config, send) : null);
}

void main() {
  /// The wait that joins many changes into one reload
  Future<void> second(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  EvacuationPoint seen(TestApp a) => a.controller.centres.single.point;

  Future<void> enter(WidgetTester tester, String password) async {
    await tester.enterText(find.byKey(const ValueKey('staff-username')), 'admin1');
    await tester.enterText(find.byKey(const ValueKey('staff-password')), password);
    await tapIt(tester, find.byKey(const ValueKey('staff-sign-in')));
  }

  /// A staff phone on screen, and a public phone that is only running
  Future<(FakeSupabase, TestApp)> openStaff(WidgetTester tester, {String role = 'super_admin'}) async {
    final server = FakeSupabase()..role = role;
    final public = server.phone();
    addTearDown(public.controller.dispose);
    public.controller.addListener(() {});
    await public.controller.init();
    final staff = server.phone(staff: true);
    await staff.start(tester);
    await openTab(tester, 'More');
    final row = find.byKey(const ValueKey('more-staff'));
    await reveal(tester, row);
    for (var i = 0; i < 5; i++) {
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('Staff sign-in'), findsOneWidget);
    await enter(tester, 'Admin1@123');
    return (server, public);
  }

  Future<void> openCentre(WidgetTester tester) async {
    await tapIt(tester, find.text('Centres').last);
    await tapIt(tester, find.text('Dewan A'));
  }

  testWidgets('LV1 count, capacity and open or closed reach another open phone by themselves', (tester) async {
    final (server, public) = await openStaff(tester);
    expect(seen(public).occupancy, 50);
    await openCentre(tester);

    // Three quick taps are all counted
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('count-arrived')));
    }
    await second(tester);
    expect((server.centre['occupancy'], seen(public).occupancy), (53, 53));

    await tapIt(tester, find.byKey(const ValueKey('capacity-edit')));
    await tester.enterText(find.byType(TextField), '320');
    await tapIt(tester, find.text('Save'));
    expect(find.text('Capacity saved. Room for 320 people.'), findsOneWidget);
    await second(tester);
    expect((seen(public).capacity, seen(public).capacityEstimated), (320, false));
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    await second(tester);
    expect((seen(public).capacity, seen(public).capacityEstimated), (200, true));
    await closeResult(tester);

    await tapIt(tester, find.byType(Switch));
    await tapIt(tester, find.text('Close centre'));
    await second(tester);
    expect(seen(public).isOpen, isFalse);
    await closeResult(tester);
    await waitForSnackBar(tester);
  });

  testWidgets('LV2 capacity below the people inside is refused', (tester) async {
    final (server, _) = await openStaff(tester);
    await openCentre(tester);
    await tapIt(tester, find.byKey(const ValueKey('capacity-edit')));
    await tester.enterText(find.byType(TextField), '20');
    await tapIt(tester, find.text('Save'));
    expect(find.text('50 people are here now, so capacity cannot be lower than that'), findsOneWidget);
    expect(server.centre['capacity'], 200);
    await closeResult(tester);
    await waitForSnackBar(tester);
  });

  testWidgets('LV3 the public Centres and route pages change while open', (tester) async {
    final server = FakeSupabase();
    final app = server.phone();
    await app.start(tester);
    await openTab(tester, 'Centres');
    expect(find.textContaining('150 of 200 places left'), findsWidgets);
    server.change({'occupancy': 60});
    await second(tester);
    expect(find.textContaining('140 of 200 places left'), findsWidgets);

    final page = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(page.push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: seen(app)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('centre-changed')), findsNothing);
    server.change({'is_open': false});
    await second(tester);
    expect(find.text('This centre is not open now. Please choose another one.'), findsOneWidget);
    await tapIt(tester, find.byKey(const ValueKey('other-centres')));
    expect(find.byType(RouteScreen), findsNothing);
    expect(app.controller.tab, AppTab.centres);
  });

  testWidgets('LV4 another staff member and a stock change: this staff page keeps up, the public sees no stock', (tester) async {
    final (server, _) = await openStaff(tester);
    await openCentre(tester);
    server.change({'occupancy': 90});
    await second(tester);
    expect(find.text('90 of 200 places', findRichText: true), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapIt(tester, find.text('Supplies').last);
    await tapIt(tester, find.text('Rice'));
    await tapIt(tester, find.byKey(const ValueKey('stock-i1')));
    await tester.enterText(find.byKey(const ValueKey('qty-field')), '5');
    await tester.pump();
    await tapIt(tester, find.byKey(const ValueKey('stock-save')));
    expect(server.tables['inventory_items']!.single['quantity'], 15);
    expect(server.writes.last, 'PATCH inventory_items {"quantity":15.0}');
    await closeResult(tester);
    await waitForSnackBar(tester);
  });

  testWidgets('LV5 wrong password, no internet, sign out, and a session that ended', (tester) async {
    final (server, _) = await openStaff(tester);
    await tapIt(tester, find.byKey(const ValueKey('staff-sign-out')));
    await enter(tester, 'wrong');
    expect(find.textContaining('Wrong username or password'), findsOneWidget);
    server.down = true;
    await enter(tester, 'Admin1@123');
    expect(find.textContaining('Check your internet'), findsOneWidget);
    server.down = false;
    await enter(tester, 'Admin1@123');
    expect(find.text('People sheltered'), findsOneWidget);

    // Offline: the last numbers stay, with a warning
    server.down = true;
    server.change({});
    await second(tester);
    expect(find.textContaining('These numbers may be old'), findsOneWidget);
    server.down = false;
    server.tokenEnded = true;
    server.change({});
    await second(tester);
    expect(find.text('Staff sign-in'), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('LV6 a field officer counts people but cannot add, delete or resize a centre', (tester) async {
    await openStaff(tester, role: 'field_officer');
    await openCentre(tester);
    expect(find.byKey(const ValueKey('count-arrived')), findsOneWidget);
    expect(find.byKey(const ValueKey('capacity-edit')), findsNothing);
    expect(find.byKey(const ValueKey('centre-menu')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Add centre'), findsNothing);
    await waitForSnackBar(tester);
  });

  testWidgets('LV8 a new centre gets its map pin set, and another open phone can then get a route', (tester) async {
    final (server, public) = await openStaff(tester);
    server.change({'location_checked': false});
    await second(tester);
    expect(seen(public).locationChecked, isFalse);
    expect((await public.controller.routeTo(seen(public))).error, RouteError.unchecked);

    // Overview leads to it
    await tapIt(tester, find.text('Check the map pin of Dewan A'));
    await tapIt(tester, find.byKey(const ValueKey('pin-set')));
    FilledButton save() => tester.widget<FilledButton>(find.byKey(const ValueKey('pin-save')));
    expect(save().onPressed, isNull, reason: 'the starting guess cannot be saved without choosing');
    final old = seen(public).location;
    await tester.drag(find.byType(FlutterMap), const Offset(-90, -90));
    await tester.pumpAndSettle();
    expect(save().onPressed, isNotNull);
    await tapIt(tester, find.byKey(const ValueKey('pin-save')));
    expect(find.text('Map pin saved.'), findsOneWidget);
    await second(tester);
    final now = seen(public);
    expect(now.locationChecked, isTrue);
    expect(distanceKm(old, now.location), greaterThan(0.05));
    expect((await public.controller.routeTo(now)).plan!.to.lat, now.location.lat);

    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    await second(tester);
    expect((seen(public).locationChecked, seen(public).location.lat), (false, old.lat));
    await closeResult(tester);

    // Standing at the centre
    await tapIt(tester, find.byKey(const ValueKey('pin-set')));
    await tapIt(tester, find.byKey(const ValueKey('pin-gps')));
    await tapIt(tester, find.byKey(const ValueKey('pin-save')));
    await closeResult(tester);
    await second(tester);
    expect((seen(public).location.lat, seen(public).location.lon), (SampleData.userLocation.lat, SampleData.userLocation.lon));
    expect((await public.controller.routeTo(seen(public))).plan!.to.lon, SampleData.userLocation.lon, reason: 'not the route to the old pin');

    // Later corrections are under Centre details
    await tapIt(tester, find.text('Centre details'));
    expect(find.byKey(const ValueKey('pin-move')), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('LV10 the map pin is part of adding a centre, and what was typed is kept', (tester) async {
    final (server, public) = await openStaff(tester);
    await tapIt(tester, find.text('Centres').last);
    await tapIt(tester, find.text('Add centre'));
    FilledButton add() => tester.widget<FilledButton>(find.byKey(const ValueKey('sheet-action')));
    await tester.enterText(find.byKey(const ValueKey('add-name')), 'Dewan Baru');
    await tester.enterText(find.byKey(const ValueKey('add-capacity')), '120');
    await tester.pump();
    expect(add().onPressed, isNull, reason: 'no map pin yet');
    // Going back without choosing changes nothing
    await tapIt(tester, find.byKey(const ValueKey('add-pin')));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(add().onPressed, isNull);
    await tapIt(tester, find.byKey(const ValueKey('add-pin')));
    await tester.drag(find.byType(FlutterMap), const Offset(-90, 0));
    await tester.pumpAndSettle();
    await tapIt(tester, find.byKey(const ValueKey('pin-save')));
    expect(find.text('Dewan Baru'), findsOneWidget);
    await tapIt(tester, find.byKey(const ValueKey('sheet-action')));
    expect(find.text('Centre added: Dewan Baru'), findsOneWidget);
    await second(tester);
    final row = server.tables['evacuation_points']!.last;
    expect((row['name'], row['capacity'], row['location_checked']), ('Dewan Baru', 120, true));
    // Moving the map left puts the pin further east than the store
    expect(row['lon'], greaterThan(SampleData.userLocation.lon));
    expect(public.controller.centres.map((c) => c.point.name), contains('Dewan Baru'));
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    await second(tester);
    expect(server.tables['evacuation_points'], hasLength(1));
    await closeResult(tester);
    await waitForSnackBar(tester);
  });

  testWidgets('LV9 no pin button for a centre from the file, or for a field officer', (tester) async {
    final (server, _) = await openStaff(tester);
    server.change({'location_checked': false, 'code': 'PPS-A'});
    await second(tester);
    await openCentre(tester);
    expect(find.byKey(const ValueKey('pin-set')), findsNothing);
    server.change({'code': null});
    await second(tester);
    expect(find.byKey(const ValueKey('pin-set')), findsOneWidget);
    await waitForSnackBar(tester);

    final (other, _) = await openStaff(tester, role: 'field_officer');
    other.change({'location_checked': false});
    await second(tester);
    await openCentre(tester);
    expect(find.byKey(const ValueKey('pin-set')), findsNothing);
    await waitForSnackBar(tester);
  });

  testWidgets('LV7 a failed save says so and changes nothing', (tester) async {
    final (server, public) = await openStaff(tester);
    await openCentre(tester);
    server.down = true;
    await tapIt(tester, find.byKey(const ValueKey('count-arrived')));
    expect(find.text('Not saved. Check your internet and try again.'), findsOneWidget);
    server.down = false;
    await closeResult(tester);
    expect((server.centre['occupancy'], seen(public).occupancy), (50, 50));
    await waitForSnackBar(tester);
  });
}
