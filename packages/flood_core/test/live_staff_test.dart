// Real staff sign-in and saving (LiveStaff) against a fake server.
import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  const config = SupabaseConfig(url: 'https://demo.supabase.co', publishableKey: 'sb_publishable_test');
  Map<String, dynamic> centre({int occupancy = 10, int capacity = 200, bool open = true}) => {
        'id': 'c1', 'name': 'Dewan A', 'lat': 3.0, 'lon': 101.5, 'capacity': capacity, 'occupancy': occupancy,
        'is_open': open, 'district': 'KLANG', 'resource_point_id': 'p1', 'location_checked': true, 'capacity_estimated': true,
      };
  const path = '/rest/v1/evacuation_points';

  FakeHttp server({String role = 'super_admin', bool active = true}) => FakeHttp()
    ..reply('/auth/v1/token', 200,
        jsonEncode({'access_token': 'staff-token', 'refresh_token': 'r', 'expires_in': 3600, 'user': {'id': 'u1'}}))
    ..reply('/rest/v1/staff_profiles', 200, jsonEncode([
      {'id': 'u1', 'full_name': 'A', 'username': 'admin1', 'role': role, 'active': active, 'assigned_district': 'KLANG', 'assigned_resource_point_id': 'p1'}
    ]))
    ..reply('/rest/v1/resource_points', 200, jsonEncode([{'id': 'p1', 'name': 'Depot', 'lat': 3.0, 'lon': 101.4, 'district': 'KLANG'}]))
    ..reply(path, 200, jsonEncode([centre()]));

  Future<LiveStaff> signedIn(FakeHttp http) async {
    final s = LiveStaff(config, http.send);
    await s.signIn('admin1', 'Admin1@123');
    return s;
  }

  test('sign-in gives the role, and a switched-off account is refused and signed out', () async {
    expect((await signedIn(server(role: 'coordinator'))).session!.district, 'KLANG');
    final off = LiveStaff(config, server(active: false).send);
    await expectLater(off.signIn('admin1', 'x'), throwsA(isA<PermissionDeniedException>()));
    expect(off.session, isNull);
    await expectLater(off.centres.all(), throwsA(isA<SupabaseException>().having((e) => e.status, 'status', 401)));
  });

  test('only the changed column is sent, with the staff token and the old value as a check', () async {
    final http = server();
    final s = await signedIn(http);
    http.reply(path, 200, jsonEncode([centre(open: false)]));
    http.reply(path, 200, jsonEncode([centre(open: false)]));
    // The first list was not read yet
    await s.centres.all();
    await s.evacuation.setOpen(s.session, 'c1', false);
    final c = http.calls.lastWhere((c) => c.uri.path == path);
    expect(c.method, 'PATCH');
    expect(c.json, {'is_open': false});
    expect([c.uri.queryParameters['id'], c.uri.queryParameters['is_open']], ['eq.c1', 'eq.true']);
    expect([c.headers['Authorization'], c.headers['Prefer']], ['Bearer staff-token', 'return=representation']);
    expect((await s.centres.byId('c1'))!.isOpen, isFalse);
  });

  test('two staff count at once: the second +1 reads again and both count', () async {
    final http = server();
    final s = await signedIn(http);
    http
      ..reply(path, 200, '[]') // someone else saved first
      ..reply(path, 200, jsonEncode([centre(occupancy: 11)]))
      ..reply(path, 200, jsonEncode([centre(occupancy: 12)]));
    expect((await s.evacuation.changeOccupancy(s.session, 'c1', 1)).occupancy, 12);
    expect([for (final c in http.calls) if (c.method == 'PATCH') c.json], [{'occupancy': 11}, {'occupancy': 12}]);
  });

  test('capacity: saved as a real number, never below the people inside, not for field officers', () async {
    final http = server();
    final s = await signedIn(http);
    await expectLater(s.evacuation.setCapacity(s.session, 'c1', 9), throwsA(isA<ValidationException>()));
    await expectLater(s.evacuation.setCapacity(s.session, 'c1', 0), throwsA(isA<ValidationException>()));
    await s.evacuation.setCapacity(s.session, 'c1', 300);
    expect(http.calls.last.json, {'capacity': 300, 'capacity_estimated': false});
    final field = await signedIn(server(role: 'field_officer'));
    await expectLater(field.evacuation.setCapacity(field.session, 'c1', 300), throwsA(isA<PermissionDeniedException>()));
  });

  test('check-in goes through the database function, and the lists are read again', () async {
    final now = DateTime.now().toUtc();
    final http = server()
      ..reply('/rest/v1/headcounts', 200, jsonEncode([
        {'household_id': 'h1', 'evacuation_point_id': 'c1', 'total': 4, 'status': 'on_the_way', 'needs': ['paracetamol'],
         'updated_at': now.toIso8601String(), 'expires_at': now.add(const Duration(hours: 2)).toIso8601String()},
        {'household_id': 'old', 'evacuation_point_id': 'c1', 'total': 4, 'status': 'arrived', 'arrived_people': 4,
         'updated_at': now.toIso8601String(), 'expires_at': now.subtract(const Duration(hours: 2)).toIso8601String()},
      ]))
      ..reply('/rest/v1/rpc/confirm_headcount', 200, jsonEncode({'status': 'arrived', 'arrived_people': 4}))
      ..reply('/rest/v1/rpc/undo_confirm_headcount', 204, '');
    final s = await signedIn(http);
    final f = (await s.headcount.forCentre(s.session, 'c1')).single;
    expect([f.isHeld(DateTime.now()), f.padUsers, f.paracetamol], [true, 2, true]);
    final after = await s.headcount.confirmArrived(s.session, 'h1');
    expect([after.status, after.arrivedPeople], [HeadcountStatus.arrived, 4]);
    await s.headcount.undoConfirm(s.session, f);
    expect(http.calls.last.json, {'p_household': 'h1', 'p_status': 'on_the_way', 'p_people': 0});
    final reads = http.calls.where((c) => c.uri.path == '/rest/v1/headcounts').length;
    await s.families.all();
    expect(http.calls.where((c) => c.uri.path == '/rest/v1/headcounts').length, reads + 1);
  });

  test('new ids are version 4 UUIDs', () {
    final ids = {for (var i = 0; i < 200; i++) newUuid()};
    expect(ids, hasLength(200));
    expect(ids.every(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch), isTrue);
  });
}
